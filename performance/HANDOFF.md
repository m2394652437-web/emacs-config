# GNU Emacs 31.1 性能优化交接

2026-12-20 核对，工作目录为 `/home/mm/.emacs.d`。目标是缩短日常开窗和文件加载时间，降低输入与滚动延迟。范围仅限 GNU Emacs。

## 当前运行状态

- **默认和运行中的守护进程均为 `text-build`**。已通过 `emacsclient` 查询实际的 `invocation-directory`。旧记录中的 `damage-build` 已过时。
- `~/.local/bin/emacs` 和 `~/.local/bin/emacsclient` 分别链接到仓库里的 `bin/emacs-fast` 和 `bin/emacsclient-fast`。桌面入口 `~/.local/share/applications/emacs.desktop` 调用前者，用户服务 `emacs-daemon.service` 通过 `--daemon` 启动。
- **当前普通 `emacs` 直接启动独立进程**。要复用守护进程可用 `emacsclient -c -n 文件名`。历史上首页 143～221 ms、打开代码 161～288 ms 来自预热后的 Xvfb 客户端实验，不能当作当前桌面图标的启动成绩。
- `dispatch-build` 为候选版，已核对可以批处理启动，尚未切换。系统版 `/usr/bin/emacs` 仍保留。

## 已落地的改动

| 位置 | 作用 |
|---|---|
| `performance/lines.patch`、`search.patch` | AVX2 换行扫描与双向字面搜索 |
| `performance/scroll.patch`、`damage.patch` | 对满足条件的 Cairo 图像表面直接复制，GTK 按区域刷新 |
| `performance/glyph.patch`、`bmp.patch` | 按字体缓存字形映射 |
| `performance/text.patch` | 加速 UTF-8 结构检测、多字节字符与字节位置双向换算 |
| `performance/build.sh`、`pgo.sh` | 本机 CPU 指令集、PGO 和 LTO 构建，详见 [PGO.md](PGO.md) |
| `early-init.el`、`init.el`、`lisp/my-idle-gc.el` | 调整 GC 时机、编译常用函数、守护进程空闲预加载 |
| `lisp/my-org-rails.el`、`lisp/my-org-excerpts.el` | 缩小 Org 编辑后重新计算的范围 |

历史对照中，`damage-build` 到 `text-build` 的中文文件读入从 15.33 降到 11.68 ms，混合文本从 17.55 降到 13.74 ms。样本至少 8 MiB，使用热文件缓存，不包括 major mode、语言服务器和界面显示。18,930 组差异对照一致，36 项 ERT 通过。

## 当前实验与下一步

`performance/dispatch.sh` 从 text-build 复制出独立构建，单独设置 bytecode.o 的编译参数，让 GCC 保留解释器的多个间接跳转。初版 120 项上游测试通过，随后修正了 doc.c 的 PGO 数据路径。脚本要求目标目录尚不存在。已有候选版可直接复测，无需删除构建目录。

12 月 20 日用 `python3 performance/dispatch-report.py` 交替复测，每版四轮取中位数。单位为毫秒，越小越好。

| 项目 | text-build | dispatch-build | 耗时变化 |
|---|---:|---:|---:|
| 批处理加载配置 | 322.44 | 316.70 | −1.8% |
| 字节码循环 | 14.60 | 9.00 | −38.4% |
| 列表遍历 | 20.19 | 13.40 | −33.7% |
| 函数调用 | 10.39 | 6.62 | −36.2% |
| 正则扫描 | 21.29 | 18.86 | −11.4% |
| 行移动 | 3.56 | 3.77 | +6.2% |
| 行号计算 | 3.35 | 3.53 | +5.1% |
| 字面搜索未命中 | 2.24 | 2.29 | +2.1% |

建议保留 text-build 为默认。下一步重复测量行移动与行号计算，区分波动和稳定退化，再复查真实 Org 编辑、图形显示与用户日常开窗。基准脚本有未使用变量 i 的编译警告，已正常输出全部结果。

## 复测和回退

从仓库根目录运行。第一项检查 text-build，后面两项直接测试候选版。

```bash
performance/check-text.sh
(cd .perf-build/dispatch-build && src/emacs -Q --batch \
  -l test/lisp/emacs-lisp/byte-run-tests.el -l test/lisp/emacs-lisp/bytecomp-tests.el \
  -l test/src/marker-tests.el -l test/src/coding-tests.el -f ert-run-tests-batch-and-exit)
.perf-build/dispatch-build/src/emacs -Q --batch -l early-init.el -l init.el \
  -f my/compile-edit-functions -l tests/edit-performance-test.el \
  -l tests/checkin-test.el -f ert-run-tests-batch-and-exit
```

- 若候选版上线后需回退，将两个启动脚本中的 dispatch-build 改回 text-build。若需撤回多字节优化，再退至 damage-build。
- 脚本变更不会替换运行中的进程。仅在确认只剩 initial_terminal、无未保存文件和需确认退出的进程后，才考虑重启用户服务。验证命令为 `emacsclient --eval '(list (file-truename invocation-directory) init-file-had-error)'`。
- 仓库有大量既有改动，交接时 performance/ 和 bin/ 尚未跟踪，构建产物 .perf-build/ 已忽略。迁移前单独保存相关补丁、脚本和测试，另核对仓库外的桌面入口与服务配置。换 CPU 后按本机重新构建。

## 12 月 20 日追加复测

继续使用 text-build，两个启动脚本和运行中的服务均未改动。运行
`xvfb-run -a python3 performance/standalone.py` 交替测量，每版六次。
从 before-init-time 到 startup hook 首次强制重绘，首页 492 → 631 ms，
打开 init.el 854 → 1063 ms。行移动 4.27 → 4.56 ms，行号 4.16 → 4.53 ms。
测试开始时 display.sh 尚在运行，开窗数据有干扰，后续应独占复测。
候选版上游测试 120 项通过。Xvfb 滚动结果因文本类型而异。

text-build 的 Org 列表输入热点是 org-indent-add-properties 经 org-at-item-p
调用 org-element-at-point。lisp/my-org-rails.el 复用同一列表项连续正文编辑的缩进。
用 performance/list-edit.el 在同一进程交替移除和恢复 my/org-indent-list-edit
五轮，每组十次编辑，中位数插入 56.66 → 7.57 ms，删除 56.37 → 1.21 ms，
替换 59.50 → 1.19 ms。删除和替换复用了插入期间建立的缓存。
本地 20 项测试通过。下一步在图形窗口复测连续输入和跨行移动。
