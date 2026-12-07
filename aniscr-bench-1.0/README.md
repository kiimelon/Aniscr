# Aniscr Bench 1.0.0

Aniscr Bench launches the frozen mpv binary in the Aniscr project to play local video and record playback state, backends, and process resources. It requires Apple Silicon, macOS 12.0 or later, and native ARM64 Python 3.9 or later accessible from the command line. No additional Python packages are required. Windowed playback requires a macOS graphical session; media with audio uses CoreAudio.

## Play Local Video

```sh
"$HOME/Projects/Aniscr/aniscr-bench-1.0/output/bin/aniscr-bench" "/path/to/video.mkv"
```

Replace the quoted media path with the absolute path to a local video. The playback window retains mpv's default keyboard controls, including Space to pause, arrow keys to seek, and `q` to quit. By default, software decoding, `gpu-next`, automatic GPU API selection, and CoreAudio are requested. The current frozen mpv advertises only Vulkan (`macvk`) for windowed rendering. Requesting `--gpu-api=opengl` records the request and capability probe and exits with an error. Explicit `--hwdec=no`, `--hwdec=auto`, and decoding modes advertised by the build are supported.

| Option | Behavior |
| --- | --- |
| `--hwdec=no` | Request software decoding (default). |
| `--hwdec=auto` | Allow mpv to select an available decoding mode; see `hwdec_active` for the actual mode. |
| `--gpu-api=vulkan` / `--gpu-api=opengl` | Request a specific GPU API; the actual API is recorded using the IPC GPU context and the binary's capability table. |
| `--duration=60` | Run for 60 seconds of monotonic wall time after the first `playback-restart`, including pauses and buffering. |
| `--interval=1` | Sampling interval in seconds; fractional values are accepted, minimum 0.01, default 1. |
| `--quiet` | Suppress scrolling data rows; the session directory is still reported to stderr on exit. |
| `--headless` | Separate diagnostic mode using `vo=null` and `ao=null`, with no window; GPU API must be `auto`. |
| `--output-dir=PATH` | Set the parent session directory; defaults to `output/sessions/` within the tool. |
| `--verify` | Read the freeze manifest, verify sizes and SHA256 hashes of 111 archives and 4 executables, and output mpv capability-probe JSON on success. |
| `--version` / `--help` | Display version or help. |

Each session uses a new log directory and a private Unix socket with a short path. The tool passes `--no-config` and disables user scripts and automatic configuration. Closing the window, pressing `q`, natural completion, Ctrl+C, or playback failure preserves collected data and cleans up subprocesses and IPC. Normal completion and intentional quit return 0; Ctrl+C returns 130, SIGTERM 143, runtime errors 1, and argument errors 2. Sessions are marked incomplete after an intentional window or player closure, interruption, or error.

Each session contains `environment.json`, `media.json`, `configuration.json`, `session.log`, `mpv.log`, `metrics.csv`, `metrics.jsonl`, `events.jsonl`, and `summary.json`. Raw mpv stdout/stderr is separately stored in `mpv.stderr.log`. Session UUIDs are independent and historical directories are not overwritten. Media paths, logs, and hashes are stored locally. [Metric definitions](METRICS.md).

## Automated Acceptance

Run in a terminal with a graphical session and an available audio device:

```sh
python3 "$HOME/Projects/Aniscr/aniscr-bench-1.0/tests/acceptance.py" \
  --output-dir "$PWD/aniscr-bench-smoke"
```

The output directory must be new. The tool uses short synthetic clips and briefly opens playback windows. If the terminal process has macOS Accessibility permission, the acceptance script clicks the actual window close button only on the mpv process it launched. Otherwise, the report records the measured Ctrl+C and `CLOSE_WIN` binding results separately and marks the actual button as pending manual acceptance. Exit code 0 means all checks passed, 1 means a check failed, and 2 means only manual acceptance remains pending.
