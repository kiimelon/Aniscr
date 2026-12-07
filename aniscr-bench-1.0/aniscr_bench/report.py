"""Session directories, consistent metric serialization, and aggregation."""

import csv
import json
import math
import os
import statistics
import time
import uuid
from datetime import datetime, timezone


UTC = timezone.utc
PROPERTIES = {
    "position_s": "time-pos", "video_codec": "video-format",
    "video_decoder": "video-codec", "width_px": "width", "height_px": "height",
    "nominal_fps": "container-fps", "filter_output_fps_estimate": "estimated-vf-fps",
    "hwdec_active": "hwdec-current", "vo": "current-vo",
    "gpu_context": "current-gpu-context", "ao": "current-ao",
    "decoder_drops": "decoder-frame-drop-count", "vo_drops": "frame-drop-count",
    "av_sync_s": "avsync", "cache_fill_pct": "cache-buffering-state",
    "buffering": "paused-for-cache", "paused": "pause", "seeking": "seeking",
    "core_idle": "core-idle",
    "display_refresh_hz": "display-fps",
    "hwdec_interop": "hwdec-interop",
    "vo_delayed_frames": "vo-delayed-frame-count",
    "vsync_jitter": "vsync-jitter",
    "vsync_ratio": "vsync-ratio",
    "mistimed_frames": "mistimed-frame-count",
}
DETAIL_PROPERTIES = {
    "_vo_passes": "vo-passes",
    "_video_out_params": "video-out-params",
    "_video_target_params": "video-target-params",
}

RENDER_FIELDS = [
    "gpu_pass_last_sum_ms",
    "gpu_pass_avg_sum_ms",
    "gpu_pass_count",
    "av_sync_abs_s",
]

FORMAT_FIELDS = [
    "video_output_pixfmt",
    "hardware_pixfmt",
    "render_target_pixfmt",
    "render_target_width_px",
    "render_target_height_px",
]

RESOURCE_FIELDS = [f"{role}_{field}" for role in ("mpv", "monitor")
                   for field in ("cpu_pct", "cpu_time_s", "rss_bytes", "peak_sampled_rss_bytes")]
FIELDS = ["sample", "monotonic_ns", "elapsed_s", "state", *PROPERTIES,
          "actual_output_fps", "gpu_api_actual",
          *RENDER_FIELDS, *FORMAT_FIELDS, *RESOURCE_FIELDS]
NUMERIC = ["position_s", "width_px", "height_px", "nominal_fps", "filter_output_fps_estimate", "actual_output_fps",
           "decoder_drops", "vo_drops", "av_sync_s", "cache_fill_pct",
           "display_refresh_hz", "vo_delayed_frames",
           "vsync_jitter", "vsync_ratio", "mistimed_frames",
           "render_target_width_px", "render_target_height_px",
           *RENDER_FIELDS, *RESOURCE_FIELDS]
BACKEND = (
    "video_codec", "video_decoder", "hwdec_active",
    "vo", "gpu_context", "gpu_api_actual", "ao",
    "hwdec_interop", "video_output_pixfmt",
    "hardware_pixfmt", "render_target_pixfmt"
)
DROPS = {"decoder_drops": 1, "vo_drops": 2}


def utc_now():
    return datetime.now(UTC).isoformat(timespec="milliseconds")


def json_text(value):
    return json.dumps(value, ensure_ascii=True, allow_nan=False)


class Session:
    def __init__(self, output):
        self.origin = time.monotonic_ns()
        self.started = utc_now()
        self.id = datetime.now(UTC).strftime("%Y%m%dT%H%M%S") + "-" + uuid.uuid4().hex
        self.path = output.resolve() / self.id
        self.path.mkdir(parents=True, mode=0o700)
        self.events = (self.path / "events.jsonl").open("x", encoding="utf-8", buffering=1)
        self.log_file = (self.path / "session.log").open("x", encoding="utf-8", buffering=1)
        self.raw = (self.path / "metrics.jsonl").open("x", encoding="utf-8", buffering=1)
        self.table = (self.path / "metrics.csv").open("x", encoding="utf-8", newline="", buffering=1)
        (self.path / "mpv.log").touch(exist_ok=False)
        (self.path / "mpv.stderr.log").touch(exist_ok=False)
        self.csv = csv.DictWriter(self.table, fieldnames=FIELDS)
        self.csv.writeheader()
        self.render_raw = (self.path / "render-passes.jsonl").open(
            "x", encoding="utf-8", buffering=1
        )
        self.samples = 0
        self.numeric = {name: [] for name in NUMERIC}
        self.actual = {name: [] for name in BACKEND}
        self.counter_total = dict.fromkeys(DROPS)
        self.counter_previous = {}
        self.log(f"Session {self.id} started.")
        self.event("session_started", session_id=self.id)
        # Keep a recognizable incomplete receipt even if the monitor is killed abruptly.
        self.save("summary.json", {"session_id": self.id, "complete": False,
                                   "performance_baseline": False, "exit_reason": "monitor_interrupted"})

    def close(self):
        for stream in (
            self.events, self.log_file, self.raw,
            self.table, self.render_raw
        ):
            stream.close()

    def save(self, name, data):
        dest = self.path / name
        temporary = dest.with_name(dest.name + ".tmp")
        temporary.write_text(json.dumps(data, indent=2, ensure_ascii=True, allow_nan=False) + "\n",
                             encoding="utf-8")
        os.replace(temporary, dest)

    def log(self, message):
        print(f"{utc_now()} {message}", file=self.log_file)

    def event(self, kind, **fields):
        now = time.monotonic_ns()
        print(json_text({"event": kind, "utc": utc_now(), "monotonic_ns": now, **fields}),
              file=self.events)
        return now

    def counter(self, name, value):
        if type(value) is not int or value < 0:
            return
        previous = self.counter_previous.get(name)
        if previous is None:
            self.counter_total[name] = value
        elif value < previous:
            self.event("drop_counter_reset", metric=name, previous=previous, value=value)
            self.counter_total[name] += value
        else:
            self.counter_total[name] += value - previous
        self.counter_previous[name] = value

    def render_snapshot(self, row, data):
        print(json_text({
            "sample": row["sample"],
            "monotonic_ns": row["monotonic_ns"],
            "elapsed_s": row["elapsed_s"],
            "position_s": row["position_s"],
            "passes": data,
        }), file=self.render_raw)

    def write(self, row):
        self.samples += 1
        print(json_text(row), file=self.raw)
        self.csv.writerow({key: json_text(value) if isinstance(value, bool) else value
                           for key, value in row.items()})
        for name, values in self.numeric.items():
            value = row[name]
            if isinstance(value, (int, float)) and math.isfinite(value):
                values.append(value)
        for name, seen in self.actual.items():
            value = row[name]
            if value is not None and value not in seen:
                seen.append(value)

    def stats(self, values):
        values.sort()
        count = len(values)
        return {"valid": count, "missing": self.samples - count,
                "mean": statistics.fmean(values) if count else None,
                "median": statistics.median(values) if count else None,
                "p95": values[math.ceil(count * 0.95) - 1] if count else None,
                "max": values[-1] if count else None}

    def summary(self):
        counters = self.counter_total.copy()
        counters["combined_drops"] = (sum(counters.values())
                                      if all(value is not None for value in counters.values())
                                      else None)
        return {"sample_count": self.samples, "statistics": {
            name: self.stats(values) for name, values in self.numeric.items()},
            "actual_backends_observed": self.actual, "observed_drop_totals": counters,
            "drop_totals_scope": "observed IPC counters through last available update"}
