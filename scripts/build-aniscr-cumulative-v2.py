#!/usr/bin/env python3
"""Rebuild the three OPT-009 engine members and build a signed Cumulative-V2 release."""

import argparse
import hashlib
import json
import os
import re
import shlex
import shutil
import subprocess as sp
import sys
import tempfile
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
AUDIT = Path.home() / "AniscrAudit"
ENGINE = AUDIT / "engines/Cumulative-V2"
BASE = AUDIT / "engines/Cumulative-V1"
REFERENCE = Path.home() / "Projects/Aniscr"
PATCH = ROOT / "dependencies/patches/aniscr-unreachable-mix-cache.patch"
PL_ARCHIVE = "dependencies/output/lib/libplacebo.a"
MPV_ARCHIVE = "libmpv-arm-silicon-0.42/output/lib/libmpv.a"
CHANGES = {
    PL_ARCHIVE: {"meson-generated_.._renderer.c.o", "utils_frame_queue.c.o"},
    MPV_ARCHIVE: {"video_out_vo_gpu_next.c.o"},
}
OPTIMIZATIONS = ["OPT-001", "OPT-002", "OPT-007-E8", "OPT-006-C3", "OPT-009-I2"]
BASE_MANIFEST_SHA = "fd8784e264e1e37f1de00e714ecf1b390d4b285b4a3a118b215d5c368b32ce7d"
INPUTS = {
    "libplacebo/src/renderer.c": "3078536f59e72186591aba7ed00b1fc76eaa06c73bed45ed7e84e3547a69b4e2",
    "libplacebo/src/utils/frame_queue.c": "dc51346bc6f7cd858f5445ec5c44c9635de34c4d9cccb004fb184fd714489a87",
    "mpv/video/out/vo_gpu_next.c": "f2613b9e20dfe30c12da932a9e620f2d7b67e9d9d64e36b413660c5240c6b68d",
}


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def sha(path):
    with Path(path).open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def save(path, blob):
    path.write_text(json.dumps(blob, indent=2, ensure_ascii=False) + "\n")


def capture(*args, cwd=ROOT):
    return sp.check_output(args, cwd=cwd, text=True, errors="replace", stderr=sp.STDOUT)


def log_run(args, cwd, log):
    with log.open("w") as stream:
        sp.run(args, cwd=cwd, stdout=stream, stderr=sp.STDOUT, check=True)


def checksum_map(engine):
    paths = sorted(p for p in engine.rglob("*") if p.is_file() and p.suffix in {".a", ".h"})
    return {str(p.relative_to(engine)): sha(p) for p in paths}


def read_checksums(engine):
    return {name.removeprefix("*"): digest for digest, name in
            (row.split(maxsplit=1) for row in (engine / "SHA256SUMS").read_text().splitlines())}


def archive_members(archive):
    order = capture("/usr/bin/ar", "-t", archive).splitlines()
    require(len(order) == len(set(order)), f"Duplicate members in {archive}")
    with tempfile.TemporaryDirectory(prefix="aniscr-archive-") as temp:
        sp.run(["/usr/bin/ar", "-x", archive], cwd=temp, check=True)
        members = {name: sha(Path(temp) / name) for name in order}
    return order, members


def checked_engine(engine, version):
    manifest_path = engine / "manifest.json"
    manifest = json.loads(manifest_path.read_text())
    require(manifest["engine"] == version, f"{engine} is not {version}")
    checksums = read_checksums(engine)
    if version == "Cumulative-V1":
        # The V1 checksum file lists archives. Its manifest also pins the headers.
        require(not (checksums.keys() & manifest["headers"].keys()),
                "Unexpected overlap in the Cumulative-V1 checksum inventory")
        checksums.update(manifest["headers"])
    require(checksums == checksum_map(engine), f"{engine} checksum/inventory verification failed")
    require(sum(p.endswith(".a") for p in checksums) == 73, "Expected 73 frozen static archives")
    require({**{r["path"]: r["sha256"] for r in manifest["archives"]},
             **manifest["headers"]} == checksums, f"{engine} manifest differs from SHA256SUMS")
    if version == "Cumulative-V2":
        require(manifest["optimizations"] == OPTIMIZATIONS and
                manifest["base_manifest_sha256"] == BASE_MANIFEST_SHA and
                manifest["patch_sha256"] == sha(PATCH), "Unexpected cumulative lineage")
    return manifest, checksums


def compile_member(database, source, member, private_header, out):
    entries = json.loads(database.read_text())
    matches = [row for row in entries if Path(row["output"]).name == member and
               ".a.p/" in row["output"]]
    require(len(matches) == 1, f"No unique compile record for {member}")
    record = matches[0]
    directory = Path(record["directory"])
    argv = shlex.split(record["command"])
    original = (directory / argv[argv.index("-c") + 1]).resolve()
    target = out / member
    for flag, path in [("-c", source), ("-o", target), ("-MQ", target),
                       ("-MF", out / (member + ".d"))]:
        argv[argv.index(flag) + 1] = str(path)
    argv.extend(["-iquote", str(original.parent), "-iquote", str(private_header),
                 "-mmacosx-version-min=12.0", "-Werror=format"])
    save(out / (member + ".command.json"), {"directory": str(directory), "argv": argv})
    log_run(argv, directory, out / (member + ".log"))
    require(capture("/usr/bin/lipo", "-archs", target).strip() == "arm64", member)
    require(re.search(r"^\s+minos 12\.0$", capture("/usr/bin/xcrun", "vtool", "-show-build", target), re.M),
            f"{member} has the wrong deployment target")
    return target


def build_engine(args):
    output = args.output.resolve()
    engine = args.engine_root.resolve()
    require(not engine.exists(), f"Refusing to overwrite {engine}")
    require(sha(BASE / "manifest.json") == BASE_MANIFEST_SHA, "Unexpected Cumulative-V1 manifest")
    parent_manifest, base_checks = checked_engine(BASE, "Cumulative-V1")
    output.mkdir(parents=True)
    overlay = output / "source"
    reference = args.reference.resolve()
    placebo = reference / "dependencies/source/libplacebo-7.387.0"
    mpv = reference / "libmpv-arm-silicon-0.42/source/mpv-0.42.0"
    for name, expected in INPUTS.items():
        prefix, relative = name.split("/", 1)
        original = (placebo if prefix == "libplacebo" else mpv) / relative
        require(sha(original) == expected, f"Unexpected source file {original}")
        dest = overlay / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(original, dest)
    log_run(["/usr/bin/patch", "-p1", "--batch", "--forward", "-i", PATCH],
            overlay, output / "patch.log")
    patched = {str(p.relative_to(overlay)): sha(p) for p in sorted(overlay.rglob("*")) if p.is_file()}
    generated = overlay / "libplacebo/src/renderer.generated.c"
    preprocess = [str(reference / "dependencies/.venv/bin/python"), "-B",
                  str(placebo / "tools/glsl_preproc/main.py"), "--strip",
                  str(overlay / "libplacebo/src/renderer.c"), str(generated)]
    save(output / "glsl-preprocess.command.json", preprocess)
    log_run(preprocess, ROOT, output / "glsl-preprocess.log")
    pl_db = reference / "dependencies/build/libplacebo-7.387.0-vulkan/compile_commands.json"
    mpv_db = reference / "libmpv-arm-silicon-0.42/build/integrated-macos12/compile_commands.json"
    private = overlay / "libplacebo/src"
    members = {
        PL_ARCHIVE: [
            compile_member(pl_db, generated, "meson-generated_.._renderer.c.o", private, output),
            compile_member(pl_db, private / "utils/frame_queue.c", "utils_frame_queue.c.o", private, output),
        ],
        MPV_ARCHIVE: [
            compile_member(mpv_db, overlay / "mpv/video/out/vo_gpu_next.c",
                           "video_out_vo_gpu_next.c.o", private, output),
        ],
    }
    engine.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".cumulative-v2-", dir=engine.parent) as temp:
        pending = Path(temp) / "engine"
        sp.run(["/bin/cp", "-cR", BASE, pending], check=True)
        delta = {}
        for rel, objects in members.items():
            archive = pending / rel
            prefix = "libmpv" if rel == MPV_ARCHIVE else "libplacebo"
            log_run(["/usr/bin/ar", "-r", archive, *objects], ROOT, output / f"{prefix}-ar.log")
            log_run(["/usr/bin/ranlib", archive], ROOT, output / f"{prefix}-ranlib.log")
            old_order, before = archive_members(BASE / rel)
            new_order, after = archive_members(archive)
            require(old_order == new_order, f"Archive member order changed in {rel}")
            indexes = {name for name in before if name.startswith("__.SYMDEF")}
            require(len(indexes) == 1, f"Expected one Mach-O archive index in {rel}")
            changed = {name for name in before.keys() - indexes if before[name] != after[name]}
            require(changed == CHANGES[rel], f"Unexpected members in {rel}: {changed}")
            delta[rel] = {name: {"before": before[name], "after": after[name]} for name in sorted(changed)}
            for name in indexes:
                delta[rel][name] = {"rebuilt_archive_index": True, "before": before[name], "after": after[name]}
            if rel == PL_ARCHIVE:
                require(before["vulkan_gpu.c.o"] == after["vulkan_gpu.c.o"], "Earlier Vulkan optimization changed")
                delta[rel]["vulkan_gpu.c.o"] = {"preserved": after["vulkan_gpu.c.o"]}
        observed = checksum_map(pending)
        require(observed.keys() == base_checks.keys(), "Frozen archive/header inventory changed")
        require({p for p in observed if observed[p] != base_checks[p]} == set(CHANGES),
                "Change outside the approved static archives")
        by_path = {r["path"]: r for r in parent_manifest["archives"]}
        archives = [{**by_path[p], "sha256": digest, "base_sha256": base_checks[p],
                     **({"optimized": True, "source": str(engine / p)} if p in CHANGES else {})}
                    for p, digest in observed.items() if p.endswith(".a")]
        manifest = {
            "engine": "Cumulative-V2", "base_engine": "Cumulative-V1",
            "created": datetime.now().astimezone().isoformat(timespec="seconds"),
            "base_manifest_sha256": BASE_MANIFEST_SHA,
            "frozen_engine_commit": parent_manifest["frozen_engine_commit"],
            "player_git_tree": capture("git", "write-tree").strip(),
            "patch_sha256": sha(PATCH), "pristine_sources": INPUTS, "patched_sources": patched,
            "optimizations": OPTIMIZATIONS, "archive_count": len(archives),
            "changed_archives": list(CHANGES), "changed_members": delta, "archives": archives,
            "headers": {p: digest for p, digest in observed.items() if p.endswith(".h")},
        }
        (pending / "SHA256SUMS").write_text("".join(f"{digest}  {p}\n" for p, digest in observed.items()))
        save(pending / "manifest.json", manifest)
        checked_engine(pending, "Cumulative-V2")
        require(checksum_map(BASE) == base_checks and sha(BASE / "manifest.json") == BASE_MANIFEST_SHA,
                "Cumulative-V1 changed")
        require(not engine.exists(), f"Target appeared during build: {engine}")
        pending.rename(engine)
    print(engine, flush=True)


def bundle_inventory(app):
    return {str(p.relative_to(app)): sha(p) for p in sorted(app.rglob("*")) if p.is_file()}


def build_release(args):
    out = args.output.resolve()
    engine = args.engine_root.resolve()
    out.mkdir(parents=True, exist_ok=True)
    manifest, _ = checked_engine(engine, args.version)
    argv = ["xcodebuild", "-project", str(ROOT / "aniscr-app/Aniscr.xcodeproj"),
            "-scheme", "Aniscr", "-configuration", "Release", "-destination", "platform=macOS,arch=arm64",
            "-derivedDataPath", str(out / "DerivedData"), "ARCHS=arm64", "ONLY_ACTIVE_ARCH=YES",
            "LD_GENERATE_MAP_FILE=YES", "CODE_SIGN_STYLE=Manual",
            f"CODE_SIGN_IDENTITY={args.signing_identity}", "ENABLE_HARDENED_RUNTIME=YES"]
    if engine != ENGINE or args.version != "Cumulative-V2":
        argv.append(f"ENGINE_ROOT={engine}")
    raw = capture(*argv, "-showBuildSettings", "-json")
    match = re.search(r"^\[", raw, re.M)
    require(match, "Xcode returned no JSON build settings")
    build_settings = json.loads(raw[match.start():])
    settings = next(r["buildSettings"] for r in build_settings
                    if r["buildSettings"].get("FULL_PRODUCT_NAME") == "Aniscr.app")
    require(Path(settings["ENGINE_ROOT"]).resolve() == engine, "Production default points outside the selected engine")
    known = {str(engine / r["path"]) for r in manifest["archives"]}
    configured = {entry for entry in shlex.split(settings["OTHER_LDFLAGS"]) if entry.endswith(".a")}
    require(configured == known, "Configured third-party archive list differs from the engine manifest")
    include = engine / "libmpv-arm-silicon-0.42/output/include"
    require(str(include) in shlex.split(settings["HEADER_SEARCH_PATHS"]),
            "Configured mpv headers are outside the selected engine")
    require("ANISCR_GPU_OPTIMIZED_ENGINE" in str(settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"]),
            "Missing cumulative runtime configuration")
    save(out / "build-settings.json", build_settings)
    save(out / "build-command.json", argv + ["build"])
    (out / "toolchain.txt").write_text(capture("xcodebuild", "-version") + capture("sw_vers"))
    log_run(argv + ["build"], ROOT, out / "build.log")
    links = list((out / "DerivedData").rglob("Aniscr-LinkMap-normal-arm64.txt"))
    require(len(links) == 1, "Expected one ARM64 Link Map")
    link = out / "Aniscr-LinkMap-normal-arm64.txt"
    shutil.copyfile(links[0], link)
    symbols = link.read_text(errors="replace")
    object_table = symbols.split("# Sections:", maxsplit=1)[0].splitlines()
    objects = {}
    for line in object_table:
        match = re.search(r"^\[\s*\d+\]\s+(.+\.a)\(([^)]+)\)$", line)
        if match:
            objects.setdefault(match.group(1), set()).add(match.group(2))
    swift_dir = Path(settings["TOOLCHAIN_DIR"]) / "usr/lib/swift/macosx"
    swift_archives = {
        path: objects[path] for path in objects.keys() - known
        if Path(path).parent == swift_dir and Path(path).name.startswith("libswiftCompatibility")
    }
    require(set(objects) - known == swift_archives.keys(), "Link Map uses an unexpected static archive")
    save(out / "toolchain-archives.json", {
        p: {"sha256": sha(p), "members": sorted(m)} for p, m in sorted(swift_archives.items())
    })
    require("vulkan_gpu.c.o" in objects.get(str(engine / PL_ARCHIVE), set()), "Earlier Vulkan optimization was not linked")
    if args.version == "Cumulative-V2":
        for relative, members in CHANGES.items():
            require(members <= objects.get(str(engine / relative), set()), f"Patched members missing from {relative}")
    save(out / "linked-archives.json", {
        str(Path(p).relative_to(engine)): {"sha256": sha(p), "members": sorted(m)} for p, m in sorted(objects.items()) if p in known
    })
    app = out / "DerivedData/Build/Products/Release/Aniscr.app"
    executable = app / "Contents/MacOS/Aniscr"
    sys.path.insert(0, str(ROOT / "aniscr-app/Tests"))
    from verify_artifacts import verify_app
    save(out / "bundle-audit.json", verify_app(app))
    if args.version == "Cumulative-V2":
        names = capture("/usr/bin/nm", executable)
        literals = capture("/usr/bin/strings", executable)
        require("_aniscr_reclaim_unreachable_mix_cache" in names and "_aniscr_mix_signature_live" in names,
                "Reclaim functions missing from executable")
        require(not any(text in literals for text in ["ANISCR_EXPERIMENT_RECLAIM_MIX_CACHE",
                    "ANISCR_EXPERIMENT_DELAYED_PEAK", "ANISCR_I1_TRACE", "ANISCR_QUALITY_DIR"]),
                "Release retained an experimental switch or capture instrumentation")
    files = bundle_inventory(app)
    canonical = json.dumps(files, sort_keys=True, separators=(",", ":")).encode()
    save(out / "bundle-files.json", files)
    save(out / "completion.json", {
        "status": "BUILD_PASS", "commit": capture("git", "rev-parse", "HEAD").strip(),
        "git_tree": capture("git", "write-tree").strip(),
        "engine": str(engine), "engine_manifest_sha256": sha(engine / "manifest.json"),
        "app": str(app), "binary": str(executable), "binary_sha256": sha(executable),
        "bundle_sha256": hashlib.sha256(canonical).hexdigest(),
        "link_map": str(link), "link_map_sha256": sha(link),
        "architecture": "arm64", "deployment_target": "12.0",
    })
    print(app, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    command = parser.add_subparsers(dest="action", required=True)
    rebuild = command.add_parser("engine", help="Rebuild the three approved members into a new engine directory")
    rebuild.add_argument("--reference", type=Path, default=REFERENCE)
    rebuild.add_argument("--engine-root", type=Path, default=ENGINE)
    rebuild.add_argument("--output", type=Path, required=True)
    rebuild.set_defaults(run=build_engine)
    release = command.add_parser("release", help="Build a signed Release from a verified frozen engine")
    release.add_argument("--engine-root", type=Path, default=ENGINE)
    release.add_argument("--version", choices=["Cumulative-V1", "Cumulative-V2"], default="Cumulative-V2")
    release.add_argument("--signing-identity", default=os.environ.get("ANISCR_SIGNING_IDENTITY",
                         "DE3E252494E0BB03AD7D977E0BFC1A151D8D40D4"))
    release.add_argument("--output", type=Path, required=True)
    release.set_defaults(run=build_release)
    args = parser.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
