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
