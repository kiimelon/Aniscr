# Batch 07: Compression, Archives and Optical Media

Status: host-level construction and regression complete.

| Project | Version | Archives |
|---|---|---:|
| Brotli | 1.2.1 | 3 |
| LZ4 | 1.11.1 | 1 |
| Zstandard | 1.6.0 | 1 |
| zlib | 1.3.2 | 1 |
| bzip2 | 1.0.8 | 1 |
| Snappy | 1.3.1 | 1 |
| libarchive | 3.8.11 | 1 |
| libudfread | 1.2.0 | 1 |
| libbluray | 1.5.2 | 1 |
| Total | | 11 |

## Acceptance Results

- Independent Batch 07 functional tests: 9
- Global verification groups: 30
- Global verification duration: 33 seconds
- Native ARM64 archives: 109
- Substantive archives: 105
- Compatibility stubs: 4
- Total archive size: 178.99 MiB
- Registry consistency: PASS
- Static archive audit: PASS

## Build Entry Points

    bash dependencies/scripts/run-07-a.sh
    bash dependencies/scripts/run-07-b.sh

Brotli is constructed by the Batch 04-B script.

## Verification Entry Points

    bash dependencies/scripts/verify-07.sh
    bash scripts/verify-all.sh

## Source Locks

See dep-versions.env.

## Remaining Requirements

See KNOWN-ISSUES.md.
