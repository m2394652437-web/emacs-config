;;; for-kitty.el --- kitty 终端专属配置（kkp 键盘协议 + 图片显示）  -*- lexical-binding: t; -*-
;;
;; 只在终端里（非图形界面）加载：图形界面下用不到 kkp，而且 kitty-graphics
;; 依赖 kitty 的图形协议。
;;
;; 注意：kkp 就是当年怀疑"多光标按键翻倍"的那个包 —— 它改变终端的键盘协议，
;; 如果哪天又出现按键被触发两次，先试试这里。

;;; Code:

(declare-function global-kkp-mode "kkp" (&optional arg))
(declare-function kitty-graphics-setup "kitty-graphics" ())

(when (and (not noninteractive) (not (display-graphic-p)))
  (add-to-list 'load-path (expand-file-name "lisp/static-packages/for-kitty" user-emacs-directory))

  (require 'kkp)
  (global-kkp-mode 1)

  (use-package kitty-graphics
    :straight (:host github :repo "cashmeredev/kitty-graphics.el")
    :demand t
    :config
    (setq kitty-graphics-enable-video t)   ; optional: inline mpv playback
    (kitty-graphics-setup)))

(provide 'for-kitty)
;;; for-kitty.el ends here
