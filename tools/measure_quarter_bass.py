"""Regenerate numbered bass attacks in source microseconds, independently of the game.

Run from the project root with PyAV, NumPy and SciPy installed:
    python tools/measure_quarter_bass.py > song_quarter_bass_us.json

Each tempo below selects the recording's approximate quarter-note counting rate.
Short overlapping windows follow its changing phase. Only strong, unambiguous
bass transients near the local quarter pulse are annotated. The measured
instant is the interpolated 20% leading edge of the 35–155 Hz bass attack.
Some quarters have no such onset. A mixed recording has no unique authored
note timestamp at which every instrument starts.
"""

import json
import sys
from pathlib import Path

import av
import numpy as np
from scipy.signal import butter, find_peaks, sosfilt

TEMPOS = {"Electric Dreams": 118, "The Descent Loop": 116.74, "夜明けごっこ": 142.02, "마음대로 안 되나요": 161.18}


def bass_rises(path):
    with av.open(str(path)) as container:
        resample = av.AudioResampler(format="fltp", layout="stereo", rate=8000)
        audio = np.concatenate([
            block.to_ndarray() for frame in container.decode(audio=0) for block in resample.resample(frame)
        ], axis=1)
    filtered = sosfilt(butter(2, [35, 155], fs=8000, btype="bandpass", output="sos"), audio)
    windows = filtered[:, :filtered.shape[1] // 16 * 16].reshape(2, -1, 16)
    level = np.sqrt(np.mean(windows ** 2, axis=(0, 2)))
    novelty = np.maximum(0, level - np.roll(level, 5))
    novelty[:5] = 0
    peaks, _ = find_peaks(novelty, distance=45, prominence=np.quantile(novelty, 0.8))
    times = []
    strength = []
    for peak in peaks:
        left = max(0, peak - 18)
        floor = level[left:peak].min()
        threshold = floor + 0.20 * (level[peak] - floor)
        below = np.flatnonzero(level[left:peak] < threshold)
        if len(below):
            i = left + below[-1]
            fraction = (threshold - level[i]) / (level[i + 1] - level[i])
            times.append((i + fraction - 0.5) * 0.002)
            strength.append(novelty[peak])
    return np.array(times), np.array(strength)


def local_quarters(times, strength, period):
    half = period / 2
    states = np.arange(72) * (period / 72)
    centers = np.arange(0, times[-1] + 2, 2)
    transitions = (states[:, None] - states[None, :] + half) % period - half
    previous = np.zeros(len(states))
    predecessors = []
    for center in centers:
        nearby = abs(times - center) < 3.5
        residual = (times[nearby, None] - states + half) % period - half
        weights = strength[nearby] ** 1.5
        score = (np.exp(-0.5 * (residual / 0.013) ** 2) * weights[:, None]).sum(0) / max(1e-9, weights.sum())
        paths = previous[:, None] - 0.12 * (transitions / 0.028) ** 2
        predecessors.append(paths.argmax(0))
        previous = score + paths.max(0)
    state = np.argmax(previous)
    path = []
    for back in reversed(predecessors):
        path.append(state)
        state = back[state]
    phase = np.unwrap(states[path[::-1]] / period * 2 * np.pi) * period / (2 * np.pi)
    position = times - np.interp(times, centers, phase)
    beats = np.rint(position / period).astype(int)
    return beats, abs(position - beats * period)


def measure(song, bpm):
    times, strength = bass_rises(Path("Songs") / song / (song + ".mp3"))
    period = 60 / bpm
    beats, residual = local_quarters(times, strength, period)
    hits = []
    for i, time in enumerate(times):
        if residual[i] > 0.10 * period or strength[i] < np.quantile(strength[abs(times - time) < 2.5], 0.65):
            continue
        rivals = (beats == beats[i]) & (residual < 0.15 * period) & (strength > strength[i] * 0.6)
        if np.count_nonzero(rivals) == 1:
            hits.append([int(beats[i]), round(time * 1e6)])
    return hits


if __name__ == "__main__":
    sections = []
    for song, tempo in TEMPOS.items():
        if song == "The Descent Loop" and not (Path("Songs") / song / (song + ".mp3")).exists():
            print(f"{song}: keeping archived annotations (no audio)", file=sys.stderr)
            fixture = Path(__file__).resolve().parents[1] / "tests/fixtures/song_quarter_bass_us.json"
            hits = json.loads(fixture.read_text(encoding="utf8"))[song]
        else:
            hits = measure(song, tempo)
        rows = [", ".join(json.dumps(hit) for hit in hits[i:i + 6]) for i in range(0, len(hits), 6)]
        sections.append(json.dumps(song, ensure_ascii=False) + ": [\n\t\t" + ",\n\t\t".join(rows) + "\n\t]")
    print("{\n\t" + ",\n\t".join(sections) + "\n}")
