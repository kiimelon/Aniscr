<!-- BEGIN CURRENT-BASELINE -->
## Current static library baseline

Updated: 2026-12-07

| Metric | Current result |
|---|---:|
| Verified static archives | 54 |
| Substantive archives | 50 |
| Compatibility stubs | 4 |
| Archive footprint | 133.14 MiB |
| Global verification groups | 27 |
| Batch 01 archives | 6 |
| Batch 02 archives | 35 |
| Batch 03 archives | 12 |
| Batch 05 early archives | 1 |

Batch 03 video codec construction is complete.
All ten planned source projects passed verification.

libogg was built early for libtheora and remains
assigned to Batch 05.

The previous batch statistics below are historical.
The authoritative current inventory is dep-versions.env.

Target: native ARM64 macOS static libraries.
No third-party dynamic library artifacts were found
in the audited library directories.

The new codec libraries have not yet been reintegrated
into FFmpeg and libmpv.

Full integration, performance baselines and optimization
will follow completion of dependency construction.

See [Batch 03 report](docs/BATCH-03.md).
<!-- END CURRENT-BASELINE -->

# Aniscr

A native Apple Silicon media player project.

## Development Status

Phase: Third-party static library construction.

| Batch | Component | Archives | Status |
|---|---|---:|---|
| 01 | FFmpeg 9.1 | 6 | Passed |
| 02 | libmpv 0.42.0 and dependencies | 35 | Passed |
| 03–10 | Additional dependencies | 47 planned | Pending |
| Total | | 41 / 88 | 46.59% |

## Architecture

- Platform: macOS
- Architecture: native ARM64
- Media engine: FFmpeg 9.1
- Playback engine: libmpv 0.42.0
- GPU rendering: libplacebo 7.387.0
- Vulkan implementation: MoltenVK 1.4.2
- Graphics backend: Metal and OpenGL
- Subtitle rendering: libass 0.17.5

Third-party libraries are preferably linked statically.
macOS system libraries and frameworks are permitted.
No Homebrew runtime library dependency is intended.

## Project Structure

    Aniscr/
    ├── ffmpeg-arm-silicon-9.1/
    ├── libmpv-arm-silicon-0.42/
    ├── aniscr-core-1.0/
    ├── dependencies/
    ├── scripts/
    ├── manifests/
    ├── docs/
    └── dep-versions.env

## Build and Verification

Check the build pipeline:

    bash scripts/build-all.sh --plan

Verify existing build artifacts:

    bash scripts/verify-all.sh

Execute the build pipeline:

    bash scripts/build-all.sh --build

The build pipeline requires prepared source trees,
external dependencies and development tools.

Complete clean-build reproducibility has not yet
been verified.

## Current Validation

- 41 native ARM64 static archives.
- 37 substantive archives.
- 4 compatibility stub archives.
- 16 global verification groups passed.
- 33 build pipeline preflight steps passed.
- libmpv client API initialization passed.
- Vulkan GPU texture and pixel verification passed.
- Tested executables use macOS system dynamic libraries.

Actual media playback and performance validation
remain pending.

## Development Policy

- Preserve upstream source code.
- Build and verify before optimization.
- Record compiler and linker warnings.
- Avoid premature feature pruning.
- Maintain versioned dependency manifests.

## Documentation

- CHANGELOG.md
- THIRD-PARTY.md
- docs/KNOWN-ISSUES.md
- manifests/static-libraries.tsv

## Licensing

Third-party components retain their respective
upstream licenses. Project-level licensing and
redistribution compliance are pending review.

## Batch 04-05 Checkpoint

- Native ARM64 static archives: 89
- Substantive archives: 85
- Compatibility stubs: 4
- Total archive size: 154.29 MiB
- Batch 04: 10 projects, 19 archives
- Batch 05: 10 projects, 14 archives
- Early Batch 07: Brotli, 3 archives
- Global verification groups: 28
- Global verification duration: 25 seconds
- Dynamic library build artifacts: none

### Build and Verification

    bash scripts/build-all.sh --plan
    bash scripts/build-all.sh --build
    bash scripts/build-all.sh --verify

The checkpoint has passed host functional verification.

Unified deployment compatibility, clean-room rebuilding,
final FFmpeg/libmpv integration and performance benchmarking
remain pending.

## Batch 06 Checkpoint

- Native ARM64 static archives: 101
- Substantive archives: 97
- Compatibility stubs: 4
- Total archive size: 175.87 MiB
- Batch 06: 10 source projects, 12 archives
- Independent Batch 06 functional tests: 10
- Global verification groups: 29
- Global verification duration: 33 seconds
- Archive registry consistency: PASS
- Third-party dynamic library artifacts: none

Batch 06 is complete at the host functional verification
level. Final FFmpeg/libmpv integration, deployment target
unification and performance benchmarking remain pending.

## Static Library Construction Checkpoint

All seven planned construction batches have completed
host-level functional verification.

- Native ARM64 static archives: 109
- Substantive archives: 105
- Compatibility stubs: 4
- Total archive size: 178.99 MiB
- Global verification groups: 30
- Global verification duration: 33 seconds
- Third-party dynamic library artifacts: none
- Archive registry consistency: PASS

Dependency coverage review, deployment target unification,
complete FFmpeg/libmpv integration, release compliance and
performance benchmarking remain pending.

## Final Dependency Construction Checkpoint

All planned independent static libraries and supplementary
functional dependencies have been constructed.

- Native ARM64 static archives: 111
- Substantive archives: 107
- Compatibility stubs: 4
- Total archive size: 179.88 MiB
- Global verification groups: 31
- IINA reference source project coverage: 33/33

The previous 109-archive checkpoint is retained as
historical construction evidence.

Final deployment target selection, dependency
reintegration, actual media playback verification,
release compliance and performance benchmarking
remain pending.
