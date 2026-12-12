# Aniscr Optimization Register

Cumulative-V2 contains five accepted optimizations, including scoped acceptances. Cumulative-V1 remains the rollback baseline.

| Optimization | Implemented scope | Integration | Status |
| --- | --- | --- | --- |
| OPT-001 | Eight-thread software decoder configuration (BENCH2-002) | `6eb4a3846d58ccce773c10085aa1214d374e1cf2` | ACCEPTED |
| OPT-002 | Normal-playback Vulkan timing and MoltenVK queue submission (BENCH2-001) | `180c03cdf29a9a4b9859f3aa2c43eb963518c723` | ACCEPTED_WITH_LIMITATIONS |
| OPT-007-E8 | Metal discrete resource indexes | `aae24c80ded24dd881c5d8c9f73bd3b1c7c789f5` | ACCEPTED_WITH_LIMITATIONS |
| OPT-006-C3 | Native video window resizing | `1769bd02da5c0b0cbc5d7783cfb2c3a3e31cf819` | ACCEPTED_WITH_LIMITATIONS |
| OPT-009-I2 | Reclaim unreachable single-frame mixing cache | Recorded in the PERF-FREEZE-002 manifest | ACCEPTED_WITH_LIMITATIONS |

[OPT-009 acceptance and rollback](optimizations/OPT-009-I2.md) covers the accepted candidate, the retired delayed-peak candidate, and the pending true HDR/EDR assessment.
