import plistlib
import tempfile
import unittest
from pathlib import Path

from aniscr_bench.engine import BenchError
from evidence import sha_index
from player import iina_preferences_sha
from recovery import normalize_monitor_fields, verified_archive

from protocol import diagnostics, runs
from reports import classification, gap_analysis, group_for


class ComparisonTests(unittest.TestCase):
    def test_standard_pairs_and_short_diagnostics(self):
        standard = runs()
        self.assertEqual(len(standard), 72)
        self.assertEqual(sum(item["duration"] for item in standard), 4320)
        self.assertEqual(len({(r["player"], r["media"], r["mode"], r["repetition"]) for r in standard}), 72)
        for first, second in zip(standard[::2], standard[1::2]):
            self.assertNotEqual(first["player"], second["player"])
            self.assertEqual(first["media"], second["media"])
            self.assertEqual(first["mode"], second["mode"])
        self.assertEqual(len(diagnostics()), 32)
        self.assertTrue(all(r["duration"] == 60 and r["media"] != "M11" for r in diagnostics()))

    def test_disjoint_reproducible_gap_with_zero_reference(self):
        a = {"value": 7, "values": [6, 7, 8]}
        i = {"value": 0, "values": [0, 0, 0]}
        label, delta, relative, *_ = classification(a, i, 2, "lower")
        self.assertEqual(label, "ANISCR_DISADVANTAGE")
        self.assertEqual(delta, 7)
        self.assertIsNone(relative)
        self.assertEqual(classification(a, i, 2, "higher")[0], "ANISCR_ADVANTAGE")

    def test_signed_iina_reference(self):
        a = {"value": 1, "values": [0, 1, 2]}
        i = {"value": -4, "values": [-5, -4, -3]}
        self.assertEqual(classification(a, i, 2, "lower")[2], -125)

    def test_preferences_guard_ignores_serialization_order_and_detects_value_changes(self):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory)
            pref = home / "Library/Preferences/com.colliderli.iina.plist"
            pref.parent.mkdir(parents=True)
            pref.write_bytes(plistlib.dumps({"b": 2, "a": 1}, fmt=plistlib.FMT_BINARY, sort_keys=False))
            first_digest = iina_preferences_sha(home)
            pref.write_bytes(plistlib.dumps({"a": 1, "b": 2}, sort_keys=False))
            self.assertEqual(iina_preferences_sha(home), first_digest)
            pref.write_bytes(plistlib.dumps({"a": 1, "b": 3}, sort_keys=False))
            self.assertNotEqual(iina_preferences_sha(home), first_digest)

    def test_overlapping_repeats_remain_inconclusive(self):
        a = {"value": 12, "values": [5, 12, 18]}
        i = {"value": 8, "values": [5, 8, 9]}
        self.assertEqual(classification(a, i, 2, "lower")[0], "INCONCLUSIVE")

    def test_peak_uses_all_valid_trials_and_no_partial_group_value(self):
        records = [{"run": {"repetition": i}, "path": str(i), "status": "VALID",
                    "metrics": {"rss": {"mean": val, "p95": val, "max": val}}}
                   for i, val in enumerate([3, 5, 4], 1)]
        self.assertEqual(group_for(records, "Aniscr", "rss", "max", 1)["value"], 5)
        self.assertEqual(group_for(records, "Aniscr", "rss", "p95", 1)["value"], 4)
        records[-1]["status"] = "INVALID"
        self.assertIsNone(group_for(records, "Aniscr", "rss", "mean", 1)["value"])

    def test_retest_validates_every_original_file_against_the_index(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            raw = root / "samples.jsonl"
            raw.write_text("{}\n")
            sha_index(root)
            self.assertEqual(verified_archive(root, lambda: None), root.resolve())
            raw.write_text("replaced\n")
            with self.assertRaisesRegex(BenchError, "Changed source evidence"):
                verified_archive(root, lambda: None)

    def test_monitor_fields_stay_empty_for_an_archived_cli_sample(self):
        self.assertEqual(normalize_monitor_fields({"worker_cpu_pct": 2}),
                         {"worker_cpu_pct": 2, "app_cpu_pct": None})

    def test_no_measurements_never_produce_a_delta(self):
        gaps = gap_analysis([])
        self.assertTrue(gaps)
        self.assertEqual(set(g["classification"] for g in gaps), {"UNAVAILABLE"})
        self.assertTrue(all(g["absolute_gap"] is None for g in gaps))
