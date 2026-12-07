# Batch 03 — Video Codecs

Date: 2026-12-07

Status: Build and regression verification complete.

## Deliverables

| Project | Version | Batch | Archives | Purpose |
|---|---|---|---|---|
| dav1d | 1.5.5 | 03 | libdav1d.a | AV1 decoder |
| SVT-AV1 | 4.3.1 | 03 | libSvtAv1Enc.a | AV1 encoder |
| libaom | 3.15.3 | 03 | libaom.a | AV1 encoder and decoder |
| x264 | r3222 | 03 | libx264.a | H.264 encoder |
| x265 | 4.3 | 03 | libx265.a | HEVC encoder |
| OpenH264 | 2.7.0 | 03 | libopenh264.a | H.264 encoder and decoder |
| libvpx | 1.17.0 | 03 | libvpx.a | VP8/VP9 encoder and decoder |
| libogg | 1.3.6 | 05 | libogg.a | Ogg container |
| libtheora | 1.2.0 | 03 | libtheora.a, libtheoraenc.a, libtheoradec.a | Theora encoder and decoder |
| VVdeC | 3.2.1 | 03 | libvvdec.a | VVC decoder |
| VVenC | 1.14.0 | 03 | libvvenc.a | VVC encoder |

## Verification results

| Test | Result |
|---|---|
| dav1d decoder lifecycle | PASS |
| SVT-AV1 handle and configuration | PASS |
| libaom AV1 encode/decode | PASS |
| x264 8/10-bit encoding | PASS |
| x265 8/10/12-bit encoding | PASS |
| OpenH264 encode/decode | PASS |
| VP8 8-bit encode/decode | PASS |
| VP9 8/10/12-bit encode/decode | PASS |
| libogg packet round-trip | PASS |
| libtheora split and combined linkage | PASS |
| Theora encode/decode | PASS |
| VVdeC decoder lifecycle | PASS |
| VVenC/VVdeC 10-bit VVC round-trip | PASS |
| VVC pkg-config joint linkage | PASS |
| Global regression, 27 groups | PASS |
| Static archive inventory audit | PASS |

## VVC joint verification

- Input: 128x128, 10-bit YUV.
- Encoded payload: 348 bytes.
- Decoded frames: 1.
- Output dimensions: 128x128.
- Output bit depth: 10.
- Resource cleanup: PASS.

## Final inventory

| Batch | Archives |
|---|---:|
| 01 | 6 |
| 02 | 35 |
| 03 | 12 |
| 05 | 1 |
| Total | 54 |

Substantive archives: 50.

Compatibility stubs: 4.

Total archive footprint: 133.14 MiB.

Global regression duration: 19 seconds.

## Scope

This milestone verifies dependency construction and
basic functionality. It is not a full media conformance,
playback, performance or redistribution certification.

Full codec reintegration into FFmpeg and libmpv is deferred
until dependency construction is complete.

See KNOWN-ISSUES.md for deferred work and build warnings.
