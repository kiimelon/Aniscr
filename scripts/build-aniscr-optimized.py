#!/usr/bin/env python3

import hashlib
import json
import re
import shlex
import shutil
import subprocess as SP
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

LP = ROOT / "dependencies/build/libplacebo-7.387.0-vulkan"
SOURCE = ROOT / "dependencies/source/libplacebo-7.387.0/src/vulkan/gpu.c"
ARCHIVE = ROOT / "dependencies/output/lib/libplacebo.a"
PATCH = ROOT / "dependencies/patches/libplacebo-vulkan-timers.patch"
PROJECT = ROOT / "aniscr-app/Aniscr.xcodeproj"

OUT = ROOT / "build/BENCH2-001" / time.strftime("%Y%m%d-%H%M%S")

def sha(path):
    h = hashlib.sha256()
    with Path(path).open("rb") as f:
        for chunk in iter(lambda: f.read(1048576), b""):
            h.update(chunk)
    return h.hexdigest()

def save(path, data):
    path.write_text(json.dumps(data, indent=2) + "\n")

def run(args, cwd, log):
    print("EXEC:", log.name, flush=True)
    with log.open("wb") as f:
        rc = SP.run(
            args, cwd=cwd,
            stdout=f, stderr=SP.STDOUT
        ).returncode

    if rc:
        print(log.read_text(errors="replace")[-10000:])
        raise RuntimeError(f"Failed: {log}")

def minos(path):
    text = SP.check_output(
        ["otool", "-l", str(path)], text=True
    )
    match = re.search(r"^\s+minos\s+(\S+)", text, re.M)
    assert match, path
    return match.group(1)

print("===== 01 PREFLIGHT =====")

assert sha(ARCHIVE) == (
    "9973287bf374eaf4e0ebae1e96156a3dd97f574b4f7ffff8841e3fdf1936283c"
)

assert sha(PATCH) == (
    "0c6521663738cc15eae20b67944a889d9bc215ccffbc14098015ccbd14bf62db"
)

assert "ANISCR_GPU_OPTIMIZED_ENGINE" in (
    ROOT / "aniscr-app/Sources/main.swift"
).read_text()

protected = {
    p: sha(p) for p in [
        SOURCE,
        ARCHIVE,
        LP / "src/libplacebo.a",
        ROOT / "libmpv-arm-silicon-0.42/output/lib/libmpv.a",
        ROOT / "libmpv-arm-silicon-0.42/output/bin/mpv",
        ROOT / "aniscr-app/Config/FrozenEngine.xcconfig",
        PROJECT / "project.pbxproj"
    ]
}

assert protected[LP / "src/libplacebo.a"] == sha(ARCHIVE)

OUT.mkdir(parents=True)

print("PREFLIGHT: PASS")
print("EVIDENCE:", OUT, flush=True)

try:

    print("\n===== 02 APPLY VALIDATED PATCH =====")

    work = OUT / "Source"
    work.mkdir()

    patched = work / "gpu.c"
    shutil.copy2(SOURCE, patched)

    run([
        "patch", "--batch", "--forward",
        "-p1", "-i", str(PATCH)
    ], work, OUT / "patch.log")

    assert sha(patched) == (
        "fbbcc4b7554e6ec28bba1a3e4e3975a764444e0391d851614c3f87f4a1fb66aa"
    )

    print("VALIDATED SOURCE: PASS")

    print("\n===== 03 COMPILE SINGLE OBJECT =====")

    member = "vulkan_gpu.c.o"

    original_obj = work / "original-vulkan_gpu.c.o"

    original_obj.write_bytes(SP.check_output([
        "ar", "-p", str(ARCHIVE), member
    ]))

    assert sha(original_obj) == (
        "ec3d2e3be2b0070af811d8854690d1aa733bf06440f4ec48665a53935e72e0b1"
    )

    assert minos(original_obj) == "12.0"

    commands = json.loads(
        (LP / "compile_commands.json").read_text()
    )

    matches = [
        c for c in commands
        if c["file"].endswith("vulkan/gpu.c")
    ]

    assert len(matches) == 1

    record = matches[0]
    argv = [a for a in shlex.split(record["command"]) if a]

    obj = work / member

    argv[argv.index("-c") + 1] = str(patched)
    argv[argv.index("-o") + 1] = str(obj)
    argv[argv.index("-MQ") + 1] = str(obj)
    argv[argv.index("-MF") + 1] = str(work / (member + ".d"))

    argv.extend([
        "-iquote", str(SOURCE.parent),
        "-mmacosx-version-min=12.0"
    ])

    save(OUT / "compile-command.json", {
        "cwd": record["directory"],
        "argv": argv
    })

    run(argv, record["directory"], OUT / "compile.log")

    assert sha(obj) != sha(original_obj)
    assert minos(obj) == "12.0"

    assert SP.check_output(
        ["lipo", "-archs", str(obj)], text=True
    ).strip() == "arm64"

    print("OPTIMIZED OBJECT: PASS")

    print("\n===== 04 CREATE ISOLATED ENGINE =====")

    engine = OUT / "Engine"
    mapped_output = engine / "dependencies/output"
    mapped_lib = mapped_output / "lib"

    mapped_lib.mkdir(parents=True)

    for name in [
        "libmpv-arm-silicon-0.42",
        "ffmpeg-arm-silicon-9.1"
    ]:
        (engine / name).symlink_to(
            ROOT / name, target_is_directory=True
        )

    for p in (ROOT / "dependencies/output").iterdir():
        if p.name != "lib":
            (mapped_output / p.name).symlink_to(
                p, target_is_directory=p.is_dir()
            )

    for p in ARCHIVE.parent.iterdir():

        target = mapped_lib / p.name

        if p.name == "libplacebo.a":
            shutil.copy2(p, target)
        else:
            target.symlink_to(
                p, target_is_directory=p.is_dir()
            )

    optimized = mapped_lib / "libplacebo.a"

    before = SP.check_output([
        "ar", "-t", str(ARCHIVE)
    ], text=True).splitlines()

    assert before.count(member) == 1

    run([
        "ar", "-r", str(optimized), str(obj)
    ], work, OUT / "archive.log")

    run([
        "ranlib", str(optimized)
    ], work, OUT / "ranlib.log")

    after = SP.check_output([
        "ar", "-t", str(optimized)
    ], text=True).splitlines()

    assert before == after

    assert SP.check_output([
        "ar", "-p", str(optimized), member
    ]) == obj.read_bytes()

    print("OPTIMIZED ARCHIVE: PASS")

    print("\n===== 05 BUILD OPTIMIZED RELEASE =====")

    derived = OUT / "DerivedData"

    command = [
        "xcodebuild",
        "-project", str(PROJECT),
        "-scheme", "Aniscr",
        "-configuration", "Release",
        "-destination", "platform=macOS,arch=arm64",
        "-derivedDataPath", str(derived),
        f"ENGINE_ROOT={engine}",
        "ARCHS=arm64",
        "LD_GENERATE_MAP_FILE=YES",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) ANISCR_GPU_OPTIMIZED_ENGINE"
    ]

    save(OUT / "build-command.json", command + ["build"])

    settings = json.loads(SP.check_output(
        command + ["-showBuildSettings", "-json"],
        text=True
    ))

    app_settings = next(
        r["buildSettings"] for r in settings
        if r["buildSettings"].get("FULL_PRODUCT_NAME") == "Aniscr.app"
    )

    assert Path(app_settings["ENGINE_ROOT"]) == engine

    assert "ANISCR_GPU_OPTIMIZED_ENGINE" in str(
        app_settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"]
    )

    save(OUT / "build-settings.json", settings)

    run(command + ["build"], ROOT, OUT / "build.log")

    app = derived / "Build/Products/Release/Aniscr.app"
    binary = app / "Contents/MacOS/Aniscr"

    assert binary.is_file()

    print("\n===== 06 VERIFY OPTIMIZED LINK =====")

    linked = []

    for path in derived.rglob("*LinkMap*"):
        if path.is_file():
            linked.extend(
                line for line in path.read_text(
                    errors="replace"
                ).splitlines()
                if str(optimized) in line
                and "vulkan_gpu.c.o" in line
            )

    assert linked, "Optimized object missing from link map"

    (OUT / "link-evidence.txt").write_text(
        "\n".join(linked) + "\n"
    )

    for line in linked:
        print(line)

    strings = SP.check_output(
        ["strings", str(binary)],
        text=True, errors="replace"
    )

    assert "ANISCR_DISABLE_VK_TIMERS" in strings
    assert "MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS" in strings

    print("OPTIMIZED LINK: PASS")

    # BENCH2-001: sign with a valid Apple Development identity.
    identities = SP.check_output(
        ["security", "find-identity", "-v", "-p", "codesigning"],
        text=True
    )

    matches = re.findall(
        r'([A-Fa-f0-9]{40})\s+"Apple Development:[^"]+"',
        identities
    )

    assert len(matches) == 1, "Expected one Apple Development identity"

    entitlements = (
        derived / "Build/Intermediates.noindex"
        / "Aniscr.build/Release/Aniscr.build/Aniscr.app.xcent"
    )

    assert entitlements.is_file(), entitlements

    run([
        "/usr/bin/codesign",
        "--force",
        "--sign", matches[0],
        "--options", "runtime",
        "--timestamp=none",
        "--entitlements", str(entitlements),
        "--generate-entitlement-der",
        str(app)
    ], ROOT, OUT / "development-sign.log")

    print("APPLE DEVELOPMENT SIGNATURE: APPLIED")

    print("\n===== 07 PRODUCT AND FROZEN ENGINE AUDIT =====")

    run([
        "python3", "-B",
        str(ROOT / "aniscr-app/Tests/verify_artifacts.py"),
        "--output", str(OUT / "artifact-audit.json"),
        str(app)
    ], ROOT, OUT / "verify.log")

    print("ARTIFACT AUDIT: PASS")

finally:

    print("\n===== 08 PROTECTED ENGINE INTEGRITY =====")

    for path, expected in protected.items():
        assert sha(path) == expected, path
        print("UNCHANGED:", path.name)

    print("FROZEN ENGINE: PASS")

save(OUT / "completion.json", {
    "status": "BUILD_PASS",
    "optimization": "BENCH2-001",
    "app": str(app),
    "binary": str(binary),
    "binary_sha256": sha(binary),
    "patch_sha256": sha(PATCH),
    "patched_source_sha256": sha(patched),
    "optimized_archive_sha256": sha(optimized),
    "optimized_object_sha256": sha(obj),
    "normal_mode": {
        "ANISCR_DISABLE_VK_TIMERS": "1",
        "MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS": "0"
    },
    "diagnostic_mode": {
        "ANISCR_DISABLE_VK_TIMERS": "0",
        "MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS": "1"
    }
})

print("\n===== BENCH2-001 BUILD PASS =====")
print("APP:", app)
print("SHA256:", sha(binary))
print("EVIDENCE:", OUT)
print("===== COMPLETE =====")
