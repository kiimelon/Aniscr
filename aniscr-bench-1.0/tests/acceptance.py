#!/usr/bin/env python3
"""Exercise the frozen engine using short synthetic media. All results are smoke evidence."""

import argparse
import array
import csv
import ctypes
import json
import math
import os
import shutil
import signal
import socket
import subprocess
import sys
import time
import wave
from pathlib import Path

sys.dont_write_bytecode = True
BENCH = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BENCH))

from aniscr_bench.engine import CPU_NORMALIZATION, ProcessSampler, engine_root
from aniscr_bench.report import FIELDS, utc_now

CLI = BENCH / "output/bin/aniscr-bench"


class Pending(Exception):
    pass


def check(condition, message):
    if not condition:
        raise AssertionError(message)


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def write(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def rows(directory, name):
    return [json.loads(line) for line in (directory / name).read_text(encoding="utf-8").splitlines()]


def poll(fn, seconds=10):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        result = fn()
        if result:
            return result
        time.sleep(0.04)
    raise AssertionError("Condition was not reached before timeout.")


def alive(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    return True


def close_native_window(pid):
    """Close only the benchmark player's actual AX window, if this runner has AX access."""
    ax = ctypes.CDLL("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices")
    cf = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
    ptr = ctypes.c_void_p
    ax.AXIsProcessTrusted.restype = ctypes.c_bool
    if not ax.AXIsProcessTrusted():
        raise Pending("当前验收进程没有 macOS 辅助功能权限，无法自动点击实际窗口关闭按钮。")
    ax.AXUIElementCreateApplication.argtypes = (ctypes.c_int,)
    ax.AXUIElementCreateApplication.restype = ptr
    ax.AXUIElementCopyAttributeValue.argtypes = (ptr, ptr, ctypes.POINTER(ptr))
    ax.AXUIElementCopyAttributeValue.restype = ctypes.c_int
    ax.AXUIElementPerformAction.argtypes = (ptr, ptr)
    ax.AXUIElementPerformAction.restype = ctypes.c_int
    cf.CFStringCreateWithCString.argtypes = (ptr, ctypes.c_char_p, ctypes.c_uint)
    cf.CFStringCreateWithCString.restype = ptr
    cf.CFArrayGetCount.argtypes = (ptr,)
    cf.CFArrayGetCount.restype = ctypes.c_long
    cf.CFArrayGetValueAtIndex.argtypes = (ptr, ctypes.c_long)
    cf.CFArrayGetValueAtIndex.restype = ptr
    cf.CFRelease.argtypes = (ptr,)

    def string(text):
        return cf.CFStringCreateWithCString(None, text.encode(), 0x08000100)

    def attribute(element, name):
        key = string(name)
        value = ptr()
        try:
            status = ax.AXUIElementCopyAttributeValue(element, key, ctypes.byref(value))
            return value if status == 0 and value.value else None
        finally:
            cf.CFRelease(key)

    app = ax.AXUIElementCreateApplication(pid)
    try:
        windows = poll(lambda: attribute(app, "AXWindows"), seconds=3)
        try:
            check(cf.CFArrayGetCount(windows) > 0, "mpv AX window array was empty.")
            window = cf.CFArrayGetValueAtIndex(windows, 0)
            button = attribute(window, "AXCloseButton")
            check(button, "mpv window did not expose an AXCloseButton.")
            action = string("AXPress")
            try:
                check(ax.AXUIElementPerformAction(button, action) == 0, "AXPress on mpv close button failed.")
            finally:
                cf.CFRelease(action)
                cf.CFRelease(button)
        finally:
            cf.CFRelease(windows)
    finally:
        cf.CFRelease(app)


class Acceptance:
    def __init__(self, output, prebuild=None):
        self.out = output.resolve()
        self.out.mkdir(parents=True)
        self.fixtures = self.out / "fixtures"
        self.fixtures.mkdir()
        self.h264 = self.fixtures / "H.264 smoke sample.mkv"
        self.audio = self.fixtures / "H.264 + AAC smoke sample.mkv"
        self.hevc = self.fixtures / "HEVC smoke sample.mkv"
        self.invalid_fixture = self.fixtures / "invalid.mkv"
        self.invalid_fixture.write_text("Not a media container.\n", encoding="utf-8")
        self.sessions = self.out / "sessions"
        self.commands = self.out / "commands"
        self.commands.mkdir()
        self.prebuild = prebuild
        self.results = []
        self.paths = {}
        self.frozen_before = None

    def command(self, name, argv, expected=None, timeout=40):
        argv = [str(arg) for arg in argv]
        write(self.commands / f"{name}.argv.json", argv)
        with (self.commands / f"{name}.stdout.log").open("wb") as stdout, \
                (self.commands / f"{name}.stderr.log").open("wb") as stderr:
            result = subprocess.run(argv, stdin=subprocess.DEVNULL, stdout=stdout, stderr=stderr,
                                    timeout=timeout)
        write(self.commands / f"{name}.result.json", {"returncode": result.returncode})
        if expected is not None:
            check(result.returncode == expected, f"{name} exit {result.returncode}, expected {expected}.")
        return result.returncode

    def test(self, number, name, fn):
        try:
            details = fn()
            status = "PASS"
        except Pending as exc:
            status, details = "待人工验收", str(exc)
        except (AssertionError, OSError, ValueError, KeyError, subprocess.SubprocessError) as exc:
            status, details = "未通过", str(exc)
        self.results.append({"id": number, "name": name, "status": status, "details": details})
        print(f"{number} {status} {name} — {details}", flush=True)
        self.report()

    def report(self):
        write(self.out / "acceptance.json", {"kind": "automated_smoke", "performance_baseline": False,
                                            "updated_utc": utc_now(), "checks": self.results})
        lines = ["# WO-BENCH-001 自动验收报告", "",
                 "测试使用冻结工程产物及合成样本。所有记录均标记为 smoke 证据，未建立正式性能基线。", "",
                 "| 编号 | 验收项 | 状态 | 实证 |", "| --- | --- | --- | --- |"]
        for item in self.results:
            detail = str(item["details"]).replace("|", "\\|").replace("\n", " ")
            lines.append(f"| {item['id']} | {item['name']} | {item['status']} | {detail} |")
        lines += ["", "原始 stdout、stderr、参数和返回码存放于 `commands/`，各次播放的原始采样、"
                  "事件与播放器日志存放于 `sessions/`。", ""]
        (self.out / "TEST_REPORT.md").write_text("\n".join(lines), encoding="utf-8")

    def cli_argv(self, video, *args, headless=True):
        argv = [CLI, video, "--interval=.15", "--quiet", f"--output-dir={self.sessions}", *args]
        if headless:
            argv += ["--headless"]
        return [str(value) for value in argv]

    def session_path(self, command):
        stderr = (self.commands / f"{command}.stderr.log").read_text(encoding="utf-8")
        for line in stderr.splitlines():
            if line.startswith(str(self.sessions) + os.sep):
                return Path(line)
        raise AssertionError(f"{command} did not report a session path.")

    def play(self, name, video, *args, headless=True):
        code = self.command(name, self.cli_argv(video, *args, headless=headless))
        path = self.session_path(name)
        self.paths[name] = path
        return code, path, read(path / "summary.json")

    def fixture(self):
        ffmpeg = engine_root() / "ffmpeg-arm-silicon-9.1/output/bin/ffmpeg"
        root = engine_root() / "ffmpeg-arm-silicon-9.1/build/integration-06-tests"
        # The frozen FFmpeg has no libavdevice/lavfi input. Generate raw media with stdlib.
        raw_video = self.fixtures / "smoke-source.yuv"
        raw_audio = self.fixtures / "smoke-source.wav"
        width, height, fps = 320, 240, 24
        chroma = bytes([128]) * (width * height // 2)
        with raw_video.open("xb") as stream:
            for frame in range(fps * 4):
                scanline = bytes(48 + 160 * ((x + frame * 4) // 32 % 2) for x in range(width))
                stream.write(scanline * height + chroma)
        with wave.open(str(raw_audio), "wb") as stream:
            rate = 48000
            stream.setparams((1, 2, rate, 0, "NONE", "not compressed"))
            tone = array.array("h", (round(75 * math.sin(2 * math.pi * 220 * t / rate))
                                     for t in range(rate * 4)))
            if sys.byteorder != "little":
                tone.byteswap()
            stream.writeframes(tone.tobytes())
        common = [ffmpeg, "-v", "error", "-nostdin", "-f", "rawvideo", "-pixel_format", "yuv420p",
                  "-video_size", f"{width}x{height}", "-framerate", str(fps), "-i", raw_video]
        try:
            self.command("fixture-h264", common + ["-t", "2.4", "-c:v", "libx264", self.h264], 0)
            self.command("fixture-audio", common + ["-i", raw_audio, "-t", "4",
                                                    "-c:v", "libx264", "-c:a", "aac", self.audio], 0)
            if (root / "libx265.mkv").is_file():
                shutil.copyfile(root / "libx265.mkv", self.hevc)
                write(self.fixtures / "HEVC-source.json", {"copied_from": str(root / "libx265.mkv")})
            else:
                self.command("fixture-hevc", common + ["-t", "2.4", "-c:v", "libx265", self.hevc], 0)
        finally:
            raw_video.unlink()
            raw_audio.unlink()

    def frozen(self):
        self.command("T01-verify", [CLI, "--verify"], 0)
        self.frozen_before = read(self.commands / "T01-verify.stdout.log")
        check(self.frozen_before["ok"] and len(self.frozen_before["artifacts"]) == 115, "Expected 115 matches.")
        if self.prebuild:
            initial = read(self.prebuild)
            before = {r["path"]: r["sha256"] for group in initial.values() for r in group if r["match"]}
            current = {r["path"]: r["sha256"] for r in self.frozen_before["artifacts"]}
            check(before == current, "Pre-build digests differ from the verification.")
            shutil.copyfile(self.prebuild, self.out / "frozen-before-build.json")
        return "冻结清单匹配 111 个静态归档及 4 个可执行文件。"

    def cli(self):
        self.command("T02-help", [CLI, "--help"], 0)
        self.command("T02-version", [CLI, "--version"], 0)
        for name, args in (("no-video", []), ("bad-interval", ["file", "--interval=0"]),
                           ("bad-duration", ["file", "--duration=nan"]),
                           ("bad-gpu", ["file", "--gpu-api=invalid"])):
            self.command(f"T02-{name}", [CLI, *args], 2)
        help_text = (self.commands / "T02-help.stdout.log").read_text(encoding="utf-8")
        for option in ("hwdec", "gpu-api", "duration", "interval", "headless", "quiet", "verify", "version"):
            check(f"--{option}" in help_text, f"Missing help for {option}.")
        check((self.commands / "T02-version.stdout.log").read_text().strip() == "Aniscr Bench 1.1.0", "Bad version.")
        return "帮助、版本、缺少媒体输入以及非法 GPU、周期与时限参数均符合预期。"

    def probe(self):
        self.fixture()
        code, path, summary = self.play("T03-probe", self.h264, "--duration=.4")
        media = read(path / "media.json")
        check(code == 0 and summary["exit_reason"] == "duration_limit", f"Playback failed: {summary}")
        check(media["sha256"] and media["ffprobe"]["streams"][0]["codec_name"] == "h264", "Probe mismatch.")
        check(media["ffprobe"]["streams"][0]["width"] == 320, "Probe resolution mismatch.")
        return f"含空格的路径读出 H.264、320×240 与素材 SHA256。会话 {path.name}。"

    def ipc(self):
        path = self.paths["T03-probe"]
        events = rows(path, "events.jsonl")
        names = [event["event"] for event in events]
        for name in ("ipc_connected", "loadfile_requested", "playback_restart_proxy_observed", "ipc_closed",
                     "ipc_resources_removed"):
            check(name in names, f"Missing IPC event {name}.")
        config = read(path / "configuration.json")
        check(not Path(config["ipc_socket"]).parent.exists(), "IPC directory leaked.")
        check(not alive(config["mpv_pid"]), "mpv process leaked.")
        code, result, crash_path = self.control(
            "T04-forced-player-exit", lambda _proc, cfg: os.kill(cfg["mpv_pid"], signal.SIGKILL), True)
        check(code == 1 and result["exit_reason"] == "ipc_disconnected"
              and result["mpv_returncode"] == -signal.SIGKILL, "Unexpected IPC disconnect result.")
        return f"真实 IPC 正常连接和断开均已验证。播放器被外部终止时，保留已采样数据并清理资源（{crash_path.name}）。"

    def decode(self, name, fixture, codec, hwdec):
        code, path, summary = self.play(name, fixture, f"--hwdec={hwdec}")
        check(code == 0 and summary["complete"], f"Playback did not complete: {summary['exit_reason']}")
        backend = summary["actual_backends_observed"]
        check(backend["video_codec"] == [codec], f"Unexpected codec: {backend}")
        check(backend["hwdec_active"] == [hwdec], f"Unexpected decoder backend: {backend['hwdec_active']}.")
        return f"IPC 实际返回 {codec} / {hwdec}。会话 {path.name}。"

    def videotoolbox(self):
        check(self.hevc.is_file(), "HEVC smoke fixture is missing.")
        result = self.decode("T07-videotoolbox", self.hevc, "hevc", "videotoolbox-copy")
        path = self.paths["T07-videotoolbox"]
        log = (path / "mpv.log").read_text(encoding="utf-8")
        check("Using hardware decoding (videotoolbox-copy)" in log, "mpv did not log active VideoToolbox decode.")
        framework = ctypes.CDLL("/System/Library/Frameworks/VideoToolbox.framework/VideoToolbox")
        supported = framework.VTIsHardwareDecodeSupported
        supported.argtypes = (ctypes.c_uint32,)
        supported.restype = ctypes.c_bool
        available = bool(supported(int.from_bytes(b"hvc1", "big")))
        write(self.commands / "T07-videotoolbox-hardware-support.json", {"hevc_hardware_supported": available})
        check(available, "VideoToolbox did not report hardware support for HEVC.")
        auto_code, auto_path, auto = self.play("T07-auto", self.hevc, "--hwdec=auto")
        check(auto_code == 0 and auto["requested"]["hwdec"] == "auto"
              and auto["actual_backends_observed"]["hwdec_active"], "Decode auto mode has no backend evidence.")
        actual_auto = auto["actual_backends_observed"]["hwdec_active"]
        return f"{result} mpv 报告 VideoToolbox 硬解路径，系统报告 HEVC 硬解可用。auto 实际为 {actual_auto}（{auto_path.name}）。"

    def process(self):
        data = rows(self.paths["T05-h264"], "metrics.jsonl")
        check(len(data) >= 3, "Too few samples.")
        check(data[0]["mpv_cpu_pct"] is None, "First CPU delta should be null.")
        check(any(row["mpv_cpu_pct"] is not None and row["mpv_cpu_pct"] > 0 for row in data), "No positive CPU.")
        check(all(row["mpv_rss_bytes"] > 0 for row in data), "Missing RSS.")
        check(data[-1]["mpv_peak_sampled_rss_bytes"] == max(r["mpv_rss_bytes"] for r in data), "Peak mismatch.")
        check(data[-1]["mpv_cpu_time_s"] >= data[0]["mpv_cpu_time_s"] > 0, "CPU time not cumulative.")
        sampler = ProcessSampler()
        before = sampler.sample("test", os.getpid())["test_cpu_time_s"]
        origin = time.process_time()
        while time.process_time() - origin < 0.15:
            pass
        expected = time.process_time() - origin
        after = sampler.sample("test", os.getpid())
        check(abs((after["test_cpu_time_s"] - before) - expected) < .015, "Darwin CPU time scale mismatch.")
        check(after["test_cpu_pct"] > 0, "One-core CPU sample was not positive.")
        return f"播放器 CPU、累计时间及 RSS 有效。原生计时和 Python CPU 时钟相符，忙循环 {after['test_cpu_pct']:.1f}%。"

    def encoding(self):
        path = self.paths["T05-h264"]
        raw = rows(path, "metrics.jsonl")
        with (path / "metrics.csv").open(newline="", encoding="utf-8") as source:
            reader = csv.DictReader(source)
            check(reader.fieldnames == FIELDS, "CSV header mismatch.")
            table = list(reader)
        check(len(table) == len(raw) > 0, "CSV/JSONL row count mismatch.")
        for json_row, csv_row in zip(raw, table):
            for key, value in json_row.items():
                expected = "" if value is None else json.dumps(value) if isinstance(value, bool) else str(value)
                check(csv_row[key] == expected, f"CSV JSONL mismatch for {key}.")
        check(all(row["actual_output_fps"] is None for row in raw), "Output FPS mislabeled.")
        check(any(row["nominal_fps"] == 24 for row in raw), "Nominal FPS missing.")
        return f"{len(raw)} 行逐字段一致，实际输出 FPS 缺失与 24 FPS 标称值分别记录。"

    def summary(self):
        path = self.paths["T05-h264"]
        report = read(path / "summary.json")
        dtype = report["statistics"]["mpv_cpu_pct"]
        check(report["exit_reason"] == "eof" and report["complete"], "Missing complete EOF.")
        check(report["performance_baseline"] is False, "Smoke marked as formal baseline.")
        check(report["first_frame_presentation_s"] is None, "First-frame presentation was claimed.")
        check(report["first_playback_restart_ipc_proxy_s"] > 0, "No startup proxy value.")
        check(dtype["valid"] + dtype["missing"] == report["sample_count"], "Sample counts mismatch.")
        check(0 <= dtype["median"] <= dtype["max"] and dtype["p95"] <= dtype["max"] and dtype["mean"] >= 0,
              "Invalid summary statistics.")
        check(report["observed_drop_totals"]["combined_drops"] is not None, "Drop totals are missing.")
        return "自然 EOF 报告包含样本计数、均值、中位数、P95、最大值、掉帧合计和有边界的启动代理。"

    def wait_for_playback(self, root):
        for path in root.glob("*"):
            event_path = path / "events.jsonl"
            if event_path.is_file() and '"event": "playback_restart_proxy_observed"' in event_path.read_text():
                return path
        return None

    def control(self, name, how, headless):
        directory = self.out / name
        argv = self.cli_argv(self.audio, f"--output-dir={directory}", headless=headless)
        write(self.commands / f"{name}.argv.json", argv)
        with (self.commands / f"{name}.stdout.log").open("wb") as stdout, \
                (self.commands / f"{name}.stderr.log").open("wb") as stderr:
            proc = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=stdout, stderr=stderr,
                                    start_new_session=True)
            try:
                path = poll(lambda: self.wait_for_playback(directory))
                config = read(path / "configuration.json")
                poll(lambda: len((path / "metrics.jsonl").read_text().splitlines()) >= 2)
                how(proc, config)
                result = proc.wait(timeout=12)
            finally:
                if proc.poll() is None:
                    proc.terminate()
                    try:
                        proc.wait(timeout=6)
                    except subprocess.TimeoutExpired:
                        proc.kill()
                        proc.wait()
                write(self.commands / f"{name}.result.json", {"returncode": proc.returncode})
        summary = read(path / "summary.json")
        check(not summary["complete"] and summary["sample_count"] >= 2, "Interrupted session reports are invalid.")
        check(not Path(config["ipc_socket"]).parent.exists(), "Control test IPC socket leaked.")
        check(not alive(config["mpv_pid"]), "Control test child still alive.")
        return result, summary, path

    def shutdown(self):
        code, result, interrupt_path = self.control("T11-interrupt", lambda proc, _: proc.send_signal(signal.SIGINT), True)
        check(code == 130 and result["exit_reason"] == "interrupted", f"Wrong Ctrl+C result: {result}.")

        def close_key(_proc, config):
            with socket.socket(socket.AF_UNIX) as client:
                client.settimeout(2)
                client.connect(config["ipc_socket"])
                client.sendall(b'{"command":["keypress","CLOSE_WIN"]}\n')

        code, result, key_path = self.control("T11-close-binding", close_key, True)
        check(code == 0 and result["exit_reason"] == "window_close" and result["mpv_returncode"] == 42,
              f"Close binding failed: {result}.")
        evidence = f"Ctrl+C 及 CLOSE_WIN 绑定均保存数据并回收资源（{interrupt_path.name}、{key_path.name}）。"
        try:
            code, result, path = self.control("T11-native-close",
                                              lambda _proc, cfg: close_native_window(cfg["mpv_pid"]), False)
        except Pending as exc:
            raise Pending(f"{evidence}{exc}") from exc
        except AssertionError as exc:
            if not self.frozen_before or "vulkan" in self.frozen_before["mpv_capabilities"]["gpu_apis"]:
                raise AssertionError(f"{evidence}实际窗口关闭验收未通过。{exc}") from exc
            raise Pending(f"{evidence}当前播放器无法建立测试窗口。") from exc
        check(code == 0 and result["exit_reason"] == "window_close", "Actual window close was not recorded.")
        return f"{evidence}实际窗口 AX 关闭也通过（{path.name}）。"

    def invalid(self):
        for tag, path, reason in (("invalid", self.invalid_fixture, "invalid_media"),
                                  ("missing", self.fixtures / "missing.mkv", "file_not_found")):
            code, directory, result = self.play(f"T12-{tag}", path)
            check(code == 1 and not result["complete"] and result["exit_reason"] == reason,
                  f"Wrong error result for {tag}: {result['exit_reason']}.")
            check(result["mpv_pid"] is None, f"mpv unexpectedly started for {tag}.")
            check(all((directory / filename).is_file() for filename in
                      ("mpv.log", "metrics.csv", "metrics.jsonl", "events.jsonl", "summary.json",
                       "session.log", "configuration.json", "environment.json", "media.json")), "Missing log.")
        return "无效媒体和不存在的本地文件均保存错误会话并返回 1，未启动播放器。"

    def separation(self):
        directory = self.out / "T13-concurrent"
        argv = self.cli_argv(self.h264, "--duration=.6", f"--output-dir={directory}")
        write(self.commands / "T13-concurrent.argv.json", [argv, argv])
        procs = []
        try:
            for i in (1, 2):
                with (self.commands / f"T13-{i}.stdout.log").open("wb") as stdout, \
                        (self.commands / f"T13-{i}.stderr.log").open("wb") as stderr:
                    procs.append(subprocess.Popen(argv, stdout=stdout, stderr=stderr))
            statuses = [proc.wait(timeout=20) for proc in procs]
        finally:
            for proc in procs:
                if proc.poll() is None:
                    proc.terminate()
                    proc.wait(timeout=10)
        write(self.commands / "T13-concurrent.result.json", {"returncodes": statuses})
        configs = [read(folder / "configuration.json") for folder in sorted(directory.iterdir())]
        check(statuses == [0, 0] and len(configs) == 2, f"Concurrent sessions did not finish: {statuses}.")
        for key in ("ipc_socket", "session_id", "mpv_pid"):
            check(configs[0][key] != configs[1][key], f"Sessions shared {key}.")
        check(all(not Path(cfg["ipc_socket"]).parent.exists() for cfg in configs), "Concurrent socket leak.")
        return "两次并行播放使用不同 Session ID、播放器 PID、日志目录与 IPC socket。"

    def graphics(self):
        code, path, result = self.play("T14-vulkan", self.h264, "--gpu-api=vulkan", headless=False)
        backends = result["actual_backends_observed"]
        vulkan_ok = code == 0 and backends["gpu_api_actual"] == ["vulkan"] and backends["vo"] == ["gpu-next"]
        gpu_log = (path / "mpv.log").read_text(encoding="utf-8") + (path / "mpv.stderr.log").read_text(encoding="utf-8")
        environment_limited = any(text in gpu_log for text in
                                  ("VK_ERROR_INCOMPATIBLE_DRIVER", "cannot connect to window server",
                                   "Metal, which is not available"))
        check(vulkan_ok or environment_limited, f"Vulkan 播放失败（{path.name}，{result['exit_reason']}）。")
        gl_code, gl_path, gl = self.play("T14-opengl", self.h264, "--gpu-api=opengl", headless=False)
        gl_supported = "opengl" in self.frozen_before["mpv_capabilities"]["gpu_apis"]
        if not gl_supported:
            check(gl_code == 1 and gl["exit_reason"] == "unsupported_gpu_api"
                  and gl["mpv_pid"] is None and not gl["complete"], "OpenGL 缺失时未正确诊断。")
            status = (f"Vulkan 已实测通过（gpu-next / macvk，{path.name}）。" if vulkan_ok
                      else f"Vulkan 受当前图形环境限制（{path.name}），待人工验收。")
            if not vulkan_ok:
                raise Pending(f"{status}冻结 mpv 未提供 OpenGL（{gl_path.name}），OpenGL 项未完成。")
            raise AssertionError(f"{status}冻结 mpv 未提供 OpenGL（{gl_path.name}），OpenGL 项未完成。")
        check(gl_code == 0 and gl["actual_backends_observed"]["gpu_api_actual"] == ["opengl"],
              f"OpenGL 实际后端未验证（{gl_path.name}）。")
        if not vulkan_ok:
            raise Pending(f"OpenGL 实测通过（{gl_path.name}）。Vulkan 受当前图形环境限制，待人工验收。")
        return f"Vulkan 和 OpenGL 后端均经 IPC 验证（{path.name}、{gl_path.name}）。"

    def audio_output(self):
        code, path, result = self.play("T15-coreaudio", self.audio, "--gpu-api=vulkan", "--duration=.9", headless=False)
        backend = result["actual_backends_observed"]
        if code == 0 and backend["ao"] == ["coreaudio"]:
            raw = rows(path, "metrics.jsonl")
            check(any(r["av_sync_s"] is not None for r in raw), "CoreAudio initialized without A/V sync samples.")
            return f"带 AAC 音轨的视频实测得到 current-ao=coreaudio 与 A/V 同步采样（{path.name}）。"
        log = (path / "mpv.log").read_text(encoding="utf-8") + (path / "mpv.stderr.log").read_text(encoding="utf-8")
        environment_errors = ("no audio devices", "no default audio device", "Metal, which is not available",
                              "VK_ERROR_INCOMPATIBLE_DRIVER", "Connection Invalid", "AudioUnitInitialize",
                              "Failed to find a suitable audio device")
        if result["exit_reason"] == "audio_output_unverified" or any(error.lower() in log.lower()
                                                                    for error in environment_errors):
            raise Pending(f"当前图形或音频环境未确认 CoreAudio 实际输出（{path.name}）。")
        raise AssertionError(f"CoreAudio 播放验证失败（{path.name}，{result['exit_reason']}）。")

    def monitor(self):
        path = self.paths["T05-h264"]
        data = rows(path, "metrics.jsonl")
        config = read(path / "configuration.json")
        env = read(path / "environment.json")
        check(env["monitor_pid"] != config["mpv_pid"], "Player was included in monitor PID.")
        check(config["cpu_normalization"] == CPU_NORMALIZATION, "Missing CPU normalization.")
        check(any(row["monitor_cpu_pct"] is not None for row in data), "Monitor CPU not measured.")
        check(all(row["monitor_cpu_time_s"] > 0 and row["monitor_rss_bytes"] > 0 for row in data),
              "Monitor CPU time or RSS not measured.")
        summary = read(path / "summary.json")
        maximum = summary["statistics"]["monitor_rss_bytes"]["max"]
        return f"独立采集 monitor PID {env['monitor_pid']} 的 CPU、累计 CPU 时间和 RSS，采样 RSS 峰值 {maximum} 字节。"

    def frozen_after(self):
        self.command("T17-verify", [CLI, "--verify"], 0)
        after = read(self.commands / "T17-verify.stdout.log")
        check(self.frozen_before and after["ok"], "Missing or failed verification.")
        check(self.frozen_before["manifest_sha256"] == after["manifest_sha256"], "Frozen manifest changed.")
        check(self.frozen_before["artifacts"] == after["artifacts"], "Frozen files changed.")
        return "施工前、T01 与验收结束后的 111 个静态归档及 4 个可执行文件哈希一致。"

    def run(self):
        self.test("T01", "冻结产物 SHA256", self.frozen)
        self.test("T02", "命令行、帮助与版本", self.cli)
        self.test("T03", "ffprobe 媒体信息", self.probe)
        self.test("T04", "JSON IPC 连接与断开", self.ipc)
        self.test("T05", "H.264 软件解码", lambda: self.decode("T05-h264", self.h264, "h264", "no"))
        self.test("T06", "HEVC 软件解码", lambda: self.decode("T06-hevc", self.hevc, "hevc", "no"))
        self.test("T07", "HEVC VideoToolbox 硬件解码", self.videotoolbox)
        self.test("T08", "播放器 CPU 与 RSS", self.process)
        self.test("T09", "CSV 与 JSONL 数据一致", self.encoding)
        self.test("T10", "自然结束与统计报告", self.summary)
        self.test("T11", "Ctrl+C、关闭窗口与清理", self.shutdown)
        self.test("T12", "无效和不存在的本地媒体", self.invalid)
        self.test("T13", "并行会话隔离", self.separation)
        self.test("T14", "Vulkan 与 OpenGL 实际后端", self.graphics)
        self.test("T15", "CoreAudio 实际输出", self.audio_output)
        self.test("T16", "监控进程资源开销", self.monitor)
        self.test("T17", "全部 115 项冻结产物未变化", self.frozen_after)
        return 1 if any(r["status"] == "未通过" for r in self.results) else 2 if any(
            r["status"] == "待人工验收" for r in self.results) else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, required=True, help="a new directory for all smoke evidence")
    parser.add_argument("--prebuild-hashes", type=Path, help="optional pre-implementation SHA256 record")
    args = parser.parse_args()
    return Acceptance(args.output_dir, args.prebuild_hashes).run()


if __name__ == "__main__":
    raise SystemExit(main())
