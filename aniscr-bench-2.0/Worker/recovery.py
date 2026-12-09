"""Verify and adopt valid receipts from a prior run without changing that archive."""
import json
import shutil
from pathlib import Path

from aniscr_bench.engine import BenchError, sha256


def slot(record):
    run = record["run"]
    return (run["type"], run["player"], run["media"], run["mode"], run["repetition"], run.get("case"))


def normalize_monitor_fields(row):
    for key in tuple(row):
        if key.startswith("worker_"):
            row.setdefault("app_" + key[7:], None)
    return row


def read(path, name):
    return json.loads((path / name).read_text())


def require(test, detail):
    if not test:
        raise BenchError("retest_source", detail)


def verified_archive(run_path, checkpoint):
    root = Path(run_path).resolve(strict=True)
    files = set()
    for line in (root / "SHA256SUMS").read_text().splitlines():
        checkpoint()
        digest, relative = line.split("  ", 1)
        path = root / relative
        require(not path.is_symlink() and path.resolve().is_relative_to(root) and path.is_file(),
                f"Invalid source evidence path {relative}.")
        require(sha256(path, checkpoint) == digest, f"Changed source evidence {relative}.")
        files.add(path)
    expected = {path for path in root.rglob("*") if path.is_file() and path != root / "SHA256SUMS"}
    require(files == expected, "The earlier evidence index does not cover every file.")
    return root


def adopt(benchmark, source):
    checkpoint = benchmark.checkpoint
    root = verified_archive(source, checkpoint)
    protocol = read(root, "protocol.json")
    summary = read(root, "summary.json")
    validation = read(root, "validation.json")
    environment = read(root, "environment.json")
    require(summary["run_id"] == root.name and summary["status"] in ("ABORTED", "PARTIAL", "PASS"),
            "The source must be a finalized standard run.")
    for name in ("version", "benchmark", "gui_commit", "frozen_engine_commit", "duration_s", "interval_s",
                 "repetitions", "steady_first_sample", "standard", "diagnostics", "audio", "video", "timing"):
        current = benchmark.protocol[name]
        require(protocol[name] == json.loads(json.dumps(current)), f"Protocol mismatch for {name}.")
    for name in ("arch", "soc", "memory_bytes"):
        require(environment[name] == benchmark.environment[name], f"Host mismatch for {name}.")
    require(environment["macos"]["stdout"] == benchmark.environment["macos"]["stdout"],
            "Operating system changed since the earlier measurements.")
    a = environment["native"]["main_display"]
    b = benchmark.environment["native"]["main_display"]
    require(all(a[k] == b[k] for k in ("id", "name", "scale", "refresh_hz", "potential_edr", "frame")),
            "The primary display changed since the earlier measurements.")
    for key, media in benchmark.media.items():
        original = validation["media"][key]
        require(media["status"] == original["status"] == "VERIFIED"
                and media["actual_sha256"] == original["actual_sha256"], f"Media identity changed for {key}.")
    for key, player in benchmark.players.items():
        original = validation["player_identity"][key]
        require(player["status"] == original["status"] == "VERIFIED" and player["observed"] == original["observed"],
                f"Player identity changed for {key}.")
    records = validation["rounds"]
    adopted = [r for r in records if
               (r["run"]["type"] == "standard" and r["status"] in ("VALID", "NOT_COMPARABLE"))
               or (r["run"]["type"] == "diagnostic" and r["status"] == "VALID")]
    require(len({slot(record) for record in adopted}) == len(adopted),
            "An effective slot occurs more than once in the earlier run.")
    destination = benchmark.session.path / "prior" / root.name
    # Independent copy keeps the retry self-contained and the source receipts untouched.
    shutil.copytree(root, destination)
    reused = {}
    invalidated = []
    for record in records:
        record = {**record, "path": str((destination / record["path"]).relative_to(benchmark.session.path))}
        if record["run"]["type"] not in ("standard", "diagnostic"):
            continue
        if ((record["run"]["type"] == "standard" and record["status"] in ("VALID", "NOT_COMPARABLE"))
                or (record["run"]["type"] == "diagnostic" and record["status"] == "VALID")):
            reused[slot(record)] = record
            benchmark.results.append(record)
            if record["run"]["type"] == "standard":
                for line in (benchmark.session.path / record["path"] / "samples.jsonl").read_text().splitlines():
                    benchmark.session.sample(normalize_monitor_fields(json.loads(line)))
        else:
            invalidated.append({k: record[k] for k in ("run_id", "run", "path", "status", "reason")})
    benchmark.session.save("retest-provenance.json", {
        "source_run": str(root), "source_run_id": root.name, "source_commit": protocol["git_commit"],
        "source_sha256_index": sha256(root / "SHA256SUMS"),
        "adopted_round_ids": [r["run_id"] for r in reused.values()], "earlier_flagged_rounds": invalidated,
    })
    benchmark.protocol["retest_source_id"] = root.name
    benchmark.session.event("retest_source_adopted", run_id=root.name, rounds=len(reused),
                            earlier_flagged_rounds=len(invalidated))
    return reused
