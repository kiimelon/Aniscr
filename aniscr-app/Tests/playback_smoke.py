#!/usr/bin/env python3
"""Run the signed Aniscr application in the logged-in macOS GUI session."""

import argparse
import hashlib
import json
import subprocess
import sys
import tempfile
import time
import uuid
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "aniscr-bench-1.0"))
from aniscr_bench.ipc import IPC, IPCDisconnected
from aniscr_bench.engine import FFPROBE, probe_media


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def wait_for(label, read, expected, timeout=12):
    deadline = time.monotonic() + timeout
    value = None
    while time.monotonic() < deadline:
        value = read()
        if expected(value):
            return value
        time.sleep(0.08)
    raise RuntimeError(f"Timed out waiting for {label}. Last value: {value!r}")


class PlaybackRun:
    def __init__(self, app, output, report):
        self.app = app
        self.executable = app / "Contents/MacOS/Aniscr"
        self.output = output
        self.report = report
        self.ipc = None
        self.frame_hashes = set()

    def call(self, *arguments, allow_unavailable=False):
        reply = self.ipc.request({"result": list(arguments)}, timeout=8)["result"]
        if allow_unavailable and reply["error"] in {"property unavailable", "property not found"}:
            return None
        require(reply["error"] == "success", f"{arguments}: {reply['error']}")
        return reply.get("data")

    def get(self, name):
        return self.call("get_property", name, allow_unavailable=True)

    def get_json(self, name):
        raw = self.get(f"user-data/aniscr/{name}")
        return json.loads(raw) if raw else {}

    def snapshot(self, filename):
        request = str(uuid.uuid4())
        self.call("script-message", "aniscr-snapshot", request)
        envelope = wait_for("matching telemetry snapshot", lambda: self.get_json("telemetry"),
                            lambda value: value.get("request_id") == request)
        snapshot = envelope["snapshot"]
        (self.output / f"{filename}.json").write_text(json.dumps(snapshot, indent=2) + "\n")
        return snapshot

    def render_capture(self, label, mode="window"):
        image = self.output / f"{label}.png"
        self.call("screenshot-to-file", str(image), mode)
        data = image.read_bytes()
        require(data.startswith(b"\x89PNG\r\n\x1a\n") and len(data) > 4096, f"Invalid frame in {image}")
        digest = hashlib.sha256(data).hexdigest()
        require(digest not in self.frame_hashes, f"Repeated frame content in {image}")
        self.frame_hashes.add(digest)
        width = int.from_bytes(data[16:20], "big")
        height = int.from_bytes(data[20:24], "big")
        require(width > 0 and height > 0, f"Invalid frame dimensions in {image}")
        return {"file": image.name, "sha256": digest, "width_px": width, "height_px": height}

    def window_capture(self, label, window_number):
        image = self.output / f"{label}-appkit.png"
        result = subprocess.run(
            ["/usr/sbin/screencapture", "-x", "-o", "-l", str(window_number), str(image)],
            capture_output=True, text=True, timeout=12,
        )
        if result.returncode or not image.is_file() or image.stat().st_size < 4096:
            return {"status": "unavailable", "reason": result.stderr.strip() or "No window image"}
        return {"status": "captured", "file": image.name, "bytes": image.stat().st_size}

    def ready(self, codec):
        wait_for(f"{codec} decoder", lambda: self.get("video-format"), lambda value: value == codec)
        wait_for("active CoreAudio", lambda: self.get("current-ao"), lambda value: value == "coreaudio")
        wait_for("video clock", lambda: self.get("time-pos"),
                 lambda value: isinstance(value, (int, float)) and value >= 0.65)

    def codec(self, label, codec, width, height, rate):
        self.ready(codec)
        audio_start = self.get("audio-pts")
        require(type(audio_start) in (float, int), f"{label}: no initial audio timestamp")
        audio_end = wait_for("audio clock progression", lambda: self.get("audio-pts"),
                             lambda value: type(value) in (float, int) and value > audio_start + 0.15)
        snapshot = self.snapshot(label)
        require((snapshot["app_version"], snapshot["app_build"]) == ("0.1", "1"), "App version")
        require(snapshot["engine_version"] == "mpv v0.42.0", "Unexpected mpv version")
        require(snapshot["video_codec"] == codec, "Unexpected video codec")
        require((snapshot["width_px"], snapshot["height_px"]) == (width, height), "Unexpected dimensions")
        require(abs(snapshot["nominal_fps"] - rate) < 0.01, "Unexpected nominal rate")
        require((snapshot["video_output"], snapshot["gpu_api"], snapshot["gpu_context"])
                == ("gpu-next", "vulkan", "macvk"), "Native Vulkan output did not become active")
        require(snapshot["audio_output"] == "coreaudio", "CoreAudio output did not become active")
        require(snapshot["hwdec_active"] != "unavailable", "Missing hardware-decoding status")
        require(type(snapshot["av_sync_s"]) in (int, float), "Missing A/V sync offset")
        for key in ("decoder_drops", "output_drops"):
            require(type(snapshot[key]) is int and snapshot[key] >= 0, f"Missing drop count {key}")
        require(type(snapshot["gpu_pass_last_sum_ms"]) in (int, float)
                and snapshot["gpu_pass_last_sum_ms"] > 0, "Missing measured GPU pass timings")
        require(snapshot["presented_fps"] == "unavailable", "Unexpected presentation FPS source")
        capture = self.render_capture(label)
        self.report["codecs"][label] = {
            key: snapshot[key] for key in (
                "video_codec", "video_decoder", "width_px", "height_px", "nominal_fps",
                "video_pixfmt", "hardware_pixfmt", "hwdec_active", "hwdec_interop",
                "video_output", "gpu_api", "gpu_context", "audio_output", "audio_codec",
                "position_s", "decoder_drops", "output_drops", "av_sync_s", "gpu_pass_last_sum_ms",
            )
        }
        self.report["codecs"][label].update(
            capture=capture, audio_pts_advance_s=audio_end - audio_start,
        )

    def controls(self, capture_screen):
        checks = self.report["checks"]
        window = self.get_json("presentation")
        window_number = window["window_number"]
        window_id = self.get("window-id")

        self.call("set_property", "pause", True)
        wait_for("pause", lambda: self.get("pause"), lambda value: value is True)
        time.sleep(0.15)
        position = self.get("time-pos")
        time.sleep(0.30)
        require(abs(self.get("time-pos") - position) < 0.06, "Position advanced while paused")
        checks["pause"] = "pass"
        self.call("seek", 5.2, "absolute+exact")
        wait_for("seek position", lambda: self.get("time-pos"), lambda value: abs(value - 5.2) < 0.09)
        wait_for("seek completion", lambda: self.get("seeking"), lambda value: value is False)
        checks["seek"] = "pass"
        checks["seek_capture"] = self.render_capture("paused-seek")
        self.call("set_property", "volume", 37)
        self.call("set_property", "mute", True)
        require(self.get("volume") == 37 and self.get("mute") is True, "Volume or mute did not change")
        self.call("set_property", "mute", False)
        self.call("set_property", "volume", 60)
        require(self.get("mute") is False and self.get("volume") == 60, "Audio controls did not restore")
        checks["volume_and_mute"] = "pass"

        self.call("set_property", "pause", False)
        wait_for("resume", lambda: self.get("time-pos"), lambda value: value is not None and value > 5.45)
        checks["resume"] = "pass"
        size = self.get("osd-width")
        self.call("set_property", "current-window-scale", self.get("current-window-scale") * 1.2)
        resized = wait_for("swapchain resize", lambda: self.get("osd-width"), lambda value: value != size)
        checks["resize"] = {"before_px": size, "after_px": resized}

        self.call("set_property", "fullscreen", True)
        wait_for("AppKit fullscreen entry", lambda: self.get_json("presentation"),
                 lambda value: value.get("fullscreen") is True)
        require(self.get("window-id") == window_id, "Fullscreen changed the playback window")
        full_width = wait_for("fullscreen swapchain resize", lambda: self.get("osd-width"),
                              lambda value: value > resized)
        self.call("set_property", "fullscreen", False)
        wait_for("AppKit fullscreen exit", lambda: self.get_json("presentation"),
                 lambda value: value.get("fullscreen") is False)
        checks["fullscreen"] = {"appkit_enter_exit": "pass", "output_width_px": full_width}
        if capture_screen:
            checks["appkit_window_capture"] = self.window_capture("playback", window_number)

    def run(self, media, capture_screen):
        self.output.mkdir(parents=True, exist_ok=True)
        checks = self.report["checks"]
        with tempfile.TemporaryDirectory(prefix="aniscr-", dir="/tmp") as directory:
            endpoint = Path(directory) / "mpv"
            with (self.output / "application.log").open("w") as log:
                child = subprocess.Popen(
                    [self.executable, "--benchmark-socket", endpoint],
                    stdout=log, stderr=subprocess.STDOUT,
                )
                try:
                    self.ipc = IPC(endpoint, child, lambda: None, self.record_event)
                    presentation = wait_for("AppKit window attachment", lambda: self.get_json("presentation"),
                                            lambda value: value.get("window_attached") is True)
                    window_id = self.get("window-id")
                    checks["startup_window"] = presentation
                    idle = self.snapshot("idle")
                    require(idle["idle"] is True and idle["position_s"] == "unavailable", "Invalid idle state")
                    if capture_screen:
                        checks["appkit_idle_capture"] = self.window_capture("idle", presentation["window_number"])

                    for label, file, codec, width, height, rate in media:
                        self.call("loadfile", str(file), "replace", -1, {"pause": "no"})
                        self.codec(label, codec, width, height, rate)
                        require(self.get("window-id") == window_id, "File change replaced the playback window")
                        if capture_screen:
                            self.report["codecs"][label]["appkit_capture"] = self.window_capture(
                                label, presentation["window_number"],
                            )
                        if codec == "h264":
                            self.controls(capture_screen)

                    for label, file, codec, *_ in media:
                        self.call("loadfile", str(file), "replace")
                        self.ready(codec)
                        require(self.get("window-id") == window_id, f"{label}: switch replaced the playback window")
                    checks["continuous_replacements"] = 5
                    self.call("stop")
                    wait_for("stop to idle", lambda: self.get("idle-active"), lambda value: value is True)
                    stopped = self.snapshot("stopped")
                    require(stopped["position_s"] == "unavailable", "Stopped position was available")
                    require(stopped["gpu_pass_last_sum_ms"] == "unavailable", "Stop leaked old GPU timings")
                    require(self.get("window-id") == window_id, "Stop closed the playback window")
                    checks["stop"] = "pass"
                    subprocess.run(["/usr/bin/open", "-a", self.app, media[0][1]], check=True, timeout=10)
                    self.ready(media[0][2])
                    require(self.get("window-id") == window_id, "Launch Services created a different window")
                    checks["launch_services_reload_after_stop"] = "pass"
                    try:
                        self.call("quit")
                    except IPCDisconnected:
                        pass
                    self.ipc.close()
                    self.ipc = None
                    require(child.wait(timeout=12) == 0, "App did not exit successfully")
                    require(not endpoint.exists(), "Benchmark socket survived quit")
                    checks["quit_while_playing"] = {"exit_code": child.returncode, "socket_removed": True}
                finally:
                    if self.ipc is not None:
                        self.ipc.close()
                    if child.poll() is None:
                        subprocess.run(
                            ["/usr/bin/sample", str(child.pid), "1", "1",
                             "-file", str(self.output / "stuck-process.txt")],
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=8, check=False,
                        )
                        child.terminate()
                        try:
                            child.wait(timeout=4)
                        except subprocess.TimeoutExpired:
                            child.kill()
                            child.wait()

    def record_event(self, event):
        with (self.output / "events.jsonl").open("a") as stream:
            stream.write(json.dumps(event) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--h264", type=Path, required=True)
    parser.add_argument("--hevc", type=Path, required=True)
    parser.add_argument("--av1", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--capture-screen", action="store_true",
                        help="Also capture the WindowServer window if screen access is available")
    arguments = parser.parse_args()
    output = arguments.output.resolve()
    output.mkdir(parents=True, exist_ok=False)
    media = [
        ("H264", arguments.h264.resolve(strict=True), "h264", 1920, 1080, 25),
        ("HEVC", arguments.hevc.resolve(strict=True), "hevc", 3840, 2160, 24),
        ("AV1", arguments.av1.resolve(strict=True), "av1", 1280, 720, 25),
    ]
    report = {"app": str(arguments.app.resolve()), "status": "failed", "checks": {}, "codecs": {}, "fixtures": {}}
    try:
        for label, file, codec, *_ in media:
            streams = probe_media(ROOT / FFPROBE, file)["streams"]
            video = next(stream for stream in streams if stream["codec_type"] == "video")
            require(video["codec_name"] == codec, f"{label}: unexpected fixture codec")
            if codec == "hevc":
                require(video["profile"] == "Main 10", "The HEVC fixture must use Main 10")
            if codec == "h264":
                require(video.get("color_transfer") == "bt709", "The H.264 fixture must be BT.709 SDR")
            report["fixtures"][label] = {
                "file": file.name, "profile": video["profile"],
                "pix_fmt": video["pix_fmt"], "color_transfer": video.get("color_transfer", "unavailable"),
            }
        PlaybackRun(arguments.app.resolve(), output, report).run(media, arguments.capture_screen)
        report["status"] = "pass"
    except Exception as error:
        report["error"] = str(error)
        raise
    finally:
        report_path = output / "summary.json"
        report_path.write_text(json.dumps(report, indent=2) + "\n")
        print(f"{report['status'].upper()} {report_path}", flush=True)


if __name__ == "__main__":
    main()
