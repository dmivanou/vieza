#!/usr/bin/env python3
"""Export the native screenshots and cut the actual half-turn from a simulator recording."""

import argparse
import json
from pathlib import Path
import shutil
import subprocess


WIDTH, HEIGHT, FPS = 40, 88, 12
SHOTS = ("front", "reverse", "approach", "sweep-end")


def frames(source, *, movie):
    resize = f"scale={WIDTH}:{HEIGHT}"
    filters = f"fps={FPS},{resize}" if movie else resize
    return subprocess.check_output([
        "ffmpeg", "-hide_banner", "-loglevel", "error", "-i", str(source), "-vf", filters,
        "-pix_fmt", "rgb24", "-f", "rawvideo", "-",
    ])


def cut_rotation(output):
    source = output / "raw.mp4"
    raw = frames(source, movie=True)
    size = WIDTH * HEIGHT * 3
    viewport = slice(WIDTH * 3 * 20, WIDTH * 3 * 70)
    reverse = frames(output / "sweep-end.png", movie=False)[viewport]
    front = frames(output / "front.png", movie=False)[viewport]

    def distance(frame, reference):
        return sum(abs(a - b) for a, b in zip(frame, reference)) / len(reference)

    window = [raw[i:i + size][viewport] for i in range(0, len(raw), size)]
    reverse_scores = [distance(frame, reverse) for frame in window]
    match = min(reverse_scores) + 2
    runs = []
    first = None
    for index, score in enumerate(reverse_scores + [float("inf")]):
        if score <= match:
            if first is None:
                first = index
        elif first is not None:
            if index - first >= FPS // 3:
                runs.append((first, index))
            first = None
    if not runs:
        raise SystemExit("The recording has no sustained reverse pose")
    settled, leave = runs[-1]
    start = max(0, settled / FPS - 3.25)
    end = min(leave / FPS - 0.08, settled / FPS + 0.8)
    beginning = window[int(start * FPS)]
    middle = window[int((start + 1.5) * FPS)]
    if distance(beginning, front) >= distance(beginning, reverse) or distance(middle, front) < 4:
        raise SystemExit("The selected interval does not contain the camera turn")

    subprocess.run([
        "ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", str(source), "-vf",
        f"trim=start={start:.3f}:end={end:.3f},setpts=PTS-STARTPTS,fps=30,scale=720:-2", "-an",
        "-c:v", "libx264", "-preset", "fast", "-crf", "19", "-pix_fmt", "yuv420p",
        "-movflags", "+faststart", str(output / "rotation.mp4"),
    ], check=True)
    print(f"{output / 'rotation.mp4'} uses source seconds {start:.3f}–{end:.3f}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    output = parser.parse_args().output
    attachments = output / "attachments"
    captured = set()
    for test in json.loads((attachments / "manifest.json").read_text()):
        for item in test["attachments"]:
            name = item["suggestedHumanReadableName"].split("_", 1)[0]
            if name in SHOTS and not item["isAssociatedWithFailure"]:
                shutil.copyfile(attachments / item["exportedFileName"], output / f"{name}.png")
                captured.add(name)
    if captured != set(SHOTS):
        raise SystemExit(f"Incomplete screenshot set: {sorted(captured)}")
    cut_rotation(output)


if __name__ == "__main__":
    main()
