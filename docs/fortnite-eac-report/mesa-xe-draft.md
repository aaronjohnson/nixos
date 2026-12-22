# GPU hang report for Mesa

Filed on 2026-12-22 as https://gitlab.freedesktop.org/mesa/mesa/-/work_items/17369
(Mesa, by the user). This file is the text as posted. The files are in the GitHub
release `xe-hang-2026-12-22` of this repo. If Mesa's developers say the kernel is at
fault, the same text moves to https://gitlab.freedesktop.org/drm/xe/kernel/-/issues.

---

**Title:** anv: GPU hang in Fortnite shadow depth pass on Panther Lake (Arc B390, xe, vkd3d-proton)

### Summary

Fortnite (D3D12 through vkd3d-proton) hangs the render engine on a Panther Lake laptop. The kernel resets `rcs` and the game exits with `DXGI_ERROR_DEVICE_REMOVED`.

There is a reproducer that needs no game, and it narrows the hang to one draw. An `xe` device coredump of the hang, taken with `INTEL_DEBUG=capture-all,noccs,nohiz`, replays with `intel_hang_replay`. The replay resets the engine every time and stops at the same ACTHD as the game did. It does so on two kernels.

Every hang was in the same render pass. Unreal's GPU breadcrumbs show `Scene > ShadowDepths > Atlas` active each time. With the game's shadows off, the scene that hangs every time did not hang.

### System

- Framework Laptop 13 Pro. Core Ultra X7 358H. Arc B390, PCI 8086:b082, revision 04. Graphics IP version 30.0.4. BIOS 03.02.
- NixOS 26.11 (nixpkgs 2786a2a). Mesa 26.3.1, ANV.
- Kernels: 7.3.9-1-cachyos-eac (a CachyOS build, which the game's anti-cheat needs) and NixOS's stock 7.3.5. `xe` driver on both.
- GuC 70.72.1 (`xe/ptl_guc_70.bin`; the driver logs "wanted 70.54.0"). HuC 10.3.3. DMC `xe3lpd_dmc.bin` 2.36.
- Fortnite Release-44.10 (CL 61568780), Unreal Engine D3D12 RHI, feature level SM6.
- GE-Proton11-14. vkd3d-proton `vkd3d-1.1-5769-gcae8353ed`.
- Hyprland (Wayland). Internal panel at 2880x1920, 120 Hz.
- IOMMU translation is on (`intel_iommu=on iommu.passthrough=0`). No DMAR faults logged.

Game settings: windowed fullscreen at 1440x960, 60 fps cap. Nanite off. Global illumination and reflections off. Shadow quality 1 (`sg.ShadowQuality=1`). The game log says "Ray tracing is enabled" and "Ray tracing shaders are disabled".

### To reproduce without the game

Files are at https://github.com/aaronjohnson/nixos/releases/tag/xe-hang-2026-12-22

Build Mesa 26.3.1 with `-Dtools=intel` and `mesa-hang-replay-userptr.patch` (see "Tool fix"). Then:

```
zstd -d xe-devcoredump-0914-reproducer.txt.zst
intel_error2hangdump -o lodge.dmp xe-devcoredump-0914-reproducer.txt
intel_hang_replay -d lodge.dmp
```

The hang dump is 16 GB, and the replay needs that much memory free. The tool's wait on the submitted job returns after about 0.7 seconds, with:

```
xe 0000:00:02.0: [drm] Tile0: GT0: Engine reset: engine_class=rcs, logical_mask: 0x1, guc_id=31, state=0x3
xe 0000:00:02.0: [drm] Tile0: GT0: Timedout job: seqno=4294967169, lrc_seqno=4294967169, guc_id=31, flags=0x0 in intel_hang_repl [302702]
```

The game's dump against the dump the replay leaves:

|                 | Game                  | Replay, 7.3.9-cachyos | Replay, stock 7.3.5   |
|-----------------|-----------------------|-----------------------|-----------------------|
| Process         | `GameThread`          | `intel_hang_repl`     | `intel_hang_repl`     |
| ACTHD           | `0x000000063e2b5f88`  | `0x000000063e2b5f88`  | `0x000000063e2b5f88`  |
| IPEHR           | `0xac000003`          | `0xac000003`          | `0xac000003`          |
| RING_INSTDONE   | `0xffdeffff`          | `0xffdeffff`          | `0xffdeffff`          |
| SC_INSTDONE[0]  | `0xffffffdc`          | `0xffffffdc`          | `0xffffffdc`          |
| ROW_INSTDONE[0] | `0x00000000`          | `0x00000000`          | `0x00000000`          |

Engine resets: 6 runs out of 6 on 7.3.9-cachyos, 3 out of 3 on 7.3.5.

### Where it stops

From `aubinator_error_decode` on the reproducer dump. The last commands executed:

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

Four game hangs left a dump. All four stop at a synchronisation point right after a draw: a `RESOURCE_BARRIER` in two, a stalling `PIPE_CONTROL` in two. `RING_INSTDONE` is `0xffdeffff` and `ROW_INSTDONE` is 0 in every slice, in all four.

| Hang                        | ACTHD          | Stopped after                                                   |
|-----------------------------|----------------|-----------------------------------------------------------------|
| Lodge, 2026-12-21 22:24     | `0x63e0afa68`  | RECTLIST draw, then `PIPE_CONTROL` (depth stall, CS stall)      |
| Match, 2026-12-22 01:34     | `0x63e434ecc`  | indexed draw, 360 vertices, then `RESOURCE_BARRIER`             |
| Lodge, 2026-12-22 08:43     | `0x63d585cdc`  | `PIPE_CONTROL`                                                  |
| Lodge, 2026-12-22 09:14     | `0x63e2b5f88`  | draw into a depth buffer, then `RESOURCE_BARRIER` (reproducer)  |

In the match dump the next command, never run, is an `MI_STORE_DATA_IMM` of `0x8012b7bd`. That is the id of Unreal's `CustomDepth` breadcrumb in the game log. So the dump and the game's breadcrumbs agree: the draw that did not finish belongs to `ShadowDepths`.

### The draw that does it

The reproducer's batch can be cut short. I wrote a probe at a chosen command (predicate off, a copy of the same `RESOURCE_BARRIER`, `MI_BATCH_BUFFER_END`) and replayed. A cut at the first command runs clean. A cut at the original barrier resets the engine. A binary search between the two ends on one draw, command 1459 of the 2817 decoded:

```
0x63e2b550c:  3DSTATE_VS               ksp 0x2ed100, SIMD8, 302 lines of asm, 13 sends, no loop
0x63e2b5530:  3DSTATE_SBE
0x63e2b5548:  3DSTATE_PS               ksp 0x53e40, SIMD16, kernel 0 enabled, no loop
0x63e2b5578:  3DSTATE_PS_EXTRA
0x63e2b5580:  3DSTATE_VERTEX_ELEMENTS  R32G32B32_FLOAT (vb 0), R32G32_UINT (vb 1), R32G32_UINT (vb 31)
0x63e2b559c:  3DSTATE_VF_INSTANCING
0x63e2b55a8:  3DSTATE_VF_INSTANCING
0x63e2b55b4:  3DSTATE_INDEX_BUFFER
0x63e2b55c8:  3DSTATE_CONSTANT_ALL
0x63e2b55f0:  3DSTATE_CONSTANT_ALL
0x63e2b5600:  3DPRIMITIVE_EXTENDED     indexed (RANDOM), topology 0, 783 vertices, 1 instance,
                                       Extended Parameters Present
```

- Cut just before that `3DPRIMITIVE_EXTENDED`: clean, two runs out of two.
- Cut just after it: engine reset.
- The whole batch with only that draw turned into `MI_NOOP`s: clean, two runs out of two.
- The whole batch with a different draw (command 1580) turned into `MI_NOOP`s: engine reset.

So one draw of the 164 in the frame is enough, and needed, for the hang. It is 126 commands before the point where the command streamer stops. Neither of its shaders has a loop. Their disassembly is in the release as `culprit-draw-1459-vs.txt` and `culprit-draw-1459-ps.txt`. The script is `xe-hang-bisect.py`.

### In the game

Six hangs in two days:

| When (PST)          | Where                              | Active shadow atlas                                     | `INTEL_DEBUG`               |
|---------------------|------------------------------------|---------------------------------------------------------|-----------------------------|
| 2026-12-21 22:24:08 | Winterfest lodge (a menu scene)    | `Frontend_CozyLodge_S39.Spotlight_PresentsRight_Kick`   | unset                       |
| 2026-12-21 22:53:16 | Lodge                              | same                                                    | unset                       |
| 2026-12-22 01:34:58 | Solo match, warm-up island, 40 s in | `Vega_Terrain.DSA_BR_Ch8S1_C` (terrain)                | unset                       |
| 2026-12-22 08:43:16 | Lodge                              | same as the first                                       | `capture-all`               |
| 2026-12-22 09:09:13 | Lodge                              | same                                                    | `noccs,nohiz`               |
| 2026-12-22 09:14:29 | Lodge                              | same                                                    | `capture-all,noccs,nohiz`   |

- The lodge hangs every time with shadows on: five entries, five hangs, within seconds.
- With the game's Shadows setting at Off (`sg.ShadowQuality=0`) the lodge did not hang. One entry.
- `noccs,nohiz` does not avoid it. The dump from that run has no buffer with a compressed PAT index.
- Matches hang less often. Two matches of five and twelve minutes ran clean before the one that hung.
- Video memory in use was 1.3 to 1.4 GB each time.

Game log at the match hang:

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

### Replays that did not match

- Dumps taken without `capture-all` hold about 125 MB of the VM. Their replay finishes in 0.2 seconds with no reset.
- A `capture-all` dump taken with compression on does reset the engine in replay, but about 500 commands earlier than the game stopped. 58 of its 159 buffers have a compressed PAT index (9 or 11), and `intel_hang_replay` warns that it cannot restore those.
- Only the dump taken with `capture-all,noccs,nohiz` replays to the game's own stop point.

### Tool fix

`intel_hang_replay_xe.c`, `userptr` buffers. The tool loads them with `malloc`, then stores the host address over the buffer's GPU address and binds at that address with an empty userptr field. Here the bind failed with EINVAL, and with EFAULT once the memory was page aligned. The patch allocates page-aligned memory, keeps the GPU address from the dump, and passes the host address in the userptr field. I can send it as a merge request.

`intel_error2hangdump` also prints `xe_vm_properties failed` for `null_sparse` entries with `cpu_caching=0`. That one is not fixed and did not stop the conversion.

### Not tested

- A kernel newer than 7.3, or drm-tip.
- Mesa main.
- `INTEL_DEBUG=no-resource-barrier`.

### Files

In the release linked above:

- `xe-devcoredump-0914-reproducer.txt.zst` (210 MB): the dump that replays.
- `xe-devcoredump-lodge-1221.txt.zst`, `xe-devcoredump-match-1222.txt.zst`: the first two dumps, default capture.
- `replay-dump-7.3.5.txt`, `replay-dump-7.3.9-cachyos.txt`: the dumps the replay left on each kernel.
- `mesa-hang-replay-userptr.patch`
- `kernel-xe-lines.txt`: the `xe` kernel log lines.
- `culprit-draw-1459-vs.txt`, `culprit-draw-1459-ps.txt`, `xe-hang-bisect.py`: see "The draw that does it".

The game log and the Unreal minidump are not included, because they hold account tokens. I can pull more excerpts on request.
