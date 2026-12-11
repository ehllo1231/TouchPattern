"""Measure numbered Pure Pulse attacks from a dry, stereo 44100 Hz float32 render.

From the project root, with NumPy and SciPy installed:
    godot --headless --path . --script tests/quarter_note_playback.gd -- --dump-dry pure.f32
    python tools/measure_pure_pulse.py pure.f32 > pure_pulse_quarters_us.json

The reference is the center of the strongest 3 ms high-frequency RMS rise
relative to 8 ms earlier, in the audio output timeline. Annotate the first
accent after the introductory pickup near 0.401 s. Follow the audible
eighth-note train near a 431 ms quarter period through the whole recording.
Number every quarter, including weak beats. Emit an observation only when
that quarter contains a single dominant, measurable attack.
"""

import argparse
import json

import numpy as np
from scipy.signal import butter, find_peaks, sosfilt


def measure(path):
    stereo = np.memmap(path, np.float32, "r").reshape(-1, 2)
    sample_rate = 44100
    band = sosfilt(butter(2, [4200, 12000], fs=sample_rate, btype="bandpass", output="sos"), stereo, axis=0)
    duration = len(stereo) / sample_rate
    edges = np.rint(np.arange(int(duration * 1000) + 1) * (sample_rate / 1000)).astype(int)
    energy = np.r_[0.0, np.cumsum((band * band).mean(axis=1))]
    rms = np.sqrt(np.diff(energy[edges]) / np.diff(edges))
    level = np.convolve(rms, np.ones(3) / 3, "same")
    rise = level - np.roll(level, 8)
    peaks, _ = find_peaks(rise, prominence=0.0005, height=0.0005, distance=12)
    amplitude = rise[peaks]

    # Unwrap the local eighth-note phase in overlapping windows. This allows
    # tempo drift without reassigning the beat number after a missing accent.
    period = 0.431
    first = 0.401
    eighth = period / 2
    centers = np.arange(0, duration + 1.5, 3)
    previous = 0.0
    phases = []
    for center in centers:
        nearby = abs(peaks * 0.001 - center) < 3.5
        times = peaks[nearby] * 0.001
        weights = amplitude[nearby] ** 1.5
        candidates = np.arange(previous - 0.030, previous + 0.031, 0.001)
        distances = (times[:, None] - first - candidates + eighth / 2) % eighth - eighth / 2
        votes = (weights[:, None] * np.exp(-0.5 * (distances / 0.008) ** 2)).sum(axis=0)
        previous = candidates[votes.argmax()]
        phases.append(previous)

    hits = []
    for beat in range(int((duration - first) / period) + 1):
        nominal = first + beat * period
        center = nominal + np.interp(nominal, centers, phases)
        ids = np.flatnonzero(abs(peaks - center * 1000) <= 24)
        if not len(ids):
            continue
        best = ids[np.argmax(amplitude[ids])]
        if amplitude[best] < 0.003:
            continue
        if len(ids) > 1 and np.partition(amplitude[ids], -2)[-2] > 0.65 * amplitude[best]:
            continue
        i = peaks[best]
        shift = 0.5 * (rise[i - 1] - rise[i + 1]) / (rise[i - 1] - 2 * rise[i] + rise[i + 1])
        hits.append([beat, round((i + shift) * 1000)])
    return hits


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pcm")
    hits = measure(parser.parse_args().pcm)
    rows = [", ".join(json.dumps(hit) for hit in hits[i:i + 6]) for i in range(0, len(hits), 6)]
    print("[\n\t" + ",\n\t".join(rows) + "\n]")
