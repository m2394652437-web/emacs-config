"""Alternate builds on one CPU and report median milliseconds."""
import os
import re
import statistics
import subprocess
from pathlib import Path

os.chdir(Path(__file__).resolve().parent.parent)
os.sched_setaffinity(0, {min(os.sched_getaffinity(0))})
results = {}
for build in ['text', 'lists', 'lists', 'text'] * 3:
    command = [f'.perf-build/{build}-build/src/emacs', '-Q', '--batch']
    def measure(*files):
        args = [arg for file in files for arg in ('-l', file)]
        return subprocess.check_output(command + args, text=True)
    names = [f'{op}-{size}' for size in (4, 24, 256)
             for op in ('length', 'memq', 'assq', 'plist-get')]
    samples = dict(zip(names, measure('performance/lists.el').split(), strict=True))
    mixed = measure('early-init.el', 'init.el', 'performance/mixed.el')
    samples.update(re.findall(r'PERF (\S+) ([\d.]+)', mixed))
    for key, value in samples.items():
        results.setdefault(key, {}).setdefault(build, []).append(float(value))
for key, values in results.items():
    a, b = (statistics.median(values[k]) for k in ('text', 'lists'))
    print(f'{key:16} {a:7.2f} {b:7.2f} {100*(b/a-1):+6.1f}%')
