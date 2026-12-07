# WO-BENCH-001 自动验收报告

测试使用冻结工程产物及合成样本。所有记录均标记为 smoke 证据，未建立正式性能基线。

| 编号 | 验收项 | 状态 | 实证 |
| --- | --- | --- | --- |
| T01 | 冻结产物 SHA256 | PASS | 冻结清单匹配 111 个静态归档及 4 个可执行文件。 |
| T02 | 命令行、帮助与版本 | PASS | 帮助、版本、缺少媒体输入以及非法 GPU、周期与时限参数均符合预期。 |
| T03 | ffprobe 媒体信息 | PASS | 含空格的路径读出 H.264、320×240 与素材 SHA256。会话 20261207T130341-5346386e9c804cb199e94822273b8c67。 |
| T04 | JSON IPC 连接与断开 | PASS | 真实 IPC 正常连接和断开均已验证。播放器被外部终止时，保留已采样数据并清理资源（20261207T130342-78aaa0a71a1346e48cb962a65296827a）。 |
| T05 | H.264 软件解码 | PASS | IPC 实际返回 h264 / no。会话 20261207T130343-b122d2cabc5b4bfdbc858431b5cf5474。 |
| T06 | HEVC 软件解码 | PASS | IPC 实际返回 hevc / no。会话 20261207T130346-2e1ad13813af407b8fcf6a97871f6da8。 |
| T07 | HEVC VideoToolbox 硬件解码 | PASS | IPC 实际返回 hevc / videotoolbox-copy。会话 20261207T130347-9c9865c1ef75478686fa4635f7dfe888。 mpv 报告 VideoToolbox 硬解路径，系统报告 HEVC 硬解可用。auto 实际为 ['videotoolbox-copy']（20261207T130349-069b605da76443009135db8f723f78fe）。 |
| T08 | 播放器 CPU 与 RSS | PASS | 播放器 CPU、累计时间及 RSS 有效。原生计时和 Python CPU 时钟相符，忙循环 99.9%。 |
| T09 | CSV 与 JSONL 数据一致 | PASS | 16 行逐字段一致，实际输出 FPS 缺失与 24 FPS 标称值分别记录。 |
| T10 | 自然结束与统计报告 | PASS | 自然 EOF 报告包含样本计数、均值、中位数、P95、最大值、掉帧合计和有边界的启动代理。 |
| T11 | Ctrl+C、关闭窗口与清理 | 待人工验收 | Ctrl+C 及 CLOSE_WIN 绑定均保存数据并回收资源（20261207T130351-e47de70eed4d46ee9e563b6e30093c3b、20261207T130352-d338663ffd8c463798c0a836130aae87）。当前验收进程没有 macOS 辅助功能权限，无法自动点击实际窗口关闭按钮。 |
| T12 | 无效和不存在的本地媒体 | PASS | 无效媒体和不存在的本地文件均保存错误会话并返回 1，未启动播放器。 |
| T13 | 并行会话隔离 | PASS | 两次并行播放使用不同 Session ID、播放器 PID、日志目录与 IPC socket。 |
| T14 | Vulkan 与 OpenGL 实际后端 | 未通过 | Vulkan 已实测通过（gpu-next / macvk，20261207T130356-f92ba66178a14d6fa0713a6a63b927af）。冻结 mpv 未提供 OpenGL（20261207T130359-1ca4899b1f1e488395e5d1b056a2b385），OpenGL 项未完成。 |
| T15 | CoreAudio 实际输出 | PASS | 带 AAC 音轨的视频实测得到 current-ao=coreaudio 与 A/V 同步采样（20261207T130400-ab9ab1c2c87342ff827af6d8e103be44）。 |
| T16 | 监控进程资源开销 | PASS | 独立采集 monitor PID 6438 的 CPU、累计 CPU 时间和 RSS，采样 RSS 峰值 29900800 字节。 |
| T17 | 全部 115 项冻结产物未变化 | PASS | 施工前、T01 与验收结束后的 111 个静态归档及 4 个可执行文件哈希一致。 |

原始 stdout、stderr、参数和返回码存放于 `commands/`，各次播放的原始采样、事件与播放器日志存放于 `sessions/`。
