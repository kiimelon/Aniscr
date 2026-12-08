# Build and run Aniscr

Build from the repository root on Apple silicon with Xcode 27.1 and its Swift 6.4 compiler. The project uses Swift 6 language mode and targets macOS 12.0 ARM64.

The engine freeze is `051150b5922d11802af6ac0f65e57b84ce45690d`. The installed archive at `libmpv-arm-silicon-0.42/output/lib/libmpv.a` must have SHA-256 `18a9b18b7cb94e9f0fa5668b8b519ea7ab5409568a82110297092ba445f912af`. Keep the installed headers and archives at their original repository-relative locations. `aniscr-app/Config/FrozenEngine.xcconfig` uses explicit absolute archive paths relative to the checkout and links the Apple frameworks and system libraries from the frozen link command. The dependency audit also verifies the full archive and executable inventory in `manifests/baseline-001/artifacts.json`. No package manager or engine rebuild is needed.

Select an Apple Development signing identity from the local keychain. Copy its hash from the first command into `signing_identity`. The repository defaults to ad hoc signing for local compilation without a key. The delivered signed products used an explicit Apple Development identity and the hardened runtime. The project disables Xcode's separate debug dylib and links the engine into the executable for both configurations.

```sh
security find-identity -v -p codesigning
signing_identity='REPLACE_WITH_LOCAL_APPLE_DEVELOPMENT_IDENTITY_HASH'

for configuration in Debug Release; do
  xcodebuild -project aniscr-app/Aniscr.xcodeproj -scheme Aniscr \
    -configuration "$configuration" -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath build/WO-GUI-001/DerivedData \
    CODE_SIGN_IDENTITY="$signing_identity" build || exit
done
```

The shared `Aniscr` scheme is also available by opening `aniscr-app/Aniscr.xcodeproj` in Xcode.

```sh
products="$PWD/build/WO-GUI-001/DerivedData/Build/Products"
open "$products/Release/Aniscr.app"
open -a "$products/Release/Aniscr.app" "/absolute/path/to/video.mkv"
"$products/Release/Aniscr.app/Contents/MacOS/Aniscr" "/absolute/path/to/video.mkv"
```

Run the frozen archive and bundle audit after building.

```sh
python3 aniscr-app/Tests/verify_artifacts.py \
  --output build/WO-GUI-001/artifact-audit.json \
  "$products/Debug/Aniscr.app" "$products/Release/Aniscr.app"
```

The audit checks the manifest from the freeze, file sizes and hashes, each configured static input, bundle attributes, Mach-O platform and architecture, dynamic dependencies, and strict verification of the Apple Development signatures.

The products are for local development and acceptance. Third-party GPL, static-linking, codec and App Store distribution compliance remains open.
