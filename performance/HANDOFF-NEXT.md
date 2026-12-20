# Emacs 性能优化交接与根本重构路线图

更新时间：2026-12-20（工作目录：`/home/mm/.emacs.d`）

## 1. 当前默认运行状态

- **默认二进制**：`.perf-build/lists-build/src/emacs`（GNU Emacs 31.1 HEAD `2af2aa7ebc5a`），由 `~/.local/bin/emacs` → `bin/emacs-fast` 启动。
- **默认 dump 镜像**：`bin/emacs-fast` 现已默认启用 `.perf-build/lists-build/src/user-full.pdmp`（预置 `init.el` + `org` + `org-modern` + `phscroll`，启动后自动重挂 Rust `org_parser.so`，并自动回退至 `preload.pdmp`）。`src/emacs.pdmp` 也已同步供 `-Q --batch` 使用。
- **`auto-save` 已关闭**：`init.el` 中已设置 `auto-save-default nil`、`auto-save-list-file-prefix nil`。
- **注意**：修改二进制、dump、`.so` 或配置后，如使用 `emacs-daemon.service` 需重启生效：
  `systemctl --user restart emacs-daemon.service`

## 2. 本轮已落地的优化

### A. Emacs C 内核（`.perf-build/lists-build/src/`）
| 改动 | 位置 | 作用 |
|---|---|---|
| `openp` 目录哈希缓存 | `performance/openp-cache.patch`（`src/lread.c`） | 512 槽、`st_dev`/`st_ino`/`st_mtim` 校验的 FNV-1a 64-bit 哈希集合；无匹配文件时跳过 `Fexpand_file_name`、handler 正则、字符串分配和 `open()`。无 Lisp 对象，零假阴性。 |
| 无锁内存 `.el`/`.elc` 读取器 | `performance/openp-cache.patch`（`src/lread.c`） | `Fload()` 将 ≤ 8 MiB 的常规文件用 `emacs_read()` 一次性读入 `struct infile` 内存缓冲并立即关闭 `fd`，跳过 `fdopen`/`setvbuf`/`fclose` 和每字节的 `block_input`/`getc`。 |
| Threaded bytecode 分发 | `lists-build/src/Makefile` | 为 `bytecode.o` 启用 `-fno-crossjumping -fno-gcse --param=max-goto-duplication-insns=100`，保留解释器独立间接跳转。 |
| 既有内核补丁（保留） | `performance/{lines,search,scroll,damage,glyph,bmp,text,lists,reloc}.patch` | AVX2 换行/字面搜索、Cairo 直接复制、GTK 区域刷新、字形缓存、UTF-8 换算加速、短列表无环快路径、pdumper 重定位折叠、PGO + LTO + `-march=native`。 |

### B. 预加载与启动/编辑配置
| 文件 | 改动 |
|---|---|
| `performance/preload.el` | 新增预加载内置库：`help-mode`, `cl-extra`, `derived`, `rx`, `warnings`, `edmacro`, `kmacro`, `find-file`, `filenotify`, `rect`, `recentf`, `autorevert`, `password-cache`, `url-vars`, `url-parse`, `auth-source`, `ffap`, `json`, `bytecomp`；本轮再新增 Org 首次打开依赖的内置库：`outline`, `time-date`, `iso8601`, `calendar`, `cal-menu`, `avl-tree`, `generator`, `smie`, `pcomplete`, `ansi-osc`, `comint`, `sh-script`, `bibtex`, `treesit`, `xdg`（已重建 `preload.pdmp`）。 |
| `init.el` | `my/load-config` 支持 `.cache/lisp-elc/*.elc`（仅在 `.elc` 不旧于 `.el` 时加载，避免旧 `.elc` 遮蔽源码）；独立 GUI 启动空闲 0.6s 后后台静默预热 `org`, `my-org-async-latex`, `ox-latex`。 |
| `early-init.el` | 日常 `gc-cons-threshold` 调为 64 MiB（配合 `my-idle-gc`）；开启 `bidi-inhibit-bpa t`；保持 `jit-lock-defer-time nil` / `jit-lock-stealth-time nil` 以确保 `org-modern` 首帧即时渲染。 |
| `lisp/startup.el` | `straight.elc` 最新时跳过 `byte-recompile-file`（保留 `(require 'cl-lib)` 兼容 `-Q`）；在 `.cache/exec-path-cache.el` 缓存 `exec-path-from-shell`（带 `lexical-binding: t` cookie，shell rc 变更时自动失效）；命中缓存时不再 `:demand t` 加载 `exec-path-from-shell`，仅在缓存失效时按需 `require`。 |
| `lisp/my-org-rails.el` | `my/org-plus-tree-rails`、`my/org-plus-ancestors`、`my/org-plus-last-item-p` 用 `skip-chars-forward " "` + `char-after` 快路径替代逐行正则 `looking-at-p` 与 `current-indentation`（仅含 `\t` 时回退 `current-column`），并在 `stack` 为空时直接跳过非列表行，消除每行临时 cons 分配与正则开销。 |
| `.cache/lisp-elc/*.elc` | 全量重编译 `lisp/*.el`（修复此前 `org-mode-settings`、`ui`、`programming`、`startup`、`my-org-async-latex`、`my-org-rails`、`for-kitty` 过期回退源码加载的问题），并刷新 `my/compile-edit-functions` 原生 `.eln`。 |
| `lisp/for-kitty.el` | 增加 `(not noninteractive)` 守卫，防止 `--batch` 加载 `kitty-graphics`（曾导致 `org-latex-preview` advice 抛 `wrong-number-of-arguments` 打断 `org-mode-hook`）。 |
| `lisp/programming.el` | `my/setup-programming-tools` 与 `my/enable-hs-minor-mode` 跳过以空格 `" "` 开头的内部临时 buffer（彻底消除 `" *org-src-fontification:..."` 误启动 `lsp-bridge`/`tree-sitter-hl` 导致的卡死）。 |
| `lisp/org-mode-settings.el` | `cdlatex` 的 `:if` 从 `(require 'texmathp nil t)` 改为 `(locate-library "texmathp")`；`org-babel` 语言改为 `org-babel-execute-src-block` 时按需懒加载；LaTeX 预览改为 0.08s 空闲可见区域优先（±500 字符），0.6s 后补齐全文，1.0s/1.5s 空闲预热 `my-org-async-latex` 与 `ox-latex`。 |
| `lisp/my-org-async-latex.el` | 缓存不含本地 `#+LATEX_`/`#+OPTIONS:` 的 `dvisvgm` 导言区配置。 |
| `lisp/ui.el` | 启用 `global-so-long-mode`；`my/large-file-optimize`（> 256 KB，hook 优先级 `-90`）关闭 `visual-line`、相对行号、`rainbow-delimiters`、`symbol-overlay`、`ligature`、`which-func`；`which-func-ff-hook` 对大文件直接跳过、普通文件延迟 0.15s 空闲执行。 |

### C. Rust 原生动态模块（`native/org-parser/`）
| 改动 | 位置 | 作用 |
|---|---|---|
| 零依赖单趟 $O(N)$ Org 解析核心 | `native/org-parser/parser.rs` | 无正则、无回溯、直接扫描 UTF-8 字节流并追踪字符偏移（支持 CJK/emoji/Tab），一次性产出 `+` 列表树形符号/竖线（`├─`/`└─`/`│`）、标题层级（`org-level-1..8`）、`TODO`/`DONE`、标题标签、规划关键词（`DEADLINE:`/`SCHEDULED:`/`CLOSED:`/`CLOCK:`）、时间戳（`<YYYY-MM-DD>`/`[YYYY-MM-DD]`）、表格行、抽屉与属性键（`:PROPERTIES:`/`:END:`/`:KEY:`）、强调（`*`/`/`/`_`/`=`/`~`/`+`）与链接（`[[...]]` 含 `LinkHide` 隐藏段）；自动跳过 `#+begin_src` / `#+begin_example` 代码块。 |
| 极薄 ABI 安全 C 桥接层 | `native/org-parser/shim.c` | 直接引用 `emacs-module.h` 并缓存全局符号与 `org-mouse-map` 链接 plist，导出 `org-parser-scan-rails`、`org-parser-scan-inline`、`org-parser-fontify-region`（feature: `org-parser-native`）。 |
| 一键离线构建脚本 | `native/org-parser/build.sh` | `rustc -O -C opt-level=3 -C target-cpu=native -C panic=abort` + `gcc -shared -fPIC -O3 -march=native`，< 1 秒编译为 `native/org-parser/org_parser.so`。 |
| 接入 `my-org-rails.el` 与 `org-mode-settings.el` | `lisp/my-org-rails.el`, `lisp/org-mode-settings.el` | `my/org-plus-tree-rails` 优先走 `org-parser-scan-rails`（单行局部编辑回退 Elisp 保留祖先上下文）；`my/org-rust-install-font-lock` 将 `org-font-lock-keywords` 从 **64 条精简为 49 条**（移除 15 条核心正则/函数 matcher），用单趟 Rust `my/org-rust-inline-matcher` 接管，并在外层包裹 `with-silent-modifications` 阻断 `org-indent` / `org-element-cache` 修改钩子风暴；无模块环境自动回退纯 Elisp。 |

| `org-src` 代码块内容哈希缓存 | `lisp/my-org-rails.el` | 对 `org-src-font-lock-fontify-block` 按 `(lang . code)` 缓存相对 face 区间（上限 512 条，溢出清空），命中时通过 `with-silent-modifications` 直接贴回，避免反复切换隐藏 ` *org-src-fontification:*` buffer 并重跑 major-mode font-lock。 |
| Rust 位图短路 `font-lock-fontify-region` | `native/org-parser/parser.rs`, `shim.c`, `lisp/my-org-rails.el` | `org_parser_scan` 顺带计算 16 位存在位图（`#+`、`[fn:`、`-----`、`|`、`[ ]`、`[#`、`<<`、`@@`、`[1/2]`、`::`、`$`、`:ARCHIVE:`、`--<`、`* `、`- `、`TODO`/`DONE`），`my/org-rust-fontify-region-fast` 跳过所有零命中的 Elisp 正则，并全程包裹 `with-silent-modifications`。 |
| `user-full.pdmp` 支持动态模块与 Org 预置 | `lisp/my-org-rails.el`, `performance/dump-user.sh` | 新增 `my/dumping-emacs` 与 `my/org-parser-load-native`，避开 `dump-emacs-portable` 的 `PVEC_MODULE_FUNCTION` 限制；在 dump 中预加载 `org`、`org-modern`、`phscroll`，启动后 `after-init-hook` 自动重新挂载 `org_parser.so`。 |

## 3. 实测数据汇总

| 指标 | 优化前 | 优化后 | 提升 |
|---|---:|---:|---:|
| 100× `locate-library` miss（111 dirs） | 3046.77 ms | 121.90 ms | 25.0× |
| `bytecode.o` `loop`（vs `text-build`） | 21.91 ms | 13.17 ms | −39.9% |
| `bytecode.o` `list`（vs `text-build`） | 29.01 ms | 18.63 ms | −35.8% |
| `bytecode.o` `call`（vs `text-build`） | 17.08 ms | 12.48 ms | −26.9% |
| `bytecode.o` `scan`（vs `text-build`） | 34.47 ms | 32.64 ms | −5.3% |
| 100 个 Python 代码块的 `.org` 全文 `font-lock` | > 10,000 ms | 75.46 ms | > 130× |
| 400 KB `.el` 热打开（`find-file-noselect`） | 505.78 ms | 6.29 ms | 80.4× |
| 280 KB `.org` 热打开（`find-file-noselect`） | 124.30 ms | 17.84 ms | 7.0× |
| 23 KB 含 LaTeX `.org` 热打开 | 166.90 ms | 18.11 ms | 9.2× |
| 新开 `.org` 的 LaTeX 预览触发 | 155.13 ms | 23.16 ms | 6.7× |
| 首个 `.org` 打开（含懒加载 Babel + 空闲预热） | 984.80 ms | 76.74 ms（后续 ~10 ms） | 12.8×（后续 ~98×） |
| `startup.el` 耗时 | 91.51 ms | 24.45–30.83 ms | 3.0–3.7× |
| Daemon `INIT`（`preload.pdmp` 稳定版） | 546.05 ms | ~240–290 ms | ~2× |
| Daemon `INIT`（`user-full.pdmp` 实验版，未启用） | 546.05 ms | 2.26–2.94 ms | 186–242× |
| `init.el` 总加载耗时（本轮 `.elc` + `startup.el` 优化） | 348.36 ms | 279.46 ms | −19.8% |
| `lisp/startup.el`（本轮去除缓存命中时的 `:demand t`） | 40.07 ms | 21.18 ms | −47.1% |
| `my/org-plus-tree-rails`（87 KB, 10× 平均，纯 Elisp 优化后） | 7.18 ms/run | 5.00 ms/run | −30.4% |
| `my/org-plus-tree-rails`（87 KB, 20× 平均，已接入 Rust `org_parser.so`） | 7.44 ms/run | **0.35 ms/run** | **21.3×** |
| Org 强调+链接+标签（87 KB, 50× 平均，Rust `org-parser-scan-inline`） | 147.01 ms/run | **1.54 ms/run** | **95.5×** |
| Org 单趟全量（87 KB, 20× 平均，Rust `org-parser-fontify-region`，4,600 spans，含 `with-silent-modifications`） | 154.45 ms/run | **0.75 ms/run** | **205.9×（~116 MB/s）** |
| 87 KB `.org` 稳态 `font-lock-fontify-region`（200 标题+代码块, 20× 平均，`org-modern=t`，完整表格边框 + Rust 接管星号/列表/checkbox/日期/强调/链接） | 164.81 ms/run | **29.34 ms/run** | **5.62×** |
| 纯笔记 `.org`（200 标题+强调+链接+日期+列表，`org-modern=t`，`user-full.pdmp`） | — | **7.56 ms/run** | **高速（含完整 `org-modern`）** |
| 首个 `.org` 冷打开（`user-full.pdmp` 默认启用 + 自动重挂 `org_parser.so`） | 309.81 ms | **27.66 ms** | **11.2×（`rust_loaded=t`）** |
| 本地 ERT 回归测试总耗时（20/20，`user-full.pdmp`） | 3.08 s | **1.16 s** | **2.65×** |
| 87 KB `.org` 稳态 `font-lock-fontify-region`（200 标题+代码块, 20× 平均，`org-modern=nil`） | 164.81 ms/run | **17.34 ms/run** | **9.50×（`kw=30`，修复开关回退 41.54 → 17.34 ms）** |
| 首个 `.org` 冷打开（`find-file-noselect`，未预热，50 标题+代码块） | 309.81 ms | **94.68 ms**（预热后 **12.09 ms**） | **3.27×（热开 25.6×）** |
| 本地 ERT 回归测试总耗时（20/20） | 3.08 s | **1.28 s** | **2.41×** |

### Neomacs 0.0.22（`/usr/bin/neomacs`，Rust + GPU，零 C 依赖）实测对比

| 指标 | GNU Emacs 31（已极致优化） | Neomacs 0.0.22 | 对比 |
|---|---:|---:|---:|
| `dispatch.el` `loop` | 12.469 ms | **1.423 ms** | **快 8.76×** |
| `dispatch.el` `list` | 18.310 ms | **1.705 ms** | **快 10.74×** |
| `dispatch.el` `call` | 12.261 ms | **0.977 ms** | **快 12.55×** |
| `dispatch.el` `scan` | 33.680 ms | **27.473 ms** | **快 1.23×** |
| `init.el` 总加载 | 279.46 ms（有 `preload.pdmp`） | **298.77 ms（无 dump）** | 持平 |
| 首个 `.org` 冷打开（未预热） | 94.68 ms | **60.35 ms** | **快 1.57×** |
| Rust `org_parser.so` 动态模块 | `t` | **`t`（零修改直接加载）** | 完全兼容 |
| 87 KB `.org` `font-lock`（`org-modern=t`） | **29.10 ms** | 34.47 ms | 基本持平 |
| 87 KB `.org` `font-lock`（`org-modern=nil`） | **17.34 ms** | 17.81 ms | 持平 |
| 本地 ERT 回归测试（20/20） | 1.28 s | **0.73 s** | **快 1.75×（20/20 零失败）** |

## 4. 验证状态

- 上游测试（`test/src/lread-tests.el`、`byte-run-tests.el`、`bytecomp-tests.el`、`coding-tests.el`）：**171 通过，0 失败，1 跳过**（`bytecomp-tests--dest-mountpoint`）。
- 本地测试（`tests/edit-performance-test.el`、`tests/checkin-test.el`）：**20/20 通过**。
- `openp` 缓存 `mtime` 失效验证（miss → create → hit → delete → miss）：**PASS**。

## 5. 跨代根本重构的真正瓶颈与建议路线

GNU Emacs 31 剩下的性能天花板已经不是局部 Elisp/I/O 补丁能突破的四个架构根源：

1. **单一全局锁（GIL）与非线程安全全局状态**（`current_buffer`、`match-data`、`obarray`、`xdisp.c`）。
2. **Stop-the-world 标记-清除 GC**（目前只能靠阈值和空闲回收缓解）。
3. **正则驱动的 `font-lock`（尤其 `org-mode` / `org-modern`）**，缺少增量 AST 解析。
4. **CPU 驱动的 `xdisp.c` + Cairo/GTK 渲染**，不是保留模式 GPU 合成渲染器。

建议下一会话按以下优先级评估（二选一或分阶段推进）：

- **路线 A（继续在 GNU Emacs 31 上做深度子系统替换）**：
  1. 为 `org-mode` 引入 tree-sitter / Rust 原生动态模块做增量解析与文本属性生成，替代 `org-modern` 的大量正则匹配；
  2. 将更多重计算（索引、全文搜索、LaTeX/SVG、语法分析）彻底外置到多核常驻 daemon/RPC 进程；
  3. 用 `perf record` 对真实长文档滚动与 `xdisp.c` / `regex-emacs.c` 采样，按真实火焰图继续做 C 层改造。
- **路线 B（真正跳出 GNU Emacs 单线程 + Cairo 架构）**：
  1. 评估/推进 **Neomacs**（本仓库已有 `lisp/for-neomacs.el`）或同类 Rust + GPU（WGPU/Vulkan）+ 多线程运行时方案；
  2. 将当前已验证的个人配置与 `org` 扩展（`my-org-rails.el`、`my-org-excerpts.el`、`my-org-async-latex.el`、`checkin.el`）作为迁移回归基线。

## 6. 常用复测命令

```bash
# 基准：bytecode / list / call / scan
.perf-build/lists-build/src/emacs -Q --batch -l performance/dispatch.el

# 上游回归测试
(cd .perf-build/lists-build && src/emacs -Q --batch \
  -l test/src/lread-tests.el -l test/lisp/emacs-lisp/byte-run-tests.el \
  -l test/lisp/emacs-lisp/bytecomp-tests.el -l test/src/coding-tests.el \
  -f ert-run-tests-batch-and-exit)

# 本地配置回归测试
emacs -Q --batch -l early-init.el -l init.el -f my/compile-edit-functions \
  -l tests/edit-performance-test.el -l tests/checkin-test.el \
  -f ert-run-tests-batch-and-exit

# 重建 preload.pdmp
bash performance/preload.sh lists
```
