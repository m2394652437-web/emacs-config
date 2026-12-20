"""Summarize the two alternating runs produced by check-pgo.sh."""
import re
import sys
from pathlib import Path
from statistics import mean, median

def results(version):
    data = (Path(sys.argv[1]) / (version + "-build")).read_text()
    samples = {}
    for label, ms in re.findall(r"PERF ([\w-]+) ([\d.]+)", data):
        samples.setdefault(label, []).append(float(ms))
    for line in re.findall(r"^1 5041 \((.*)\)$", data, re.M):
        samples.setdefault("scroll", []).append(1000 * median(map(float, line.split())))
    if len(samples) != 10 or any(len(v) != 2 for v in samples.values()):
        raise ValueError("Incomplete benchmark")
    return {k: mean(v) for k, v in samples.items()}

old, new = results("scroll"), results("pgo")
for k in old:
    print(f"{k} {old[k]:.2f} -> {new[k]:.2f} ms ({100*(new[k]/old[k]-1):+.1f}%)")
