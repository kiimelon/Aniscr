# WO-BENCH-001 Automated Acceptance Report

Testing used frozen project artifacts and synthetic samples. All records are designated as smoke evidence; no formal performance baseline was established.

| ID | Acceptance item | Status | Evidence |
| --- | --- | --- | --- |
| T01 | Frozen artifact SHA256 | PASS | The freeze manifest matched 111 static archives and 4 executables. |
| T02 | Command line, help, and version | PASS | Help, version, missing media input, and invalid GPU, interval, and duration arguments behaved as expected. |
| T03 | ffprobe media information | PASS | A path containing spaces yielded H.264, 320 x 240, and the media SHA256. Session 20261207T130341-5346386e9c804cb199e94822273b8c67. |
| T04 | JSON IPC connection and disconnection | PASS | Actual IPC connection and disconnection were verified. External player termination preserved collected data and cleaned up resources (20261207T130342-78aaa0a71a1346e48cb962a65296827a). |
| T05 | H.264 software decoding | PASS | IPC actually returned h264 / no. Session 20261207T130343-b122d2cabc5b4bfdbc858431b5cf5474. |
| T06 | HEVC software decoding | PASS | IPC actually returned hevc / no. Session 20261207T130346-2e1ad13813af407b8fcf6a97871f6da8. |
| T07 | HEVC VideoToolbox hardware decoding | PASS | IPC actually returned hevc / videotoolbox-copy. Session 20261207T130347-9c9865c1ef75478686fa4635f7dfe888. mpv reported the VideoToolbox hardware decoding path, and the system reported HEVC hardware decoding availability. Auto selected ['videotoolbox-copy'] (20261207T130349-069b605da76443009135db8f723f78fe). |
| T08 | Player CPU and RSS | PASS | Player CPU, cumulative time, and RSS were valid. Native timing agreed with the Python CPU clock; busy-loop utilization was 99.9%. |
| T09 | CSV and JSONL consistency | PASS | All 16 rows matched field by field; unavailable actual output FPS and nominal 24 FPS were recorded separately. |
| T10 | Natural completion and statistical report | PASS | The natural EOF report included sample count, mean, median, P95, maximum, total dropped frames, and a bounded startup proxy. |
| T11 | Ctrl+C, window close, and cleanup | PENDING MANUAL ACCEPTANCE | Ctrl+C and the CLOSE_WIN binding both preserved data and cleaned up resources (20261207T130351-e47de70eed4d46ee9e563b6e30093c3b, 20261207T130352-d338663ffd8c463798c0a836130aae87). The acceptance process lacked macOS Accessibility permission and could not automatically click the actual window close button. |
| T12 | Invalid and missing local media | PASS | Invalid media and missing local files both preserved error sessions and returned 1 without launching the player. |
| T13 | Concurrent session isolation | PASS | Two concurrent playback sessions used different session IDs, player PIDs, log directories, and IPC sockets. |
| T14 | Actual Vulkan and OpenGL backends | FAIL | Vulkan passed actual testing (gpu-next / macvk, 20261207T130356-f92ba66178a14d6fa0713a6a63b927af). The frozen mpv did not provide OpenGL (20261207T130359-1ca4899b1f1e488395e5d1b056a2b385); the OpenGL item was incomplete. |
| T15 | Actual CoreAudio output | PASS | Video with AAC audio yielded current-ao=coreaudio and A/V synchronization samples (20261207T130400-ab9ab1c2c87342ff827af6d8e103be44). |
| T16 | Monitor process overhead | PASS | CPU, cumulative CPU time, and RSS were collected independently for monitor PID 6438; peak sampled RSS was 29900800 bytes. |
| T17 | All 115 frozen artifacts unchanged | PASS | Hashes of the 111 static archives and 4 executables agreed before work, during T01, and after acceptance. |

Raw stdout, stderr, arguments, and return codes are stored in `commands/`. Raw playback samples, events, and player logs are stored in `sessions/`.
