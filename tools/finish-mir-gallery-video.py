#!/usr/bin/env python3
"""Cut the continuous approach from the native simulator screen recording."""

import argparse
import subprocess
from pathlib import Path


FPS, WIDTH, HEIGHT = 12, 40, 88
VIEWPORT = slice(WIDTH * 3 * 19, WIDTH * 3 * 73)


def decode(source, video=False):
    resize = f"scale={WIDTH}:{HEIGHT}"
    return subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", str(source), "-vf", f"fps={FPS},{resize}" if video else resize,
        "-pix_fmt", "rgb24", "-f", "rawvideo", "-",
    ])


def distance(left, right):
    return sum(abs(a - b) for a, b in zip(left, right)) / len(right)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    raw = args.recording / "raw.mp4"
    video = decode(raw, video=True)
    step = WIDTH * HEIGHT * 3
    frames = [video[i:i + step][VIEWPORT] for i in range(0, len(video), step)]
    first = decode(args.recording / "approach-start.png")[VIEWPORT]
    last = decode(args.recording / "approach-end.png")[VIEWPORT]
    scores = [distance(frame, last) for frame in frames]
    target = min(scores) + 2
    runs = []
    start = None
    for index, score in enumerate(scores + [float("inf")]):
        if score < target:
            if start is None:
                start = index
        elif start is not None:
            if index - start >= 4:
                runs.append((start, index))
            start = None
    if not runs:
        raise SystemExit("The threshold pose was not reached in the recording")
    reached, left = runs[-1]
    start = max(0, reached / FPS - 4.1)
    end = min(reached / FPS + 0.8, left / FPS - 0.08)
    beginning = frames[int(start * FPS)]
    if distance(beginning, first) >= distance(beginning, last):
        raise SystemExit("The clip does not begin on the approach side")
    subprocess.run([
        "ffmpeg", "-v", "error", "-y", "-i", str(raw), "-vf",
        f"trim=start={start:.3f}:end={end:.3f},setpts=PTS-STARTPTS,fps=30,scale=720:-2",
        "-an", "-c:v", "libx264", "-crf", "19", "-preset", "fast", "-pix_fmt", "yuv420p",
        "-movflags", "+faststart", str(args.output),
    ], check=True)
    print(f"Recorded source interval {start:.3f}–{end:.3f}s")


if __name__ == "__main__":
    main()
