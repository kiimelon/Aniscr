# Aniscr Benchmark 2.0 (1)

Native ARM64 macOS comparison app for WO-BENCH-002. The builds use AppKit and the fixed Aniscr and IINA applications on the M5 Max MacBook Pro. Open the Release bundle and choose **Start Benchmark**. The standard run includes 72 planned 60-second slots, followed by the separately archived short diagnostics. Start automatically opens the report when the test ends. All raw artifacts are under `~/Library/Application Support/Aniscr Benchmark/Runs`.

**Aniscr Only**, **IINA Only**, and **Live Compare** observe the original M01 in the actual player windows. The OSD uses native non-interactive panels. Standard runs begin with OSD drawing off. The sample stream continues in the background.

## Build

Run `./aniscr-bench-2.0/build-app.sh Debug` and `./aniscr-bench-2.0/build-app.sh Release`. The script builds for arm64, includes the source revision in the bundle, verifies the local signature and prints the app path. It uses an ad-hoc signature by default. `ANISCR_BENCH_SIGN_IDENTITY` can select a local identity. The target Mac already supplies Xcode's `/usr/bin/python3`. The bundle includes the worker, configuration and frozen Python modules and resolves the two original application paths and eight original media files on this Mac.

## Reuse and adaptations

| Asset | Reuse |
| --- | --- |
| Benchmark 1.1.0 `engine.py` | Exact module bundled from the frozen commit. Keeps the SHA-256 implementation, Mach timebase, `proc_pid_rusage` and CPU calculation. The V0 capture also exposes user/system counters, process generation, wakeups and Physical Footprint. |
| Benchmark 1.1.0 `ipc.py` | Exact socket/protocol implementation. An adapter converts the Python 3.9 timeout into the same idle poll as newer runtimes. |
| Benchmark 1.1.0 `cli.py`, `report.py`, `METRICS.md` | Playback-restart anchor, monotonic one-second schedule, missed-slot handling, property names, nearest-rank P95 and expected counts. Benchmark 2.0 adds JSONL/CSV receipts, session/round indexes, measurement validation and comparison. |
| Aniscr `playback_smoke.py`, `MediaEngine.swift`, `Telemetry.swift` | Existing private benchmark socket and live libmpv property semantics. The project builds and runs independently of the player source projects. |
| BASELINE-001 | Original media hashes from the migration manifest, first 60 seconds, steady samples 6–60 for standard runs, three independent repetitions, group medians and sampled maxima. `~/Movies/test.mp4` and `~/Movies/Youtube/LofiGirl/cozy spring.mp4` resolve the original M03 and M07. |
| ISSUE-REGISTER and OPT-REGISTER | Output drop semantics, HDR render cost, resource variability and subtitle leads inform the evidence and hypotheses. The current run provides the evidence for each candidate. |

The media hash manifest includes the original clip sizes and locations as recorded in `~/AniscrLabTransfer/media-sha256.json`. M03 uses a 1920×1076 drawable. Other standard clips use a 1920×1080 drawable. The UI places native windows using the players' geometry controls and reads evidence from WindowServer. Aniscr uses Vulkan/gpu-next/macvk. IINA 1.4.4 uses its libmpv OpenGL host. [IINA 1.4.4 VideoView](https://github.com/iina/iina/blob/v1.4.4/iina/VideoView.swift)

## Evidence and comparison

Each run has a unique directory and each round has its own receipt, logs, samples and monotonic commands. Qualification, profiles and short specialties are separate from the 72 standard slots. Failed, skipped and aborted slots retain their reasons. Display placement is checked before the steady section contributes data, and a display-invalid standard slot is retried once after the initial matrix. The SHA-256 index covers the finalized receipts.

For acceptance recovery, launch the same AppKit entry point with `--retry-run /path/to/a/finalized/run` and use **Start Benchmark**. Recovery matches the benchmark protocol, verifies the source run index, player binaries, original media and primary display, and copies earlier valid evidence into the new unique directory. It measures the remaining or invalid slots and records both their original and replacement evidence. Report comparisons still require consistent observed conditions across all six repeats.

For each metric the comparison stores all three trial summaries, representative values, ranges, absolute differences and percentages relative to IINA. It treats zero denominators as undefined. It checks observed ranges and a unit-specific practical floor for interpretation. Categories rank within their units. Sampled system load, AC state and thermal state are recorded, and player, GUI and worker PID accounting is independent.

IINA opens its initial media from the CLI. That path prevents an equivalent explicit-load startup proxy; the launch-to-restart and IPC-ready observations remain in the evidence. The display and IPC telemetry constrain HDR comparisons. Color spans, GPU execution, physical energy and presentation instrumentation require independent verification. Sampled pauses and stalls cannot resolve sub-second frame pacing. System-level data are reported with their attribution. Internal render passes and native output-drop counters have renderer-specific scopes.

The recovered specialty inventory contains TrueHD, the audio switch at 20/40 seconds, three ASS on/off pairs at 4.616 seconds and three PGS on/off pairs at zero. Their direct-mpv historical data were collected with a different sampler. Benchmark 2.0 records the same clips, timing and track cases independently through the GUI players' IPC. Visual subtitle verification and an equivalent instrumented seek response remain unavailable.

The IINA adapter sets temporary process arguments, gives file-based support resources a private home and uses an explicit write boundary around the normal IINA paths. Ending the owned IINA PID avoids the native window-close preference write. This lifecycle limits IINA post-stop resource measurement. The test guards the digest of persisted preference values, independent of plist byte order. Guard failure terminates the run with its evidence. [IINA 1.4.4 window callback](https://github.com/iina/iina/blob/v1.4.4/iina/MainWindowController.swift)

## Development checks

Run `PYTHONDONTWRITEBYTECODE=1 PYTHONPATH=aniscr-bench-1.0:aniscr-bench-2.0/Worker /usr/bin/python3 -m unittest discover -s aniscr-bench-2.0/Tests` from the project root. These checks exercise deterministic protocol and report behavior. A separately recorded on-device run supplies the real playback acceptance evidence.
