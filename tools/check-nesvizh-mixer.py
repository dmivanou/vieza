"""Verify app-mixer PCM measurements from NesvizhAtmosphereUITests."""

import argparse
from collections import defaultdict
import json
from pathlib import Path
import subprocess


def extract_clip(rows, match, source, output):
    blocks = [[]]
    for row in rows:
        if match(row):
            blocks[-1].append(row)
        elif blocks[-1]:
            blocks.append([])
    block = max(blocks, key=lambda part: sum(row["frames"] for row in part))
    assert block, f"No audio window for {output.stem}"
    first, last = block[0], block[-1]
    start = first["endFrame"] - first["frames"]
    end = last["endFrame"]
    subprocess.run(
        ["ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-i", str(source),
         "-af", f"atrim=start_sample={start}:end_sample={end},asetpts=PTS-STARTPTS",
         "-c:a", "pcm_s16le", str(output)], check=True,
    )
    print(f"{output.name}: {(end - start) / first['sampleRate']:.2f} s from the live final-mixer tap")


def settled_bed(row):
    phase = row["phase"]
    return (row["event"] == "mix" and row["engineRunning"] and row["frames"] > 0
            and row.get("rmsDBFS", -120) > -62 and row["gains"][phase] > 0.45
            and all(gain <= 0.02 for name, gain in row["gains"].items() if name != phase))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("probe", type=Path)
    parser.add_argument("--clips", type=Path, help="Extract representative WAV excerpts from the adjacent CAF")
    args = parser.parse_args()
    rows = [json.loads(line) for line in args.probe.read_text().splitlines() if line]
    assert rows, "No mixer measurements"
    graphs = defaultdict(list)
    for row in rows:
        graphs[row["graph"]].append(row)
        assert row["clippedSamples"] == 0 and row["peak"] < 1, row

    phases = {"day", "sunset", "night"}
    original = next(graph for graph in reversed(list(graphs.values()))
                    if {row["phase"] for row in graph if row["event"] == "mix"} == phases)
    mixes = [row for row in original if row["event"] == "mix"]
    first_generation = mixes[0]["generation"]
    for phase in sorted(phases):
        steady = [
            row for row in mixes
            if row["phase"] == phase and row["generation"] == first_generation and settled_bed(row)
        ]
        assert steady, f"No distinct settled audio for {phase}"
        print(f"{phase}: peak {max(row['peak'] for row in steady):.4f}, "
              f"RMS {min(row['rmsDBFS'] for row in steady):.1f}…{max(row['rmsDBFS'] for row in steady):.1f} dBFS")

    def close_day(row):
        return (row["phase"] == "day" and row["generation"] == first_generation
                and row["frames"] > 0 and row["proximity"] > 0.85 and row.get("rmsDBFS", -120) > -62)

    park = [row for row in mixes if close_day(row) and row["city"] < 0.15
            and row["street"] < 0.05 and row["wind"] > 0.55]
    town = [row for row in mixes if close_day(row) and row["city"] > 0.85
            and row["street"] > 0.55 and row["wind"] < 0.22]
    assert park and town, "Did not measure distinctly weighted park and city playback"
    print(f"Park gains wind/street {park[-1]['wind']:.2f}/{park[-1]['street']:.2f}")
    print(f"City gains wind/street {town[-1]['wind']:.2f}/{town[-1]['street']:.2f}")

    for reason in ("mute", "background", "map-exit"):
        stop = next(i for i, row in enumerate(original) if row["event"] == f"stop-{reason}")
        quiet = next(i for i in range(stop + 1, len(original)) if original[i]["event"] == f"quiet-{reason}")
        stopped, silent = original[stop], original[quiet]
        assert not silent["engineRunning"] and silent["frames"] == 0 and silent["peak"] == 0, silent
        assert silent["endFrame"] == stopped["endFrame"], silent
        if reason != "map-exit":
            assert any(row["generation"] == stopped["generation"] + 1 and settled_bed(row)
                       for row in original[quiet + 1:])
        print(f"{reason}: zero rendered samples in the quiet window")

    subsequent = list(graphs.values())[list(graphs.values()).index(original) + 1:]
    reentered = [graph for graph in subsequent
                 if any(row["phase"] == "day" and row["generation"] == 1 and settled_bed(row) for row in graph)]
    assert reentered, "No fresh graph after re-entering the map"
    print("Re-entry uses a fresh graph. Clipped samples: 0.")

    if args.clips:
        args.clips.mkdir(parents=True, exist_ok=True)
        source = args.probe.parent / f"nesvizh-{original[0]['graph']}.caf"
        for phase in sorted(phases):
            extract_clip(
                original,
                lambda row: (row["event"] == "mix" and row["phase"] == phase
                             and row["generation"] == first_generation and row["city"] < 0.15
                             and row["proximity"] > 0.85 and row["frames"] > 0
                             and row["gains"].get(phase, 0) > 0.50),
                source, args.clips / f"{phase}-park.wav",
            )
        extract_clip(original, lambda row: row in town, source, args.clips / "day-square.wav")


if __name__ == "__main__":
    main()
