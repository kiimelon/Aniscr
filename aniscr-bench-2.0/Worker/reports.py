"""Convert independent player rounds into traceable within-protocol comparisons."""
import json
import re
import statistics
from collections import Counter
from pathlib import Path

from evidence import save
from protocol import MODES, PLAYERS, STANDARD_MEDIA


# Practical floors in each displayed unit. These are policy, not hypothesis tests.
# Keys with unmatched Native APIs retain their per-player measurements in evidence.
METRICS = {
    "cpu_mean": ("CPU", "% of one core", 2, "player_cpu_pct", "mean", 1),
    "cpu_p95": ("CPU", "% of one core", 2, "player_cpu_pct", "p95", 1),
    "cpu_peak": ("CPU", "% of one core", 4, "player_cpu_pct", "max", 1),
    "cpu_time": ("CPU", "s", 1, "player_cpu_time_s", "last", 1),
    "cpu_user_time": ("CPU", "s", 1, "player_user_time_s", "last", 1),
    "cpu_kernel_time": ("CPU", "s", 0.5, "player_system_time_s", "last", 1),
    "rss_mean": ("Memory", "MiB", 16, "player_rss_bytes", "mean", 1048576),
    "rss_p95": ("Memory", "MiB", 16, "player_rss_bytes", "p95", 1048576),
    "rss_peak": ("Memory", "MiB", 16, "player_rss_bytes", "max", 1048576),
    "rss_growth": ("Memory", "MiB", 16, "memory_growth_bytes", "summary", 1048576),
    "footprint_mean": ("Memory", "MiB", 16, "player_footprint_bytes", "mean", 1048576),
    "footprint_peak": ("Memory", "MiB", 16, "player_footprint_bytes", "max", 1048576),
    "decoder_drops": ("Playback", "frames", 2, "decoder_drops", "drops", 1),
    "output_drops": ("Playback", "frames", 3, "vo_drops", "drops", 1),
    "av_sync": ("Playback", "ms", 10, "av_sync_abs_ms", "mean", 1),
    "playback_progress": ("Playback", "s", 0.5, "progress_s", "summary", 1),
    "sampled_stalls": ("Playback", "events", 1, "sampled_stall_count", "summary", 1),
    "sampled_stall_duration": ("Playback", "s", 1, "sampled_stall_s", "summary", 1),
    "render_pass_time": ("GPU", "ms", 0.15, "render_time_ms", "mean", 1),
    "process_gpu_time": ("GPU", "ms", 1, None, "summary", 1),
    "system_gpu_active": ("GPU", "%", 1, None, "summary", 1),
    "process_energy": ("Energy", "J", 1, None, "summary", 1),
    "system_power": ("Energy", "W", 1, None, "summary", 1),
    "system_cpu_power": ("Energy", "W", 1, None, "summary", 1),
    "system_gpu_power": ("Energy", "W", 1, None, "summary", 1),
    "startup_proxy": ("Response", "ms", 20, "startup_proxy_s", "summary", 0.001),
    "app_ipc_ready": ("Response", "ms", 20, "application_ipc_ready_s", "summary", 0.001),
    "first_presented_frame": ("Response", "ms", 20, None, "summary", 1),
    "presented_fps": ("Playback", "frames/s", 1, None, "summary", 1),
    "seek_response": ("Response", "ms", 20, None, "summary", 1),
}
HIGHER = {"playback_progress", "presented_fps"}
INCOMPATIBLE = {
    "render_pass_time": "Native Vulkan and OpenGL render-pass scopes and timing availability differ.",
    "startup_proxy": "Aniscr uses explicit IPC loadfile. IINA opens the initial file as part of GUI launch.",
    "app_ipc_ready": "IPC readiness includes different native startup and initial-load work.",
    "output_drops": "The libmpv OpenGL host and gpu-next swapchain report different output-drop scopes.",
}
QUALITY_SENSITIVE = {"CPU", "Memory", "GPU", "Energy"}


def finite(value):
    return type(value) in (float, int)


def rounding(number):
    return round(number, 5) if finite(number) else None


def variation(values):
    if len(values) != 3:
        return None
    middle = statistics.median(values)
    return (max(values) - min(values)) / abs(middle) * 100 if middle != 0 else None


def metric_value(record, key, source, divisor):
    if source == "summary":
        raw = record.get(key)
    elif source == "drops":
        raw = record.get("drops", {}).get(key)
    elif source == "last":
        raw = record.get("all_sample_metrics", {}).get(key, {}).get("max")
    else:
        raw = record.get("metrics", {}).get(key, {}).get(source)
    return raw / divisor if finite(raw) else None


def window_compatibility(left, right, media):
    all_runs = left + right
    observations = [r["observed"] for r in all_runs]
    displays = [o["display"] for o in observations]
    if any(not isinstance(d["video_size_px"], list) for d in displays):
        return "Actual video rectangle could not be verified."
    for key in ("id", "scale", "window_size_pt", "osd_size_px", "video_size_px", "power_source", "low_power_mode"):
        if any(d[key] != displays[0][key] for d in displays[1:]):
            return f"Observed {key} differs across repetitions or players."
    for key in ("aid", "sid", "audio", "audio_codec", "hardware_pixfmt", "nominal_fps"):
        if any(o[key] != observations[0][key] for o in observations[1:]):
            return f"Observed {key} differs across repetitions or players."
    if media in ("M05", "M09"):
        if any(not o.get("actual_output_color") for o in observations):
            return "Effective HDR output and tone mapping cannot be verified on both renderers."
        if any(o["actual_output_color"] != observations[0]["actual_output_color"] for o in observations[1:]):
            return "Effective color targets differ."
    if any(o["thermal_states"] != observations[0]["thermal_states"] for o in observations[1:]):
        return "Thermal state differed across repetitions or players."
    load = [o["system_load_average_1m"]["mean"] for o in observations]
    if max(load) - min(load) > max(4, statistics.median(load) * 0.6):
        return "Background system load varied across repetitions."
    return None


def classification(a, i, floor, direction):
    # Compare observed repeat ranges plus a practical floor. This is a descriptive decision rule.
    av, iv = a["value"], i["value"]
    absolute = av - iv
    relative = absolute / iv * 100 if iv else None
    a_min, a_max = min(a["values"]), max(a["values"])
    i_min, i_max = min(i["values"]), max(i["values"])
    wider = max(a_max - a_min, i_max - i_min)
    practical = max(floor, 0.05 * abs(iv))
    separated = max(a_min - i_max, i_min - a_max)
    if abs(absolute) <= practical and wider <= practical:
        label = "EQUIVALENT"
    elif abs(absolute) > practical and separated > 0 and abs(absolute) >= wider:
        score = absolute if direction == "lower" else -absolute
        label = "ANISCR_DISADVANTAGE" if score > 0 else "ANISCR_ADVANTAGE"
    else:
        label = "INCONCLUSIVE"
    return label, absolute, relative, practical, separated


def group_for(records, metric, key, source, divisor):
    trials = []
    for record in sorted(records, key=lambda r: r["run"]["repetition"]):
        trial = {"repetition": record["run"]["repetition"], "path": record["path"],
                 "status": record["status"], "reason": record.get("reason")}
        trial["value"] = metric_value(record, key, source, divisor) if record["status"] == "VALID" else None
        trial["statistics"] = record.get("metrics", {}).get(key)
        trials.append(trial)
    values = [trial["value"] for trial in trials if finite(trial["value"])]
    representative = None
    if len(values) == 3:
        representative = max(values) if source == "max" else statistics.median(values)
    return {"player": metric, "value": representative, "trials": trials, "values": values,
            "variability_pct": variation(values)}


def gap_analysis(results):
    standard = [r for r in results if r["run"]["type"] == "standard"]
    matrix = []
    for media in STANDARD_MEDIA:
        for mode in MODES:
            groups = {p: [r for r in standard if r["run"]["media"] == media and r["run"]["mode"] == mode
                          and r["run"]["player"] == p] for p in PLAYERS}
            statuses = [r["status"] for r in groups["Aniscr"] + groups["IINA"]]
            complete = len(statuses) == 6 and set(statuses) == {"VALID"}
            compatibility = window_compatibility(*groups.values(), media) if complete else None
            for key, (category, unit, floor, field, source, divisor) in METRICS.items():
                a, i = (group_for(groups[p], p, field, source, divisor) for p in PLAYERS)
                direction = "higher" if key in HIGHER else "lower"
                row = {"media": media, "mode": mode, "metric": key, "category": category, "unit": unit,
                       "direction": direction, "Aniscr": a, "IINA": i, "absolute_gap": None,
                       "gap_pct_vs_IINA": None, "practical_floor": floor, "repeat_range_separation": None,
                       "run_statuses": statuses, "reason": None}
                if "INVALID" in statuses or "ABORTED" in statuses:
                    label, reason = "INVALID", "At least one required repeat is invalid or aborted."
                elif "NOT_COMPARABLE" in statuses:
                    label, reason = "NOT_COMPARABLE", "One or more rounds did not achieve the requested equivalent decode workload."
                elif not complete:
                    label, reason = "UNAVAILABLE", "Three valid repeats per player are unavailable."
                elif key in INCOMPATIBLE:
                    label, reason = "NOT_COMPARABLE", INCOMPATIBLE[key]
                elif not finite(a["value"]) or not finite(i["value"]):
                    label, reason = "UNAVAILABLE", "The same metric was not measured in all six rounds."
                elif compatibility:
                    label, reason = "NOT_COMPARABLE", compatibility
                else:
                    label, gap, percentage, practical, separation = classification(a, i, floor, direction)
                    row.update(absolute_gap=rounding(gap), gap_pct_vs_IINA=rounding(percentage),
                               practical_floor=rounding(practical), repeat_range_separation=rounding(separation))
                    reason = ("IINA reference is zero. Percentage is undefined." if i["value"] == 0 else None)
                    if label == "ANISCR_ADVANTAGE" and category in QUALITY_SENSITIVE:
                        quality = [r for r in groups["Aniscr"] + groups["IINA"]]
                        if any((r["drops"].get("decoder_drops") is None or
                                r["drops"].get("vo_drops") is None) for r in quality):
                            label, reason = "INCONCLUSIVE", "Playback quality counters are incomplete."
                        elif any((max(r["drops"][kind] for r in groups["Aniscr"]) >
                                  max(r["drops"][kind] for r in groups["IINA"]) + 3)
                                 for kind in ("decoder_drops", "vo_drops")):
                            label, reason = "INCONCLUSIVE", "Aniscr recorded more drops. Equivalent delivered playback quality is unresolved."
                row.update(classification=label, reason=reason,
                           meaningful=label in ("ANISCR_ADVANTAGE", "ANISCR_DISADVANTAGE"))
                matrix.append(row)
    coverage = {}
    for row in matrix:
        if row["classification"] == "ANISCR_DISADVANTAGE":
            coverage.setdefault(row["metric"], set()).add((row["media"], row["mode"]))
    def ordering(row):
        strength = abs(row["gap_pct_vs_IINA"] or 0)
        evidence = row["repeat_range_separation"] or 0
        return (row["category"], row["classification"] != "ANISCR_DISADVANTAGE",
                row["classification"] != "ANISCR_ADVANTAGE",
                -len(coverage.get(row["metric"], ())), -strength, -evidence, row["metric"], row["media"], row["mode"])
    matrix.sort(key=ordering)
    return matrix


def profile_observations(path, related, category):
    observations = {}
    for record in related:
        artifact = record.get("profile_evidence", {})
        if record["status"] != "VALID" or not artifact.get("captured"):
            continue
        name = record["run"]["player"]
        filename = record["path"] + "/" + artifact["file"]
        trace = (path / filename).read_text(errors="replace")
        if category == "Memory":
            size = r"(\d+(?:\.\d+)?[KMGTP])"
            sources = {
                "Physical footprint": r"^Physical footprint:\s+" + size,
                "IOAccelerator (graphics) resident": r"^IOAccelerator \(graphics\)\s+" + size + r"\s+" + size,
                "IOSurface resident": r"^IOSurface\s+" + size + r"\s+" + size,
            }
            observed = {}
            for metric, pattern in sources.items():
                match = re.search(pattern, trace, re.MULTILINE)
                if match:
                    observed[metric] = match.group(match.lastindex)
        else:
            section = trace.partition("Sort by top of stack, same collapsed")[2].split("Binary Images:", 1)[0]
            frames = re.findall(r"^\s{4,}(.+?) +\(in (.+?)\)\s+(\d+)\s*$", section, re.MULTILINE)
            observed = {"leaf_sample_counts": [
                {"symbol": symbol, "image": image, "count": int(count)}
                for symbol, image, count in frames[:12]
            ]}
        observations[name] = {"file": filename, **observed}
    return observations


def vmmap_bytes(value):
    if not value or value[-1] not in "KMGTP":
        return None
    return float(value[:-1]) * 1024 ** ("KMGTP".index(value[-1]) + 1)


def candidates(gaps, profiles, path=None):
    result, used = [], set()
    for row in gaps:
        if row["classification"] != "ANISCR_DISADVANTAGE":
            continue
        category = row["category"]
        if category in used:
            continue
        used.add(category)
        if category == "CPU":
            component = "GUI, decoder, renderer and audio thread CPU attribution"
            experiment = "Collect paired Time Profiler traces for the same clip and decode mode. Attribute hot stacks by thread and distinguish decoder, renderer, audio and UI work."
            files = ["aniscr-app/Sources/MediaEngine.swift", "aniscr-app/Sources/PlayerController.swift",
                     "aniscr-app/Sources/PlayerOverlay.swift"]
        elif category == "Memory":
            component = "Frame buffers, texture residency and resource lifetime"
            experiment = "Compare paired vmmap summaries and Instruments Allocations/VM Tracker during playback and after stop. Attribute growth to regions and allocations before designing a change."
            files = ["aniscr-app/Sources/MediaEngine.swift", "aniscr-app/Sources/VideoPresentation.swift"]
        else:
            component = "Decode, output scheduling and audio synchronization"
            experiment = "Collect per-frame presentation and decoder events on both players. Align timestamps to the same scene and reconcile dropped-frame counters with observed frames."
            files = ["aniscr-app/Sources/MediaEngine.swift", "aniscr-app/Sources/Telemetry.swift"]
        evidence = [t["path"] for t in row["Aniscr"]["trials"] + row["IINA"]["trials"]]
        related = [p for p in profiles if p["run"].get("case") == category
                   and p["run"]["media"] == row["media"] and p["run"]["mode"] == row["mode"]]
        for profile in related:
            artifact = profile.get("profile_evidence", {})
            if artifact.get("captured"):
                evidence.append(profile["path"] + "/" + artifact["file"])
        observations = (profile_observations(path, related, category)
                        if path is not None and category in ("CPU", "Memory") else {})
        assessment = "Attribution requires additional profiling."
        confidence = "REQUIRES_FURTHER_PROFILING"
        if category == "CPU" and observations:
            assessment = ("Paired sample traces show leaf stacks from both players. Counts include waiting threads. "
                          "Use a CPU or System Trace recording to separate active kernel work from blocked stacks.")
        if category == "Memory" and set(observations) == set(PLAYERS):
            label = "IOAccelerator (graphics) resident"
            a = vmmap_bytes(observations["Aniscr"].get(label))
            i = vmmap_bytes(observations["IINA"].get(label))
            if a is not None and i is not None and a > i:
                confidence = "SUPPORTED_HYPOTHESIS"
                assessment = ("A paired vmmap snapshot shows more resident bytes in the Aniscr graphics regions. "
                              "Graphics resource residency may account for part of the footprint gap. "
                              "The snapshot does not establish which buffers, textures or resource lifetimes caused it.")
        related_gaps = [r for r in gaps if r["metric"] == row["metric"]
                        and r["classification"] == "ANISCR_DISADVANTAGE"]
        result.append({
            "candidate_id": f"BENCH2-{len(result) + 1:03d}", "problem": row["metric"],
            "affected_media": sorted({r["media"] for r in related_gaps}),
            "affected_decode_modes": sorted({r["mode"] for r in related_gaps}),
            "reference_media": row["media"], "reference_mode": row["mode"],
            "aniscr_measurement": row["Aniscr"]["value"], "iina_measurement": row["IINA"]["value"],
            "unit": row["unit"], "measured_gap": row["absolute_gap"], "relative_gap_pct": row["gap_pct_vs_IINA"],
            "reproducibility": {"Aniscr": row["Aniscr"]["values"], "IINA": row["IINA"]["values"],
                                "range_separation": row["repeat_range_separation"]},
            "supporting_evidence": evidence, "suspected_component": component, "relevant_source_files": files,
            "proposed_optimization": None, "expected_benefit": "Target only: close at least half the measured gap.",
            "diagnostic_experiment": experiment,
            "regression_risks": "Playback quality, A/V sync, HDR output and decode-mode changes.",
            "verification_method": "Repeat the same three paired 60-second rounds after a causal hypothesis is verified.",
            "acceptance_criteria": f"Reduce {row['metric']} by at least {abs(row['absolute_gap']) / 2:.3f} {row['unit']} and exceed the measured repeat spread while preserving the tested playback workload and quality.",
            "priority": "HIGH" if len(related_gaps) > 1 else "NORMAL",
            "confidence": confidence, "profiling_assessment": assessment, "profiling_observations": observations,
        })
    return result


def fmt(value):
    return f"{value:.3f}" if finite(value) else "N/A"


def md(path, name, lines):
    (path / name).write_text("\n".join(lines) + "\n", encoding="utf-8")


def generate(path, run_id, result, reason, results, media, players, caps, protocol, environment):
    standard = [r for r in results if r["run"]["type"] == "standard"]
    specialty = [r for r in results if r["run"]["type"] == "diagnostic"]
    qualified = [r for r in results if r["run"]["type"] == "qualification"]
    profiles = [r for r in results if r["run"]["type"] == "profile"]
    counts = dict(Counter(r["status"] for r in standard))
    special_counts = dict(Counter(r["status"] for r in specialty))
    gaps = gap_analysis(results)
    roadmap = candidates(gaps, profiles, path)
    labels = dict(Counter(r["classification"] for r in gaps))
    comparable = sum(labels.get(label, 0) for label in
                     ("ANISCR_ADVANTAGE", "ANISCR_DISADVANTAGE", "EQUIVALENT", "INCONCLUSIVE"))
    formal_complete = counts.get("VALID") == 72 and len(specialty) == len(protocol["diagnostics"])
    if result == "COMPLETE":
        status = ("PASS" if formal_complete and special_counts.get("VALID") == len(specialty) and comparable
                  and all(g["classification"] not in ("NOT_COMPARABLE", "INVALID", "UNAVAILABLE")
                          for g in gaps if g["metric"] in ("cpu_mean", "rss_mean")) else "PARTIAL")
    else:
        status = result
    summary = {
        "run_id": run_id, "status": status, "reason": reason, "planned": 72, "standard": counts,
        "retest_source_id": protocol.get("retest_source_id"),
        "standard_recorded": len(standard), "standard_samples": sum(r["sample_count"] for r in standard),
        "diagnostics_planned": len(protocol["diagnostics"]), "diagnostics": special_counts,
        "diagnostics_recorded": len(specialty), "qualifications": dict(Counter(r["status"] for r in qualified)),
        "comparison_classes": labels, "comparable_metrics": comparable, "candidates": len(roadmap),
        "comparison": [{k: row[k] for k in ("media", "mode", "metric", "classification", "unit",
                        "absolute_gap", "gap_pct_vs_IINA")} |
                       {p: row[p]["value"] for p in PLAYERS} for row in gaps
                       if row["metric"] in ("cpu_mean", "rss_mean", "footprint_mean", "decoder_drops")],
    }
    save(path / "validation.json", {**summary, "rounds": results, "media": media,
                                   "player_identity": players, "qualification": caps.get("players", {})})
    save(path / "comparison.json", {"summary": summary, "standard": standard, "specialty": specialty,
                                   "metric_matrix": gaps, "profiles": profiles, "protocol": protocol,
                                   "capabilities": caps, "environment": environment})
    save(path / "performance-gaps.json", {"run_id": run_id, "comparison": gaps, "optimization_candidates": roadmap})
    table = ["| Media | Decode | Category | Metric | Unit | Aniscr | IINA | Δ | Gap vs IINA | Classification |",
             "| --- | --- | --- | --- | --- | ---: | ---: | ---: | ---: | --- |"]
    for row in gaps:
        percent = fmt(row["gap_pct_vs_IINA"])
        table.append(f"| {row['media']} | {row['mode']} | {row['category']} | {row['metric']} | {row['unit']} | "
                     f"{fmt(row['Aniscr']['value'])} | {fmt(row['IINA']['value'])} | {fmt(row['absolute_gap'])} | "
                     f"{percent + '%' if percent != 'N/A' else percent} | {row['classification']} |")
    diagnostic_table = ["| Case | Player | Media | Repeat | Status | Samples | Audio observed | Subtitle timing samples |",
                        "| --- | --- | --- | ---: | --- | ---: | --- | ---: |"]
    for record in specialty:
        item, observed = record["run"], record.get("observed", {})
        audio = ", ".join(observed.get("audio_codecs", [])) or "N/A"
        diagnostic_table.append(f"| {item['case']} | {item['player']} | {item['media']} | {item['repetition']} | "
                                f"{record['status']} | {record['sample_count']} | {audio} | "
                                f"{observed.get('subtitle_timing_samples', 'N/A')} |")
    limits = [f"- {k} · {v['status']} · {v.get('reason', v.get('source', ''))}"
              for k, v in caps.items() if isinstance(v, dict) and k != "players"]
    reasons = Counter(row["reason"] for row in gaps if row["reason"])
    limits.extend(f"- {text} ({count} metric cells)" for text, count in reasons.items())
    md(path, "COMPARISON.md", [
        "# Aniscr Benchmark 2.0", "", "## Executive Summary", "",
        f"- Run `{run_id}` · **{status}**", f"- Standard rounds {len(standard)}/72 · {counts}",
        f"- Standard samples {summary['standard_samples']}/4320",
        f"- Specialty rounds {len(specialty)}/{len(protocol['diagnostics'])} · {special_counts}",
        f"- Comparable metric cells {comparable} · {labels}",
        f"- Evidence-linked diagnostic candidates {len(roadmap)}", *(["- " + reason] if reason else []),
        *([f"- Retest of run {protocol['retest_source_id']} · [adopted and replaced round receipts](retest-provenance.json)"]
          if protocol.get("retest_source_id") else []),
        *(["- [Display retry attempt receipts](retries.json)"] if (path / "retries.json").is_file() else []),
        "", "## Performance Matrix", "", *table,
        "", "## Short diagnostics", "", *diagnostic_table,
        "", "## Performance Gaps", "", "[Gap analysis](PERFORMANCE-GAPS.md)",
        "", "## Bottleneck Analysis", "", "[Measured evidence and attribution](BOTTLENECK-ANALYSIS.md)",
        "", "## Optimization Roadmap", "", "[Candidates and verification](OPTIMIZATION-ROADMAP.md)",
        "", "## Known Limitations", "", *limits, "", "## Reproducibility", "",
        f"- Protocol `{protocol['version']}` · Git `{protocol['git_commit']}`",
        "- Player versions, signatures and hashes in [player.json](player.json).",
        "- Original media hashes in [media.json](media.json).",
        "- Host and displays in [environment.json](environment.json).",
        "- Command lines in [commands.json](commands.json) and each round.",
        "- Round status and raw evidence paths in [validation.json](validation.json).",
        "- Integrity index in [SHA256SUMS](SHA256SUMS).",
    ])
    gap_lines = ["# Performance Gaps", "",
                 "Comparison uses IINA as the reference. Zero IINA values have no relative percentage.",
                 "Ranges and practical thresholds are descriptive. Separately archived repetitions remain available.",
                 "", *table, "", "## Repetitions and variability", ""]
    for row in gaps:
        if row["Aniscr"]["trials"] or row["IINA"]["trials"]:
            gap_lines += [f"### {row['media']} · {row['mode']} · {row['metric']}", "",
                          f"- Aniscr repeats {row['Aniscr']['values']} · range/median {fmt(row['Aniscr']['variability_pct'])}%",
                          f"- IINA repeats {row['IINA']['values']} · range/median {fmt(row['IINA']['variability_pct'])}%",
                          f"- Decision {row['classification']} · {row['reason'] or 'Observed repeat ranges and practical floor.'}", ""]
    md(path, "PERFORMANCE-GAPS.md", gap_lines)
    bottleneck = ["# Bottleneck Analysis", ""]
    plan = ["# Optimization Roadmap", ""]
    for item in roadmap:
        heading = f"## {item['candidate_id']} · {item['problem']}"
        bottleneck += [heading, "", f"- Attribution {item['confidence']}",
                       f"- Candidate scope {item['suspected_component']}",
                       f"- Measurement {fmt(item['aniscr_measurement'])} vs {fmt(item['iina_measurement'])} {item['unit']}",
                       f"- Profile interpretation {item['profiling_assessment']}",
                       f"- Experiment {item['diagnostic_experiment']}", ""]
        for player, observation in item["profiling_observations"].items():
            entries = {key: value for key, value in observation.items()
                       if key not in ("file", "leaf_sample_counts")}
            if entries:
                values = " · ".join(f"{label} {value}" for label, value in entries.items())
                bottleneck.append(f"- {player} vmmap {values}. [{observation['file']}]({observation['file']})")
            elif observation.get("leaf_sample_counts"):
                active = observation["leaf_sample_counts"][:5]
                values = ", ".join(f"{r['symbol']} ({r['count']})" for r in active)
                bottleneck.append(f"- {player} top sampled leaves {values}. [{observation['file']}]({observation['file']})")
        bottleneck += ["", *[f"- [{ref}]({ref})" for ref in item["supporting_evidence"]], ""]
        plan += [heading, "", *[f"- {k.replace('_', ' ').capitalize()} · {v}"
                                 for k, v in item.items() if k != "candidate_id"], ""]
    if not roadmap:
        message = "No repeatable, comparable Aniscr disadvantage was established by this run."
        bottleneck.append(message)
        plan.append(message)
    md(path, "BOTTLENECK-ANALYSIS.md", bottleneck)
    md(path, "OPTIMIZATION-ROADMAP.md", plan)
    return summary
