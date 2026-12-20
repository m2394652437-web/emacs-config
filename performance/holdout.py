"""Alternate builds on startup and workloads excluded from PGO training."""
from statistics import median
from subprocess import check_output, DEVNULL
from time import perf_counter

versions = ["scroll", "pgo"]
times = {v: {} for v in versions}
for i in range(6):
    for v in versions[::(-1 if i % 2 else 1)]:
        exe = f".perf-build/{v}-build/src/emacs"
        cmd = [exe, "-Q", "--batch"]
        start = perf_counter()
        check_output(cmd + ["-l", "early-init.el", "-l", "init.el",
                             "-f", "my/compile-edit-functions"], stderr=DEVNULL)
        times[v].setdefault("startup", []).append(1000 * (perf_counter() - start))
        for line in check_output(cmd + ["-l", "performance/bench.el"], text=True).splitlines():
            name, ms, unit = line.split()
            times[v].setdefault(name, []).append(float(ms))
for key in times["scroll"]:
    old, new = [median(times[v][key]) for v in versions]
    print(f"{key} {old:.2f} -> {new:.2f} ms ({100*(new/old-1):+.1f}%)")
