"""Independent 30 s scoring of NOOP intervals against Walch et al. sleep-accel v1.0.0.

Usage: python3 validate_predictions.py DATASET_ROOT predictions.csv
Input is public reference data, not a NOOP database. See README for attribution.
"""
import argparse
import csv
from collections import Counter, defaultdict
from itertools import groupby
from pathlib import Path
from statistics import mean

STAGES = ("wake", "light", "light", "deep", "deep", "rem")


def read_predictions(path):
    predictions = defaultdict(dict)
    with path.open() as file:
        for row in csv.DictReader(file):
            start, end = int(row["start"]), int(row["end"])
            if start % 30 or end % 30 or end <= start or row["stage"] not in STAGES:
                raise ValueError(row)
            night = predictions[row["subject"]]
            for ts in range(start, end, 30):
                if ts in night:
                    raise ValueError(f"Overlapping predictions at {ts}")
                night[ts] = row["stage"]
    return predictions


def score(root, path):
    predictions = read_predictions(path)
    files = sorted((root / "labels").glob("*_labeled_sleep.txt"))
    subjects = {file.name.split("_")[0] for file in files}
    if not subjects or predictions.keys() - subjects:
        raise ValueError("Check the sleep-accel root and prediction IDs")
    pairs = Counter()
    errors = []
    scored = bouts = detected = 0
    for file in files:
        pred = predictions[file.name.split("_")[0]]
        truth = {}
        for line in file.read_text().splitlines():
            ts, code = map(int, line.split())
            if ts % 30 or ts in truth:
                raise ValueError(line)
            if 0 <= code < len(STAGES):
                truth[ts] = STAGES[code]
        scored += len(truth)
        paired = truth.keys() & pred.keys()
        pairs.update((truth[t], pred[t]) for t in paired)
        if paired:
            errors.append(sum(int(pred[t] == "wake") - int(truth[t] == "wake") for t in paired) / 2)
        # Interior reference wake runs >=10 minutes, flanked by sleep. Break on
        # unscored epochs. Count a hit only if >=half the run was called wake.
        grid = range(min(truth), max(truth) + 30, 30)
        for stage, times in groupby(grid, truth.get):
            run = list(times)
            if stage != "wake" or len(run) < 20:
                continue
            if all(truth.get(t) in ("light", "deep", "rem") for t in (run[0] - 30, run[-1] + 30)):
                bouts += 1
                detected += 2 * sum(pred.get(t) == "wake" for t in run) >= len(run)
    if not pairs:
        raise ValueError("No paired epochs")
    print(f"{len(errors)}/{len(files)} nights, {sum(pairs.values())}/{scored} epochs paired")
    for stage in dict.fromkeys(STAGES):
        tp = pairs[stage, stage]
        actual = sum(n for (a, _), n in pairs.items() if a == stage)
        called = sum(n for (_, b), n in pairs.items() if b == stage)
        print(f"{stage} correct={tp} actual={actual} predicted={called}")
    print(f"Mean paired wake error {mean(errors):+.2f} min, prolonged interruptions {detected}/{bouts}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("predictions", type=Path)
    args = parser.parse_args()
    score(args.root, args.predictions)
