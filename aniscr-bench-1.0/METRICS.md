# Aniscr Bench 指标定义

## 时间与采样

- 每个会话开始后分配 UUID。文件中的 UTC 时间为 ISO 8601，带时区。终端与采样时钟以单调时间为准。
- `monotonic_ns` 是 Python 单调时钟读数，单位纳秒，跨会话差值无意义。`elapsed_s` 是该时间减去本会话单调起点，单位秒。它包括素材探测、哈希和播放器启动时间。
- 收到首个 `playback-restart` 后开始采样。后续以该时刻和设定周期安排采样，错过的周期直接跳过。每行的时间戳取自发出该批 IPC 请求前，IPC 属性和两个进程的原生计数依次读取。
- `first_playback_restart_ipc_proxy_s` 是监控程序记录发送 `loadfile` 前到收到首次 `playback-restart` 的单调时钟差值。它包括 mpv 加载与 IPC 回传开销。`first_frame_presentation_s` 保留为 `null`，当前构建未提供实际首帧呈现时间。
- `sample` 从 1 开始。缺失值在 JSON 中为 `null`、CSV 中为空字段、终端中为 `N/A`。CSV 的布尔值为小写 `true` 或 `false`。0 表示 IPC 或系统实际观测到零。

## 播放及后端

| 字段 | 含义及单位 |
| --- | --- |
| `position_s` | mpv 播放位置，秒。键盘跳转可使其倒退 |
| `state` | 根据缓存暂停、用户暂停、寻址和播放器 idle 状态确定。优先级依次为 `buffering`、`paused`、`seeking`、`playing` / `idle` |
| `video_codec` / `video_decoder` | IPC 实际活动视频格式与解码器描述 |
| `width_px` / `height_px` | mpv 读取的视频参数，像素 |
| `nominal_fps` | IPC `container-fps`，容器标称帧率，帧/秒 |
| `filter_output_fps_estimate` | IPC `estimated-vf-fps`，按近 10 帧时长估算的视频滤镜输出速率，帧/秒 |
| `actual_output_fps` | 实际显示的视频帧率，帧/秒。本构建无已验证属性，记录为 `null`。显示器刷新率、容器帧率和滤镜输出估计各有独立含义 |
| `hwdec_active` | IPC `hwdec-current`。例如 `no` 表示报告软件解码，`videotoolbox-copy` 表示已启用 VideoToolbox 取回路径。此字段反映播放器所用接口，无法读取系统解码会话内部的硬件单元遥测 |
| `vo` / `gpu_context` / `gpu_api_actual` | IPC 实际视频输出、GPU context 和经由 mpv 的 `--gpu-api=help` 对照表映射得到的实际 API |
| `ao` | IPC 实际音频输出后端。无音轨时可缺失 |
| `decoder_drops` / `vo_drops` | mpv 解码器和视频输出各自的累计掉帧计数 |
| `av_sync_s` | IPC `avsync`，mpv 最近的 A/V 差值，秒，保留符号 |
| `buffering` / `cache_fill_pct` | 是否因缓存暂停，以及恢复播放对应的缓冲填充百分比（0–100） |
| `paused` / `seeking` / `core_idle` | IPC 暂停、寻址及播放器核心空闲标志 |

`configuration.json` 记录请求的解码器和输出、完整 mpv argv、`loadfile` IPC 参数及能力表。每次启动对冻结的 mpv 执行 `--list-properties` 与选项帮助查询，只访问该构建公布的属性。IPC 返回属性当前不可取时，该样本记录为缺失。`summary.json` 汇总每个后端字段实际观测到的不同值。

## 进程资源及终端

独立读取 mpv 和监控程序 PID 的 Darwin `proc_pid_rusage(RUSAGE_INFO_V0)`。CPU 累计计数为用户态与系统态之和，使用 `mach_timebase_info` 转换成秒。`*_cpu_pct = 100 × 两次累计 CPU 时间的差值 ÷ 两次读取的单调墙钟差值`。单个逻辑核心满载是 100%，多核累加可以超过 100%。配置和报告记录口径 `one_logical_core_100_percent`。首个有效样本或原生统计不可读时，当期 CPU 百分比为空。

`*_cpu_time_s` 为各自 PID 的累计 CPU 秒数。`*_rss_bytes` 为实时 RSS 字节数。`*_peak_sampled_rss_bytes` 为该 PID 各次读取中观测到的最大 RSS。采样始于播放，因此采样峰值无法覆盖进程完整生命周期。监控开销包含监控 PID 本身，ffprobe 辅助进程和其他系统进程有各自的资源归属。

终端每 20 行重印标题。TIME、POSITION 使用秒。FPS 使用实际输出帧率字段。CPU 使用单核 100% 的百分比口径。RSS 使用 MiB，AV_SYNC 使用毫秒，DEC_DROP 与 VO_DROP 使用帧。

## 汇总与完整性

对报告内每项数值记录有效数、缺失数、平均值、中位数、P95 和最大值。P95 使用最近秩法 `ceil(0.95 × 有效样本数)`。报告通过采样和掉帧 IPC 订阅记录可见的掉帧计数，收到计数器重置后按新段累计。合计为两个可用计数之和。属性不可读或子进程在最终计数回传前退出时，报告仅覆盖最后可见的更新。

自然 EOF 或达到指定时间、且具备活动视频输出等证据时，`complete` 为 `true`。窗口关闭、主动退出、信号、IPC 意外断开和其他异常为不完整会话。未取得数据的数值不参与统计，也不补零。所有会话都设 `performance_baseline: false`，正式基线的素材和验收由用户决定。

## 1.1.0 — Rendering telemetry

- `display_refresh_hz`: display refresh rate, not video presentation FPS.
- `hwdec_interop`: active hardware image interoperation.
- `video_output_pixfmt`, `hardware_pixfmt`: video output formats.
- `render_target_pixfmt`: renderer target format.
- `render_target_width_px`, `render_target_height_px`: target dimensions.
- `vo_delayed_frames`: observed delayed output frame counter.
- `vsync_jitter`, `vsync_ratio`, `mistimed_frames`: native mpv properties; unavailable values remain null.
- `av_sync_abs_s`: absolute A/V synchronization difference in seconds.
- `gpu_pass_count`: number of reported fresh rendering passes.
- `gpu_pass_last_sum_ms`: sum of reported fresh pass last durations.
- `gpu_pass_avg_sum_ms`: sum of reported fresh pass rolling mean durations.
- Pass durations are converted from nanoseconds to milliseconds.
- Pass sums are not end-to-end frame presentation latency or GPU utilization.
- `render-passes.jsonl` stores raw mpv snapshots, including per-pass last, avg, peak, count and samples.
- Successive snapshots may contain overlapping historical samples; never pool them as independent frame measurements.
- Terminal VF-FPS is the filter output FPS estimate, not actual display FPS.
- Actual presentation FPS remains null until a verified measurement is available.
