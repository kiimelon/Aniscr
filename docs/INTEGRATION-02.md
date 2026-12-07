# Integration-02: Supplementary Dependencies

## Source Projects

| Project | Version | Archive |
|---|---|---|
| XZ Utils | 5.8.4 | liblzma.a |
| libde265 | 1.1.3 | libde265.a |

Source locks are recorded in dep-versions.env.

## Acceptance

- XZ lossless round-trip: PASS.
- CRC64 known-answer test: PASS.
- Corrupted XZ stream rejection: PASS.
- HEVC 128x128 I420 lossless decode: PASS.
- YUV pixel equality: PASS.
- Native ARM64 static archive audit: PASS.
- Global verification groups: 31, PASS.

## Final Construction Inventory

| Batch | Archives |
|---|---:|
| 01 | 6 |
| 02 | 35 |
| 03 | 12 |
| 04 | 19 |
| 05 | 14 |
| 06 | 12 |
| 07 | 13 |
| Total | 111 |

- Substantive archives: 107.
- Compatibility stubs: 4.
- Total archive size: 179.88 MiB.

## Reference Coverage

All 33 projects in the reviewed IINA dependency build
project list have corresponding constructed components.

This does not establish equivalent enabled features
or runtime capabilities.

## Next Phase

Select a unified macOS deployment target, rebuild
and integrate the dependency graph, then complete
FFmpeg and libmpv feature verification.

Performance baseline and optimization follow integration.
