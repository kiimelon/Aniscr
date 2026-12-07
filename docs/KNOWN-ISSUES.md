# Aniscr Known Issues

Baseline: Batch 01–02
Date: 2026-12-07

## 1. Compiler and Linker Warnings

Deferred until the optimization stage.

- FFmpeg: 23 previously recorded upstream warnings.
- SecureTransport deprecated APIs.
- OpenGL and CAOpenGLLayer deprecated APIs.
- CVDisplayLink deprecated APIs.
- CoreAudio deprecated property constants.
- Deprecated AppKit appearance materials.
- FriBidi enum conversion warnings.
- Autotools obsolete single_module linker option.
- Meson static system library discovery warnings.
- Meson library name_prefix metadata warnings.
- Duplicate system library linker arguments.
- MoltenVK Xcode script sandbox warning.

No global warning suppression has been introduced.

## 2. Static Linking Integration

- FFmpeg requires explicit iconv linkage.
- Vulkan pkg-config metadata is maintained by Aniscr.
- libplacebo pkg-config metadata requires correction
  for the current glslang archive layout.
- libmpv requires native archive merging because
  the Swift output is itself a static archive.
- Four glslang compatibility archives are retained
  and counted separately from substantive libraries.
- Some verification scripts also install artifacts.

## 3. Dependency Compatibility

- glslang and MoltenVK use different upstream
  SPIRV-Tools revision recommendations.
- The selected shared dependency combination passed
  shader compilation and conversion smoke tests.
- Broader compatibility testing remains pending.
- MoltenVK reports 1 MB of GPU memory still allocated
  during libplacebo texture test teardown.
  A memory leak has not been established.

## 4. Deferred Features

The current baseline is not the final feature set.

- Lua / LuaJIT scripting.
- JavaScript scripting.
- SDL2 integration.
- VideoToolbox-libplacebo interoperability.
- Additional codecs and media formats.
- Additional audio processing libraries.
- Additional macOS integration features.
- Complete HDR and Dolby Vision playback.

## 5. Outstanding Verification

- Complete clean build from prepared sources.
- Fresh checkout dependency acquisition.
- Minimum supported macOS version.
- Real media decoding and playback.
- Native video window rendering.
- Hardware decoding.
- Audio output.
- Shader execution and video rendering.
- Long-duration stability and memory testing.
- Performance benchmarks.
- License and redistribution compliance review.

The global build entry has passed preflight checks.
A complete end-to-end build has not yet been verified.

The current verification entry may reinstall existing
artifacts and update integration metadata.

## 6. Development Policy

- Native ARM64 only.
- Prefer static third-party libraries.
- macOS system dynamic libraries are permitted.
- No Homebrew runtime library dependency.
- Preserve upstream source code.
- No premature performance optimization.
- Record warnings rather than suppressing them.

<!-- BEGIN BATCH-03-ISSUES -->
## Batch 03 known issues and deferred work

### Deferred correctness review

- x265: non-trivially copyable C++ objects passed to memset.
- x265: symbol-free assembly archive members.
- x264: unused functions and variables.
- libogg: obsolete linker flag and deprecated -O4.
- VVC joint pkg-config linkage: duplicate -lc++ warning.

Warnings are retained rather than globally suppressed.
The successful smoke tests do not establish that all
warning conditions are harmless.

### Resolved build and test issues

- libvpx: incorrect iOS target replaced with macOS target.
- VVdeC: duplicate payload release in the test corrected.
- VVdeC: pkg-config package name corrected to libvvdec.
- VVenC: access-unit cleanup API corrected.
- VVenC: dynamic dependency checker corrected.

### Outstanding engineering work

- Complete FFmpeg and libmpv codec reintegration.
- Real-world media playback and codec regression.
- dav1d actual AV1 decoding test.
- SVT-AV1 actual frame encoding test.
- Clean-environment full pipeline rebuild.
- Remove verification dependence on staging directories.
- Confirm macOS deployment compatibility across machines.
- Third-party license and patent compliance review.
- Establish performance baseline before optimization.

### Recorded build warnings


### dav1d 1.5.5

Recorded warning lines: 0.

No matching warning lines in the build log.

### SVT-AV1 4.3.1

Recorded warning lines: 0.

No matching warning lines in the build log.

### libaom 3.15.3

Recorded warning lines: 0.

No matching warning lines in the build log.

### x264 r3222

Recorded warning lines: 5.

```text
[1x] ../../source/x264/common/cpu.c:111:22: warning: unused function 'x264_getauxval' [-Wunused-function]
[2x] ../../source/x264/encoder/cavlc.c:128:18: warning: variable 'i_sign' set but not used [-Wunused-but-set-variable]
[2x] ../../source/x264/encoder/ratecontrol.c:2883:9: warning: variable 'iterations' set but not used [-Wunused-but-set-variable]
```

### x265 4.3

Recorded warning lines: 138.

```text
[3x] CMake Warning:
[35x] ${ROOT}/dependencies/source/x265-4.3/source/common/lowres.h:42:32: warning: first argument in call to 'memset' is a pointer to non-trivially copyable type 'x265_12bit::ReferencePlanes' [-Wnontrivial-memcall]
[3x] ${ROOT}/dependencies/source/x265-4.3/source/encoder/frameencoder.cpp:62:12: warning: first argument in call to 'memset' is a pointer to non-trivially copyable type 'RateControlEntry' [-Wnontrivial-memcall]
[3x] ${ROOT}/dependencies/source/x265-4.3/source/common/frame.cpp:50:12: warning: first argument in call to 'memset' is a pointer to non-trivially copyable type 'Lowres' [-Wnontrivial-memcall]
[3x] ${ROOT}/dependencies/source/x265-4.3/source/common/framedata.cpp:92:12: warning: first argument in call to 'memset' is a pointer to non-trivially copyable type 'RCStatRow' [-Wnontrivial-memcall]
[1x] ${ROOT}/dependencies/source/x265-4.3/source/common/cudata.cpp:116:12: warning: first argument in call to 'memset' is a pointer to non-trivially copyable type 'x265_12bit::CUData' [-Wnontrivial-memcall]
[35x] ${ROOT}/dependencies/source/x265-4.3/source/common/lowres.h:42:32: warning: first argument in call to 'memset' is a pointer to non-trivially copyable type 'x265_10bit::ReferencePlanes' [-Wnontrivial-memcall]
[1x] ${ROOT}/dependencies/source/x265-4.3/source/common/cudata.cpp:116:12: warning: first argument in call to 'memset' is a pointer to non-trivially copyable type 'x265_10bit::CUData' [-Wnontrivial-memcall]
[35x] ${ROOT}/dependencies/source/x265-4.3/source/common/lowres.h:42:32: warning: first argument in call to 'memset' is a pointer to non-trivially copyable type 'x265::ReferencePlanes' [-Wnontrivial-memcall]
[1x] ${ROOT}/dependencies/source/x265-4.3/source/common/cudata.cpp:116:12: warning: first argument in call to 'memset' is a pointer to non-trivially copyable type 'x265::CUData' [-Wnontrivial-memcall]
[3x] libtool: warning: 'libx265.a(asm.S.o)' has no symbols
[3x] libtool: warning: 'libx265.a(mc-a-common.S.o)' has no symbols
[3x] libtool: warning: 'libx265.a(pixel-util-common.S.o)' has no symbols
[3x] libtool: warning: 'libx265.a(p2s-common.S.o)' has no symbols
[3x] libtool: warning: 'libx265.a(ssd-a-common.S.o)' has no symbols
[3x] libtool: warning: 'libx265.a(asm-sve.S.o)' has no symbols
```

### OpenH264 2.7.0

Recorded warning lines: 0.

No matching warning lines in the build log.

### libvpx 1.17.0

Recorded warning lines: 0.

No matching warning lines in the build log.

### libogg 1.3.6

Recorded warning lines: 5.

```text
[1x] checking for -single_module linker flag... ld: warning: -single_module is obsolete
[1x] clangclang: : warning: warning: -O4 is equivalent to -O3 [-Wdeprecated]-O4 is equivalent to -O3 [-Wdeprecated]
[2x] clang: warning: -O4 is equivalent to -O3 [-Wdeprecated]
[1x] libtool: warning: remember to run 'libtool --finish ${ROOT}/dependencies/output/lib'
```

### libtheora 1.2.0

Recorded warning lines: 8.

```text
[1x] checking for -single_module linker flag... ld: warning: -single_module is obsolete
[1x] configure: WARNING: *** doxygen not found, API documentation will not be built
[1x] configure: WARNING: *** Format Specification will not built.
[1x] configure: WARNING: *** Unable to find SDL -- Not compiling example players ***
[1x] configure: WARNING: OSS audio support not found -- not compiling player_example
[1x] echo "*** Warning: Doxygen not found; documentation will not be built."
[1x] *** Warning: Doxygen not found; documentation will not be built.
[1x] libtool: warning: remember to run 'libtool --finish ${ROOT}/dependencies/output/lib'
```

### VVdeC 3.2.1

Recorded warning lines: 0.

No matching warning lines in the build log.

### VVenC 1.14.0

Recorded warning lines: 0.

No matching warning lines in the build log.
<!-- END BATCH-03-ISSUES -->

## Batch 04-05 Deferred Integration Issues

### Deployment Targets

- Archive metadata includes macOS 11.0, 12.0, 27.0 and 27.2.
- x265 and libmpv contain mixed deployment targets.
- See manifests/deployment-targets.tsv.
- Compatibility with macOS 12 is not certified.
- A unified deployment target must be selected before
  final integration.

### libheif

- AVIF functional round-trip passed.
- HEVC encoder enabled.
- HEVC decoder unavailable in the current configuration.
- VVenc and VVdec were built independently but are not
  detected by libheif.
- Other enabled codec backends require dedicated tests.

### Optional Dependencies

Review optional TIFF, FreeType and other dependencies
after Batch 06 and Batch 07 construction.

### Compiler and Linker Warnings

- x265 non-trivial memory operation warnings.
- x265 empty assembly object warnings.
- Duplicate libc++ linker arguments.
- Obsolete single_module linker option.
- Deprecated O4 optimization option.

Warnings remain visible for future investigation.

### Reproducibility

- Host functional regression and pipeline preflight passed.
- Complete clean-room rebuilding remains unverified.
- Some source archive hashes are locally pinned digests
  rather than independently authenticated upstream checksums.

### Licensing

Upstream licenses and static-linking obligations must be
reviewed before binary distribution.

### Performance

No dedicated performance optimization has been completed.
Establish the unified performance baseline after all planned
dependencies and final FFmpeg/libmpv integration.

## Batch 06 Deferred Integration Issues

### Deployment Compatibility

Batch 06 uses macOS 27.2 as its build target.
Earlier archives contain mixed deployment targets.
The final minimum supported macOS version remains undecided.

Apple HVF availability must be reviewed before distribution.

### Functional Coverage

- libaribcaption: decoder and renderer initialization passed;
  actual broadcast caption decoding and rendering pending.
- OpenSSL: SHA-256, random generation and TLS context tests
  passed; complete TLS handshake testing pending.
- libssh: session lifecycle and Ed25519 generation passed;
  SSH authentication and SFTP transfer testing pending.
- LuaJIT: script execution and engine status passed;
  JIT trace generation and signed application execution
  require additional verification.
- SDL2: surface operations and event queue passed;
  actual Metal, window and audio-device tests pending.

### Warnings

- libssh deprecated ssh_pki_generate API.
- x265 non-trivial memory operation warnings.
- x265 empty assembly objects.
- Duplicate system linker arguments.
- MoltenVK unsandboxed build script phases.
- Obsolete linker and compiler options.

Warnings remain visible and have not been globally suppressed.

### Runtime Resources

Fontconfig configuration and cache initialization passed
on the development host. Bundle relocation and runtime
resource packaging remain pending.

### Reproducibility and Licensing

Complete clean-room rebuilding, independent source
authentication and static-linking license compliance
remain release requirements.

### Performance

No dedicated performance optimization has been performed.
Establish the unified baseline after all planned dependencies
and final FFmpeg/libmpv integration are complete.

## Batch 07 Deferred Integration Issues

### Compression Integration

Existing libraries may have been configured against the
macOS system zlib and bzip2 before their independent
static versions were constructed.

Final integration must explicitly select the intended
compression libraries and check for duplicate symbols
and mixed linkage.

### libarchive

TAR read/write round-trips with gzip, bzip2, LZ4 and
Zstandard passed.

XZ/liblzma and additional optional compression backends
require dependency coverage review.

OpenSSL and XML backend feature coverage requires
further verification.

### Optical Media

libudfread and libbluray initialization, invalid-input
rejection and resource cleanup passed.

Real UDF image reading, Blu-ray playlist parsing and
media reading remain unverified.

BD-J JAR construction is disabled.

Encrypted optical media support is outside the current
verified feature scope.

### Compiler Warnings

- libbluray calls through function pointers without
  prototypes in optional disc protection interfaces.
- libbluray deprecated readdir_r usage.
- libbluray character array initializer warning.
- Duplicate system linker arguments.

These warnings are recorded, not globally suppressed.

### Release Requirements

- Complete dependency coverage review.
- Unified macOS deployment target.
- Clean-room reconstruction.
- Final FFmpeg and libmpv integration.
- Runtime resource relocation.
- Source provenance and licensing review.
- Functional playback verification.
- Unified performance baseline.

No dedicated performance optimization has been performed.

## Integration-02 Deferred Issues

- XZ has been independently constructed and verified.
  Its integration into TIFF and libarchive is pending.
- libde265 has passed HEVC lossless round-trip testing.
  Integration into libheif and real HEIF decoding
  verification are pending.
- libde265 produced four sprintf deprecation warnings.
  Upstream source is unchanged.
- ARM64 SIMD configuration does not establish actual
  SIMD coverage or performance improvement.
- Deployment target unification remains pending.
- Complete source and license compliance review
  remains pending.

No dedicated performance optimization has been performed.
