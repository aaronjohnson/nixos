# GPU hang report for Mesa

Draft, written 2026-12-22. Not filed. Meant for
https://gitlab.freedesktop.org/mesa/mesa/-/issues, as an ANV issue. If Mesa's
developers say the kernel is at fault, the same text moves to
https://gitlab.freedesktop.org/drm/xe/kernel/-/issues.

Before filing, see "Not tested yet" and "To attach" at the end.

---

**Title:** anv: GPU hang in Fortnite shadow depth pass on Panther Lake (Arc B390, xe, vkd3d-proton)

### Description

Fortnite hangs the GPU on a Panther Lake laptop. It has happened three times in about
ninety minutes of play. The kernel resets the render engine and the game exits with
`DXGI_ERROR_DEVICE_REMOVED`.

All three hangs were in the same render pass. Unreal's GPU breadcrumbs show
`Scene > ShadowDepths > Atlas` as the active pass each time. Twice it was a spotlight
shadow in a menu scene. Once it was the terrain shadow in a match.

Two `xe` device coredumps are saved, one from each scene.

### System

- Framework Laptop 13 Pro. Core Ultra X7 358H. Arc B390, PCI 8086:b082, revision 04.
  Graphics IP version 30.0.4. BIOS 03.02.
- NixOS 26.11 (nixpkgs 2786a2a). Mesa 26.3.1, ANV.
- Kernel 7.3.9-1-cachyos-eac, `xe` driver. This is a CachyOS build, not mainline.
- GuC 70.72.1 (`xe/ptl_guc_70.bin`; the driver logs "wanted 70.54.0"). HuC 10.3.3.
  DMC `xe3lpd_dmc.bin` 2.36.
- Fortnite Release-44.10 (CL 61568780), Unreal Engine D3D12 RHI, feature level SM6.
- GE-Proton11-14. vkd3d-proton `vkd3d-1.1-5769-gcae8353ed`.
- Hyprland (Wayland). Internal panel at 2880x1920, 120 Hz.
- IOMMU translation is on (`intel_iommu=on iommu.passthrough=0`). No DMAR faults logged.

Game settings: windowed fullscreen at 1440x960, 60 fps cap. Nanite off. Global
illumination and reflections off. Shadow quality 1 (the second-lowest step). The game
log says "Ray tracing is enabled" and "Ray tracing shaders are disabled".

### What happens

1. Start Fortnite and play.
2. At some point the picture freezes.
3. About five seconds later the kernel logs an engine reset. The job timeout is 5000 ms.
4. The game reports the device as removed and exits.

The three occurrences:

| When (PST)          | Where                                   | Active shadow atlas at the hang                         |
|---------------------|-----------------------------------------|---------------------------------------------------------|
| 2026-12-21 22:24:08 | Winterfest lodge (menu scene)           | `Frontend_CozyLodge_S39.Spotlight_PresentsRight_Kick`   |
| 2026-12-21 22:53:16 | Winterfest lodge again                  | `Frontend_CozyLodge_S39.Spotlight_PresentsRight_Kick`   |
| 2026-12-22 01:34:58 | Solo match, warm-up island, 40 s in     | `Vega_Terrain.DSA_BR_Ch8S1_C` (directional, terrain)    |

The lodge hung two times out of two, four seconds after entering on the second try.
Between the lodge hangs, two matches ran for five and twelve minutes with no hang. So
the match case is not every time.

In the match hang, `CustomDepth` was also marked active, and `BasePass` had finished.
In the lodge hangs only `ShadowDepths` was active below `Scene`.

Video memory in use was 1.3 to 1.4 GB each time. The machine has 47 GB shared.

### Kernel log

From the third hang. The other two look the same.

```
xe 0000:00:02.0: [drm] Tile0: GT0: Engine reset: engine_class=rcs, logical_mask: 0x1, guc_id=96, state=0x209
xe 0000:00:02.0: [drm] Xe device coredump has been created
xe 0000:00:02.0: [drm] Check your /sys/class/drm/card0/device/devcoredump/data
xe 0000:00:02.0: [drm] Tile0: GT0: Timedout job: seqno=344778, lrc_seqno=344778, guc_id=96, flags=0x80 in GameThread [3870]
```

32 more `Timedout job` lines follow in the same second, seqno 344779 to 344871.

### Game log

```
LogD3D12RHI: Error: GPU crash detected:
	- Device 0 Removed: DXGI_ERROR_DEVICE_REMOVED
LogRHI: Error: Active GPU breadcrumbs:
	Device 0, Pipeline Graphics:
		[     Active]	Frame 5179
		[     Active]		SceneRender - ViewFamilies
		[     Active]			RenderGraphExecute
		[     Active]				Scene
		[   Finished]					BasePass
		[   Finished]					StochasticLighting
		[   Finished]					SingleLayerWaterDepthPrepass
		[     Active]					ShadowDepths
		[     Active]						BuildRenderingCommandsDeferred
		[     Active]						Atlas
		[     Active]							Vega_Terrain.DSA_BR_Ch8S1_C
		[     Active]									ParallelDraw (Index: 0, Num: 1)
		[     Active]					CustomDepth
		[Not Started]					RenderDeferredLighting
LogD3D12RHI: Error: GPU Crashed or D3D Device Removed.
```

### From the device coredumps

|                 | Lodge, 2026-12-21 22:24    | Match, 2026-12-22 01:34    |
|-----------------|----------------------------|----------------------------|
| Reason          | Timedout job, seqno 717199 | Timedout job, seqno 344778 |
| Engine          | rcs0, capture source GuC   | rcs0, capture source GuC   |
| IPEHR           | `0x7a000004`               | `0xac000003`               |
| ACTHD           | `0x000000063e0afa68`       | `0x000000063e434ecc`       |
| batch_addr[0]   | `0x000000063e0da000`       | `0x000000063f238000`       |
| RING_HEAD       | `0x14002844`               | `0x7ae01974`               |
| RING_TAIL       | `0x000006e8`               | `0x00003818`               |
| RING_ESR / EIR  | 0 / 0                      | 0 / 0                      |
| RING_INSTDONE   | `0xffdeffff`               | `0xffdeffff`               |
| ROW_INSTDONE[n] | `0x00000000`               | `0x00000000`               |

`RING_INSTDONE` is the same in both. The second lodge hang left no dump: the driver
held the first one.

Both dumps have the VM state section, 49 and 51 buffers. The hung batch address and
ACTHD fall inside captured buffers in both.

### Decoded with `aubinator_error_decode` (Mesa 26.3.1, `-Dtools=intel`)

Both decode cleanly. In both, the command streamer is stopped at a synchronisation
point that waits for the 3D pipeline to drain. The pipeline never drains.
`ROW_INSTDONE` is 0 in every slice in both dumps.

Lodge, ACTHD `0x63e0afa68`. The last commands executed:

```
0x63e0afa34:  3DPRIMITIVE_EXTENDED   RECTLIST, 3 vertices, 1 instance
0x63e0afa50:  PIPE_CONTROL           Depth Cache Flush, Depth Stall, PSS Stall Sync,
                                     Command Streamer Stall, Force Device Coherency
0x63e0afa68 (ACTHD):  3DSTATE_MULTISAMPLE
```

What follows in the batch is a depth buffer setup: `3DSTATE_DEPTH_BUFFER`,
`3DSTATE_STENCIL_BUFFER`, `3DSTATE_HIER_DEPTH_BUFFER`, then two `3DSTATE_WM_HZ_OP`.

Match, ACTHD `0x63e434ecc`. The last commands executed:

```
0x63e434e60:  3DPRIMITIVE_EXTENDED   indexed, 360 vertices, 1 instance
0x63e434e88:  PIPE_CONTROL           Post Sync: Write Timestamp
0x63e434ea0:  PIPE_CONTROL           Post Sync: Write Immediate Data
0x63e434eb8:  RESOURCE_BARRIER       Wait Stage TOP, Signal Stage Color and Compute, Immediate
0x63e434ecc (ACTHD):  MI_STORE_DATA_IMM   Immediate Data 0x8012b7bd
```

`0x8012b7bd` is the id of Unreal's `CustomDepth` breadcrumb in the game log. So the
store that would mark the start of `CustomDepth` never ran. The draw before the
barrier belongs to `ShadowDepths`. The dump and the game's breadcrumbs agree.

The two stalls differ in form: a stalling `PIPE_CONTROL` in one, a `RESOURCE_BARRIER`
in the other. Both come right after a draw in the shadow depth pass.

### Shadows off

With the game's Shadows setting at Off (`sg.ShadowQuality=0`), the lodge did not hang.
One entry, 2026-12-22 08:35, same boot, kernel and Mesa. With shadows at 1 it hung two
out of two. No engine reset in the kernel log for that session.

### Compression off

With `INTEL_DEBUG=noccs,nohiz` and shadows at 1, the lodge still hung, twice
(2026-12-22 09:09:13 and 09:14:29). Same breadcrumbs: `ShadowDepths`, atlas of the
same spotlight. The second one has a device coredump, with no compressed buffers in it. So the hang does not need colour compression or
the hierarchical depth buffer.

### Replay

First attempt, with the two dumps above. `intel_hang_replay` ran each to completion in
0.2 seconds, three times out of three. No engine reset. Those dumps hold about 125 MB
of a 1.3 GB VM, so most buffers read as a scratch page.

Second attempt, with a full capture. The game was started with
`INTEL_DEBUG=capture-all` and the lodge hung again (2026-12-22 08:43:16, shadows at 1).
That dump is 707 MB as text: 159 buffers, 19.5 GB of address space. It converts to a
16 GB hang dump.

`intel_hang_replay` in Mesa 26.3.1 could not bind this dump's three `userptr` buffers
on `xe`. It needed a small patch (see "Tool fix" below). With the patch, the replay
resets the render engine every time, four runs out of four:

```
xe 0000:00:02.0: [drm] Tile0: GT0: Engine reset: engine_class=rcs, logical_mask: 0x1, guc_id=31, state=0x3
xe 0000:00:02.0: [drm] Tile0: GT0: Timedout job: seqno=4294967169, lrc_seqno=4294967169, guc_id=31, flags=0x0 in intel_hang_repl [289967]
```

The tool's wait on the submitted job returns after 0.66 seconds, with the reset.

With that dump the replay stops about 500 commands earlier than the game did
(`RESOURCE_BARRIER` before a `COMPUTE_WALKER`, ACTHD `0x63faa09ac` against the game's
`0x63d585cdc`). 58 of its 159 buffers are compressed (PAT 9 or 11), and the tool warns
that it cannot restore those.

Third attempt: full capture with compression off. The game was started with
`INTEL_DEBUG=capture-all,noccs,nohiz` and the lodge hung again (2026-12-22 09:14:29).
That dump has 156 buffers and none with a compressed PAT index. Its replay resets the
engine three runs out of three, and stops exactly where the game stopped:

|                 | Game, 09:14:29        | Replay, 09:15:07      |
|-----------------|-----------------------|-----------------------|
| Process         | `GameThread`          | `intel_hang_repl`     |
| batch_addr[0]   | `0x000000063fad4000`  | `0x000000063fad4000`  |
| ACTHD           | `0x000000063e2b5f88`  | `0x000000063e2b5f88`  |
| IPEHR           | `0xac000003`          | `0xac000003`          |
| RING_INSTDONE   | `0xffdeffff`          | `0xffdeffff`          |
| SC_INSTDONE[0]  | `0xffffffdc`          | `0xffffffdc`          |
| ROW_INSTDONE[0] | `0x00000000`          | `0x00000000`          |

So this dump is a reproducer. It needs no game, no Proton and no anti-cheat.

It also reproduces on a second kernel. The same replay on NixOS's stock `linux-7.3.5`
(not the CachyOS build, same GuC 70.72.1) resets the engine three runs out of three
and stops at the same ACTHD `0x63e2b5f88`, with the same IPEHR and INSTDONE values.
So the hang is not specific to the CachyOS kernel.

The last commands executed, from `aubinator_error_decode`:

```
0x63e2b5e90:  3DSTATE_DEPTH_BUFFER
0x63e2b5eb0:  3DSTATE_STENCIL_BUFFER
0x63e2b5ed0:  3DSTATE_HIER_DEPTH_BUFFER
0x63e2b5ee4:  3DPRIMITIVE_EXTENDED
0x63e2b5f00:  3DSTATE_DEPTH_BUFFER
0x63e2b5f20:  3DSTATE_STENCIL_BUFFER
0x63e2b5f40:  3DSTATE_HIER_DEPTH_BUFFER
0x63e2b5f54:  3DSTATE_CPSIZE_CONTROL_BUFFER
0x63e2b5f74:  RESOURCE_BARRIER   Wait Stage TOP, Signal Stage Color and Compute,
                                 Immediate, Depth Cache, Color Cache, L1 Dataport UAV Flush
0x63e2b5f88 (ACTHD):  PIPE_CONTROL
```

Every stop captured, four from the game and the replays of two dumps, is at a
synchronisation point: a stalling `PIPE_CONTROL` or a `RESOURCE_BARRIER`.

To reproduce: build Mesa 26.3.1 with `-Dtools=intel` and the tool fix below, then

```
intel_error2hangdump -o lodge.dmp xe-devcoredump-0914.txt
intel_hang_replay -d lodge.dmp
```

The hang dump is 16 GB. The replay needs that much memory free.

### Tool fix

`intel_hang_replay_xe.c`, `userptr` buffers. The tool loaded them with `malloc`, then
stored the host address over the buffer's GPU address and bound at that address with
an empty userptr field. On this kernel the bind failed with EINVAL, then with EFAULT
once the memory was page aligned. The patch allocates page-aligned memory, keeps the
GPU address from the dump, and passes the host address in the userptr field.
`intel_error2hangdump` also prints `xe_vm_properties failed` for `null_sparse` entries
with `cpu_caching=0`. That one is not fixed and did not stop the conversion.

### Not tested yet

- A kernel newer than 7.3, or drm-tip. The replay runs on any kernel now.
- Another Mesa version, or Mesa main.
- `-dred` or `-gpucrashdebugging` on the game's command line, for finer breadcrumbs.
- Whether the lodge hang is still two out of two on a later day.
- `INTEL_DEBUG=no-resource-barrier`.

### To attach

- `xe-devcoredump-lodge.txt.zst` (16 MB) and `xe-devcoredump-match.txt.zst` (17 MB).
  Each is about 105 MB unpacked.
- The full-capture dump `xe-devcoredump-0914.txt.zst`, the reproducer. It is too big
  for an attachment and needs a download link. It holds the whole frame's memory, so
  look at what is on that screen before sharing it.
- `patches/mesa-hang-replay-userptr.patch`.
- The `xe` kernel lines from both boots.
- Not the game log or the Unreal minidump. They hold account tokens. Excerpts only.
