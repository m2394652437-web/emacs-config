"""Measure independent graphical launches through the first forced redisplay."""
from pathlib import Path
import os
import statistics
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
EARLY = """;;; -*- lexical-binding: t; -*-
(setq user-emacs-directory (file-name-as-directory (getenv "BENCH_HOME"))
      package-enable-at-startup nil)
(when (getenv "BENCH_FULL")
  (load (expand-file-name "early-init.el" user-emacs-directory)))
(add-hook 'window-setup-hook
 (lambda ()
   (redisplay t)
   (let ((elapsed (* 1000 (- (float-time) (string-to-number (getenv "BENCH_START")))))
         (name (buffer-name)))
     (unless (and (display-graphic-p) (not init-file-had-error)
                  (or (not (getenv "BENCH_FULL")) (equal name "*dashboard*")))
       (kill-emacs 2))
     (with-temp-file (getenv "BENCH_RESULT")
       (insert (format "%.2f %.2f %s %s" elapsed
                       (* 1000 (float-time (time-subtract after-init-time before-init-time)))
                       window-system name))))
   (kill-emacs)) 99)
"""
INIT = """;;; -*- lexical-binding: t; -*-
(when (getenv "BENCH_FULL")
  (load (expand-file-name "init.el" user-emacs-directory)))
"""


def measure(folder, build, full):
    src = ROOT / ".perf-build" / (build + "-build") / "src"
    result = folder / "result"
    result.unlink(missing_ok=True)
    env = dict(os.environ, BENCH_HOME=str(ROOT), BENCH_RESULT=str(result))
    env.pop("BENCH_FULL", None)
    if full:
        env["BENCH_FULL"] = "1"
    cmd = [src / "emacs", f"--dump-file={src}/preload.pdmp", f"--init-directory={folder}"]
    env["BENCH_START"] = str(time.time())
    subprocess.run(cmd, cwd=ROOT, env=env, check=True, timeout=20)
    row = result.read_text()
    print(build, row, flush=True)
    return [float(x) for x in row.split()[:2]]


with tempfile.TemporaryDirectory() as tmp:
    folder = Path(tmp)
    (folder / "early-init.el").write_text(EARLY)
    (folder / "init.el").write_text(INIT)
    for full in (False, True):
        samples = {"lists": [], "xfast": []}
        for i in range(7):
            for name in (samples if i % 2 == 0 else reversed(samples)):
                sample = measure(folder, name, full)
                if i:
                    samples[name].append(sample)
        for name, rows in samples.items():
            print("median", "dashboard" if full else "minimal", name,
                  "redisplay / init (ms)", *map(statistics.median, zip(*rows)), flush=True)
