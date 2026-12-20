;;; -*- lexical-binding: t; -*-
(setq gc-cons-threshold 80000000
      gc-cons-percentage 0.5)

(setq package-enable-at-startup nil
      frame-inhibit-implied-resize t)

;; Create the first graphical frame with its final layout.
(dolist (param '((menu-bar-lines . 0) (tool-bar-lines . 0)
                 (vertical-scroll-bars . nil) (undecorated . t)))
  (add-to-list 'default-frame-alist param))


;; 包加载期间沿用上面的启动阈值，启动完成后恢复日常设置。
;; 64 MiB 避免打开大文件/Org 文档时频繁触发同步 GC，配合 my-idle-gc 在空闲时回收。
(defun my/restore-gc-threshold ()
  (setq gc-cons-threshold 67108864))

(defun my/finish-startup-gc ()
  ;; Include command-line file visits, even when startup never goes idle.
  (run-at-time 2 nil #'my/restore-gc-threshold))

(add-hook 'after-init-hook #'my/finish-startup-gc)

;; 给交互线程和语言服务器留出 CPU。
(setq native-comp-async-jobs (max 1 (min 4 (/ (num-processors) 2)))
      read-process-output-max (* 1024 1024)
      redisplay-skip-fontification-on-input t
      bidi-inhibit-bpa t
      jit-lock-defer-time nil
      jit-lock-chunk-size 1000
      jit-lock-stealth-time nil)

(load (expand-file-name "lisp/my-idle-gc.el" user-emacs-directory) nil t)
