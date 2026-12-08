#!/bin/bash
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
project="$(cd "$here/.." && pwd)"
config="${1:-Release}"
case "$config" in
  Debug) swift_opt=(-Onone -g); clang_opt=(-O0 -g) ;;
  Release) swift_opt=(-O); clang_opt=(-O2) ;;
  *) printf 'Expected Debug or Release.\n' >&2; exit 2 ;;
esac

destination="$here/build/$config"
app="$destination/Aniscr Benchmark.app"
mkdir -p "$destination"
stage="$(mktemp -d "$destination/.build-XXXXXX")"
staged="$stage/Aniscr Benchmark.app"
bundle="$staged/Contents"
resources="$bundle/Resources"
mkdir -p "$bundle/MacOS" "$resources/Worker" "$resources/Config" "$resources/FrozenBench/aniscr_bench"

xcrun swiftc -target arm64-apple-macos13.0 "${swift_opt[@]}" -framework AppKit \
  "$here"/Sources/*.swift -o "$bundle/MacOS/Aniscr Benchmark"
xcrun clang -target arm64-apple-macos13.0 "${clang_opt[@]}" -dynamiclib -fobjc-arc \
  -framework AppKit -framework ApplicationServices -framework IOKit \
  "$here/Sources/Native.m" -o "$resources/libBenchNative.dylib"

cp "$here/Config/Info.plist" "$bundle/Info.plist"
cp "$here/Config/media.json" "$here/Config/players.json" "$resources/Config/"
cp "$here"/Worker/*.py "$resources/Worker/"
for module in engine ipc report; do
  git -C "$project" show "051150b5922d11802af6ac0f65e57b84ce45690d:aniscr-bench-1.0/aniscr_bench/$module.py" \
    > "$resources/FrozenBench/aniscr_bench/$module.py"
done
git -C "$project" rev-parse HEAD > "$resources/revision.txt"

identity="${ANISCR_BENCH_SIGN_IDENTITY:--}"
codesign --force --sign "$identity" --timestamp=none "$resources/libBenchNative.dylib"
codesign --force --sign "$identity" --timestamp=none "$staged"
codesign --verify --deep --strict "$staged"
if [[ -e "$app" ]]; then
  mv "$app" "$stage/Previous.app"
fi
mv "$staged" "$app"
printf '%s\n' "$app"
