;;; -*- lexical-binding: t; -*-
(with-eval-after-load 'neomacs-effects
  (setopt
   ;; 光标平滑移动
   neomacs-cursor-motion-enabled t
   neomacs-cursor-motion-style 'neovide
   neomacs-cursor-motion-duration 0.12
   neomacs-cursor-motion-trail-size 0.3

   neomacs-effect-cursor-comet
   '(:enabled t
	      :trail-length 8
	      :fade-ms 400
	      :color "#BCDAFF"
	      :opacity 0.6)

   ;; 滚动过渡
   neomacs-scroll-transition-enabled t
   neomacs-scroll-transition-effect 'wave
   neomacs-scroll-transition-duration 0.12

   ;; Buffer 切换淡入淡出
   neomacs-buffer-transition-enabled t
   neomacs-buffer-transition-effect 'crossfade
   neomacs-buffer-transition-duration 0.3)
  )

(defun my/neomacs-use-system-decorations (frame)
  "Use system decorations on Neomacs FRAME to avoid its title bar overlay."
  (when (eq (window-system frame) 'neo)
    (set-frame-parameter frame 'undecorated nil)))

(with-eval-after-load 'neo-win
  ;; This build lacks `neomacs-set-titlebar-height'.  Leaving borderless
  ;; mode disables the custom title bar through the supported frame API.
  (add-to-list 'default-frame-alist '(undecorated . nil))
  (add-hook 'after-make-frame-functions #'my/neomacs-use-system-decorations)
  (mapc #'my/neomacs-use-system-decorations (frame-list))
  ;; 不要设 `neomacs-extra-line-spacing'。
  ;;
  ;; 它是渲染层的额外行距（neo-win.el 里由 :set 调 neomacs-set-extra-spacing），
  ;; 加在 Emacs 算完行高之后：Emacs 的 hl-line 矩形、display-line-numbers、
  ;; 窗口行数仍按原行高计算，于是每行多推 N px，偏差逐行累积 —— 2px 时每 10 行
  ;; 高亮就整整错开一行，行越多越明显（Neomacs 0.0.21 实测）。
  ;;
  ;; 需要行距就用 Emacs 自己的 `line-spacing'（整数值=像素，float=字高倍数），
  ;; 它参与 Emacs 的行高计算，hl-line 一定对得上。
  ;;
  ;; `neomacs-corner-radius' 在 0.0.21 已被删除（grep 无此变量），一并去掉。
  )

(require 'cl-lib)

(defun my/neomacs-acm-with-line-height (original &rest args)
  "Use at least one rendered text row when positioning ACM in Neomacs."
  (if (eq window-system 'neo)
      ;; Neomacs can report 1 from `line-pixel-height' despite a much
      ;; taller font.  ACM then places its menu on the editing row.
      (let ((height (max (line-pixel-height)
                         (+ (frame-char-height)
                            (if (boundp 'neomacs-extra-line-spacing)
                                neomacs-extra-line-spacing
                              0)))))
        (cl-letf (((symbol-function 'line-pixel-height)
                   (lambda () height)))
          (apply original args)))
    (apply original args)))

(with-eval-after-load 'acm
  (dolist (function '(acm-frame-get-popup-position acm-menu-adjust-pos))
    (advice-add function :around #'my/neomacs-acm-with-line-height)))

(provide 'for-neomacs)
