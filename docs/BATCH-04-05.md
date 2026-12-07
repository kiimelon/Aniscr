# Batch 04-05

Status: construction and host functional regression complete.

## Batch 04: Image Processing

| Project | Static archives |
|---|---:|
| zimg | 1 |
| libjpeg-turbo | 2 |
| libpng | 1 |
| libwebp | 5 |
| Highway | 2 |
| OpenJPEG | 1 |
| libtiff | 2 |
| libheif | 1 |
| libyuv | 1 |
| libjxl | 3 |
| Total | 19 |

## Batch 05: Audio Processing

| Project | Static archives |
|---|---:|
| libogg | 1 |
| libvorbis | 3 |
| Opus | 1 |
| FLAC | 2 |
| LAME | 1 |
| TwoLAME | 1 |
| libsoxr | 2 |
| libbs2b | 1 |
| Rubber Band | 1 |
| Speex | 1 |
| Total | 14 |

## Early Batch 07

Brotli: 3 static archives.

## Acceptance Results

- ARM64 architecture: PASS
- macOS platform: PASS
- Static archive registry: PASS
- Dynamic library artifact exclusion: PASS
- New functional regression tests: 21
- Global verification groups: 28
- Host verification duration: 25 seconds
- Total static archives: 89
- Substantive archives: 85
- Compatibility stubs: 4
- Total archive size: 154.29 MiB

## Source Registry

Source versions, URLs, Git commits and pinned archive
digests are recorded in dep-versions.env.

## Build Order

1. Batch 01-03 and early libogg.
2. Batch 04-A.
3. Batch 04-B and early Brotli.
4. Batch 05-A.
5. Batch 05-B.
6. Global functional verification.

## Deferred Work

See KNOWN-ISSUES.md for deployment compatibility,
codec backend coverage, source reproducibility,
licensing and final integration requirements.
