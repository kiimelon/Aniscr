# Aniscr Bench Metric Definitions

## Time and Sampling

- Each session is assigned a UUID when it starts. UTC timestamps in files use ISO 8601 with a time zone. The terminal and sampling clock use monotonic time.
- `monotonic_ns` is the Python monotonic clock reading in nanoseconds; differences across sessions are meaningless. `elapsed_s` is the difference from the session's monotonic start, in seconds, including media probing, hashing, and player startup.
- Sampling starts upon receipt of the first `playback-restart`. Subsequent samples are scheduled relative to that instant and the configured interval; missed intervals are skipped. Each row is timestamped before issuing the batch of IPC requests. IPC properties and native counters for the two processes are read sequentially.
- `first_playback_restart_ipc_proxy_s` is the monitor's monotonic elapsed time from immediately before sending `loadfile` to receiving the first `playback-restart`. It includes mpv loading and IPC return overhead. `first_frame_presentation_s` remains `null`: the current build does not expose actual first-frame presentation time.
- `sample` starts at 1. Missing values are `null` in JSON, empty fields in CSV, and `N/A` in the terminal. CSV Boolean values are lowercase `true` or `false`. Zero denotes a zero actually observed through IPC or the operating system.

## Playback and Backends

| Field | Meaning and unit |
| --- | --- |
| `position_s` | mpv playback position in seconds; keyboard seeking may move it backward. |
| `state` | Derived from cache pause, user pause, seeking, and player idle state, in priority order: `buffering`, `paused`, `seeking`, `playing` / `idle`. |
| `video_codec` / `video_decoder` | Active video format and decoder description reported through IPC. |
| `width_px` / `height_px` | Video dimensions read by mpv, in pixels. |
| `nominal_fps` | IPC `container-fps`, nominal container frame rate in frames per second. |
| `filter_output_fps_estimate` | IPC `estimated-vf-fps`, estimated video-filter output rate based on the duration of approximately 10 recent frames, in frames per second. |
| `actual_output_fps` | Actual displayed video frame rate in frames per second. No verified property exists in this build, so it is recorded as `null`. Display refresh rate, container frame rate, and estimated filter output rate are distinct. |
| `hwdec_active` | IPC `hwdec-current`. For example, `no` reports software decoding, and `videotoolbox-copy` reports the active VideoToolbox copy-back path. This field identifies the interface used by the player; it cannot expose hardware-unit telemetry within the system decoder session. |
| `vo` / `gpu_context` / `gpu_api_actual` | Actual video output and GPU context from IPC, and the actual API mapped using the capability table from mpv `--gpu-api=help`. |
| `ao` | Actual audio output backend from IPC; may be absent without an audio track. |
| `decoder_drops` / `vo_drops` | Cumulative dropped-frame counters for the mpv decoder and video output, respectively. |
| `av_sync_s` | IPC `avsync`, the most recent signed mpv A/V difference in seconds. |
| `buffering` / `cache_fill_pct` | Whether playback is paused for caching, and cache fill percentage (0-100) relative to resuming playback. |
| `paused` / `seeking` / `core_idle` | IPC pause, seeking, and player-core idle flags. |

`configuration.json` records the requested decoder and output, complete mpv argv, `loadfile` IPC parameters, and capability table. Each launch queries the frozen mpv with `--list-properties` and option help and accesses only properties advertised by that build. If IPC reports that a property is currently unavailable, the sample records it as missing. `summary.json` lists the distinct values actually observed for each backend field.

## Process Resources and Terminal

Darwin `proc_pid_rusage(RUSAGE_INFO_V0)` is read independently for the mpv and monitor PIDs. Cumulative CPU time is the sum of user and system time, converted to seconds using `mach_timebase_info`. `*_cpu_pct = 100 * change in cumulative CPU time / change in monotonic wall time between readings`. One fully utilized logical core is 100%; multiple cores may exceed 100%. Configuration and reports identify this convention as `one_logical_core_100_percent`. The first valid sample, or a sample for which native statistics are unavailable, has a missing CPU percentage.

`*_cpu_time_s` is cumulative CPU seconds for the corresponding PID. `*_rss_bytes` is instantaneous RSS in bytes. `*_peak_sampled_rss_bytes` is the maximum RSS observed in readings for that PID. Sampling starts during playback, so sampled peaks do not cover the entire process lifetime. Monitoring overhead covers the monitor PID itself; ffprobe helper processes and other system processes have separate resource attribution.

The terminal reprints its header every 20 rows. TIME and POSITION use seconds. FPS uses the actual output frame rate field. CPU uses the one-logical-core-is-100% convention. RSS uses MiB, AV_SYNC uses milliseconds, and DEC_DROP and VO_DROP use frames.
