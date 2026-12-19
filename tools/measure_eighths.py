"""Number strong eighth-note attacks independently of the chart and BPM detector.

Run from the repository root with NumPy, SciPy and PyAV:
    godot --headless --path . --script tests/eighth_note_playback.gd -- --dump-dry .tools/dry
    python tools/measure_eighths.py .tools/dry --output tests/fixtures/song_eighths_us.json

The manifest supplies audio paths and sample-rate conversions. Each output
row is [eighth index, source time in microseconds].

The original quarter annotations fix the pulse numbering on older songs.
For those songs, look for actual attacks between the quarters, including
when a quarter is missing. A straight line between observations is only a
search window, never a timestamp. No timestamp is emitted for a rest or an
ambiguous attack. Test coverage of clap scheduling is measured separately.
"""

import argparse
import json
import sys
from pathlib import Path

import numpy as np
from scipy.signal import butter, find_peaks, sosfilt

from measure_quarter_bass import TEMPOS, bass_rises

FIXTURES = Path(__file__).resolve().parents[1] / "tests" / "fixtures"
SUNSET = "해가 지는 게 아쉬웠는데"
RATE = 44100

# Counted from the dry audio. The first accent plus the recurring midrange
# and percussion interval identify the train even when the hats accent the
# other half of the beat (Neon Nights). Times here are output milliseconds.
TRAINS = {
    "Castle of Drazel": (256, 120),
    "Keep Me Jumping": (21, 120),
    "Neon Nights": (24, 120),
    "Spin Me Around": (25, 120),
    "ぼくのかみさま": (86, 140),
    "影だけ笑う": (375, 120),
}


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def between(quarters):
    for (first, a), (last, b) in zip(quarters, quarters[1:]):
        if last - first <= 6:
            for beat in range(first, last):
                yield 2 * beat + 1, a + (beat + 0.5 - first) * (b - a) / (last - first)


def bass_offbeats(path, quarters):
    # Same 35–155 Hz leading edge and local 65th percentile as the
    # quarter-note annotations, measured on the decoded source clock.
    times, strength = bass_rises(path)
    for index, center in between(quarters):
        distance = abs(times - center / 1e6)
        near = np.flatnonzero(distance <= 0.020)
        if not len(near):
            continue
        best = near[np.argmax(strength[near])]
        local = strength[abs(times - times[best]) < 2.5]
        rivals = (distance <= 0.060) & (strength > 0.6 * strength[best])
        if strength[best] >= np.quantile(local, 0.65) and np.count_nonzero(rivals) == 1:
            yield [index, round(times[best] * 1e6)]


def treble_envelope(stereo, frequencies):
    band = sosfilt(butter(2, frequencies, fs=RATE, btype="bandpass", output="sos"), stereo, axis=0)
    bins = np.rint(np.arange(int(len(stereo) / RATE * 1000) + 1) * (RATE / 1000)).astype(int)
    energy = np.r_[0.0, np.cumsum((band * band).mean(axis=1))]
    rms = np.sqrt(np.diff(energy[bins]) / np.diff(bins))
    level = np.convolve(rms, np.ones(3) / 3, "same")
    return rms, level - np.roll(level, 8)


def quiet_peak(envelope, center):
    rms, rise = envelope
    start = center - 13
    peak = start + np.argmax(rise[start:center + 14])
    baseline = np.mean(rms[center - 25:center - 7])
    if baseline > 0 and rise[peak] >= 0.5 * baseline:
        return peak
    return None


def treble_hits(path, ratio, song, quarters):
    # Same dry output landmark as tools/measure_pure_pulse.py. The drum
    # references on Sunset are for quarter notes. The offbeats are hats.
    stereo = np.memmap(path, dtype="<f4", mode="r").reshape(-1, 2)
    main = treble_envelope(stereo, [4200, 12000])
    _, rise = main
    # Preserve the additional independently annotated attacks on the
    # 250 ms train, including the quiet breakdown and the final fade.
    upper = treble_envelope(stereo, [8500, 16000]) if song == "Spin Me Around" else None
    peaks, _ = find_peaks(rise, prominence=0.0005, height=0.0005, distance=12)
    if song in TRAINS:
        first, bpm = TRAINS[song]
        train = np.arange(first, len(rise), 30000 / bpm)
        if song == "影だけ笑う":
            # The opening accelerates. Count the audible strikes at 0.448,
            # 4.421, 8.418 and 10.377 s before the regular pulse settles.
            # These only center the search windows in the dry recording.
            train += np.interp(np.arange(len(train)), [0, 16, 32, 40], [73, 46, 43, 2])
        centers = enumerate(train)
    else:
        centers = ((i, us / (1000 * ratio)) for i, us in between(quarters))
    for index, center in centers:
        candidates = peaks[abs(peaks - center) <= 24]
        strong = candidates[rise[candidates] >= 0.003]
        if len(strong):
            i = strong[np.argmax(rise[strong])]
            if np.count_nonzero(rise[candidates] > 0.65 * rise[i]) > 1:
                if upper is None:
                    continue
                # Two accents overlap. Pick the strong one on the counted pulse.
                i = strong[np.argmin(abs(strong - center))]
        elif upper is not None:
            i = quiet_peak(main, round(center))
            other = quiet_peak(upper, round(center))
            if i is None or other is None or abs(i - other) > 2:
                continue
        else:
            continue
        delta = 0.5 * (rise[i - 1] - rise[i + 1]) / (rise[i - 1] - 2 * rise[i] + rise[i + 1])
        yield [index, round((i + delta) * 1000 * ratio)]


def measure(directory):
    manifest = read(directory / "manifest.json")
    bass = read(FIXTURES / "song_quarter_bass_us.json")
    malf = read(FIXTURES / "malf_quarter_attacks_us.json")
    dry_quarters = {
        "RITEX": read(FIXTURES / "pure_pulse_quarters_us.json"),
        "MAL-F": malf["body"] + malf["outro"],
    }
    # tools/generate_sample.py schedules 68 pairs of hats before the tail.
    hat_frames = [round(i * 0.5 * (60 / 112) * RATE) for i in range(136)]
    results = {"First Echo": [[i, round(frame * 1e6 / RATE)] for i, frame in enumerate(hat_frames)]}
    for song in sorted(set(TEMPOS) | set(TRAINS) | set(dry_quarters) | {SUNSET}):
        if song in {"The Descent Loop", "ぼくのかみさま"} and song not in manifest:
            print(f"{song}: keeping archived annotations (no dry audio)", file=sys.stderr)
            results[song] = read(FIXTURES / "song_eighths_us.json")[song]
            continue
        info = manifest[song]
        ratio = info["ratio"]
        if info["rate"] != RATE:
            raise ValueError("Record the dry tracks at 44100 Hz.")
        if song in bass:
            quarters = bass[song]
            more = bass_offbeats(Path(info["path"].removeprefix("res://")), quarters)
        else:
            if song == SUNSET:
                quarters = [[i, round(t * 1e6)] for i, t in read(FIXTURES / "sunset_drum_pulses.json")]
            else:
                quarters = [[i, round(t * ratio)] for i, t in dry_quarters.get(song, [])]
            more = treble_hits(directory / (song + ".f32"), ratio, song, quarters)
        hits = [[2 * i, t] for i, t in quarters]
        hits.extend(more)
        hits.sort()
        if not any(i % 2 for i, _ in hits) or not any(i % 2 == 0 for i, _ in hits):
            raise ValueError(f"{song}: expected both quarters and offbeats")
        if any(j <= i or b <= a for (i, a), (j, b) in zip(hits, hits[1:])):
            raise ValueError(f"{song}: nonmonotone attack numbers or times")
        results[song] = hits
    return results


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dry", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    sections = []
    for song, hits in measure(args.dry).items():
        print(song, len(hits), "attacks,", sum(i % 2 for i, _ in hits), "offbeats", file=sys.stderr)
        rows = [", ".join(json.dumps(h) for h in hits[i:i + 6]) for i in range(0, len(hits), 6)]
        sections.append(json.dumps(song, ensure_ascii=False) + ": [\n\t\t" + ",\n\t\t".join(rows) + "\n\t]")
    data = "{\n\t" + ",\n\t".join(sections) + "\n}\n"
    if args.output:
        args.output.write_text(data, encoding="utf-8", newline="\n")
    else:
        sys.stdout.buffer.write(data.encode("utf-8"))
