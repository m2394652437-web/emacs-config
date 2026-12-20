;;; init.el --- 配置入口：只放全局变量与 load-path，具体配置都在 lisp/ 里 -*- lexical-binding: t; -*-
;;
;; lisp/ 目录约定（一个文件只处理一类问题）：
;;
;;   startup.el            启动流程：straight、custom-file、exec-path、GC
;;   keybindings.el        全局键位
;;   packages.el           第三方补全/搜索包（vertico、consult、embark…）
;;   file-management.el    文件与 dired、文件组
;;   buffer-management.el  ibuffer、自动清理 buffer
;;   insert.el             输入法（rime）、ligature、插入类命令
;;   programming.el        各语言 major mode、格式化、lsp-bridge、multiple-cursors
;;   for-shell.el          eshell / shell
;;   modes.el              其它 minor mode
;;   menus.el              hydra 菜单（原 menu&bookmark.el，名字去掉 `&' 便于命令行引用）
;;   ui.el                 字体、主题、modeline
;;   dashboard-settings.el dashboard
;;   for-neomacs.el        neomacs 专属（光标动效等）
;;   for-kitty.el          kitty 终端专属（kkp 键盘协议），只在非图形界面加载
;;   org-mode-settings.el  org / org-roam
;;   privacy.el            个人隐私信息（被 .gitignore 忽略，由 privacy-example.el 兜底）
;;   static-packages/      直接塞进配置里的第三方包
;;   attic/                停用但保留的配置，不在 load-path 内，不会被加载
;;
;; require 的顺序有依赖，别随意调整。

;;; 1. 全局基础设置
(add-to-list 'load-path (expand-file-name "lisp" user-emacs-directory))
(add-to-list 'load-path (expand-file-name "lisp/static-packages" user-emacs-directory))

(setq make-backup-files nil)
(setq auto-save-default nil)
(setq auto-save-list-file-prefix nil)

(setq tramp-mode t)
(setq tramp-gvfs-enabled t)
(setq tramp-default-remote-shell "/bin/sh")

;; 提前启用 Emacs 内建的超长行显示优化。
(setq long-line-threshold 10000)

(defconst my/lisp-elc-dir
  (expand-file-name ".cache/lisp-elc" user-emacs-directory))

(defun my/load-config (feature)
  "Load FEATURE from cached bytecode when fresh, otherwise from source."
  (let* ((name (symbol-name feature))
         (src (expand-file-name (concat "lisp/" name ".el") user-emacs-directory))
         (elc (expand-file-name (concat name ".elc") my/lisp-elc-dir)))
    (if (and (file-exists-p elc)
             (not (file-newer-than-file-p src elc)))
        (require feature elc)
      (require feature src))))

;;; 2. 个人设置（字体名、邮箱、org-agenda 路径等）
;; privacy.el 不入库；没有它时用 privacy-example.el 的默认值。其它模块只读取
;; my-font / my-cjk-font / my-agenda-files / initial-message 这几个变量。
(if (file-exists-p (expand-file-name "lisp/privacy.el" user-emacs-directory))
    (my/load-config 'privacy)
  (my/load-config 'privacy-example)
  (message "No privacy configuration found. "))

;;; 3. 包管理与启动流程
(add-to-list 'warning-suppress-types '(straight package))
(my/load-config 'startup)

;;; 4. 全局键位（先于包加载，后加载的包才不会被这里覆盖）
(my/load-config 'keybindings)

;;; 5. 第三方包
(my/load-config 'packages)
(my/load-config 'file-management)
(my/load-config 'buffer-management)
(my/load-config 'insert)
(my/load-config 'programming)
(my/load-config 'for-shell)
(my/load-config 'modes)

;;; 6. 菜单与界面
(my/load-config 'menus)
(my/load-config 'ui)
(my/load-config 'dashboard-settings)

;;; 7. 环境专属配置
(my/load-config 'for-neomacs)

;; 这里不能再写 (require 'custom)：Emacs 内建 `custom' 特性在 dump 时就已提供，
;; 该 (require 'custom) 从不加载 ~/.emacs.d/custom.el。真正的 custom-file 在
;; lisp/startup.el 里设置并加载。

;; kitty 键盘协议只在终端（非图形界面）下才有意义
(my/load-config 'for-kitty)
(my/load-config 'org-mode-settings)
(my/load-config 'checkin)

;; 邮件配置（mu4e）已停用，代码移到 lisp/attic/email.el；需要时用 (load ...) 取回

;; 仅编译当前会话中的高频函数，避免旧 .elc 遮蔽修改后的源码。
(defun my/compile-edit-functions ()
  (dolist (fn '(my/org-plus-last-item-p my/org-plus-tree-bullet
                my/org-plus-ancestors my/org-plus-draw-rails
                my/org-plus-tree-rails my/org-plus-before-edit my/org-plus-track-edit
                my/org-plus-tree-extend-region my/org-search-tagged-excerpt
                my/org-display-tagged-body-indent my/org-refresh-tagged-markers
                my/org-body-edit-p my/org-check-deletion
                my/org-plain-insertion-p my/org-schedule-tagged-refresh
                my/org-reveal-image-link-at-point
                my/lsp-bridge--calculate-column my/change-hook-guard
                my/lsp-bridge-record-before-change-text
                my/lsp-bridge-sync-whole-change))
    (when (interpreted-function-p (symbol-function fn))
      (byte-compile fn))))

(run-with-idle-timer 0.8 nil #'my/compile-edit-functions)

;; Load one library per idle interval so input can interrupt the queue.
(defun my/warm-daemon (libraries)
  (when libraries
    (condition-case err
        (require (car libraries))
      (error (message "Daemon preload %s: %s" (car libraries) err)))
    (when (cdr libraries)
      (run-at-time 0.1 nil #'run-with-idle-timer 0.5 nil
                   #'my/warm-daemon (cdr libraries)))))

(defun my/client-dashboard ()
  (when (frame-parameter nil 'my-open-dashboard)
    (set-frame-parameter nil 'my-open-dashboard nil)
    (require 'dashboard)
    (dashboard-insert-startupify-lists)
    (dashboard-initialize)
    (run-with-idle-timer
     0.6 nil
     (lambda (frame)
       (when (and (frame-live-p frame)
                  (eq (window-buffer (frame-selected-window frame))
                      (get-buffer dashboard-buffer-name)))
         (with-selected-frame frame
           (save-excursion (dashboard-insert-startupify-lists t)))))
     (selected-frame))))

(if (daemonp)
    (progn
      (add-hook 'server-after-make-frame-hook #'my/client-dashboard)
      (with-eval-after-load 'dashboard
        (add-hook 'window-size-change-functions #'dashboard-resize-on-hook 100))
      (run-with-idle-timer 0.4 nil #'my/warm-daemon
                           '(org dashboard tree-sitter-langs tree-sitter-hl lsp-bridge tramp)))
  ;; Standalone GUI: silently preload Org after the dashboard has drawn so the
  ;; very first .org file opens in ~10 ms instead of ~490 ms.
  (when (and (display-graphic-p) (not noninteractive))
    (run-with-idle-timer 0.6 nil #'my/warm-daemon
                         '(org my-org-async-latex ox-latex))))
