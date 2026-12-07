"""Validate one QA scene run and summarize its sampled process footprint and thermal state."""
import argparse
import collections
import json
from pathlib import Path


def summarize(path, allow_smoke):
    rows = [json.loads(line) for line in path.read_text().splitlines()]
    if not rows or rows[0]["event"] != "run_started" or rows[-1]["event"] != "run_completed":
        raise ValueError("missing start or successful completion")
    meta = rows[0]
    for key in ("schema", "runID", "buildNumber", "scene", "timing", "cameraMode"):
        if any(row[key] != meta[key] for row in rows):
            raise ValueError(f"inconsistent {key}")
    if meta["schema"] != 1:
        raise ValueError("unsupported report schema")
    if meta["timing"] == "smoke" and not allow_smoke:
        raise ValueError("smoke run is excluded from hardware comparison")
    if any(a["elapsedSeconds"] > b["elapsedSeconds"] for a, b in zip(rows, rows[1:])):
        raise ValueError("non-monotonic elapsed time")
    if any("physicalFootprintBytes" not in row for row in rows):
        raise ValueError("physical footprint unavailable for one or more readings")

    residuals = [row for row in rows if row["event"] == "closed_residual"]
    cycles = 2 if meta["timing"] == "smoke" else 10
    if [row.get("cycle") for row in residuals] != list(range(1, cycles + 1)):
        raise ValueError(f"expected {cycles} closed-map readings")
    samples = [row for row in rows if row["event"] == "sample"]
    if not any(row["phase"] == "idle" for row in samples) or not any(row["phase"] == "active" for row in samples):
        raise ValueError("missing periodic idle or active samples")

    peak = max(row["physicalFootprintBytes"] for row in rows)
    if rows[-1]["sampledPeakBytes"] != peak:
        raise ValueError("reported peak differs from the largest recorded footprint")
    thermal_time = collections.defaultdict(float)
    for earlier, later in zip(rows, rows[1:]):
        thermal_time[earlier["thermalState"]] += later["elapsedSeconds"] - earlier["elapsedSeconds"]

    phase_starts = [row for row in rows if row["event"] == "phase_started"]
    phase_duration = {
        earlier["phase"]: later["elapsedSeconds"] - earlier["elapsedSeconds"]
        for earlier, later in zip(phase_starts, phase_starts[1:])
        if earlier["phase"] in {"warmup", "idle", "active"}
    }
    minimums = {"warmup": 0.4, "idle": 0.6, "active": 1.2}
    if meta["timing"] != "smoke":
        minimums = {"warmup": 30, "idle": 60, "active": 900}
    if any(phase_duration.get(phase, 0) < minimum - 0.05 for phase, minimum in minimums.items()):
        raise ValueError("warmup, idle or active interval too short")

    mib = 1024 * 1024
    print(f"{meta['scene']} · build {meta['buildNumber']} · {meta['cameraMode']} · {meta['timing']}")
    print(f"Duration {rows[-1]['elapsedSeconds']:.1f} s, {len(samples)} periodic samples")
    print(f"Sampled peak {peak / mib:.1f} MiB")
    for phase in ("idle", "active"):
        phase_peak = max(row["physicalFootprintBytes"] for row in rows if row["phase"] == phase)
        print(f"{phase}: {phase_duration[phase]:.1f} s, sampled peak {phase_peak / mib:.1f} MiB")
    print("After close, MiB:", ", ".join(f"{row['physicalFootprintBytes'] / mib:.1f}" for row in residuals))
    labels = {0: "nominal", 1: "fair", 2: "serious", 3: "critical"}
    print("Thermal duration estimate:", ", ".join(
        f"{labels.get(key, str(key))} {duration:.1f} s" for key, duration in sorted(thermal_time.items())
    ))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("--allow-smoke", action="store_true")
    args = parser.parse_args()
    try:
        summarize(args.report, args.allow_smoke)
    except (ValueError, KeyError, OSError) as error:
        parser.exit(1, f"Invalid run: {error}\n")
