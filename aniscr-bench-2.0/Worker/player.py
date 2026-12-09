"""Own only the exact GUI process launched for a benchmark round."""
import hashlib
import json
import math
import os
import plistlib
import socket
import subprocess
import tempfile
import time
from pathlib import Path

from aniscr_bench.engine import BenchError, sha256
from aniscr_bench.ipc import IPC, IPCDisconnected
from aniscr_bench.report import DETAIL_PROPERTIES, DROPS, PROPERTIES

from platform_mac import ResourceSampler

EXTRA_PROPERTIES = {
    "path": "path", "engine": "mpv-version", "speed": "speed", "aid": "aid", "sid": "sid",
    "muted": "mute", "volume": "volume", "audio_codec": "audio-codec-name", "audio": "audio-out-params",
    "tracks": "track-list", "refresh_names": "display-names", "hidpi": "display-hidpi-scale",
    "osd": "osd-dimensions", "sub_text": "sub-text", "sub_start": "sub-start", "sub_end": "sub-end",
    "_source_params": "video-params", "color_hint": "target-colorspace-hint",
    "tone_mapping": "options/tone-mapping", "hdr_peak_compute": "options/hdr-compute-peak",
}
FIXED_OPTIONS = {
    "mute": "yes", "volume": "100", "speed": "1", "ao": "coreaudio",
    "audio-spdif": "", "sid": "no", "aid": "auto", "sub-auto": "no",
    "audio-file-auto": "no", "resume-playback": "no", "save-position-on-quit": "no",
}
def iina_protected_paths(home):
    return (
        home / "Library/Preferences",
        home / "Library/Application Support/com.colliderli.iina",
        home / "Library/Saved Application State/com.colliderli.iina.savedState",
        home / "Library/Caches/com.colliderli.iina",
        home / "Library/WebKit/com.colliderli.iina",
        home / ".config/mpv",
    )


def iina_sandbox(home):
    restrictions = " ".join(f"(subpath {json.dumps(str(p))})" for p in iina_protected_paths(home))
    preferences = json.dumps(str(iina_protected_paths(home)[0] / "com.colliderli.iina.plist"))
    return (f"(version 1) (allow default) (deny file-write* {restrictions}) "
            f"(deny file-read-data (literal {preferences})) "
            '(deny mach-lookup (global-name "com.apple.cfprefsd.agent" "com.apple.cfprefsd.daemon" '
            '"com.apple.cfprefsd.daemon.system" "com.apple.system.opendirectoryd.libinfo") '
            '(local-name "com.apple.cfprefsd.agent")) '
            '(deny ipc-posix-shm* (ipc-posix-name-prefix "apple.cfprefs.") '
            '(ipc-posix-name-prefix "apple.shm.cfprefsd."))')


def iina_preferences_sha(home):
    preferences = iina_protected_paths(home)[0] / "com.colliderli.iina.plist"
    try:
        with preferences.open("rb") as stream:
            values = plistlib.load(stream)
    except FileNotFoundError:
        return None
    # cfprefsd can rewrite a binary plist with a different object order. The
    # identity that protects the user's settings is the canonical key/value set.
    canonical = plistlib.dumps(values, fmt=plistlib.FMT_BINARY, sort_keys=True)
    return hashlib.sha256(canonical).hexdigest()


IINA_PROFILE = {
    "recordPlaybackHistory": False, "resumeLastPosition": False, "enableThumbnailPreview": False,
    "iinaEnablePluginSystem": False, "SUEnableAutomaticChecks": False, "SUAutomaticallyUpdate": False,
    "pauseWhenOpen": False, "pauseWhenInactive": False, "pauseWhenMinimized": False,
    "alwaysFloatOnTop": False, "autoAddMatchedFiles": False, "openMediaInNewWindow": False,
}


def inspect_player(name, specification, root, checkpoint):
    record = {"name": name, **specification}
    bundle = root / record["path"]
    with (bundle / "Contents/Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    executable = (bundle / "Contents/MacOS" / info["CFBundleExecutable"]).resolve(strict=True)
    observed = {
        "bundle_id": info["CFBundleIdentifier"], "version": info["CFBundleShortVersionString"],
        "build": info["CFBundleVersion"], "sha256": sha256(executable, checkpoint),
    }
    if name == "IINA":
        observed["libmpv_sha256"] = sha256(bundle / "Contents/Frameworks/libmpv.2.dylib", checkpoint)
    record.update(absolute_bundle=str(bundle.resolve()), executable=str(executable),
                  observed=observed, mismatches=[k for k, v in observed.items() if record[k] != v])
    for key, command in (
        ("architecture", ["/usr/bin/lipo", "-archs", str(executable)]),
        ("signature", ["/usr/bin/codesign", "--verify", "--strict", str(bundle)]),
    ):
        result = subprocess.run(command, capture_output=True, text=True, timeout=20)
        record[key] = {"status": result.returncode, "output": (result.stdout + result.stderr).strip()}
    if record["architecture"]["status"] != 0 or "arm64" not in record["architecture"]["output"].split():
        record["mismatches"].append("architecture")
    if record["signature"]["status"] != 0:
        record["mismatches"].append("signature")
    record["status"] = "VERIFIED" if not record["mismatches"] else "INVALID"
    return record


def options_for(run):
    return {
        **FIXED_OPTIONS, "hwdec": run["mode"], "start": str(run.get("start", 0)),
        "aid": str(run.get("aid") or "auto"), "sid": str(run.get("sid") or "no"),
    }


class PlayerIPC(IPC):
    def receive(self, timeout):
        # Python 3.9's socket.timeout is an OSError, while newer Python aliases it to TimeoutError.
        try:
            return super().receive(timeout)
        except IPCDisconnected as error:
            if isinstance(error.__cause__, socket.timeout):
                return None
            raise


class Player:
    def __init__(self, identity, media, run, evidence, native, checkpoint, rectangle, display_scale):
        self.identity, self.media, self.run = identity, media, run
        self.evidence, self.native, self.checkpoint = evidence, native, checkpoint
        self.rectangle, self.scale = rectangle, display_scale
        self.ipc = self.process = self.temp = None
        self.sampler = ResourceSampler()
        self.loaded_ns = self.restart_ns = self.exit_event = None
        self.start_file = False
        self.daily_home = Path.home()
        self.daily_prefs = None
        self.options = options_for(run)

    def event(self, event):
        at = self.evidence.event("mpv_ipc", mpv=event)
        if event["event"] == "start-file":
            self.start_file = True
        if event["event"] == "playback-restart" and self.restart_ns is None and self.loaded_ns is not None:
            self.restart_ns = at
        if event["event"] == "end-file":
            self.exit_event = event

    def commands(self, commands, timeout=3, required=True):
        self.evidence.command("ipc", commands)
        replies = self.ipc.request(commands, timeout)
        if required:
            failures = {k: v["error"] for k, v in replies.items() if v.get("error") != "success"}
            if failures:
                raise BenchError("ipc_command_failed", str(failures))
        return replies

    def set(self, name, value):
        return self.commands({name: ["set_property", name, value]})

    def launch(self):
        self.checkpoint()
        self.temp = tempfile.TemporaryDirectory(prefix="ab2-", dir="/tmp")
        temp = Path(self.temp.name)
        endpoint = temp / "mpv"
        executable = self.identity["executable"]
        x, y, w, h = self.rectangle
        env = dict(os.environ)
        if self.identity["name"] == "Aniscr":
            argv = [executable, "--benchmark-socket", str(endpoint)]
        else:
            home = temp / "home"
            preferences = home / "Library/Preferences"
            preferences.mkdir(parents=True)
            display = self.native.window()["main_display"]["frame"]
            left = x - display["x"]
            bottom = display["h"] - (y - display["y"]) - h
            geometry = f"{int(w)}x{int(h)}+{int(left)}+{int(bottom)}"
            profile = {**IINA_PROFILE, "initialWindowSizePosition": geometry,
                       "MainWindowLastPosition": f"{{{{{int(x)}, {int(bottom)}}}, {{{int(w)}, {int(h)}}}}}"}
            with (preferences / "com.colliderli.iina.plist").open("wb") as stream:
                plistlib.dump(profile, stream)
            support = home / "Library/Application Support/com.colliderli.iina"
            support.mkdir(parents=True)
            for flag in (".firstLaunchAfter1.4.4", ".installedDefaultPlugins"):
                (support / flag).touch()
            env.update(HOME=str(home), CFFIXED_USER_HOME=str(home), XDG_CONFIG_HOME=str(home / ".config"),
                       MPV_HOME=str(home / ".config/mpv"), __CFPREFERENCES_AVOID_DAEMON="1")
            args = {**self.options, "input-ipc-server": str(endpoint), "config": "no",
                    "geometry": geometry, "ytdl": "no", "load-scripts": "no"}
            if self.run["type"] == "live":
                args["keep-open"] = "yes"
            # NSArgumentDomain applies these ephemeral keys even when CFPreferences uses the account daemon.
            preference_argv = []
            for key, value in profile.items():
                preference_argv.extend(("-" + key, ("YES" if value else "NO") if isinstance(value, bool) else value))
            argv = ["/usr/bin/sandbox-exec", "-p", iina_sandbox(self.daily_home), executable,
                    *preference_argv, *(f"--mpv-{key}={value}" for key, value in args.items()),
                    self.media["absolute_path"]]
            self.daily_prefs = iina_preferences_sha(self.daily_home)
            self.evidence.command("isolated_iina_profile", {"directory": str(home), "preferences": profile,
                                                           "daily_preferences_sha256_before": self.daily_prefs})
        self.evidence.command("spawn", argv)
        self.spawn_ns = time.monotonic_ns()
        if self.identity["name"] == "IINA":
            self.loaded_ns = self.spawn_ns
        with self.evidence.open_logs() as (stdout, stderr):
            self.process = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=stdout, stderr=stderr,
                                            env=env, start_new_session=True)
        self.evidence.event("player_spawned", pid=self.process.pid, executable=executable)
        identity_deadline = time.monotonic() + 3
        while self.sampler.executable(self.process.pid) != Path(executable):
            self.checkpoint()
            if self.process.poll() is not None or time.monotonic() >= identity_deadline:
                raise BenchError("player_identity", "The process executable does not match the verified application.")
            time.sleep(0.015)
        self.ipc = PlayerIPC(endpoint, self.process, self.checkpoint, self.event)
        self.evidence.event("ipc_connected", pid=self.process.pid)
        self.ipc_ready_ns = time.monotonic_ns()
        self.commands({k: ["observe_property", i, PROPERTIES[k]] for k, i in DROPS.items()}, required=False)
        if self.identity["name"] == "Aniscr":
            self.configure_aniscr_window()
            properties = {key: ["set_property", "options/" + key, value] for key, value in self.options.items()}
            self.commands(properties)
            self.loaded_ns = time.monotonic_ns()
            self.commands({"loadfile": ["loadfile", self.media["absolute_path"], "replace"]}, timeout=10)
        self.await_restart()

    def configure_aniscr_window(self):
        deadline = time.monotonic() + 3
        while time.monotonic() < deadline:
            self.checkpoint()
            reply = self.ipc.request({"window": ["get_property", "user-data/aniscr/presentation"]})["window"]
            if reply.get("data") and json.loads(reply["data"]).get("window_attached"):
                break
            time.sleep(0.03)
        x, y, width, height = self.rectangle
        options = (
            ("keepaspect-window", "no"), ("screen", "0"), ("force-window-position", "yes"),
            ("macos-geometry-calculation", "whole"),
            ("geometry", f"{int(width * self.scale)}x{int(height * self.scale)}"
                         f"+{int(x * self.scale)}+{int(y * self.scale)}"),
        )
        for key, value in options:
            self.set("options/" + key, value)
        native = self.native.window(self.process.pid)
        frame = (native.get("display") or {}).get("frame")
        main = native["main_display"]["frame"]
        edge_x = None
        if frame and frame["x"] >= main["x"] + main["w"]:
            edge_x = int((main["w"] - width + 8) * self.scale)
        elif frame and frame["x"] + frame["w"] <= main["x"]:
            edge_x = 0
        if edge_x is not None:
            # Move through the shared screen edge before the final macvk geometry.
            dimensions = f"{int(width * self.scale)}x{int(height * self.scale)}"
            self.set("options/geometry", f"{dimensions}+{edge_x}+{int(y * self.scale)}")
            time.sleep(0.11)
            self.set("options/geometry", options[-1][1])
        until = time.monotonic() + 1.0
        while time.monotonic() < until:
            self.checkpoint()
            window = self.native.window(self.process.pid).get("window") or {}
            if (window.get("x"), window.get("y"), window.get("w"), window.get("h")) == tuple(self.rectangle):
                return
            time.sleep(0.025)
        if self.native.window()["accessibility"]:
            self.arrange()

    def await_restart(self):
        deadline = time.monotonic() + 20
        while self.restart_ns is None:
            self.checkpoint()
            if self.exit_event is not None:
                raise BenchError("player_ended_at_startup", str(self.exit_event))
            if time.monotonic() >= deadline:
                raise BenchError("playback_restart_missing", "No first playback-restart IPC event was received.")
            self.ipc.dispatch(0.1)

    def arrange(self):
        status = self.native.arrange(self.process.pid, self.rectangle)
        self.evidence.event("window_arrangement", status=status, rectangle=self.rectangle)

    def collect(self):
        pid = self.process.pid
        stamp = time.monotonic_ns()
        queries = {**PROPERTIES, **DETAIL_PROPERTIES, **EXTRA_PROPERTIES}
        replies = self.ipc.request({name: ["get_property", prop] for name, prop in queries.items()})
        row = {k: replies[k].get("data") if replies[k]["error"] == "success" else None for k in queries}
        for key, value in row.items():
            if isinstance(value, float) and not math.isfinite(value):
                row[key] = None
        row["elapsed_s"] = (stamp - self.restart_ns) / 1e9
        row["monotonic_ns"] = stamp
        row["pid"] = pid
        row["window_server"] = self.native.window(pid)
        row["load_average"] = os.getloadavg()
        row.update(self.sampler.sample("player", pid))
        out = row.pop("_video_out_params") or {}
        row["video_output_params"] = out
        row["hardware_pixfmt"] = out.get("hw-pixelformat")
        target = row.pop("_video_target_params") or {}
        row["render_target"] = target
        dims = row["osd"] or {}
        if dims.get("w") and dims.get("h"):
            row["visible_video_px"] = [
                dims["w"] - dims.get("ml", 0) - dims.get("mr", 0),
                dims["h"] - dims.get("mt", 0) - dims.get("mb", 0),
            ]
        else:
            row["visible_video_px"] = None
        passes = row.pop("_vo_passes")
        row["render_passes"] = passes
        fresh = (passes or {}).get("fresh")
        if fresh and all(type(p.get("last")) in (int, float) and p["last"] >= 0 for p in fresh):
            row["render_time_ms"] = sum(p["last"] for p in fresh) / 1_000_000
        else:
            row["render_time_ms"] = None
        row["av_sync_abs_ms"] = abs(row["av_sync_s"]) * 1000 if row["av_sync_s"] is not None else None
        if row["buffering"]:
            row["state"] = "buffering"
        elif row["paused"]:
            row["state"] = "paused"
        elif row["seeking"]:
            row["state"] = "seeking"
        else:
            row["state"] = {True: "idle", False: "playing"}.get(row["core_idle"])
        return row

    def drain(self, until_ns):
        while time.monotonic_ns() < until_ns and self.exit_event is None:
            self.checkpoint()
            remaining = (until_ns - time.monotonic_ns()) / 1e9
            if remaining > 0:
                self.ipc.dispatch(min(remaining, 0.1))

    def stop_and_sample(self):
        if self.identity["name"] == "IINA":
            self.evidence.event("stop_resources_unavailable",
                                reason="IINA window-close preferences are guarded by owned-PID termination.")
            return None
        self.commands({"stop": ["stop"]})
        deadline = time.monotonic() + 2
        while time.monotonic() < deadline:
            idle = self.ipc.request({"idle": ["get_property", "idle-active"]})["idle"].get("data")
            if idle is True:
                return self.sampler.sample("player", self.process.pid)
            self.checkpoint()
            time.sleep(0.025)
        return None

    def close(self):
        try:
            if self.process is None:
                return
            if self.process.poll() is None and self.identity["name"] == "IINA":
                # IINA windowWillClose writes the daily last-window geometry via cfprefsd.
                # Unwind the isolated PID without running that application callback.
                self.evidence.command("terminate", {"pid": self.process.pid, "signal": "SIGTERM"})
                self.process.terminate()
            if self.process.poll() is None:
                terminated = (self.identity["name"] == "IINA" or self.native.terminate(self.process.pid))
                if not terminated and self.ipc is not None:
                    try:
                        self.evidence.command("ipc", {"quit": ["quit"]})
                        self.ipc.send({"quit": ["quit"]})
                    except (IPCDisconnected, OSError):
                        pass
                try:
                    self.process.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    self.process.terminate()
                    try:
                        self.process.wait(timeout=2)
                    except subprocess.TimeoutExpired:
                        self.process.kill()
                        self.process.wait()
            self.evidence.event("player_reaped", pid=self.process.pid, returncode=self.process.returncode)
            if self.identity["name"] == "IINA":
                after = iina_preferences_sha(self.daily_home)
                self.evidence.event("daily_preferences_guard", before=self.daily_prefs, after=after,
                                    unchanged=self.daily_prefs == after)
                if after != self.daily_prefs:
                    raise BenchError("preferences_changed", "IINA daily preference identity changed during playback.")
        finally:
            if self.ipc is not None:
                self.ipc.close()
            if self.temp is not None:
                self.temp.cleanup()
