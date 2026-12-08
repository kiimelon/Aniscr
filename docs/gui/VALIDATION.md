# Validation

## Host and artifacts

Final signed builds and playback runs were completed on 2026-12-08 (Asia/Shanghai) on an Apple M5 Max with macOS 27.2.1 (26B131), Xcode 27.1 (27A9269) and Swift 6.4.

| Check | Result |
| --- | --- |
| Debug and Release | Both Xcode builds succeeded. Both bundles launched and passed the playback smoke test. |
| Product metadata | Aniscr 0.1 (1), `studio.remio.aniscr`. |
| Native executable | Both Mach-O executables are thin ARM64 with a minimum macOS version of 12.0. |
| Development signing | Both bundles have an Apple Development signature and Hardened Runtime. Both passed `codesign --verify --deep --strict` and satisfied their designated requirements. |
| Static freeze | All 111 archives and 4 executables matched the sizes and hashes in the manifest at `051150b5922d11802af6ac0f65e57b84ce45690d`. All 73 archives in the GUI linker configuration are in that manifest. `libmpv.a` matched the work-order SHA-256. |
| Dynamic dependencies | All reported dependencies under `otool -L` were Apple system libraries or frameworks. Both app bundles contain a single executable and no embedded dylibs or frameworks. |

Full build logs and the artifact audit are under `build/WO-GUI-001/`. The audit includes both CDHashes, executable hashes, Mach-O deployment metadata, signature verification output and complete dynamic dependency lists.

## Playback and controls

All three clips progressed with active `gpu-next`, `macvk`, Vulkan and CoreAudio in both configurations. MoltenVK 1.4.2 logged a Vulkan 1.4.357 instance using the Apple M5 Max and successful native swapchain creation. The smoke test captured both mpv window-sized render output and WindowServer PNGs of the actual AppKit window for each codec. WindowServer captures show the video composited with the Aniscr transport. The H.264 input was BT.709 SDR, and the 4K HEVC source was confirmed as Main 10 using the frozen ffprobe.

| Sample | Input | Active VideoToolbox mode and format | Audio and progression | Release GPU fresh-pass sum, last sample |
| --- | --- | --- | --- | --- |
| H.264 High | 1920×1080, 25 fps, 8-bit SDR | `videotoolbox`, NV12 | AAC, CoreAudio, advancing audio PTS | 0.609 ms |
| HEVC Main 10 | 3840×2160, 24 fps, 10-bit SDR | `videotoolbox`, P010 | E-AC-3, CoreAudio, advancing audio PTS | 2.893 ms |
| AV1 Main | 1280×720, 25 fps, 8-bit SDR | `videotoolbox`, NV12 | AAC, CoreAudio, advancing audio PTS | 1.592 ms |

The measurements are single short-run snapshots. The six per-codec snapshots across Debug and Release reported zero decoder and output drops. The telemetry also returned a signed A/V offset for all six samples. VideoToolbox status comes from `hwdec-current` and the imported hardware pixel format reported by the actual playback pipeline. The individual VideoToolbox session's hardware counters are outside the engine interface.

| Automated check | Observed result in Debug and Release |
| --- | --- |
| Empty startup | A native window was attached and captured. Idle playback position was `unavailable`. |
| Playback control | Paused clock held, exact seek settled at 5.2 seconds and produced a different rendered frame, and resuming advanced playback. Volume and mute changes read back correctly. |
| Resize and fullscreen | Windowed output resized from 1920 to 2304 pixels wide, then reached 5120 pixels wide in native fullscreen. AppKit reported both entry and exit on the same window. |
| File replacement and stop | Five consecutive replacements played in the same window. Stop returned to idle and invalidated the former clip's position and GPU timings. Launch Services opened a new file in that same process after stop. |
| Live JSON export | The benchmark snapshot returned the app and engine versions, runtime decode and render paths, timing, drop counters and unavailable markers. |
| Teardown | IPC quit during playback returned exit code 0, removed its Unix socket and logged Vulkan device and instance destruction. |

A separate Release launch opened a video via the executable's normal file argument with benchmark mode off. WindowServer captured the video in the visible player window. An AppKit `NSRunningApplication.terminate()` request returned exit code 0 and the Vulkan teardown completed.

The first hardened signed run hit a code-signing invalid-page termination in mpv's built-in LuaJIT path. The final builds disable mpv scripts and retain Hardened Runtime. An earlier IPC quit run timed out while AppKit was in its terminate-later loop. The final quit runs passed after teardown was moved outside that modal loop.

## Reproduce

Run the build and signature commands in [BUILD.md](BUILD.md) first. Use the existing M01 and M04 local clips, then create the AV1 fixture using the frozen FFmpeg. This command writes into the work-order build directory.

```sh
base="$HOME/Movies/Aniscr-Baseline"
out="$PWD/build/WO-GUI-001"
products="$out/DerivedData/Build/Products"
mkdir -p "$out/fixtures"

ffmpeg-arm-silicon-9.1/output/bin/ffmpeg -hide_banner -loglevel error \
  -i "$base/M01-H264-1080p25-SDR.mkv" -t 16 -vf scale=1280:720 \
  -c:v libsvtav1 -preset 10 -crf 33 -pix_fmt yuv420p -c:a aac \
  "$out/fixtures/AV1-720p25-AAC.mkv"
```

In a logged-in local macOS GUI session, run each bundle in turn. Use a fresh output directory for every run. The optional `--capture-screen` flag adds WindowServer screenshots when screen capture is authorized. It can be omitted for the mpv readback and IPC checks.

```sh
run_id="$(date +%Y%m%dT%H%M%S)"
for configuration in Debug Release; do
  python3 aniscr-app/Tests/playback_smoke.py \
    --app "$products/$configuration/Aniscr.app" \
    --h264 "$base/M01-H264-1080p25-SDR.mkv" \
    --hevc "$base/M04-HEVC-4K-10bit-SDR.mkv" \
    --av1 "$out/fixtures/AV1-720p25-AAC.mkv" \
    --output "$out/$configuration-$run_id" --capture-screen || exit
done
```

Local evidence is stored in `debug-validation/`, `release-validation/`, `normal-launch.json`, `normal-launch.log` and `artifact-audit.json` under `build/WO-GUI-001/`. Each playback directory contains the summary, detailed codec snapshots, app log, event log and images. Source clips and runtime captures stay out of Git.

## Manual acceptance

- [ ] Open the bundle from Finder. Open a local file with the central button and the File menu, then drag a different media file onto the video area and confirm that it replaces playback.
- [ ] Watch moving video for each codec. Check motion, color, aspect ratio, letterboxing and picture continuity while resizing and entering/exiting fullscreen.
- [ ] Listen on the intended speakers or headphones. Check audibility, stereo routing, lip sync, volume changes and mute/unmute.
- [ ] Use the actual AppKit transport controls for pause, resume, timeline seeking, volume, mute, stop and fullscreen. Confirm that the empty state returns after stop.
- [ ] Use File → Export Playback Telemetry… and inspect the saved JSON. The shared snapshot generator already passed through IPC.
- [ ] While playback is active, use the red close button, Command-W and Command-Q across separate launches. AppKit app termination was tested independently, and the actual control clicks still need this check.
