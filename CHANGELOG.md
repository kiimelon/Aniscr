<!-- BEGIN BATCH-03 -->
## 2026-12-07 — Batch 03

### Added

- Ten video codec source projects.
- Twelve verified Batch 03 static archives.
- libogg as an early Batch 05 dependency.
- Native ARM64 macOS codec builds.
- Multi-bit-depth x264, x265 and VP9 support.
- VVenC/VVdeC joint VVC verification.
- Build and verification scripts for all new projects.

### Changed

- Static archive registry maintained in dep-versions.env.
- Global audit reads the registry instead of fixed counts.
- Added Mach-O platform inspection.
- Global build plan expanded to 55 steps.
- Global regression expanded to 27 verification groups.

### Verification

- Global regression: PASS.
- Static archive audit: PASS.
- Total archives: 54.
- Substantive archives: 50.
- Compatibility stubs: 4.
- Archive footprint: 133.14 MiB.
- Global verification elapsed time: 19 seconds.

Full FFmpeg/libmpv codec reintegration remains pending.
No upstream source patches or project-specific performance
optimization were introduced.
<!-- END BATCH-03 -->

# Changelog

## Unreleased

### 2026-12-07 — Batch 01: FFmpeg 9.1

- Established the Aniscr project structure.
- Verified the official FFmpeg 9.1 source archive.
- Built six native ARM64 static libraries:
  - libavutil.a
  - libavcodec.a
  - libavformat.a
  - libavfilter.a
  - libswscale.a
  - libswresample.a
- Enabled VideoToolbox, AudioToolbox and Metal.
- Passed static linking and API smoke tests.
- Verified that the test executable has no third-party
  dynamic library dependencies.

### 2026-12-07 — Batch 02: libmpv 0.42.0

- Built and verified 35 native ARM64 static archives.
- Integrated FreeType, FriBidi, HarfBuzz, libunibreak,
  libass, Little CMS 2, libdovi and xxHash.
- Built SPIRV-Tools, SPIRV-Cross and glslang.
- Integrated MoltenVK 1.4.2 with Vulkan 1.4.357.
- Enabled Vulkan and OpenGL in libplacebo 7.387.0.
- Verified GPU texture operations and pixel readback
  on Apple M5 Max.
- Built libmpv 0.42.0 with FFmpeg 9.1.
- Resolved Swift archive nesting using Apple libtool
  without modifying upstream source code.
- Verified libmpv client API 2.6 and 497 decoder entries.
- Verified incremental libmpv build repeatability.
- Verified that tested executables depend only on
  macOS system libraries and frameworks.
- Added individual verification scripts.
- Passed all 16 global verification groups.
- Passed all 33 build pipeline preflight steps.
- Generated the static library inventory with SHA256 hashes.

### Cumulative Status

- Batch 01: 6 static archives.
- Batch 02: 35 static archives.
- Total: 41 of 88 archives (46.59%).
- Substantive archives: 37.
- Compatibility stub archives: 4.
- Total archive size: 88.29 MiB.
- All archives are native ARM64.
- Symbolic library aliases are excluded from the count.

### Known Issues

- 23 upstream compiler warnings deferred to the optimization stage.
- Static linking requires an explicit -liconv flag.
- Media decoding and performance benchmarks are pending.

## Batch 04-05

### Added

- Native ARM64 static image processing libraries.
- Native ARM64 static audio processing libraries.
- Early Batch 07 Brotli dependency.
- Independent Batch 04-05 regression suite.
- External Highway integration for JPEG XL.
- Deployment-target inventory.
- Root build and verification pipeline integration.

### Fixed

- Vorbis obsolete linker flag incompatibility.
- libyuv CMake 4 compatibility.
- libheif SharpYUV static linkage.
- Rubber Band size_t header compatibility.
- Rubber Band test buffer retrieval size.
- FLAC++ abstract decoder test.
- JPEG XL external Highway target visibility.

### Verification

- 89 static archives.
- 85 substantive archives.
- 4 compatibility stubs.
- 21 new functional regression tests.
- 28 global verification groups.
- Global verification: PASS.

## Batch 06

### Added

- Fontconfig 2.18.4
- libaribcaption 1.1.2
- uchardet 0.0.8
- OpenSSL 4.1.1
- libssh 0.12.2
- libxml2 2.15.4
- ZeroMQ 4.3.5
- LuaJIT v2.1, commit b82d612fe6d4
- MuJS 1.3.11
- SDL2 2.32.10

### Fixed

- Fontconfig official source download URL.
- Fontconfig Apple HVF transitive linkage.
- Fontconfig runtime configuration resources.
- Fontconfig writable cache configuration.
- SDK Expat pkg-config metadata.
- libssh duplicate static archive build rules.
- libssh OpenSSL and zlib transitive dependencies.
- uchardet and ZeroMQ Apple libc++ metadata.
- LuaJIT functional test return-value handling.
- MuJS pkg-config version generation.
- Root build and verification pipeline integration.

### Verification

- 10 new functional tests passed.
- 29 global verification groups passed.
- 101 native ARM64 static archives audited.
- Global regression duration: 33 seconds.

## Batch 07

### Added

- Brotli 1.2.1 (built early during Batch 04)
- LZ4 1.11.1
- Zstandard 1.6.0
- zlib 1.3.2
- bzip2 1.0.8
- Snappy 1.3.1
- libarchive 3.8.11
- libudfread 1.2.0
- libbluray 1.5.2

### Fixed

- macOS Bash empty-array compatibility.
- libbluray DiskArbitration framework linkage.
- libarchive static pkg-config metadata.
- Deployment manifest LF line endings.
- Root build and verification integration.

### Verification

- Batch 07 functional tests: 9, PASS.
- Global verification groups: 30, PASS.
- Global verification duration: 33 seconds.
- Total static archives: 109.
- Substantive archives: 105.
- Compatibility stubs: 4.
- Total archive size: 178.99 MiB.

## Integration-02

### Added

- XZ Utils 5.8.4 / liblzma.a.
- libde265 1.1.3 / libde265.a.
- XZ lossless compression and CRC64 verification.
- Corrupted XZ stream rejection.
- HEVC lossless round-trip verification using x265.
- Supplementary dependency regression entry point.

### Verification

- Static archives: 111.
- Substantive archives: 107.
- Compatibility stubs: 4.
- Total archive size: 179.88 MiB.
- Global verification groups: 31, PASS.
