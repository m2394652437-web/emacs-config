# GNU Emacs 31.1 本机优化

在仓库根目录运行。需要 GCC、GNU Emacs 构建依赖、Xvfb 和 ImageMagick。使用本机指令集，生成的程序只用于这台机器。

- `performance/pgo.sh` 从 scroll-build 复制已有补丁版本，缺少时先运行 build.sh。仅对 src 下的 Emacs 内核启用 GCC PGO 和 LTO。训练使用本地配置、合成文本、搜索和 X11 滚动，不打开个人文档。
- `performance/check-pgo.sh` 运行差分和 ERT 测试，并按旧、新、新、旧顺序对照。每轮取五次中位数，最后对两轮取均值。图形测试使用 Xvfb。
- `python3 performance/holdout.py` 另测六轮批处理配置加载和大文件操作。启动时间包含手动加载配置和编译热点函数，未计入图形窗口创建。
- `performance/check-scroll.sh scroll-build pgo-build` 对比两个版本的滚动截图。

已有 trained 文件时，pgo.sh 复用训练数据。更换编译器、补丁或训练集时，保留原目录并在独立构建目录重新训练（例如 `PGO_BUILD=pgo-next performance/pgo.sh`）。不要在运行中的默认版本目录内重建。回退时将 bin/emacs-fast 和 bin/emacsclient-fast 中的 pgo-build 改回 scroll-build。后台服务在下次启动时采用新路径。

在仓库根目录执行 `bin/emacs-fast -Q --batch -l performance/native-edit.el` 可构建列表和摘录的原生模块。源文件变化后，旧缓存不再匹配，启动时回退到源码和字节编译。重新运行该命令可生成新缓存。

## Cairo 字形缓存

从未创建过的 glyph-build 目录开始，执行 `GLYPH_CACHE=1 PGO_BUILD=glyph-build performance/pgo.sh`，再执行 `performance/glyph-check.sh` 比较字形及截图。运行 `performance/display.sh pgo-build glyph-build glyph-build pgo-build` 对照显示耗时。每行依次为滚动 100 次、交替输入删除 100 次、跨屏重绘 40 次的毫秒数，取五轮中位数。测试使用 Xvfb 强制同步 redisplay，无法测量实际显示器的端到端输入延迟。
glyph-build 是首版缓存。回退到上一版时将两个启动脚本中的 glyph-build 改为 pgo-build。

## 扩大多语言字形缓存

首次构建使用 `GLYPH_CACHE=1 BMP_CACHE=1 PGO_BUILD=bmp-build performance/pgo.sh`。这两个补丁按顺序应用。比较当前和候选版时运行以下命令。

```bash
performance/glyph-check.sh glyph-build bmp-build
CJK_STRESS=1 performance/display.sh glyph-build bmp-build bmp-build glyph-build > /tmp/display-cjk.log
python3 performance/display-report.py /tmp/display-cjk.log
```

压力测试包括自带的中文教程和两组顺序打乱的连续汉字。连续码位更容易命中扩大后的缓存，不能代表所有中文文档。

### GTK 局部刷新

图形局部刷新版本为 damage-build。回退时将 bin/emacs-fast 和 bin/emacsclient-fast 中的 damage-build 换回 bmp-build。构建时使用新目录，已有目录不会重新打补丁。

```bash
GLYPH_CACHE=1 BMP_CACHE=1 DAMAGE=1 PGO_BUILD=damage-build performance/pgo.sh
bash performance/check-damage.sh
performance/glyph-check.sh bmp-build damage-build
DAMAGE_TEST=1 performance/display.sh bmp-build damage-build damage-build bmp-build
```

每轮各做 120 次光标移动和带移动的插入，间隔 21 ms，统计 Emacs 进程 CPU 时间。Xvfb 不覆盖 Wayland 合成器。滚动复制和超出 4096 逻辑像素范围的更新会请求全窗口刷新。

### 多字节位置与 UTF-8 检测

当前默认使用 text-build。两个启动脚本中将 text-build 换回 damage-build 可回退。以下构建命令需要新的构建目录。

```bash
GLYPH_CACHE=1 BMP_CACHE=1 DAMAGE=1 TEXT_SIMD=1 PGO_BUILD=text-build performance/pgo.sh
performance/check-text.sh
```

text-bench.el 每行三列依次为文件读入、127 次字符转字节、127 次字节转字符。单位为毫秒，取七轮中位数。样本反复倍增到至少 8 MiB，使用热文件缓存，不计 major mode 和图形显示。
