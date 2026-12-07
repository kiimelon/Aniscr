"""The Aniscr Bench entry point and the single-playback session controller."""

import argparse
import json
import math
import os
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from .engine import (
    CPU_NORMALIZATION, FFPROBE, MPV, PROJECT, VERSION, BenchError, ProcessSampler,
    capabilities, engine_root, environment, probe_media, require_host, sha256, verify_frozen,
)
from .ipc import IPC, IPCDisconnected
from .report import (
    DROPS, FIELDS, PROPERTIES, DETAIL_PROPERTIES,
    Session, utc_now
)

CLOSE_STATUS = 42
COMPLETE_REASONS = {"eof", "duration_limit"}
DROP_BY_ID = {identifier: name for name, identifier in DROPS.items()}


def positive(value):
    try:
        result = float(value)
    except ValueError as exc:
        raise argparse.ArgumentTypeError("expected a positive number") from exc
    if not math.isfinite(result) or result <= 0:
        raise argparse.ArgumentTypeError("expected a positive finite number")
    return result


def seconds_to_ns(seconds):
    numerator, denominator = seconds.as_integer_ratio()
    return numerator * 1_000_000_000 // denominator


def parse_args(argv):
    parser = argparse.ArgumentParser(
        prog="aniscr-bench", description="Play a local video with frozen Aniscr mpv and record metrics.")
    parser.add_argument("video", nargs="?", help="path to a local video file")
    parser.add_argument("--hwdec", default="no", help="requested mpv hwdec mode (default: no)")
    parser.add_argument("--gpu-api", choices=("auto", "vulkan", "opengl"), default="auto",
                        help="requested GPU API (default: auto)")
    parser.add_argument("--duration", type=positive, metavar="SECONDS",
                        help="wall-time limit after the first playback-restart event")
    parser.add_argument("--interval", type=positive, default=1.0, metavar="SECONDS",
                        help="sampling interval (default: 1)")
    parser.add_argument("--headless", action="store_true",
                        help="diagnostic-only mode, use null video and audio outputs")
    parser.add_argument("--quiet", action="store_true", help="suppress live terminal metrics")
    parser.add_argument("--output-dir", type=Path, default=PROJECT / "output" / "sessions",
                        help="parent directory for isolated session logs")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--verify", action="store_true", help="verify frozen SHA256 and query mpv capabilities")
    action.add_argument("--version", action="version", version=f"Aniscr Bench {VERSION}")
    args = parser.parse_args(argv)
    if args.verify == bool(args.video):
        parser.error("provide one video path or use --verify")
    if args.headless and args.gpu_api != "auto":
        parser.error("--headless requires --gpu-api=auto")
    if args.interval < 0.01:
        parser.error("--interval must be at least 0.01 seconds")
    return args


class Signals:
    def __init__(self):
        self.received = None

    def handle(self, signum, _frame):
        self.received = self.received or signum

    def checkpoint(self):
        if self.received == signal.SIGINT:
            raise BenchError("interrupted", "Interrupted by Ctrl+C or SIGINT.")
        if self.received is not None:
            raise BenchError("terminated", "The monitor received SIGTERM.")


class Terminal:
    def __init__(self, quiet):
        self.enabled = not quiet
        self.count = 0

    def sample(self, row):
        if not self.enabled:
            return
        keys = (
            "elapsed_s", "position_s",
            "filter_output_fps_estimate",
            "mpv_cpu_pct", "mpv_rss_bytes",
            "gpu_pass_avg_sum_ms",
            "decoder_drops", "vo_drops",
            "av_sync_s"
        )
        headers = (
            "TIME", "POSITION", "VF-FPS",
            "CPU%", "RSS MiB", "GPU-ms",
            "DEC_DROP", "VO_DROP", "AV-ms"
        )
        divisors = (1, 1, 1, 1, 1048576, 1, 1, 1, 0.001)
        digits = (2, 2, 2, 1, 1, 3, 0, 0, 3)
        try:
            if self.count % 20 == 0:
                print(" ".join(f"{name:>9}" for name in headers), flush=True)
            values = []
            for name, divisor, places in zip(keys, divisors, digits):
                value = row[name]
                values.append("N/A" if value is None else f"{value / divisor:.{places}f}")
            print(" ".join(f"{value:>9}" for value in values), flush=True)
        except (BrokenPipeError, OSError):
            self.enabled = False
            # Prevent Python's final flush from reporting the already handled broken pipe.
            with open(os.devnull, "w", encoding="utf-8") as sink:
                os.dup2(sink.fileno(), sys.stdout.fileno())
        self.count += 1


class Playback:
    def __init__(self, args, session, signals, root):
        self.args = args
        self.session = session
        self.signals = signals
        self.root = root
        self.terminal = Terminal(args.quiet)
        self.child = None
        self.ipc = None
        self.temp = None
        self.started_ns = None
        self.loaded_ns = None
        self.first_restart_ns = None
        self.end_reason = None
        self.end_error = None
        self.cleanup_action = None
        self.disconnected = False
        self.caps = {}
        self.sampler = None
        self.metadata = {}
        self.config = {
            "session_id": session.id, "mode": "headless_diagnostic" if args.headless else "windowed",
            "requested": {"hwdec": args.hwdec, "gpu_api": args.gpu_api,
                          "vo": "null" if args.headless else "gpu-next",
                          "ao": "null" if args.headless else "coreaudio"},
            "monitor_argv": sys.argv, "interval_s": args.interval, "duration_limit_s": args.duration,
            "duration_clock": "monotonic_wall_time_from_first_playback_restart_event_receipt",
            "cpu_normalization": CPU_NORMALIZATION, "terminal_metrics": not args.quiet,
            "player_argv": None, "initial_load_ipc_command": None, "mpv_capabilities": None,
            "mpv_config_enabled": False, "performance_baseline": False,
        }

    def preflight(self):
        session = self.session
        media_path = Path(self.args.video).expanduser().resolve()
        media = {"path": str(media_path), "sha256": None, "bytes": None, "ffprobe": None}
        session.save("media.json", media)
        session.save("configuration.json", self.config)
        require_host()
        env = environment(self.root, self.signals.checkpoint)
        session.save("environment.json", env)
        if not media_path.is_file():
            raise BenchError("file_not_found", f"Local video file not found: {media_path}")
        try:
            media["bytes"] = media_path.stat().st_size
            media["sha256"] = sha256(media_path, self.signals.checkpoint)
            self.metadata = probe_media(self.root / FFPROBE, media_path)
            media["ffprobe"] = self.metadata
        except (BenchError, ValueError, OSError) as exc:
            if isinstance(exc, BenchError) and exc.reason in ("interrupted", "terminated"):
                raise
            media["probe_error"] = str(exc)
            raise BenchError("invalid_media", f"Unable to read a video stream: {exc}") from exc
        finally:
            session.save("media.json", media)
        if env["metadata_errors"].keys() & {"mpv_version", "ffprobe_version", "mpv_sha256", "ffprobe_sha256"}:
            raise BenchError("engine_unavailable", f"Frozen engine metadata could not be read: {env['metadata_errors']}")
        mpv = self.root / MPV
        self.caps = capabilities(mpv)
        self.config["mpv_capabilities"] = self.caps
        session.save("configuration.json", self.config)
        if self.args.gpu_api not in self.caps["gpu_apis"] and not self.args.headless:
            available = ", ".join(self.caps["gpu_apis"]) or "none"
            raise BenchError("unsupported_gpu_api",
                             f"Frozen mpv does not support --gpu-api={self.args.gpu_api} (available: {available}).")
        if self.args.hwdec not in self.caps["hwdec_modes"]:
            raise BenchError("unsupported_hwdec", f"Frozen mpv does not list --hwdec={self.args.hwdec}.")
        self.sampler = ProcessSampler()
        return media_path, mpv

    def on_event(self, message):
        name = message["event"]
        if name == "property-change":
            metric = DROP_BY_ID.get(message.get("id"))
            if metric:
                self.session.counter(metric, message.get("data"))
            return
        now = self.session.event("mpv_ipc_event", mpv=message)
        if name == "playback-restart" and self.first_restart_ns is None:
            self.first_restart_ns = now
            self.session.event("playback_restart_proxy_observed", after_load_s=(now - self.loaded_ns) / 1e9)
        if name == "end-file":
            self.end_reason = message.get("reason") or "unknown"
            self.end_error = message.get("file_error")

    def launch(self, media_path, mpv):
        session = self.session
        self.signals.checkpoint()
        self.temp = tempfile.TemporaryDirectory(prefix="aniscr-", dir="/tmp")
        ipc_path = Path(self.temp.name) / "mpv.sock"
        bindings = Path(self.temp.name) / "input.conf"
        bindings.write_text(f"CLOSE_WIN quit {CLOSE_STATUS}\n", encoding="utf-8")
        self.config["private_input_binding"] = f"CLOSE_WIN quit {CLOSE_STATUS}"
        requested = self.config["requested"]
        argv = [str(mpv), "--no-config", "--no-terminal", "--no-input-terminal",
                "--load-scripts=no", "--load-auto-profiles=no", "--no-ytdl", "--input-default-bindings=yes",
                "--input-vo-keyboard=yes", "--idle=yes", "--keep-open=no",
                f"--input-conf={bindings}", f"--input-ipc-server={ipc_path}",
                f"--log-file={session.path / 'mpv.log'}", f"--hwdec={requested['hwdec']}",
                f"--vo={requested['vo']}", f"--ao={requested['ao']}"]
        if not self.args.headless:
            argv.append(f"--gpu-api={requested['gpu_api']}")
        load = ["loadfile", str(media_path), "replace"]
        self.config.update(player_argv=argv, initial_load_ipc_command=load, ipc_socket=str(ipc_path))
        session.save("configuration.json", self.config)
        self.started_ns = session.event("player_spawn_requested", argv=argv)
        with (session.path / "mpv.stderr.log").open("ab") as stderr:
            self.child = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=stderr, stderr=stderr,
                                          start_new_session=True)
        self.config["mpv_pid"] = self.child.pid
        session.save("configuration.json", self.config)
        self.ipc = IPC(ipc_path, self.child, self.signals.checkpoint, self.on_event)
        session.log(f"Connected to mpv PID {self.child.pid} at {ipc_path}.")
        session.event("ipc_connected", path=str(ipc_path), mpv_pid=self.child.pid)
        observers = {name: ["observe_property", identifier, PROPERTIES[name]]
                     for name, identifier in DROPS.items() if PROPERTIES[name] in self.caps["properties"]}
        if observers:
            replies = self.ipc.request(observers)
            for name, reply in replies.items():
                if reply.get("error") != "success":
                    session.event("property_observe_failed", property=PROPERTIES[name], reply=reply)
        self.loaded_ns = session.event("loadfile_requested", command=load)
        reply = self.ipc.request({"loadfile": load}, timeout=10)["loadfile"]
        if reply.get("error") != "success":
            raise BenchError("playback_error", f"mpv rejected loadfile: {reply.get('error')}")

    def sample(self):
        now = time.monotonic_ns()
        available = set(self.caps["properties"])
        replies = self.ipc.request({name: ["get_property", prop] for name, prop in
                                     {**PROPERTIES, **DETAIL_PROPERTIES}.items()
                                     if prop in available})
        row = dict.fromkeys(FIELDS)
        row.update(sample=self.session.samples + 1, monotonic_ns=now,
                   elapsed_s=(now - self.session.origin) / 1e9)
        for name, reply in replies.items():
            value = reply.get("data")
            if reply.get("error") == "success" and not (isinstance(value, float) and not math.isfinite(value)):
                if name in row:
                    row[name] = value

        def detail(name):
            reply = replies.get(name, {})
            data = reply.get("data")
            if reply.get("error") == "success" and isinstance(data, dict):
                return data
            return {}

        out = detail("_video_out_params")
        target = detail("_video_target_params")
        passes = detail("_vo_passes")

        row["video_output_pixfmt"] = out.get("pixelformat")
        row["hardware_pixfmt"] = out.get("hw-pixelformat")
        row["render_target_pixfmt"] = target.get("pixelformat")
        row["render_target_width_px"] = target.get("w")
        row["render_target_height_px"] = target.get("h")

        if row["av_sync_s"] is not None:
            row["av_sync_abs_s"] = abs(row["av_sync_s"])

        if passes:
            self.session.render_snapshot(row, passes)

            fresh = passes.get("fresh")
            if isinstance(fresh, list) and fresh:
                row["gpu_pass_count"] = len(fresh)

                for source, destination in (
                    ("last", "gpu_pass_last_sum_ms"),
                    ("avg", "gpu_pass_avg_sum_ms")
                ):
                    values = [
                        p.get(source) for p in fresh
                        if isinstance(p, dict)
                    ]

                    if len(values) == len(fresh) and all(
                        isinstance(v, (int, float))
                        and math.isfinite(v) and v >= 0
                        for v in values
                    ):
                        row[destination] = sum(values) / 1_000_000

        if row["gpu_context"] is not None:
            row["gpu_api_actual"] = self.caps["gpu_context_to_api"].get(row["gpu_context"])
        if row["buffering"] is True:
            row["state"] = "buffering"
        elif row["paused"] is True:
            row["state"] = "paused"
        elif row["seeking"] is True:
            row["state"] = "seeking"
        elif row["core_idle"] is False:
            row["state"] = "playing"
        elif row["core_idle"] is True:
            row["state"] = "idle"
        for name in DROPS:
            # Property observation is authoritative for totals. Snapshots remain independent.
            if name not in self.session.counter_previous:
                self.session.counter(name, row[name])
        row.update(self.sampler.sample("mpv", self.child.pid))
        row.update(self.sampler.sample("monitor", os.getpid()))
        self.session.write(row)
        self.terminal.sample(row)

    def run(self):
        media_path, mpv = self.preflight()
        self.launch(media_path, mpv)
        next_sample = None
        interval_ns = seconds_to_ns(self.args.interval)
        duration_ns = seconds_to_ns(self.args.duration) if self.args.duration is not None else None
        startup_deadline = self.loaded_ns + 20_000_000_000
        while True:
            self.signals.checkpoint()
            if self.end_reason is not None:
                if self.end_reason == "eof":
                    return "eof"
                if self.end_reason in ("quit", "stop"):
                    return "player_quit"
                raise BenchError("playback_error", f"mpv ended playback ({self.end_reason}): {self.end_error}")
            now = time.monotonic_ns()
            if self.first_restart_ns is None:
                if now >= startup_deadline:
                    raise BenchError("playback_timeout", "mpv did not start playback within 20 seconds.")
                self.ipc.dispatch(0.10)
                continue
            if next_sample is None:
                next_sample = self.first_restart_ns
            limit = self.first_restart_ns + duration_ns if duration_ns is not None else None
            if limit is not None and now >= limit and self.session.samples:
                return "duration_limit"
            if now >= next_sample:
                self.sample()
                step = (time.monotonic_ns() - next_sample) // interval_ns + 1
                next_sample += step * interval_ns
                continue
            deadline = min(next_sample, limit) if limit is not None else next_sample
            self.ipc.dispatch(min(0.10, (deadline - now) / 1e9))

    def cleanup(self, reason):
        child = self.child
        status = None
        try:
            if child:
                if child.poll() is None:
                    if reason in ("player_quit", "ipc_disconnected"):
                        try:
                            child.wait(timeout=0.35)
                        except subprocess.TimeoutExpired:
                            pass
                    if child.poll() is None and self.ipc and not self.disconnected:
                        try:
                            self.ipc.send({"quit": ["quit"]})
                            self.cleanup_action = "ipc_quit"
                            child.wait(timeout=1.5)
                        except (IPCDisconnected, subprocess.TimeoutExpired):
                            pass
                    if child.poll() is None:
                        child.terminate()
                        self.cleanup_action = "terminate"
                        try:
                            child.wait(timeout=1.0)
                        except subprocess.TimeoutExpired:
                            child.kill()
                            self.cleanup_action = "kill"
                status = child.wait()
        finally:
            if self.ipc:
                self.ipc.close()
                self.session.event("ipc_closed")
            if self.temp:
                self.temp.cleanup()
                self.session.event("ipc_resources_removed")
        return status

    def finish(self, reason, detail):
        status = self.cleanup(reason)
        if self.signals.received is not None:
            reason = "interrupted" if self.signals.received == signal.SIGINT else "terminated"
        elif status == CLOSE_STATUS and reason in ("ipc_disconnected", "player_quit"):
            reason, detail = "window_close", None
        elif reason == "ipc_disconnected" and self.end_reason == "quit" and status == 0:
            reason, detail = "player_quit", None
        elif status not in (None, 0) and reason in COMPLETE_REASONS | {"player_quit"}:
            reason, detail = "player_exit", f"mpv exited with status {status}."
        session = self.session
        if reason in COMPLETE_REASONS:
            requested = self.args.gpu_api
            actual = session.actual
            has_audio = any(stream.get("codec_type") == "audio" for stream in self.metadata.get("streams", []))
            if not session.samples or not actual["vo"]:
                reason, detail = "missing_playback_evidence", "No active mpv video output was sampled."
            elif not self.args.headless and requested != "auto" and actual["gpu_api_actual"] != [requested]:
                reason, detail = "gpu_backend_unverified", f"Requested {requested}, observed {actual['gpu_api_actual']}."
            elif not self.args.headless and has_audio and "coreaudio" not in actual["ao"]:
                reason, detail = "audio_output_unverified", "No active CoreAudio backend was observed."
        if detail:
            session.log(detail)
        session.log(f"Session ended with reason {reason}, mpv status {status}, "
                    f"and {session.samples} metric samples.")
        session.event("session_finished", exit_reason=reason, mpv_returncode=status, detail=detail)
        proxy_s = ((self.first_restart_ns - self.loaded_ns) / 1e9 if self.first_restart_ns is not None else None)
        session.save("summary.json", {
            "session_id": session.id, "started_utc": session.started, "finished_utc": utc_now(),
            "mode": self.config["mode"], "requested": self.config["requested"],
            "complete": reason in COMPLETE_REASONS, "performance_baseline": False,
            "exit_reason": reason, "error": detail, "mpv_returncode": status, "mpv_pid": self.config.get("mpv_pid"),
            "mpv_end_file_reason": self.end_reason, "mpv_end_file_error": self.end_error,
            "cleanup_action": self.cleanup_action, "first_playback_restart_ipc_proxy_s": proxy_s,
            "first_frame_presentation_s": None, "cpu_normalization": CPU_NORMALIZATION,
            **session.summary(),
        })
        return reason, detail


def main(argv=None):
    args = parse_args(argv)
    root = engine_root()
    if args.verify:
        try:
            require_host()
            verification = verify_frozen(root)
            if verification["ok"]:
                verification["mpv_capabilities"] = capabilities(root / MPV)
            print(json.dumps(verification, indent=2))
            return 0 if verification["ok"] else 1
        except (OSError, ValueError, KeyError, BenchError) as exc:
            print(f"Verification failed: {exc}", file=sys.stderr)
            return 1
    signals = Signals()
    previous = {number: signal.signal(number, signals.handle) for number in (signal.SIGINT, signal.SIGTERM)}
    session = None
    try:
        session = Session(args.output_dir)
        playback = Playback(args, session, signals, root)
        try:
            session.save("environment.json", {"session_id": session.id, "metadata_pending": True})
            reason, detail = playback.run(), None
        except IPCDisconnected as exc:
            playback.disconnected = True
            session.event("ipc_disconnected", detail=str(exc))
            reason, detail = "ipc_disconnected", str(exc)
        except BenchError as exc:
            reason, detail = exc.reason, str(exc)
        except (OSError, ValueError) as exc:
            reason, detail = "monitor_error", str(exc)
        finally:
            # Every exception after launch, including unexpected ones, reaps the child.
            if sys.exc_info()[0] is not None and "reason" not in locals():
                playback.cleanup("monitor_error")
        reason, detail = playback.finish(reason, detail)
        print(f"Session {session.id} ({reason})\n{session.path}", file=sys.stderr)
        if detail:
            print(detail, file=sys.stderr)
        if reason == "interrupted":
            return 130
        if reason == "terminated":
            return 143
        return 0 if reason in COMPLETE_REASONS | {"window_close", "player_quit"} else 1
    except OSError as exc:
        print(f"Unable to write or finalize the session: {exc}", file=sys.stderr)
        return 1
    finally:
        if session:
            session.close()
        for number, handler in previous.items():
            signal.signal(number, handler)
