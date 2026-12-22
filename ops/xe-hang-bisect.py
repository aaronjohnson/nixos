#!/usr/bin/env python3
"""Find the command in a captured xe GPU hang after which the GPU stops draining.

The reproducer is a hang dump (see ops/xe-hang-replay.sh). Its batch ends, in
effect, at a RESOURCE_BARRIER that never completes. This script cuts the batch
short at a chosen command: it writes a "probe" there (predicate off, a copy of
that same barrier, MI_BATCH_BUFFER_END) and replays. If the engine is reset, the
fault is already in the commands before the cut. A binary search over the cut
point then names the first command that makes the barrier hang.

  ops/xe-hang-bisect.py probe N     replay with the cut at command N (1-based,
                                    in the order of the decoded dump)
  ops/xe-hang-bisect.py bisect      binary search; prints each step and the result
  ops/xe-hang-bisect.py skip N...   replay the whole batch with commands N... as NOOPs
  ops/xe-hang-bisect.py list A B    print commands A..B with their addresses

Each replay hangs the render engine on purpose; the kernel resets it in under a
second. Variants are reflink copies of the 16 GB dump, deleted after each run.
Nothing is written to the original dump. Results: ops/log/xe-hang-bisect.log.
"""
import os
import re
import struct
import subprocess
import sys
import time

HOME = os.path.expanduser("~")
BASE = f"{HOME}/.local/share/eac-reports/2026-12-22/xe-devcoredump-0914"
DUMP = BASE + ".hang.dmp"
DECODED = BASE + ".decoded.txt"
TOOL = f"{HOME}/.local/share/eac-reports/mesa-intel-tools/bin/intel_hang_replay"
LOG = os.path.join(os.path.dirname(os.path.realpath(__file__)), "log", "xe-hang-bisect.log")

# Block sizes from Mesa's src/intel/common/intel_hang_dump.h (version 2).
HEADER, BO, MAP, EXEC, HW_IMAGE, VM_FLAGS = 1, 2, 3, 4, 5, 6
BLOCK_SIZE = {HEADER: 24, BO: 112, MAP: 88, EXEC: 16, HW_IMAGE: 24, VM_FLAGS: 12}
NULL_SPARSE = 3

MI_SET_PREDICATE_OFF = 0x00800000
MI_BATCH_BUFFER_END = 0x05000000
BARRIER_DWORDS = 5


def index_dump(path):
    """Return [(gpu_addr, size, file_offset)] for every buffer with data."""
    bos = []
    with open(path, "rb") as f:
        while True:
            base = f.read(8)
            if len(base) < 8:
                break
            (btype, _pad) = struct.unpack("<II", base)
            rest = f.read(BLOCK_SIZE[btype] - 8)
            if btype == BO:
                mem_type = struct.unpack_from("<I", rest, 4)[0]
                addr, size = struct.unpack_from("<QQ", rest, len(rest) - 16)
                # Every buffer has its data in the file, sparse placeholders too.
                if mem_type != NULL_SPARSE:
                    bos.append((addr, size, f.tell()))
                f.seek(size, os.SEEK_CUR)
            elif btype == HW_IMAGE:
                size = struct.unpack_from("<Q", rest, 0)[0]
                f.seek(size, os.SEEK_CUR)
    return bos


def file_offset(bos, addr, length):
    for start, size, off in bos:
        if start <= addr and addr + length <= start + size:
            return off + (addr - start)
    raise SystemExit(f"address {addr:#x} (+{length}) is not inside one captured buffer")


def commands():
    """[(addr, name)] in decode order, and the 1-based index of the stop."""
    rx = re.compile(r"^0x([0-9a-f]+)( \(ACTHD\))?: +0x[0-9a-f]+: +([A-Z0-9_]+)")
    cmds, stop = [], None
    with open(DECODED, errors="replace") as f:
        for line in f:
            m = rx.match(line)
            if m:
                cmds.append((int(m.group(1), 16), m.group(3)))
                if m.group(2):
                    stop = len(cmds)
    return cmds, stop


def resets_since(stamp):
    out = subprocess.run(["journalctl", "-k", "-b", "--since", stamp, "--no-pager"],
                         capture_output=True, text=True).stdout
    return out.count("Engine reset")


def probe(bos, cmds, barrier, n, keep=False):
    """Replay with the cut at command n. True if the engine was reset."""
    addr = cmds[n - 1][0]
    words = [MI_SET_PREDICATE_OFF] + barrier + [MI_BATCH_BUFFER_END]
    blob = struct.pack(f"<{len(words)}I", *words)
    off = file_offset(bos, addr, len(blob))
    variant = f"{BASE}.probe-{n}.hang.dmp"
    subprocess.run(["cp", "--reflink=always", DUMP, variant], check=True)
    try:
        with open(variant, "r+b") as f:
            f.seek(off)
            f.write(blob)
        stamp = time.strftime("%Y-%m-%d %H:%M:%S")
        time.sleep(1.1)  # journal --since has one-second resolution
        stamp = time.strftime("%Y-%m-%d %H:%M:%S")
        subprocess.run(["timeout", "240", TOOL, "-d", variant],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(1.5)
        hung = resets_since(stamp) > 0
    finally:
        if not keep:
            os.unlink(variant)
    line = f"{time.strftime('%FT%T')} cut at {n} ({addr:#x} {cmds[n - 1][1]}): {'RESET' if hung else 'clean'}"
    print(line, flush=True)
    with open(LOG, "a") as f:
        f.write(line + "\n")
    return hung


def main():
    cmds, stop = commands()
    if len(sys.argv) >= 4 and sys.argv[1] == "list":
        for i in range(int(sys.argv[2]), int(sys.argv[3]) + 1):
            print(f"{i:5d} {cmds[i - 1][0]:#x} {cmds[i - 1][1]}{'  <- ACTHD' if i == stop else ''}")
        return
    os.makedirs(os.path.dirname(LOG), exist_ok=True)
    bos = index_dump(DUMP)
    barrier_n = stop - 1
    b_addr, b_name = cmds[barrier_n - 1]
    assert b_name == "RESOURCE_BARRIER", b_name
    with open(DUMP, "rb") as f:
        f.seek(file_offset(bos, b_addr, 4 * BARRIER_DWORDS))
        barrier = list(struct.unpack(f"<{BARRIER_DWORDS}I", f.read(4 * BARRIER_DWORDS)))
    assert barrier[0] == 0xAC000003, hex(barrier[0])
    print(f"{len(cmds)} commands, {len(bos)} buffers, barrier at command {barrier_n} ({b_addr:#x})")

    if sys.argv[1] == "probe":
        probe(bos, cmds, barrier, int(sys.argv[2]), keep="--keep" in sys.argv)
        return
    if sys.argv[1] == "skip":
        # Replay the whole batch with the named commands turned into MI_NOOPs.
        variant = f"{BASE}.skip.hang.dmp"
        subprocess.run(["cp", "--reflink=always", DUMP, variant], check=True)
        try:
            with open(variant, "r+b") as f:
                for n in [int(a) for a in sys.argv[2:]]:
                    length = cmds[n][0] - cmds[n - 1][0]
                    assert 0 < length <= 256, (n, length)
                    f.seek(file_offset(bos, cmds[n - 1][0], length))
                    f.write(bytes(length))
            time.sleep(1.1)
            stamp = time.strftime("%Y-%m-%d %H:%M:%S")
            subprocess.run(["timeout", "240", TOOL, "-d", variant],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            time.sleep(1.5)
            hung = resets_since(stamp) > 0
        finally:
            os.unlink(variant)
        line = f"{time.strftime('%FT%T')} whole batch without {' '.join(sys.argv[2:])}: {'RESET' if hung else 'clean'}"
        print(line)
        with open(LOG, "a") as f:
            f.write(line + "\n")
        return
    if sys.argv[1] == "bisect":
        lo, hi = 1, barrier_n  # cut at lo must be clean, cut at hi must reset
        if not probe(bos, cmds, barrier, hi):
            raise SystemExit("the cut at the original barrier does not reset: method is not valid")
        if probe(bos, cmds, barrier, lo):
            raise SystemExit("the cut at the first command resets: method is not valid")
        while hi - lo > 1:
            mid = (lo + hi) // 2
            hung = probe(bos, cmds, barrier, mid)
            if not hung:  # a clean result is checked twice before it is believed
                hung = probe(bos, cmds, barrier, mid)
            if hung:
                hi = mid
            else:
                lo = mid
        print(f"\nFirst cut that resets: {hi}. So command {hi - 1} is the last one needed:")
        for i in range(max(1, hi - 12), hi + 1):
            print(f"{i:5d} {cmds[i - 1][0]:#x} {cmds[i - 1][1]}{'   <- culprit' if i == hi - 1 else ''}")
        return
    raise SystemExit(__doc__)


if __name__ == "__main__":
    main()
