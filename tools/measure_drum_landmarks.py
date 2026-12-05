"""Regenerate the audio-only reference points used by song_grid_benchmark.gd.

Run from the project root with PyAV, NumPy and SciPy installed. Writes JSON
to stdout. The benchmark uses the frozen measurements in tests/fixtures.
"""

import argparse
import json
from pathlib import Path

import av
import numpy as np
from scipy.signal import butter, find_peaks, sosfilt


def excerpt_landmarks(envelope, peaks, novelty, start):
    attacks = peaks[(peaks >= start) & (peaks < start + 8000)]
    if len(attacks) < 5:
        return []
    weights = novelty[attacks] ** 2
    seconds = attacks * 0.002
    tempos = np.arange(65, 161, 0.1)
    phases = np.exp(2j * np.pi * seconds[:, None] * (tempos / 60))
    sums = (phases * weights[:, None]).sum(axis=0)
    best = np.argmax(abs(sums))
    period = 60 / tempos[best]
    offset = np.angle(sums[best]) * period / (2 * np.pi)
    distance = abs((seconds - offset + 0.5 * period) % period - 0.5 * period)
    selected = attacks[(distance < 0.035) & (weights > np.quantile(weights, 0.55))]
    marks = []
    for peak in selected:
        start = max(0, peak - 18)
        floor = np.min(envelope[start:peak])
        threshold = floor + 0.20 * (envelope[peak] - floor)
        earlier = np.flatnonzero(envelope[start:peak + 1] <= threshold)
        if len(earlier):
            marks.append(round((start + earlier[-1]) * 0.002, 4))
    return marks


def measure(path, fractions=(0.12, 0.48, 0.82)):
    with av.open(str(path)) as container:
        resampler = av.AudioResampler(format="fltp", layout="stereo", rate=8000)
        audio = np.concatenate([
            chunk.to_ndarray()
            for frame in container.decode(audio=0)
            for chunk in resampler.resample(frame)
        ], axis=1)
    filtered = sosfilt(butter(2, [35, 155], fs=8000, btype="bandpass", output="sos"), audio)
    windows = filtered[:, :filtered.shape[1] // 16 * 16].reshape(2, -1, 16)
    envelope = np.sqrt(np.mean(windows ** 2, axis=(0, 2)))
    novelty = np.maximum(0, envelope - np.roll(envelope, 5))
    novelty[:5] = 0
    peaks, _ = find_peaks(novelty, distance=78, prominence=np.quantile(novelty, 0.88))
    return [
        excerpt_landmarks(envelope, peaks, novelty, int(fraction * len(envelope)))
        for fraction in fractions
    ]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--additional", action="store_true", help="Measure the 25%, 60% and 72% excerpts.")
    args = parser.parse_args()
    fractions = (0.25, 0.60, 0.72) if args.additional else (0.12, 0.48, 0.82)
    results = {path.stem: measure(path, fractions) for path in sorted(Path("Songs").glob("*/*.mp3"))}
    print(json.dumps(results, ensure_ascii=False, indent=2))
