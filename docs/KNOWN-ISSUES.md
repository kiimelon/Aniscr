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
