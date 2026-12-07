#!/usr/bin/env python3

from pathlib import Path
import hashlib
import subprocess
import tempfile
import datetime
import importlib
import json
import os
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
DEPS = ROOT / "dependencies"
SCRIPTS = DEPS / "scripts"
BUILD = DEPS / "build"
PREFIX = DEPS / "output"
LIB = PREFIX / "lib"
LOGS = DEPS / "logs"

BACKUP = (
    Path.home()
    / "Projects"
    / "Aniscr-checkpoints"
    / "pre-macos12-builds"
)

STATE = LOGS / "integration-05-eh-state.json"

LOGS.mkdir(parents=True, exist_ok=True)
BACKUP.mkdir(parents=True, exist_ok=True)

os.chdir(ROOT)

env = os.environ.copy()

target = env["MACOSX_DEPLOYMENT_TARGET"]

assert target == "12.0"
assert env["ANISCR_CPU_BASELINE"] == "apple-m1"

env.update({
    "CFLAGS": env["ANISCR_COMMON_CFLAGS"],
    "CXXFLAGS": env["ANISCR_COMMON_CFLAGS"],
    "LDFLAGS": env["ANISCR_COMMON_LDFLAGS"],
    "PKG_CONFIG_PATH": "",
    "PKG_CONFIG_LIBDIR": str(LIB / "pkgconfig"),
    "ANISCR_DEFER_GLOBAL_AUDIT": "1",
})

# name, aliases, archives, prerequisites
PROJECTS = [
    (
        "speex",
        ["speex", "libspeex"],
        ["libspeex.a"],
        []
    ),
    (
        "zimg",
        ["zimg", "libzimg"],
        ["libzimg.a"],
        []
    ),
    (
        "jpeg-turbo",
        ["jpeg-turbo", "libjpeg-turbo", "jpeg"],
        ["libjpeg.a", "libturbojpeg.a"],
        []
    ),
    (
        "png",
        ["png", "libpng", "libpng16"],
        ["libpng16.a"],
        []
    ),
    (
        "webp",
        ["webp", "libwebp"],
        [
            "libwebp.a",
            "libwebpdecoder.a",
            "libwebpdemux.a",
            "libwebpmux.a",
            "libsharpyuv.a"
        ],
        []
    ),
    (
        "highway",
        ["highway", "hwy"],
        ["libhwy.a", "libhwy_contrib.a"],
        []
    ),
    (
        "openjpeg",
        ["openjpeg", "openjp2"],
        ["libopenjp2.a"],
        []
    ),
    (
        "tiff",
        ["tiff", "libtiff"],
        ["libtiff.a", "libtiffxx.a"],
        ["jpeg-turbo", "webp"]
    ),
    (
        "heif",
        ["heif", "libheif"],
        ["libheif.a"],
        ["jpeg-turbo", "openjpeg"]
    ),
    (
        "libyuv",
        ["libyuv", "yuv"],
        ["libyuv.a"],
        []
    ),
    (
        "jxl",
        ["jxl", "libjxl", "jpeg-xl"],
        [
            "libjxl.a",
            "libjxl_cms.a",
            "libjxl_threads.a"
        ],
        ["highway"]
    ),
    (
        "aribcaption",
        ["aribcaption", "libaribcaption"],
        ["libaribcaption.a"],
        []
    ),
    (
        "xml2",
        ["xml2", "libxml2"],
        ["libxml2.a"],
        []
    ),
    (
        "zmq",
        ["zmq", "zeromq", "libzmq"],
        ["libzmq.a"],
        []
    ),
    (
        "sdl2",
        ["sdl2", "sdl", "SDL2"],
        ["libSDL2.a", "libSDL2main.a"],
        []
    ),
    (
        "luajit",
        ["luajit", "lua-jit"],
        ["libluajit-5.1.a"],
        []
    ),
    (
        "libarchive",
        ["libarchive", "archive"],
        ["libarchive.a"],
        ["xml2"]
    ),
    (
        "bluray",
        ["bluray", "libbluray"],
        ["libbluray.a"],
        ["xml2"]
    ),
    (
        "libdovi",
        ["libdovi", "dovi"],
        ["libdovi.a"],
        []
    ),
]

BATCHES = [
    "run-04-a.sh",
    "run-04-b.sh",
    "run-05-a.sh",
    "run-05-b.sh",
    "run-06-a.sh",
    "run-06-b.sh",
    "run-07-a.sh",
    "run-07-b.sh",
]

policy = (
    'source "$(cd "$(dirname "$0")/../.." && pwd)'
    '/scripts/build-policy.sh"'
)

def digest(path):
    return hashlib.sha256(
        path.read_bytes()
    ).hexdigest()

def archive_hashes(names):
    return {
        name: digest(LIB / name)
        for name in names
    }

def run(command, cwd=ROOT, custom_env=None):

    subprocess.run(
        command,
        cwd=cwd,
        env=custom_env or env,
        check=True
    )

def audit(names):

    run([
        sys.executable,
        str(ROOT / "scripts/audit-deployment.py"),
        target,
        *[str(LIB / name) for name in names]
    ])

def patch_script(path):

    original = path.read_text()
    s = original

    if policy not in s:

        marker = "set -euo pipefail"

        if marker not in s:
            raise RuntimeError(
                f"Unrecognized script structure: {path}"
            )

        s = s.replace(
            marker,
            marker + "\n\n" + policy + "\n"
            'export CFLAGS="$ANISCR_COMMON_CFLAGS"\n'
            'export CXXFLAGS="$ANISCR_COMMON_CFLAGS"\n'
            'export LDFLAGS="$ANISCR_COMMON_LDFLAGS"',
            1
        )

    s = re.sub(
        r'(?m)^(\s*(?:export\s+)?'
        r'MACOSX_DEPLOYMENT_TARGET=)'
        r'["\']?(?:12\.0|27\.0|27\.2)["\']?',
        r'\1"$ANISCR_DEPLOYMENT_TARGET"',
        s
    )

    s = re.sub(
        r'(-DCMAKE_OSX_DEPLOYMENT_TARGET=)'
        r'(?:12\.0|27\.0|27\.2)\b',
        r'\1$ANISCR_DEPLOYMENT_TARGET',
        s
    )

    s = re.sub(
        r'(-mmacosx-version-min=)'
        r'(?:12\.0|27\.0|27\.2)\b',
        r'\1$ANISCR_DEPLOYMENT_TARGET',
        s
    )

    s = s.replace(
        "-arch arm64 -isysroot",
        "-arch arm64 -mcpu=$ANISCR_CPU_BASELINE -isysroot"
    )

    s = re.sub(
        r'(?<![\w,-])-lhvf\b',
        "-Wl,-weak-lhvf",
        s
    )

    if s != original:
        path.write_text(s)
        print("Policy updated:", path.name)

    run(["bash", "-n", str(path)])

def discover(aliases):

    for name in aliases:

        build = SCRIPTS / f"build-{name}.sh"
        verify = SCRIPTS / f"verify-{name}.sh"

        if build.is_file() and verify.is_file():
            return ("standalone", build, verify)

    for filename in BATCHES:

        path = SCRIPTS / filename

        if not path.is_file():
            continue

        source = path.read_text()

        for name in aliases:

            if re.search(
                r"(?m)^build_" +
                re.escape(name) +
                r"\(\)",
                source
            ):
                return ("batch", path, name)

    raise RuntimeError(
        "No build runner found for " + str(aliases)
    )

def quarantine(name, aliases):

    keys = {
        a.lower()
        for a in [name, *aliases]
    }

    keys |= {
        "lib" + a
        for a in list(keys)
        if not a.startswith("lib")
    }

    for path in sorted(BUILD.iterdir()):

        if not path.is_dir():
            continue

        base = path.name.lower()

        if not any(
            base == key or
            base.startswith(key + "-")
            for key in keys
        ):
            continue

        dest = Path(tempfile.mkdtemp(
            prefix=name + ".",
            dir=BACKUP
        ))

        path.rename(dest / path.name)

        print("Preserved:", dest / path.name)

def execute_logged(command, cwd, logfile):

    print("Command:", " ".join(map(str, command)))

    with logfile.open("a") as log:

        process = subprocess.Popen(
            command,
            cwd=cwd,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            errors="replace",
            bufsize=1
        )

        for line in process.stdout:
            sys.stdout.write(line)
            sys.stdout.flush()
            log.write(line)
            log.flush()

        result = process.wait()

        if result:
            raise RuntimeError(
                f"Build exited with status {result}"
            )

def verify_staged(archives):

    for name in archives:

        matches = [
            p for p in BUILD.rglob(name)
            if p.is_file()
            and "/output/lib/" in str(p)
        ]

        if not matches:
            raise RuntimeError(
                f"No staged archive found: {name}"
            )

        for path in matches:

            run([
                sys.executable,
                str(ROOT / "scripts/audit-deployment.py"),
                target,
                str(path)
            ])

def save_state(state):

    temporary = STATE.with_suffix(".tmp")

    temporary.write_text(
        json.dumps(state, indent=2) + "\n"
    )

    temporary.replace(STATE)

state = {}

if STATE.is_file():
    state = json.loads(STATE.read_text())

results = {}

# Verify existing prerequisite archives.
audit([
    "libz.a",
    "libbz2.a",
    "liblzma.a",
    "libzstd.a",
    "liblz4.a",
    "libx265.a",
    "libde265.a",
    "libaom.a",
    "libdav1d.a",
    "libfreetype.a",
    "libfontconfig.a",
    "libudfread.a",
    "libcrypto.a",
])

print("\n===== INTEGRATION-05-EH =====")
print("Projects:", len(PROJECTS))

for index, project in enumerate(PROJECTS, 1):

    name, aliases, archives, requires = project

    print(
        f"\n===== [{index}/{len(PROJECTS)}] "
        f"{name} =====",
        flush=True
    )

    blocked = [
        dep for dep in requires
        if results.get(dep) != "PASS"
    ]

    if blocked:

        results[name] = "BLOCKED"

        print("Blocked by:", ", ".join(blocked))

        continue

    logfile = LOGS / f"integration-05-eh-{name}.log"

    try:

        runner = discover(aliases)

        mode, build_script, argument = runner

        patch_script(build_script)

        if mode == "standalone":
            patch_script(argument)

        # Resume only if both scripts and artifacts
        # remain identical to the recorded PASS.
        identity = {
            str(build_script): digest(build_script)
        }

        if mode == "standalone":
            identity[str(argument)] = digest(argument)

        identity["build-policy"] = digest(
            ROOT / "scripts/build-policy.sh"
        )

        identity["audit-policy"] = digest(
            ROOT / "scripts/audit-deployment.py"
        )

        identity["target"] = target

        for dep in requires:
            identity["dependency:" + dep] = state[dep]["archives"]

        previous = state.get(name, {})

        if previous.get("status") == "PASS":

            try:

                unchanged = (
                    previous["identity"] == identity
                    and previous["archives"]
                    == archive_hashes(archives)
                )

                if unchanged:

                    audit(archives)

                    results[name] = "PASS"

                    print("Resume: verified PASS")

                    continue

            except Exception:

                print("Checkpoint stale; rebuilding")

        state.pop(name, None)
        save_state(state)

        quarantine(name, aliases)

        logfile.write_text(
            f"Project: {name}\n"
            f"Started: {datetime.datetime.now().isoformat()}\n"
        )

        if name == "libdovi":

            env["MACOSX_DEPLOYMENT_TARGET"] = target
            env["CARGO_BUILD_TARGET"] = "aarch64-apple-darwin"

            current = env.get("RUSTFLAGS", "")

            env["RUSTFLAGS"] = (
                current + " -C target-cpu=apple-m1"
            ).strip()

        if mode == "standalone":

            execute_logged(
                ["bash", str(build_script)],
                DEPS,
                logfile
            )

            # If the builder uses DESTDIR, check staged
            # archives before the verifier installs them.
            staged = all(
                any(
                    "/output/lib/" in str(p)
                    for p in BUILD.rglob(a)
                    if p.is_file()
                )
                for a in archives
            )

            if staged:
                verify_staged(archives)

            execute_logged(
                ["bash", str(argument)],
                DEPS,
                logfile
            )

        else:

            execute_logged(
                ["bash", str(build_script), argument],
                ROOT,
                logfile
            )

        normalizer = SCRIPTS / "fix-hvf-pkgconfig.py"

        if normalizer.is_file():

            run([
                sys.executable,
                str(normalizer)
            ])

        audit(archives)

        state[name] = {
            "status": "PASS",
            "identity": identity,
            "archives": archive_hashes(archives),
        }

        save_state(state)

        results[name] = "PASS"

        print(f"===== {name}: PASS =====")

    except Exception as error:

        results[name] = "FAIL"

        with logfile.open("a") as log:
            log.write(f"\nFAIL: {error}\n")

        print(f"===== {name}: FAIL =====")
        print(error)

print("\n===== INTEGRATION-05-EH SUMMARY =====")

for name, status in results.items():
    print(f"{name:20} {status}")

passed = [
    name for name, status in results.items()
    if status == "PASS"
]

failed = [
    name for name, status in results.items()
    if status != "PASS"
]

print("Passed:", len(passed))
print("Failed or blocked:", len(failed))

run([
    "bash",
    str(ROOT / "scripts/audit-static-libraries.sh")
])

if failed:

    print("\n===== FAILURE DETAILS =====")

    for name in failed:

        logfile = LOGS / f"integration-05-eh-{name}.log"

        print(f"\n--- {name} ---")

        if results[name] == "FAIL" and logfile.is_file():
            print("\n".join(
                logfile.read_text(
                    errors="replace"
                ).splitlines()[-45:]
            ))

    print("===== WO-INTEGRATION-05-EH: PARTIAL =====")

    sys.exit(1)

print("\n===== ALL INDEPENDENT ARCHIVES AUDIT =====")

sys.path.insert(0, str(ROOT / "scripts"))

auditor = importlib.import_module("audit-deployment")

count = 0
objects = 0
errors = []

for archive in sorted(LIB.glob("*.a")):

    if archive.is_symlink():
        continue

    try:

        members = list(auditor.members(archive))

        if members:

            objects += auditor.audit(
                archive, (12, 0, 0)
            )

        else:

            assert archive.name in {
                "libSPIRV.a",
                "libMachineIndependent.a",
                "libOSDependent.a",
                "libGenericCodeGen.a",
            }

            print(
                archive.name,
                "registered empty compatibility stub"
            )

        count += 1

    except Exception as error:

        errors.append(str(error))
        print("FAIL:", error)

print("Independent archives verified:", count)
print("Object members verified:", objects)

if errors:

    print("\n===== REMAINING DEPLOYMENT ISSUES =====")

    for error in errors:
        print(error)

    sys.exit(1)

assert count == 104, count

print("===== INDEPENDENT ARCHIVES: PASS =====")
print("===== WO-INTEGRATION-05-EH: PASS =====")
