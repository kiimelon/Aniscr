#!/usr/bin/env python3
"""Audit the baseline artifacts and the signed ARM64 Aniscr bundles."""

import argparse
import json
import plistlib
import re
import subprocess
import sys
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "aniscr-bench-1.0"))
from aniscr_bench.engine import MANIFEST, sha256, verify_frozen

FROZEN_COMMIT = "051150b5922d11802af6ac0f65e57b84ce45690d"
LIBMPV = "libmpv-arm-silicon-0.42/output/lib/libmpv.a"
LIBMPV_SHA256 = "18a9b18b7cb94e9f0fa5668b8b519ea7ab5409568a82110297092ba445f912af"
EXPECTED_INFO = {
    "CFBundleIdentifier": "studio.remio.aniscr",
    "CFBundleName": "Aniscr",
    "CFBundleShortVersionString": "0.1",
    "CFBundleVersion": "1",
    "LSMinimumSystemVersion": "12.0",
}


def capture(*arguments):
    result = subprocess.run(arguments, cwd=ROOT, capture_output=True, check=True)
    return result.stdout + result.stderr


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def verify_engine():
    frozen_manifest = subprocess.check_output(
        ["/usr/bin/git", "show", f"{FROZEN_COMMIT}:{MANIFEST.as_posix()}"], cwd=ROOT,
    )
    require((ROOT / MANIFEST).read_bytes() == frozen_manifest, "Baseline manifest differs from frozen commit")
    report = verify_frozen(ROOT)
    require(report["ok"], "Frozen artifact audit failed")
    archives = {row["path"]: row["sha256"] for row in report["artifacts"] if row["kind"] == "archives"}
    require(archives[LIBMPV] == LIBMPV_SHA256, "libmpv differs from the work order SHA256")
    flags = (ROOT / "aniscr-app/Config/FrozenEngine.xcconfig").read_text()
    linked = set(re.findall(r'"\$\(ENGINE_ROOT\)/([^"]+\.a)"', flags))
    require(LIBMPV in linked and linked <= archives.keys(), "Build links an archive outside the freeze")
    return {
        "commit": FROZEN_COMMIT,
        "counts": report["expected_counts"],
        "manifest_sha256": report["manifest_sha256"],
        "libmpv_sha256": archives[LIBMPV],
        "linked_archives": len(linked),
    }


def verify_app(app):
    executable = app / "Contents/MacOS/Aniscr"
    with (app / "Contents/Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    require(all(info.get(key) == value for key, value in EXPECTED_INFO.items()), f"Unexpected Info.plist in {app}")
    architecture = capture("/usr/bin/lipo", "-archs", executable).decode().strip()
    require(architecture == "arm64", f"{app} has architecture {architecture}")
    load_commands = capture("/usr/bin/xcrun", "vtool", "-show-build", executable).decode()
    require(re.search(r"^\s+minos 12\.0$", load_commands, re.M), f"{app} has a different Mach-O deployment target")
    dylibs = capture("/usr/bin/otool", "-L", executable).decode().splitlines()[1:]
    dependencies = [line.split(" (compatibility version", 1)[0].strip() for line in dylibs]
    require(all(path.startswith(("/System/Library/", "/usr/lib/")) for path in dependencies),
            f"{app} has a non-system load dependency")
    require(not list((app / "Contents").rglob("*.dylib")) and not list((app / "Contents").rglob("*.framework")),
            f"{app} contains dynamic libraries or frameworks")
    verification = capture("/usr/bin/codesign", "--verify", "--deep", "--strict", "--verbose=2", app).decode()
    signature = capture("/usr/bin/codesign", "--display", "--verbose=4", app).decode()
    require("Authority=Apple Development:" in signature and "(runtime)" in signature,
            f"{app} requires a hardened Apple Development signature")
    return {
        "app": str(app),
        "architecture": architecture,
        "info": {key: info[key] for key in EXPECTED_INFO},
        "mach_o_build": load_commands,
        "executable_sha256": sha256(executable),
        "dynamic_dependencies": dependencies,
        "verification": verification,
        "signature": [line for line in signature.splitlines() if line.startswith(
            ("Identifier=", "CDHash=", "CodeDirectory ", "TeamIdentifier=", "Runtime Version=")
        )],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("apps", nargs="+", type=Path)
    args = parser.parse_args()
    report = {"engine": verify_engine(), "apps": [verify_app(app.resolve()) for app in args.apps]}
    args.output.write_text(json.dumps(report, indent=2) + "\n")
    print(f"PASS {args.output}")


if __name__ == "__main__":
    main()
