"""Benchmark 2.0 worker. The window controller consumes its JSON status stream."""
import argparse
import json
import os
import platform
import signal
import statistics
import subprocess
import sys
import time
import traceback
from pathlib import Path

from aniscr_bench.engine import BenchError, sha256
from aniscr_bench.ipc import IPCDisconnected
from aniscr_bench.report import DROPS, Session

from evidence import Evidence, sha_index
from platform_mac import Native, ResourceSampler
from player import Player, iina_preferences_sha, inspect_player
from protocol import DURATION_S, INTERVAL_S, MODES, PLAYERS, PROTOCOL_VERSION, STANDARD_MEDIA
from protocol import STEADY_FIRST_SAMPLE, diagnostics, runs
from recovery import adopt, normalize_monitor_fields, slot as receipt_slot

NS = 1_000_000_000
VERSION = "2.0 (1)"
ENGINE_COMMIT = "051150b5922d11802af6ac0f65e57b84ce45690d"
GUI_COMMIT = "b73ad89000911f4d6e2130b249642780e7164e12"
CORE_FIELDS = ("player_cpu_pct", "player_rss_bytes", "player_start_ticks", "position_s", "hwdec_active")


class Stopped(Exception):
    pass


def inspect(argv, timeout=15):
    try:
        child = subprocess.run(argv, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=timeout)
        return {"argv": argv, "exit_code": child.returncode,
                "stdout": child.stdout.strip(), "stderr": child.stderr.strip()}
    except (subprocess.TimeoutExpired, OSError) as error:
        return {"argv": argv, "exit_code": None, "stderr": str(error)}


def empty(value):
    return value in (None, False, "no")


def stats(values, expected=None):
    # Use the frozen definition of nearest-rank P95 and sample counts.
    result = Session.stats(argparse.Namespace(samples=len(values) if expected is None else expected),
                           [v for v in values if type(v) in (int, float)])
    observed = [v for v in values if type(v) in (int, float)]
    return {**result, "min": min(observed) if observed else None}


def display_signature(row):
    native = row["window_server"]
    screen = native.get("display") or {}
    return {
        "display": screen.get("name"), "id": screen.get("id"), "scale": screen.get("scale"),
        "refresh_hz": screen.get("refresh_hz"), "edr_potential": screen.get("potential_edr"),
        "window_size_pt": [native["window"][k] for k in ("w", "h")] if native.get("window") else None,
        "osd_size_px": [row["osd"].get(k) for k in ("w", "h")] if row.get("osd") else None,
        "video_size_px": row["visible_video_px"], "power_source": native.get("power_source"),
        "low_power_mode": native.get("low_power_mode"),
    }


def tier(row, media, run, identity):
    if row["hwdec_active"] not in (None, run["mode"]):
        return "NOT_COMPARABLE", f"Requested {run['mode']}, active decoder {row['hwdec_active']}."
    if (row["path"] != media["absolute_path"] or row["video_codec"] != media["codec"]
            or row["engine"] != identity["engine"]):
        return "INVALID", "IPC media path, codec or engine differs from the verified target."
    if row["hwdec_active"] is None or (run["mode"] == "videotoolbox" and not row["hardware_pixfmt"]):
        return "INVALID", "Active decode mode or hardware pixel format could not be verified."
    if row["vo"] != ("gpu-next" if run["player"] == "Aniscr" else "libmpv"):
        return "INVALID", "Native renderer is inactive."
    if row["speed"] != 1 or row["muted"] is not True or row["volume"] != 100:
        return "INVALID", "Playback speed, volume or mute deviated from the fixed protocol."
    if empty(run.get("sid")) and not empty(row["sid"]):
        return "INVALID", "Subtitles were active in a subtitles-off workload."
    if not empty(run.get("sid")) and row["sid"] != run["sid"]:
        return "INVALID", "Requested diagnostic subtitle track is inactive."
    if row["audio_codec"] and row["ao"] != "coreaudio":
        return "INVALID", "CoreAudio was not observed for an active audio track."
    return "VALID", None


def diagnostics_summary(rows, run):
    selected = rows[-1].get("tracks", []) if rows else []
    return {
        "case": run.get("case"), "selected_tracks_at_end": [t for t in (selected or []) if t.get("selected")],
        "nonempty_subtitle_text_samples": sum(bool(r["sub_text"]) for r in rows),
        "subtitle_timing_samples": sum(r["sub_start"] is not None and r["sub_end"] is not None for r in rows),
        "audio_codecs": sorted({r["audio_codec"] for r in rows if r["audio_codec"]}),
        "visual_validation": "UNAVAILABLE",
    }


def stopping_signals():
    cancelled = False

    def on_signal(_number, _frame):
        nonlocal cancelled
        cancelled = True

    def checkpoint():
        if cancelled:
            raise Stopped("Stopped by the benchmark operator.")

    for name in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(name, on_signal)
    return checkpoint


class Benchmark:
    def __init__(self, args):
        self.args = args
        self.config = args.config
        self.checkpoint = stopping_signals()
        self.native = Native(args.native)
        self.root = args.project
        self.session = Evidence(args.output, args.mode)
        self.sampler = ResourceSampler()
        self.results = []
        self.adopted = {}
        self.retries = []
        self.daily_prefs = iina_preferences_sha(Path.home())
        self.caps = {}
        self.media, self.players, self.environment = {}, {}, {}
        self.protocol = {
            "version": PROTOCOL_VERSION, "benchmark": VERSION, "git_commit": args.commit,
            "gui_commit": GUI_COMMIT, "frozen_engine_commit": ENGINE_COMMIT,
            "duration_s": DURATION_S, "interval_s": INTERVAL_S, "repetitions": 3,
            "steady_first_sample": STEADY_FIRST_SAMPLE, "expected_samples": 4320,
            "standard": runs(), "diagnostics": diagnostics(),
            "audio": "Native CoreAudio, mute in each test process, volume 100, automatic audio track",
            "timing": "Monotonic from first playback-restart IPC, sample immediately, skip missed slots",
            "video": "Native renderers, LG UltraFine main 60 Hz, subtitles off for standard tests, speed 1",
            "source": "BASELINE-001 protocol.md and results.json",
        }
        self.status("started", path=str(self.session.path), mode=args.mode)

    def verify_preference_guard(self):
        actual = iina_preferences_sha(Path.home())
        if actual != self.daily_prefs:
            self.session.event("daily_preferences_guard", original=self.daily_prefs, observed=actual, unchanged=False)
            raise BenchError("preferences_changed", "The IINA daily preferences changed during this run.")

    def status(self, event, **payload):
        message = json.dumps({"kind": event, **payload}, allow_nan=False)
        print(message, flush=True)
        if event == "finished":
            return
        with (self.session.path / "stdout.log").open("a") as out:
            out.write(message + "\n")

    def failure(self, error):
        with (self.session.path / "stderr.log").open("a") as err:
            traceback.print_exception(type(error), error, error.__traceback__, file=err)

    def preflight(self):
        self.session.save("protocol.json", self.protocol)
        self.session.command("benchmark", [sys.executable, *sys.argv])
        self.environment = {
            "platform": platform.platform(), "arch": platform.machine(),
            "soc": inspect(["/usr/sbin/sysctl", "-n", "machdep.cpu.brand_string"])["stdout"],
            "memory_bytes": int(inspect(["/usr/sbin/sysctl", "-n", "hw.memsize"])["stdout"]),
            "macos": inspect(["/usr/bin/sw_vers"]),
            "power": inspect(["/usr/bin/pmset", "-g", "batt"]),
            "audio": inspect(["/usr/sbin/system_profiler", "SPAudioDataType"]),
            "native": self.native.window(), "load_average": os.getloadavg(),
            "worker_pid": os.getpid(), "app_pid": self.args.app_pid,
            "python": sys.version,
        }
        self.session.save("environment.json", self.environment)
        self.status("stage", text="Verifying player signatures and BASELINE-001 SHA-256")
        for name, spec in json.loads((self.config / "players.json").read_text()).items():
            try:
                self.players[name] = inspect_player(name, spec, self.root, self.checkpoint)
            except (OSError, ValueError, KeyError) as error:
                self.players[name] = {**spec, "status": "UNAVAILABLE", "reason": str(error)}
        self.session.save("player.json", self.players)
        only = self.args.mode in PLAYERS
        selected = [self.args.mode] if only else PLAYERS
        for name in selected:
            if self.players[name]["status"] != "VERIFIED":
                raise BenchError("player_preflight", f"{name} identity: {self.players[name]}")
        for id_, spec in json.loads((self.config / "media.json").read_text()).items():
            if self.args.mode in (*PLAYERS, "live") and id_ != "M01":
                continue
            path = self.args.media_root / spec["path"]
            try:
                resolved = path.resolve(strict=True)
                actual_hash = sha256(resolved, self.checkpoint)
                actual_bytes = resolved.stat().st_size
                state = "VERIFIED" if (actual_hash, actual_bytes) == (spec["sha256"], spec["bytes"]) else "INVALID"
                self.media[id_] = {**spec, "absolute_path": str(resolved), "actual_sha256": actual_hash,
                                   "actual_bytes": actual_bytes, "status": state}
            except OSError as error:
                self.media[id_] = {**spec, "absolute_path": str(path), "status": "UNAVAILABLE", "reason": str(error)}
        self.session.save("media.json", self.media)
        power = inspect(["/usr/bin/powermetrics", "--samplers", "cpu_power,gpu_power", "-i", "1000", "-n", "1"], 5)
        self.caps = {
            "physical_footprint": {"status": "AVAILABLE", "source": "proc_pid_rusage V0",
                                   "self_probe": self.sampler.sample("worker", os.getpid())},
            "system_power": {"status": "UNAVAILABLE", "probe": power,
                             "reason": "Privileged continuous sampler not provisioned."},
            "process_gpu": {"status": "UNAVAILABLE", "reason": "No validated continuous per-PID GPU counter."},
            "process_energy": {"status": "UNAVAILABLE", "reason": "No validated per-PID physical power measurement."},
            "actual_presentation": {"status": "UNAVAILABLE", "reason": "No verified presentation timestamps."},
            "numeric_temperature_frequency": {"status": "UNAVAILABLE", "reason": "Privileged counters unavailable."},
            "render_passes": {"status": "NOT_COMPARABLE", "reason": "Vulkan and OpenGL pass scopes differ."},
            "app_startup": {"status": "NOT_COMPARABLE", "reason": "IINA CLI begins opening media as part of startup."},
            "startup_proxy": {"status": "NOT_COMPARABLE", "reason": "No explicit loadfile-to-restart interval for IINA CLI."},
            "players": {},
        }
        self.session.save("capabilities.json", self.caps)
        active = inspect(["/bin/ps", "-ax", "-o", "pid=", "-o", "comm="])
        if active["exit_code"] != 0:
            raise BenchError("process_preflight", active.get("stderr") or "Process scan failed.")
        for line in active["stdout"].splitlines():
            parts = line.strip().split(maxsplit=1)
            if len(parts) == 2 and parts[1].endswith(("/Contents/MacOS/Aniscr", "/Contents/MacOS/IINA")):
                raise BenchError("player_already_running", f"Close the existing player before an isolated run. {line.strip()}")
        missing = [k for k, v in self.media.items() if v["status"] != "VERIFIED"]
        if missing and self.args.mode != "standard":
            raise BenchError("media_preflight", f"Original SHA-256 verification failed for {', '.join(missing)}.")
        if self.args.mode in ("standard", "qualification"):
            display = self.environment["native"]["main_display"]
            if (self.environment["arch"] != "arm64" or self.environment["soc"] != "Apple M5 Max"
                    or self.environment["memory_bytes"] != 48 * 1024 ** 3
                    or display.get("name") != "LG UltraFine" or abs(display.get("refresh_hz", 0) - 60) > 0.15):
                raise BenchError("host_preflight", "Formal measurements require M5 Max / 48 GiB and LG UltraFine at 60 Hz.")

    def rectangle(self, name, live=False, media=None):
        screen = self.environment["native"]["main_display"]["frame"]
        w = 960 if not live else min(1160, (screen["w"] - 90) // 2)
        # Original M03 is 1920×1076. Give both renderers the same drawable.
        h = 538 if not live and media == "M03" else round(w * 9 / 16)
        cx = (screen["w"] - w) / 2
        if live:
            cx = (screen["w"] / 2 - w - 12) if name == "Aniscr" else (screen["w"] / 2 + 12)
        return [screen["x"] + cx, screen["y"] + 90, w, h]

    def prepare_window(self):
        if self.args.app_pid:
            # This action precedes spawn and the original playback-restart clock.
            self.status("prepare_window")
            time.sleep(0.15)

    def new_player(self, run, evidence, live=False):
        identity, media = self.players[run["player"]], self.media[run["media"]]
        return Player(identity, media, run, evidence, self.native, self.checkpoint,
                      self.rectangle(run["player"], live, run["media"]),
                      self.environment["native"]["main_display"]["scale"])

    def annotate(self, row, run, number, clock_slot):
        row.update(sample=number, slot=clock_slot, kind=run["type"], media_id=run["media"],
                   player=run["player"], requested_decode=run["mode"])
        row.update(self.sampler.sample("worker", os.getpid()))
        if self.args.app_pid:
            row.update(self.sampler.sample("app", self.args.app_pid))
        return normalize_monitor_fields(row)

    def archive_round(self, run, order, seconds=None, skipped=None, profile=None):
        formal = run["type"] == "standard"
        folder = {"standard": "rounds", "diagnostic": "diagnostics",
                  "qualification": "qualification", "profile": "profiles"}[run["type"]]
        evidence = Evidence(self.session.path / folder, run["type"], f"{order:03d}-")
        media, identity = self.media[run["media"]], self.players[run["player"]]
        evidence.save("media.json", media)
        evidence.save("player.json", identity)
        evidence.save("environment.json", self.environment)
        evidence.save("protocol.json", {"version": PROTOCOL_VERSION, "benchmark": VERSION,
                                        "git_commit": self.args.commit, **run})
        evidence.save("capabilities.json", self.caps["players"].get(run["player"], {}))
        report = {"run": run, "run_id": evidence.id, "path": str(evidence.path.relative_to(self.session.path)),
                  "status": "INVALID", "reason": None, "sample_count": 0, "slots": [], "metrics": {}}
        rows = []
        player = None
        records = []
        try:
            self.checkpoint()
            self.verify_preference_guard()
            if skipped or media["status"] != "VERIFIED":
                report.update(status=skipped[0] if skipped else "BLOCKED",
                              reason=skipped[1] if skipped else "Original media identity failed preflight.")
                return report
            self.prepare_window()
            player = self.new_player(run, evidence)
            player.launch()
            if profile:
                records = self.launch_profile(player, evidence, profile)
            duration = seconds if seconds is not None else run["duration"]
            limit = player.restart_ns + duration * NS
            slot = 0
            properties_checked = False
            start_ticks = None
            while slot < duration:
                next_ns = player.restart_ns + slot * NS
                player.drain(next_ns)
                if player.exit_event is not None:
                    raise BenchError("premature_end", str(player.exit_event))
                if time.monotonic_ns() >= limit:
                    break
                self.checkpoint()
                for when, track in run.get("switches", ()):
                    if slot == when:
                        player.set("aid", track)
                row = self.annotate(player.collect(), run, len(rows) + 1, slot)
                rows.append(row)
                evidence.sample(row)
                if formal:
                    self.session.sample(row)
                if self.args.live_status and run["type"] != "profile":
                    self.status("sample", row=preview(row, identity))
                if start_ticks is None:
                    start_ticks = row["player_start_ticks"]
                if row["player_start_ticks"] != start_ticks:
                    raise BenchError("player_identity_changed", "Darwin process generation changed.")
                if player.exit_event:
                    raise BenchError("premature_end", str(player.exit_event))
                window = row["window_server"]
                if (slot >= STEADY_FIRST_SAMPLE - 1 and
                        ((window.get("display") or {}).get("name") != "LG UltraFine" or
                         window.get("window_fraction_on_display", 0) < 0.999)):
                    raise BenchError("window_display", "Player was not fully on the LG UltraFine 60 Hz display.")
                if not properties_checked and row["position_s"] is not None:
                    report["ipc_properties_present"] = [k for k, v in row.items() if v is not None]
                    properties_checked = True
                step = (time.monotonic_ns() - player.restart_ns) // NS + 1
                slot = max(slot + 1, step)
            player.drain(limit)
            if player.exit_event is not None:
                raise BenchError("premature_end", str(player.exit_event))
            try:
                report["stop_resources"] = player.stop_and_sample()
            except (BenchError, OSError, IPCDisconnected) as error:
                report["stop_resources"] = None
                evidence.event("stop_resources_unavailable", reason=str(error))
            report.update(self.validate(rows, run, media, identity, duration))
            report["application_ipc_ready_s"] = (player.ipc_ready_ns - player.spawn_ns) / NS
            report["launch_to_playback_restart_s"] = (player.restart_ns - player.spawn_ns) / NS
            report["startup_proxy_s"] = ((player.restart_ns - player.loaded_ns) / NS
                                         if run["player"] == "Aniscr" else None)
            report["player_pid"] = player.process.pid
        except Stopped as error:
            report.update(status="ABORTED", reason=str(error))
            raise
        except Exception as error:
            report.update(status="INVALID", reason=f"{getattr(error, 'reason', type(error).__name__)}: {error}")
            with (evidence.path / "stderr.log").open("a") as log:
                traceback.print_exception(type(error), error, error.__traceback__, file=log)
        finally:
            try:
                self.finish_profiles(records, report)
                if player:
                    player.close()
            except Exception as error:
                report.update(status="INVALID", reason=f"Cleanup failed: {error}")
                self.failure(error)
            report.update(sample_count=len(rows), slots=[r["slot"] for r in rows])
            evidence.finish(report)
            self.results.append(report)
        self.verify_preference_guard()
        return report

    def validate(self, rows, run, media, identity, duration):
        if not rows:
            return {"status": "INVALID", "reason": "No samples were collected."}
        steady = [r for r in rows if r["slot"] >= STEADY_FIRST_SAMPLE - 1] if duration == DURATION_S else rows[-2:]
        if not steady:
            return {"status": "INVALID", "reason": "No steady samples were collected."}
        last = steady[-1]
        statuses = [tier(r, media, run, identity) for r in steady]
        local = next((status for status in statuses if status[0] != "VALID"), ("VALID", None))
        display = display_signature(last)
        progress = last["position_s"] - rows[0]["position_s"] if all(
            r["position_s"] is not None for r in (last, rows[0])
        ) else None
        field_set = ("player_cpu_pct", "player_cpu_time_s", "player_user_time_s", "player_system_time_s",
                     "player_rss_bytes", "player_footprint_bytes", "player_idle_wakeups",
                     "player_interrupt_wakeups", "worker_cpu_pct", "worker_rss_bytes",
                     "worker_footprint_bytes", "app_cpu_pct", "app_rss_bytes", "app_footprint_bytes",
                     "render_time_ms", "av_sync_abs_ms", "position_s", "decoder_drops", "vo_drops")
        def summarize(segment):
            return {key: stats([r.get(key) for r in segment]) for key in field_set}

        observed = {
            "hwdec": sorted({str(r["hwdec_active"]) for r in steady}),
            "hardware_pixfmt": last["hardware_pixfmt"], "hwdec_interop": last["hwdec_interop"],
            "vo": last["vo"], "gpu_context": last["gpu_context"], "engine": last["engine"],
            "render_target": last["render_target"], "nominal_fps": last["nominal_fps"],
            "source_params": last["_source_params"], "actual_output_color": (
                {k: last["render_target"].get(k) for k in ("gamma", "primaries", "max-luma")}
                if last["render_target"] else None
            ),
            "tone_mapping_option": last["tone_mapping"], "display": display, "audio": last["audio"],
            "audio_codec": last["audio_codec"], "aid": last["aid"], "sid": last["sid"],
            "thermal_states": sorted({r["window_server"]["thermal_state"] for r in steady}),
            "system_load_average_1m": stats([r["load_average"][0] for r in steady]),
        }
        if run["type"] == "diagnostic":
            observed.update(diagnostics_summary(rows, run))
        stalled = []
        active_stall = False
        stalled_seconds = 0.0
        for first, second in zip(rows, rows[1:]):
            elapsed = second["elapsed_s"] - first["elapsed_s"]
            if first["position_s"] is None or second["position_s"] is None or elapsed > 1.5:
                active_stall = False
                continue
            if second["position_s"] - first["position_s"] < elapsed * 0.25:
                if not active_stall:
                    stalled.append(first["elapsed_s"])
                stalled_seconds += elapsed
                active_stall = True
            else:
                active_stall = False
        expected = duration
        issues = []
        if len(rows) != expected:
            issues.append(f"Expected {expected} one-second slots, collected {len(rows)}.")
        if progress is None or abs(progress - (last["elapsed_s"] - rows[0]["elapsed_s"])) > 0.9:
            issues.append(f"Playback progress {progress} did not track monotonic elapsed time.")
        core = [f for f in CORE_FIELDS if any(r.get(f) is None for r in steady)]
        if duration == DURATION_S and core:
            issues.append(f"Missing core fields in steady samples: {', '.join(core)}.")
        if any(r["state"] != "playing" for r in steady):
            issues.append("A steady-state sample was not playing.")
        if (display["display"] != "LG UltraFine" or display["refresh_hz"] is None
                or abs(display["refresh_hz"] - 60) > 0.15
                or any(r["window_server"].get("window_fraction_on_display", 0) < 0.999 for r in steady)):
            issues.append("Player was not fully on the LG UltraFine 60 Hz display.")
        if not display["video_size_px"] or any(display_signature(r) != display for r in steady):
            issues.append("Display, video geometry or power state changed during the steady section.")
        if run["type"] != "diagnostic":
            expected_h = 1076 if run["media"] == "M03" else 1080
            if display["osd_size_px"] != [1920, expected_h]:
                issues.append(f"Expected a 1920×{expected_h} drawable. Observed {display['osd_size_px']}.")
        if duration == DURATION_S and any(r["window_server"]["thermal_state"] >= 2 for r in steady):
            issues.append("System thermal state reached serious or critical.")
        if any(not r["player_start_ticks"] for r in steady):
            issues.append("Process identity counters were unavailable.")
        if run["type"] == "diagnostic" and run.get("aid") and observed["audio_codec"] != "truehd":
            issues.append("TrueHD track was not active at the end of the diagnostic.")
        status, reason = local
        if issues and status != "NOT_COMPARABLE":
            status, reason = "INVALID", "; ".join(([reason] if reason else []) + issues)
        return {"status": status, "reason": reason, "metrics": summarize(steady),
                "all_sample_metrics": summarize(rows), "observed": observed, "progress_s": progress,
                "last_position_s": last["position_s"],
                "sampled_stall_count": len(stalled), "sampled_stall_s": stalled_seconds,
                "sampled_stall_start_offsets_s": stalled,
                "drops": {k: last[k] for k in DROPS},
                "memory_growth_bytes": (last["player_rss_bytes"] - steady[0]["player_rss_bytes"]
                                        if all(r["player_rss_bytes"] is not None for r in (last, steady[0])) else None)}

    def qualify(self):
        tested = {}
        for index, (media, mode, player) in enumerate(
            (m, d, p) for m in STANDARD_MEDIA for d in MODES for p in PLAYERS
        ):
            self.checkpoint()
            self.status("stage", text=f"Checking {player} · {media} · {mode} ({index + 1}/24)")
            run = {"type": "qualification", "player": player, "media": media, "mode": mode,
                   "repetition": 0, "duration": 4}
            result = self.archive_round(run, index + 1, seconds=4)
            tested[(player, media, mode)] = result
            profiles = self.caps["players"].setdefault(player, {})
            profiles[f"{media}/{mode}"] = {key: result.get(key) for key in
                                           ("status", "reason", "observed", "ipc_properties_present", "path")}
            self.session.save("capabilities.json", self.caps)
        return tested

    def matrix(self, qualification):
        valid = failed = 0
        invalid_display = []
        for index, run in enumerate(runs(), start=1):
            self.checkpoint()
            self.status("round", **run, index=index, total=len(runs()), valid=valid, failed=failed)
            key = (run["player"], run["media"], run["mode"])
            check = qualification[key]
            skipped = None
            if check["status"] in ("NOT_COMPARABLE", "BLOCKED"):
                skipped = (check["status"], check["reason"] + f" See {check['path']}.")
            key = receipt_slot({"run": run})
            result = self.adopted.get(key)
            if result is None:
                result = self.archive_round(run, index, skipped=skipped)
            if result["status"] == "INVALID" and "LG UltraFine" in (result.get("reason") or ""):
                invalid_display.append((index, result))
            valid += result["status"] == "VALID"
            failed += result["status"] != "VALID"
            self.status("round_finished", index=index, total=len(runs()), valid=valid, failed=failed,
                        status=result["status"], reason=result["reason"])
        for index, earlier in invalid_display:
            self.checkpoint()
            run = earlier["run"]
            self.status("stage", text=f"Rechecking display · {run['player']} · {run['media']} · repeat {run['repetition']}")
            retried = self.archive_round(run, index)
            self.results.remove(earlier)
            self.retries.append({"earlier": earlier, "replacement": retried["run_id"]})
            self.session.save("retries.json", self.retries)
        if invalid_display:
            # Rebuild the aggregate sample files from the effective slot records.
            # Failed attempts keep their unmodified per-round files.
            self.rebuild_standard_samples()

    def rebuild_standard_samples(self):
        self.session.raw.seek(0)
        self.session.raw.truncate()
        self.session.tabular.seek(0)
        self.session.tabular.truncate()
        self.session.csv = None
        for record in self.results:
            if record["run"]["type"] == "standard":
                path = self.session.path / record["path"] / "samples.jsonl"
                for line in path.read_text().splitlines():
                    self.session.sample(normalize_monitor_fields(json.loads(line)))

    def specialties(self):
        for index, run in enumerate(diagnostics(), start=1):
            self.checkpoint()
            if receipt_slot({"run": run}) not in self.adopted:
                self.status("stage", text=f"Specialty · {run['case']} · {run['player']} ({index}/{len(diagnostics())})")
                self.archive_round(run, index)

    def live(self):
        entries = []
        name = self.args.mode
        players = PLAYERS if name == "live" else [name]
        try:
            for player_name in players:
                run = {"type": "live", "player": player_name, "media": "M01", "mode": "videotoolbox"}
                evidence = Evidence(self.session.path / "live", run["type"], player_name + "-")
                player = self.new_player(run, evidence, live=name == "live")
                entries.append((player, evidence))
                evidence.save("media.json", player.media)
                evidence.save("player.json", player.identity)
                evidence.save("protocol.json", {"version": PROTOCOL_VERSION, **run})
                evidence.save("environment.json", self.environment)
                evidence.save("capabilities.json", self.caps)
                player.launch()
                player.arrange()
            while True:
                self.checkpoint()
                if any(p.exit_event for p, _ in entries):
                    return "OBSERVATION_COMPLETE"
                next_tick = time.monotonic_ns() + NS
                for player, evidence in entries:
                    row = self.annotate(player.collect(), player.run, len(evidence.commands), 0)
                    evidence.sample(row)
                    self.status("sample", row=preview(row, player.identity))
                self.drain_live(entries, next_tick)
        finally:
            for player, evidence in entries:
                try:
                    player.close()
                finally:
                    evidence.finish({"status": "OBSERVATION_ENDED", "run": player.run})

    def drain_live(self, entries, next_tick):
        while time.monotonic_ns() < next_tick:
            self.checkpoint()
            for player, _ in entries:
                player.ipc.dispatch(0.04)

    def launch_profile(self, player, evidence, category):
        pid = str(player.process.pid)
        if category == "Memory":
            argv = ["/usr/bin/vmmap", "-summary", pid]
            target = None
        else:
            target = evidence.path / "sample.txt"
            argv = ["/usr/bin/sample", pid, "4", "2", "-file", str(target)]
        evidence.command("profile", argv)
        out = (evidence.path / "profile.log").open("w")
        try:
            process = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT)
        finally:
            out.close()
        return [(process, target or evidence.path / "profile.log")]

    def finish_profiles(self, records, report):
        for process, target in records:
            try:
                code = process.wait(timeout=2)
            except subprocess.TimeoutExpired:
                process.terminate()
                code = process.wait(timeout=2)
            report["profile_evidence"] = {"file": target.name, "exit_code": code,
                                          "captured": code == 0 and target.exists() and target.stat().st_size > 0}

    def execute(self):
        from reports import generate
        inhibitor = None
        result = "BLOCKED"
        reason = None
        try:
            self.preflight()
            inhibitor = subprocess.Popen(["/usr/bin/caffeinate", "-di", "-w", str(os.getpid())])
            self.session.event("sleep_inhibitor", pid=inhibitor.pid)
            if self.args.mode in ("standard", "qualification"):
                qualification = self.qualify()
                if self.args.mode == "standard":
                    if self.args.retry_from:
                        self.adopted = adopt(self, self.args.retry_from)
                    self.matrix(qualification)
                    from reports import gap_analysis
                    self.profile_gaps(gap_analysis(self.results))
                    self.specialties()
                    self.verify_preference_guard()
                    result = "COMPLETE"
                else:
                    result = "QUALIFICATION_COMPLETE"
            else:
                result = self.live()
        except Stopped as error:
            result, reason = "ABORTED", str(error)
        except Exception as error:
            result, reason = "BLOCKED", str(error)
            self.failure(error)
        finally:
            if inhibitor is not None:
                inhibitor.terminate()
                inhibitor.wait(timeout=4)
        self.session.save("environment.json", self.environment)
        self.session.save("player.json", self.players)
        self.session.save("media.json", self.media)
        self.session.save("protocol.json", self.protocol)
        self.session.save("capabilities.json", self.caps)
        if self.args.mode in ("standard", "qualification"):
            summary = generate(self.session.path, self.session.id, result, reason, self.results,
                               self.media, self.players, self.caps, self.protocol, self.environment)
        else:
            summary = {"status": result, "reason": reason}
        self.session.finish(summary)
        sha_index(self.session.path)
        self.status("finished", status=summary["status"], reason=reason, summary=summary,
                    path=str(self.session.path), report=self.args.mode in ("standard", "qualification"))
        return 0 if summary["status"] not in ("BLOCKED", "ABORTED") else 1

    def profile_gaps(self, gaps):
        categories = set()
        index = 0
        for gap in gaps:
            category = gap["category"]
            if (gap["classification"] != "ANISCR_DISADVANTAGE"
                    or category not in ("CPU", "Memory") or category in categories):
                continue
            categories.add(category)
            self.status("stage", text=f"Profiling {category} · {gap['media']} · {gap['mode']}")
            for player in PLAYERS:
                index += 1
                run = {"type": "profile", "case": category, "player": player, "media": gap["media"],
                       "mode": gap["mode"], "duration": 8, "repetition": 0}
                self.archive_round(run, index, seconds=8, profile=category)


def preview(row, identity):
    return {**{k: row.get(k) for k in ("player", "media_id", "video_codec", "width_px", "height_px",
            "hwdec_active", "hardware_pixfmt", "player_cpu_pct", "player_rss_bytes",
            "player_footprint_bytes", "render_time_ms", "decoder_drops", "vo_drops", "av_sync_s",
            "position_s", "pid", "state")}, "version": identity["version"], "renderer": identity["renderer"],
            "window": row["window_server"].get("window"), "window_number": row["window_server"].get("number")}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=("standard", "qualification", "live", *PLAYERS))
    parser.add_argument("--config", type=Path, required=True)
    parser.add_argument("--native", type=Path, required=True)
    parser.add_argument("--project", type=Path, required=True)
    parser.add_argument("--media-root", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--app-pid", type=int)
    parser.add_argument("--commit", required=True)
    parser.add_argument("--live-status", action="store_true")
    parser.add_argument("--retry-from", type=Path)
    args = parser.parse_args()
    if args.retry_from and args.mode != "standard":
        parser.error("--retry-from requires the standard matrix")
    return Benchmark(args).execute()


if __name__ == "__main__":
    sys.exit(main())
