"""Compare two alternating display.sh runs, including CJK_STRESS."""
import re
import statistics
import sys

samples = {}
with open(sys.argv[1]) as log:
    for line in log:
        if line.strip().endswith("-build"):
            version = line.strip()
        elif line.startswith("(("):
            for case, scroll, edit, jump in re.findall(
                r'\(("[^"]+"|\w+) ([\d.]+) ([\d.]+) ([\d.]+)\)', line
            ):
                samples.setdefault(version, {}).setdefault(case, []).append(
                    tuple(map(float, (scroll, edit, jump)))
                )
base, new = samples
print(base, "->", new, "ms")
for case in samples[base]:
    runs = [samples[v][case] for v in (base, new)]
    if len(runs[0]) != len(runs[1]):
        raise ValueError("Missing sample")
    for label, old, current in zip(("scroll", "edit", "jump"), *[
        list(map(statistics.mean, zip(*group))) for group in runs
    ]):
        print(f"{case} {label} {old:.1f} -> {current:.1f} ({100*(current/old-1):+.1f}%)")
