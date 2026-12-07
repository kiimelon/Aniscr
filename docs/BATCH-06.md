# Batch 06: General Dependencies

Status: construction and host functional verification complete.

## Source Projects

| Project | Version | Archives |
|---|---|---:|
| Fontconfig | 2.18.4 | 1 |
| libaribcaption | 1.1.2 | 1 |
| uchardet | 0.0.8 | 1 |
| OpenSSL | 4.1.1 | 2 |
| libssh | 0.12.2 | 1 |
| libxml2 | 2.15.4 | 1 |
| ZeroMQ | 4.3.5 | 1 |
| LuaJIT | 2.1-b82d612fe6d4 | 1 |
| MuJS | 1.3.11 | 1 |
| SDL2 | 2.32.10 | 2 |
| Total | | 12 |

## Acceptance Results

- Independent functional tests: 10, PASS
- Global verification groups: 29, PASS
- Global verification duration: 33 seconds
- Native ARM64 archives: 101
- Substantive archives: 97
- Compatibility stubs: 4
- Total archive size: 175.87 MiB
- Archive registry consistency: PASS
- Dynamic library artifact exclusion: PASS
- Fontconfig cache warning check: PASS
- Static pkg-config linkage: PASS

## Build Entry Points

    bash dependencies/scripts/run-06-a.sh
    bash dependencies/scripts/run-06-b.sh

## Verification Entry Points

    bash dependencies/scripts/verify-06.sh
    bash scripts/verify-all.sh

## Source Locks

See dep-versions.env for source versions, URLs,
Git commits and SHA-256 digests.

## Deployment Targets

See manifests/deployment-targets.tsv.

## Remaining Work

See KNOWN-ISSUES.md for integration, runtime packaging,
deployment compatibility, functional coverage,
licensing and performance requirements.
