"""Frozen executable discovery, capability queries, and native process accounting."""

import ctypes
import hashlib
import json
import os
import platform
import re
import subprocess
import time
from pathlib import Path

VERSION = "1.1.0"
PROJECT = Path(__file__).resolve().parents[1]
MANIFEST = Path("manifests/baseline-001/artifacts.json")
MPV = Path("libmpv-arm-silicon-0.42/output/bin/mpv")
FFPROBE = Path("ffmpeg-arm-silicon-9.1/output/bin/ffprobe")
CPU_NORMALIZATION = "one_logical_core_100_percent"


class BenchError(Exception):
    """A user-visible failure with a stable session exit reason."""

    def __init__(self, reason, detail):
        super().__init__(detail)
        self.reason = reason


def engine_root():
    if (PROJECT.parent / MANIFEST).is_file():
        return PROJECT.parent
    return Path.home() / "Projects" / "Aniscr"


def sha256(path, checkpoint=None):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
            if checkpoint:
                checkpoint()
    return h.hexdigest()


def verify_frozen(root):
    path = root / MANIFEST
    manifest = json.loads(path.read_text(encoding="utf-8"))
    counts = {"archives": 111, "executables": 4}
    entries = []
    seen = set()
    shape_ok = manifest.get("status") == "ARTIFACTS_FROZEN"
    shape_ok &= manifest.get("architecture") == "arm64" and manifest.get("deployment_target") == "12.0"
    for kind, expected_count in counts.items():
        group = manifest.get(kind, [])
        shape_ok &= len(group) == expected_count
        for item in group:
            relative = Path(item["path"])
            if relative.is_absolute() or ".." in relative.parts or relative in seen:
                raise BenchError("invalid_manifest", f"Invalid or duplicate manifest path: {relative}")
            seen.add(relative)
            artifact = root / relative
            row = {"kind": kind, "path": str(relative), "expected_sha256": item["sha256"],
                   "expected_bytes": item["bytes"], "sha256": None, "bytes": None}
            try:
                row["bytes"] = artifact.stat().st_size
                row["sha256"] = sha256(artifact)
            except OSError as exc:
                row["error"] = str(exc)
            row["match"] = (row["sha256"] == row["expected_sha256"]
                            and row["bytes"] == row["expected_bytes"])
            entries.append(row)
    executables = {Path(row["path"]) for row in entries if row["kind"] == "executables"}
    shape_ok &= {MPV, FFPROBE} <= executables
    return {"manifest": str(path), "manifest_sha256": sha256(path), "expected_counts": counts,
            "manifest_valid": bool(shape_ok), "artifacts": entries,
            "ok": bool(shape_ok and all(row["match"] for row in entries))}


def require_host():
    version = platform.mac_ver()[0]
    if platform.system() != "Darwin" or platform.machine() != "arm64" or not version:
        raise BenchError("unsupported_host", "Requires native ARM64 Python on macOS 12.0 or later.")
    if int(version.split(".")[0]) < 12:
        raise BenchError("unsupported_host", "Requires macOS 12.0 or later.")


def capture(argv, timeout=20, allowed=(0,)):
    try:
        result = subprocess.run([str(arg) for arg in argv], stdin=subprocess.DEVNULL,
                                capture_output=True, text=True, encoding="utf-8",
                                errors="replace", timeout=timeout)
    except (OSError, subprocess.TimeoutExpired) as exc:
        raise BenchError("command_failed", f"{argv[0]}: {exc}") from exc
    if result.returncode not in allowed:
        raise BenchError("command_failed", f"{argv[0]} exited {result.returncode}: {result.stderr.strip()}")
    return result.stdout


def environment(root, checkpoint):
    release = platform.mac_ver()[0]
    data = {"product": "Aniscr Bench", "version": VERSION, "architecture": platform.machine(),
            "macos_version": release or None, "python_version": platform.python_version(),
            "monitor_pid": os.getpid(), "logical_cpu_count": os.cpu_count(),
            "hardware_model": None, "macos_build": None, "mpv_version": None,
            "ffmpeg_version": None, "ffprobe_version": None, "mpv_sha256": None,
            "ffprobe_sha256": None, "engine_root": str(root), "metadata_errors": {}}
    for name, argv in {
        "hardware_model": ("/usr/sbin/sysctl", "-n", "hw.model"),
        "macos_build": ("/usr/bin/sw_vers", "-buildVersion"),
        "mpv_version": (root / MPV, "--no-config", "--version"),
        "ffprobe_version": (root / FFPROBE, "-version"),
    }.items():
        checkpoint()
        try:
            value = capture(argv).splitlines()
            data[name] = value[0].strip() if value else None
            if name == "mpv_version":
                data["mpv_version_output"] = value
            if name == "ffprobe_version" and data[name]:
                data["ffmpeg_version"] = data[name].replace("ffprobe version ", "", 1).split()[0]
        except BenchError as exc:
            data["metadata_errors"][name] = str(exc)
    for name, relative in (("mpv_sha256", MPV), ("ffprobe_sha256", FFPROBE)):
        try:
            data[name] = sha256(root / relative, checkpoint)
        except OSError as exc:
            data["metadata_errors"][name] = str(exc)
    return data


def capabilities(mpv):
    """Read the actual build's property list and option-help tables."""
    def query(arg):
        return capture((mpv, "--no-config", arg))

    properties = query("--list-properties")
    gpu_apis = query("--gpu-api=help")
    audio = query("--ao=help")
    video = query("--vo=help")
    hwdec = query("--hwdec=help")
    mapping = {}
    for line in gpu_apis.partition("Available GPU APIs and contexts:")[2].splitlines():
        parts = line.split()
        if len(parts) == 2 and parts[0] != "auto":
            mapping[parts[1]] = parts[0]

    def first_tokens(text):
        return [line.split()[0] for line in text.splitlines() if line.startswith("  ") and line.strip()]

    return {
        "properties": sorted(set(re.findall(r"^\s+([\w/-]+)\s*$", properties, re.MULTILINE))),
        "gpu_apis": first_tokens(gpu_apis.split("Available GPU APIs and contexts:")[0]),
        "gpu_context_to_api": mapping,
        "audio_outputs": first_tokens(audio), "video_outputs": first_tokens(video),
        "hwdec_modes": list(dict.fromkeys(first_tokens(hwdec))),
    }


def probe_media(ffprobe, path):
    text = capture((ffprobe, "-v", "error", "-of", "json", "-show_format", "-show_streams", "-i", path),
                   timeout=30)
    data = json.loads(text)
    if not any(s.get("codec_type") == "video" and not s.get("disposition", {}).get("attached_pic")
               for s in data.get("streams", [])):
        raise BenchError("invalid_media", "No video stream was found in the local file.")
    return data


class RusageV0(ctypes.Structure):
    _fields_ = [("uuid", ctypes.c_uint8 * 16)] + [
        (name, ctypes.c_uint64) for name in (
            "user_time", "system_time", "pkg_idle_wkups", "interrupt_wkups",
            "pageins", "wired_size", "resident_size", "phys_footprint",
            "proc_start_abstime", "proc_exit_abstime",
        )
    ]


class MachTimebase(ctypes.Structure):
    _fields_ = [("numer", ctypes.c_uint32), ("denom", ctypes.c_uint32)]


class ProcessSampler:
    """Collect independent PID counters via Darwin libproc RUSAGE_INFO_V0."""

    def __init__(self):
        self.lib = ctypes.CDLL("/usr/lib/libproc.dylib", use_errno=True)
        self.read = self.lib.proc_pid_rusage
        self.read.argtypes = (ctypes.c_int, ctypes.c_int, ctypes.c_void_p)
        self.read.restype = ctypes.c_int
        timebase_info = ctypes.CDLL("/usr/lib/libSystem.B.dylib").mach_timebase_info
        timebase_info.argtypes = (ctypes.POINTER(MachTimebase),)
        timebase_info.restype = ctypes.c_int
        self.timebase = MachTimebase()
        if timebase_info(ctypes.byref(self.timebase)) != 0 or not self.timebase.denom:
            raise BenchError("native_stats_unavailable", "Unable to determine the Mach timebase.")
        self.previous = {}
        self.peak = {}

    def sample(self, role, pid):
        values = RusageV0()
        result = {"cpu_pct": None, "cpu_time_s": None, "rss_bytes": None,
                  "peak_sampled_rss_bytes": self.peak.get(role)}
        if self.read(pid, 0, ctypes.byref(values)) != 0:
            return {f"{role}_{name}": value for name, value in result.items()}
        now = time.monotonic_ns()
        # The kernel reports Mach absolute-time ticks on the supported ARM64 host.
        ticks = values.user_time + values.system_time
        cpu_ns = ticks * self.timebase.numer // self.timebase.denom
        previous = self.previous.get(role)
        if previous and now > previous[0] and cpu_ns >= previous[1]:
            result["cpu_pct"] = round(100 * (cpu_ns - previous[1]) / (now - previous[0]), 6)
        self.previous[role] = (now, cpu_ns)
        self.peak[role] = max(values.resident_size, self.peak.get(role, 0))
        result.update(cpu_time_s=cpu_ns / 1e9, rss_bytes=values.resident_size,
                      peak_sampled_rss_bytes=self.peak[role])
        return {f"{role}_{name}": value for name, value in result.items()}
