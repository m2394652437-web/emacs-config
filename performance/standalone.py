"""Run under xvfb-run -a, alternating standalone builds and Org workloads."""
import os
from pathlib import Path
from statistics import median
from subprocess import check_output
from tempfile import TemporaryDirectory

samples = {}
with TemporaryDirectory() as tmp:
    result = Path(tmp) / "result"
    for version in ("text", "dispatch", "dispatch", "text") * 3:
        exe = f".perf-build/{version}-build/src/emacs"
        data = samples.setdefault(version, {})
        for name, files in (("home", []), ("code", ["init.el"])):
            result.unlink(missing_ok=True)
            check_output([exe, *files, "-l", "performance/standalone.el"], timeout=20,
                         env=dict(os.environ, DISPLAY_RESULT=str(result), GSETTINGS_BACKEND="memory"))
            data.setdefault(name, []).append(float(result.read_text()))
        for args in (["-l", "performance/bench.el"],
                     ["-l", "early-init.el", "-l", "init.el", "-f", "my/compile-edit-functions",
                      "-l", "performance/list-edit.el", "-l", "performance/join-lines.el"]):
            out = check_output([exe, "-Q", "--batch", *args], text=True, timeout=30)
            for line in out.splitlines():
                if line.endswith(" ms"):
                    key, value, _ = line.rsplit(" ", 2)
                    key = key.split("\x1b\\")[-1]
                    data.setdefault(key, []).append(float(value))
for key in samples["text"]:
    a, b = [median(samples[v][key]) for v in ("text", "dispatch")]
    print(f"{key}: {a:.3f} -> {b:.3f} ms ({100*(b/a-1):+.1f}%)")
