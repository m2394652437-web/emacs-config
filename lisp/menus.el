;;; menus.el --- hydra 菜单与鼠标菜单  -*- lexical-binding: t; -*-
;;
;; 原文件名 menu&bookmark.el：名字里的 `&' 在 shell、grep、补全里都要转义，
;; 改名为 menus.el。里面只有 hydra 菜单和鼠标右键菜单。

;;; Code:

;; 下面这些命令来自其它模块/第三方包。声明一下只是为了让 byte-compile 不再告警，
;; 运行时由 init.el 的 require 顺序保证它们已经存在。
(declare-function hydra--digit-argument "hydra" (arg))
(declare-function mc/mark-next-like-this "multiple-cursors" (&optional arg))
(declare-function mc/mark-previous-like-this "multiple-cursors" (&optional arg))
(declare-function mc/mark-all-like-this "multiple-cursors" (&optional arg))
(declare-function mc/edit-lines "multiple-cursors" (&optional arg))
(declare-function consult-imenu "consult" (&optional arg))

;; defhydra 展开出来的代码在运行时要调用 hydra 内部函数，所以必须真的加载
;; hydra（不能只 :defer）。编译期再 require 一次，让编译器也认识那些函数。
(use-package hydra
  :demand t)
(eval-and-compile (require 'hydra nil t))

;; 多光标菜单（keybindings.el 里绑到 M-b）
(defhydra hydra-buffer-menu (:color red
    :hint nil)
"
^Mark^
--------
_n_: next       _b_:imenu
_p_: previous          
_a_: all        
_l_: lines       
"
  ("n" mc/mark-next-like-this)
  ("p" mc/mark-previous-like-this)
  ("a" mc/mark-all-like-this)
  ("l" mc/edit-lines)
  ("b" consult-imenu)
  ("ESC" nil "cancel"))

;; 鼠标右键菜单
(defun freedom-context-menu (event)
  "在 EVENT 处弹出右键菜单（复制/粘贴/上下滚动）。"
  (interactive "e")
  (let ((menu (easy-menu-create-menu
               "Menu"
               '(["Copy" kill-ring-save]
                 ["Paste" yank]
                 ["Scroll up" scroll-up-command]
                 ["Scroll down" scroll-down-command]))))
    (x-popup-menu event menu)))

(keymap-global-set "<mouse-3>" #'freedom-context-menu)

(provide 'menus)
;;; menus.el ends here
