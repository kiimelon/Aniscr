"""Append-only session and round artifacts."""
import csv
import hashlib
import json
import time
import uuid
from contextlib import contextmanager
from datetime import datetime, timezone
from pathlib import Path

from aniscr_bench.report import utc_now


def save(path, data):
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(json.dumps(data, indent=2, allow_nan=False) + "\n", encoding="utf-8")
    temporary.replace(path)


def sha_index(root, checkpoint=lambda: None):
    index = root / "SHA256SUMS"
    lines = []
    for path in sorted(root.rglob("*")):
        if path.is_file() and path != index:
            checkpoint()
            digest = hashlib.sha256()
            with path.open("rb") as stream:
                for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                    digest.update(chunk)
            lines.append(f"{digest.hexdigest()}  {path.relative_to(root)}")
    index.write_text("\n".join(lines) + "\n", encoding="utf-8")


class Evidence:
    def __init__(self, parent, kind, prefix=""):
        self.id = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ") + "-" + uuid.uuid4().hex[:12]
        self.path = Path(parent) / f"{prefix}{self.id}"
        self.path.mkdir(parents=True, mode=0o700, exist_ok=False)
        self.events = (self.path / "events.jsonl").open("x", buffering=1)
        self.raw = (self.path / "samples.jsonl").open("x", buffering=1)
        self.tabular = (self.path / "samples.csv").open("x", newline="", buffering=1)
        self.csv = None
        self.commands = []
        self.started = utc_now()
        for name in ("stdout.log", "stderr.log"):
            (self.path / name).touch(exist_ok=False)
        self.save("commands.json", [])
        self.save("summary.json", {"run_id": self.id, "status": "INTERRUPTED", "kind": kind,
                                   "started": self.started})
        self.event("started", run_kind=kind)

    def save(self, filename, data):
        save(self.path / filename, data)

    def event(self, kind, **fields):
        stamp = time.monotonic_ns()
        self.events.write(json.dumps({"utc": utc_now(), "monotonic_ns": stamp, "event": kind, **fields},
                                     allow_nan=False) + "\n")
        return stamp

    def command(self, kind, data):
        stamp = self.event("command", kind_detail=kind, data=data)
        self.commands.append({"monotonic_ns": stamp, "kind": kind, "data": data})
        self.save("commands.json", self.commands)
        return stamp

    def sample(self, row):
        self.raw.write(json.dumps(row, allow_nan=False) + "\n")
        if self.csv is None:
            self.csv = csv.DictWriter(self.tabular, fieldnames=list(row))
            self.csv.writeheader()
        def cell(value):
            return json.dumps(value, allow_nan=False) if isinstance(value, (dict, list, tuple, bool)) else value
        self.csv.writerow({key: cell(value) for key, value in row.items()})

    @contextmanager
    def open_logs(self):
        with (self.path / "stdout.log").open("ab") as out, (self.path / "stderr.log").open("ab") as err:
            yield out, err

    def finish(self, summary):
        self.event("finished", status=summary["status"])
        self.save("summary.json", {"run_id": self.id, "started": self.started, "finished": utc_now(), **summary})
        self.events.close()
        self.raw.close()
        self.tabular.close()
