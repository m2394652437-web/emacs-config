"""Compare alternating samples for interpreter and general operations."""
from statistics import median
from subprocess import check_output
from time import perf_counter

samples = {}
for version in ("text", "dispatch", "dispatch", "text") * 2:
    exe = [f".perf-build/{version}-build/src/emacs", "-Q", "--batch"]
    start = perf_counter()
    check_output(exe + ["-l", "early-init.el", "-l", "init.el", "-f", "my/compile-edit-functions"])
    data = samples.setdefault(version, {})
    data.setdefault("startup", []).append(1000 * (perf_counter() - start))
    for suite in ("dispatch", "search-bench"):
        for line in check_output(exe + ["-l", f"performance/{suite}.el"], text=True).splitlines():
            key, value, unit = line.rsplit(" ", 2)
            data.setdefault(key, []).append(float(value))
for key in samples["text"]:
    a, b = (median(samples[v][key]) for v in ("text", "dispatch"))
    print(f"{key} {a:.3f} -> {b:.3f} ms ({100*(b/a-1):+.1f}%)")
