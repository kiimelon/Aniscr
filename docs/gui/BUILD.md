# Build and run Aniscr

Build on Apple silicon with Xcode 27.1. The project uses Swift 6 and targets macOS 12.0 ARM64. The standard Xcode configuration resolves third-party archives and mpv headers from `~/AniscrAudit/engines/Cumulative-V2`. The archive paths are explicit and the Release build script verifies every archive and header against the engine manifest.

## Signed Release

Use an Apple Development signing identity from the local keychain.

```sh
security find-identity -v -p codesigning
python3 scripts/build-aniscr-cumulative-v2.py release \
  --signing-identity YOUR_APPLE_DEVELOPMENT_IDENTITY_HASH \
  --output build/Cumulative-V2/Release
```

The script verifies the ARM64 build, minimum deployment version, system-only dynamic linkage, hardened signature and static Link Map. The signed bundle is at `build/Cumulative-V2/Release/DerivedData/Build/Products/Release/Aniscr.app`.

## Rebuild the engine from frozen inputs

The incremental engine build uses the existing Cumulative-V1 frozen engine, pristine libplacebo 7.387.0 and mpv 0.42.0 sources, and their original Meson compile databases from the dependency checkout. The source preimages, archive membership, unchanged static inputs and Cumulative-V1 integrity are checked. The destination must be new.

```sh
python3 scripts/build-aniscr-cumulative-v2.py engine \
  --reference "$HOME/Projects/Aniscr" \
  --engine-root "$HOME/AniscrAudit/engines/Cumulative-V2-rebuilt" \
  --output build/Cumulative-V2/EngineRebuild
python3 scripts/build-aniscr-cumulative-v2.py release \
  --engine-root "$HOME/AniscrAudit/engines/Cumulative-V2-rebuilt" \
  --signing-identity YOUR_APPLE_DEVELOPMENT_IDENTITY_HASH \
  --output build/Cumulative-V2/Release
```

The patch is [aniscr-unreachable-mix-cache.patch](../../dependencies/patches/aniscr-unreachable-mix-cache.patch). It is applied in the build evidence directory. The original dependency checkout supplies the compile configuration and is read-only during this build.

## Rollback to Cumulative-V1

The Cumulative-V1 freeze and signed app remain available under `~/AniscrAudit`. To build a rollback app with the same player sources, explicitly select the V1 archives.

```sh
python3 scripts/build-aniscr-cumulative-v2.py release \
  --version Cumulative-V1 \
  --engine-root "$HOME/AniscrAudit/engines/Cumulative-V1" \
  --signing-identity YOUR_APPLE_DEVELOPMENT_IDENTITY_HASH \
  --output build/Cumulative-V1/Rollback
```
