"""Synthesize the original offline Mir ambience. Requires numpy and ffmpeg."""
import argparse
import subprocess
import tempfile
import wave
from pathlib import Path

import numpy as np

RATE = 24000
ROOT = Path(__file__).resolve().parents[1]
RNG = np.random.default_rng(2053)


def noise(count, low, high):
    """Periodic filtered noise, so the end joins the start of each bed."""
    f = np.fft.rfftfreq(count, 1 / RATE)
    response = (f / (low + f)) ** 2 * (1 + (f / high) ** 2) ** -1.8
    noise = np.fft.irfft(np.fft.rfft(RNG.normal(size=count)) * response, n=count)
    return noise / noise.std()


def lay(destination, start, phrase):
    index = round(start * RATE)
    offsets = (index + np.arange(len(phrase))) % len(destination)
    destination[offsets] += phrase


def bird_call(base, syllables, interval):
    count = round(interval * (syllables + 1) * RATE)
    output = np.zeros(count)
    for note in range(syllables):
        length = RNG.uniform(0.075, 0.14)
        t = np.arange(round(length * RATE)) / RATE
        p = t / length
        f = base * (0.82 + 0.33 * np.sin(np.pi * p) + 0.09 * note)
        phase = 2 * np.pi * np.cumsum(f) / RATE
        pulse = np.sin(np.pi * p) ** 1.8 * (np.sin(phase) + 0.18 * np.sin(phase * 2.02))
        lay(output, note * interval, pulse * RNG.uniform(0.70, 1))
    return output


def bed(kind):
    duration = 32
    count = duration * RATE
    t = np.arange(count) / RATE
    gusts = 0.62 + 0.22 * np.sin(2 * np.pi * t * 3 / duration)
    gusts += 0.12 * np.sin(2 * np.pi * t * 7 / duration + 1.4)
    mix = (0.042 * noise(count, 75, 560) + 0.014 * noise(count, 360, 2100)) * gusts
    times = {
        "day": (2.2, 5.8, 10.4, 15.7, 21.1, 26.2, 29.3),
        "sunset": (7.4, 23.5),
        "night": (19.2,),
    }
    for i, start in enumerate(times[kind]):
        base = RNG.uniform(1620, 2800) if kind != "night" else 1050
        loudness = 0.066 if kind == "day" else 0.032
        lay(mix, start, loudness * bird_call(base, 2 + i % 3, 0.18))
    if kind != "day":
        for frequency, gap, start in ((3640, 1.27, 0.4), (4170, 2.14, 1.04), (4860, 3.03, 1.7)):
            while start < duration - 0.5:
                n = np.arange(0, 0.28, 1 / RATE)
                pulse = np.maximum(0, np.sin(2 * np.pi * n * 19)) ** 3
                chirp = np.sin(2 * np.pi * (frequency * n + 60 * n ** 2))
                loudness = 0.026 if kind == "sunset" else 0.042
                lay(mix, start, loudness * pulse * chirp * np.sin(np.pi * n / 0.28))
                start += gap * RNG.uniform(0.82, 1.23)
    return mix


def traffic():
    duration = 5.4
    n = round(duration * RATE)
    t = np.arange(n) / RATE
    # Doppler shift, a broad tyre hiss and a quieter engine harmonic ladder.
    pitch = 93 - 29 / (1 + np.exp(-(t - duration / 2) * 3.2))
    phase = 2 * np.pi * np.cumsum(pitch) / RATE
    motor = sum(a * np.sin(phase * i) for i, a in enumerate((0, .16, .089, .033, .026)))
    tyre = .12 * noise(n, 170, 1150) + .037 * noise(n, 950, 3600)
    return (motor + tyre) * np.sin(np.pi * t / duration) ** 1.8


def write_wave(path, samples):
    with wave.open(str(path), "wb") as out:
        out.setnchannels(1 if samples.ndim == 1 else samples.shape[1])
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes((np.clip(samples, -0.99, 0.99) * 32767).astype("<i2").tobytes())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--examples", type=Path)
    args = parser.parse_args()
    car = traffic()
    tracks = {kind: bed(kind) for kind in ("day", "sunset", "night")}
    tracks["car"] = car
    with tempfile.TemporaryDirectory() as temp:
        for kind, samples in tracks.items():
            wav = Path(temp) / f"{kind}.wav"
            write_wave(wav, samples)
            subprocess.run(
                ["ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-i", str(wav),
                 "-map_metadata", "-1", "-c:a", "alac", "-fflags", "+bitexact",
                 str(ROOT / "App" / "Resources" / f"Mir-ambience-{kind}.m4a")],
                check=True,
            )
    if args.examples:
        args.examples.mkdir(parents=True, exist_ok=True)
        for kind in ("day", "sunset", "night"):
            clip = np.tile(tracks[kind][: 17 * RATE, None] * .68, (1, 2))
            if kind == "day":
                pan = np.linspace(-.63, .81, len(car))
                left = np.sqrt((1 - pan) / 2)
                right = np.sqrt((1 + pan) / 2)
                clip[9 * RATE : 9 * RATE + len(car)] += (car * .36)[:, None] * np.stack((left, right), axis=1)
            write_wave(args.examples / f"sound-{kind}.wav", clip)


if __name__ == "__main__":
    main()
