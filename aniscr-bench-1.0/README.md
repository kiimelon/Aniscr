# Aniscr Bench 1.0.0

Aniscr Bench 启动 Aniscr 工程内冻结的 mpv，播放本地视频并记录播放状态、后端及进程资源。需要 Apple Silicon、macOS 12.0 或以上，以及可从命令行运行的原生 ARM64 Python 3.9 或以上。运行不需要额外 Python 包。窗口播放需要 macOS 图形会话，带音轨的媒体使用 CoreAudio。

## 播放本地视频

```sh
"$HOME/Projects/Aniscr/aniscr-bench-1.0/output/bin/aniscr-bench" "/path/to/video.mkv"
```

把引号内的素材路径替换为本地视频的绝对路径。播放窗口沿用 mpv 的默认键盘操作，例如空格暂停、方向键跳转、`q` 退出。默认请求软件解码、`gpu-next`、自动 GPU API 和 CoreAudio。当前冻结 mpv 的窗口渲染只公布 Vulkan（`macvk`）。请求 `--gpu-api=opengl` 时，程序会记录请求及能力探测结果，以错误状态退出。显式 `--hwdec=no`、`--hwdec=auto` 和构建公布的解码模式均可传入。

| 参数 | 行为 |
| --- | --- |
| `--hwdec=no` | 请求使用软件解码，默认设置 |
| `--hwdec=auto` | 让 mpv 选择可用解码模式，实际模式见 `hwdec_active` |
| `--gpu-api=vulkan` / `--gpu-api=opengl` | 请求指定的 GPU API，实际 API 根据 IPC 当前 GPU context 与该二进制的能力表记录 |
| `--duration=60` | 从收到第一次 `playback-restart` 起计 60 秒单调墙钟，暂停和缓冲计入时限 |
| `--interval=1` | 以秒设定采样周期，可使用小数，最低为 0.01，默认 1 |
| `--quiet` | 关闭滚动数据行，退出时仍在 stderr 报告会话目录 |
| `--headless` | 独立诊断。使用 `vo=null`、`ao=null`，不打开窗口；GPU API 需为 `auto` |
| `--output-dir=PATH` | 指定会话父目录，默认位于工具内的 `output/sessions/` |
| `--verify` | 读冻结清单，核验 111 个归档和 4 个可执行文件的字节大小及 SHA256，成功后输出 mpv 能力探测 JSON |
| `--version` / `--help` | 显示版本或帮助 |

每个会话使用新建日志目录及短路径私有 Unix socket。工具传入 `--no-config`，并禁用加载用户脚本和自动配置。关闭窗口、按 `q`、自然结束、Ctrl+C 或播放异常时，会保存已取得的数据并回收子进程和 IPC。正常结束和主动退出的命令退出码为 0，Ctrl+C 为 130，SIGTERM 为 143，运行错误为 1，参数错误为 2。主动关闭窗口或播放器，以及中断和错误，会话报告标为不完整。

每个会话包含 `environment.json`、`media.json`、`configuration.json`、`session.log`、`mpv.log`、`metrics.csv`、`metrics.jsonl`、`events.jsonl`、`summary.json`。mpv 的原始 stdout/stderr 另存在 `mpv.stderr.log`。会话 UUID 独立，历史目录不会被覆盖。媒体路径、日志和哈希保存在本地。[指标定义](METRICS.md)

## 自动验收

在有图形会话和可用音频设备的终端执行：

```sh
python3 "$HOME/Projects/Aniscr/aniscr-bench-1.0/tests/acceptance.py" \
  --output-dir "$PWD/aniscr-bench-smoke"
```

输出目录须为新目录。工具使用合成短片，会短时打开播放窗口。如果终端进程获准使用 macOS 辅助功能，验收脚本会仅对自己启动的 mpv 点按真实窗口的关闭按钮。如果缺少该权限，报告会分别记录 Ctrl+C 和 `CLOSE_WIN` 绑定的实测结果，并标明实际按钮待人工验收。退出码 0 表示全通过，1 表示有未通过的检查，2 表示仅剩待人工验收。

这些短片用于验收功能。正式性能测试需由用户选择真实素材和测试条件。自动验收产物及会话报告一律标记 `performance_baseline: false`。[验收报告](TEST_REPORT.md)

## Aniscr Bench 1.1.0

Adds rendering-pass telemetry, hardware interoperation,
pixel formats, display refresh, absolute A/V sync error
and independent render-passes.jsonl snapshots.

The live VF-FPS column reports estimated filter output FPS.
GPU-ms reports the sum of fresh rendering-pass rolling means.

The frozen media engine remains unchanged.
