;;; ui.el --- 字体、主题、modeline 等界面设置  -*- lexical-binding: t; -*-
;;
;; 个人字体名来自 privacy.el（my-font / my-cjk-font），启动时已由 init.el 加载。

;;; Code:

;;; 第三方包/变量的前置声明（只为 byte-compile 消警，不影响运行时）
(defvar my-font)
(defvar my-cjk-font)
(defvar my-nerd-font)
(defvar nerd-icons-font-family)
(defvar display-line-numbers-type)
(defvar pixel-scroll-precision-use-momentum)
(defvar mouse-yank-at-point)
(defvar mouse-wheel-scroll-amount)
(defvar mouse-wheel-progressive-speed)
(defvar mouse-wheel-follow-mouse)
(defvar mouse-wheel-tilt-scroll)
(defvar catppuccin-flavor)
(declare-function eshell-git-prompt-use-theme "eshell-git-prompt" (theme))
(declare-function straight-use-package "straight" (package))
(declare-function solaire-global-mode "solaire-mode" (&optional arg))
(declare-function rainbow-delimiters-mode "rainbow-delimiters" (&optional arg))
(declare-function doom-modeline-vcs-name "doom-modeline" ())
(declare-function doom-modeline-format--main "doom-modeline" ())

(use-package all-the-icons)

;; eshell-git-prompt 的主题要在包加载之后设，所以要放进 :config
(use-package eshell-git-prompt
  :after esh-mode
  :config
  (eshell-git-prompt-use-theme 'powerline))

(use-package rainbow-delimiters
  :hook (prog-mode . rainbow-delimiters-mode))

;;; 基础开关
(which-function-mode 1)
(pixel-scroll-precision-mode 1)
(setq pixel-scroll-precision-use-momentum t)
;;(pixel-scroll-mode 1)

;;; 鼠标与滚轮（GUI，daemon 下也需提前设好）
(setq mouse-yank-at-point t
      mouse-wheel-scroll-amount '(3
                                  ((shift) . hscroll)
                                  ((meta))
                                  ((control meta) . global-text-scale)
                                  ((control) . text-scale))
      mouse-wheel-progressive-speed nil
      mouse-wheel-follow-mouse t
      mouse-wheel-tilt-scroll t)

(blink-cursor-mode -1)
(menu-bar-mode -1)
(tool-bar-mode -1)
(scroll-bar-mode -1)
(global-visual-line-mode 1)
(global-so-long-mode 1)

(defcustom my/large-file-threshold (* 256 1024)
  "Byte size above which heavy visual minor modes are disabled for a buffer."
  :type 'integer
  :group 'convenience)

(defun my/large-file-optimize ()
  "Disable expensive display/fontification minor modes in large buffers."
  (when (> (buffer-size) my/large-file-threshold)
    (when (bound-and-true-p visual-line-mode) (visual-line-mode -1))
    (when (bound-and-true-p display-line-numbers-mode) (display-line-numbers-mode -1))
    (when (bound-and-true-p rainbow-delimiters-mode) (rainbow-delimiters-mode -1))
    (when (bound-and-true-p symbol-overlay-mode) (symbol-overlay-mode -1))
    (when (bound-and-true-p ligature-mode) (ligature-mode -1))
    (when (bound-and-true-p which-func-mode) (setq-local which-func-mode nil))
    (message "Large file (>%d KB): disabled heavy visual modes for speed"
             (/ my/large-file-threshold 1024))))
(add-hook 'find-file-hook #'my/large-file-optimize -90)

;; which-func-ff-hook runs imenu synchronously across the ENTIRE buffer on every
;; find-file (e.g. ~490 ms on a 400 KB .el file).  Skip it on large files, and
;; defer it briefly on normal files so the buffer displays immediately.
(with-eval-after-load 'which-func
  (defun my/which-func-ff-hook-fast (orig)
    (cond
     ((> (buffer-size) my/large-file-threshold)
      (setq-local which-func-mode nil))
     (noninteractive
      (funcall orig))
     (t
      (let ((buf (current-buffer)))
        (run-with-idle-timer
         0.15 nil
         (lambda ()
           (when (buffer-live-p buf)
             (with-current-buffer buf
               (funcall orig)))))))))
  (advice-add 'which-func-ff-hook :around #'my/which-func-ff-hook-fast))
(setq inhibit-startup-screen t)
(setq display-line-numbers-type 'relative)
(global-display-line-numbers-mode 1)
;; Org 中行号会显著增加重绘开销，其他模式保留相对行号。
(defun my/org-disable-line-numbers ()
  (display-line-numbers-mode -1))
(add-hook 'org-mode-hook #'my/org-disable-line-numbers)
(global-hl-line-mode 1)
(add-to-list 'default-frame-alist '(undecorated . t))

;;; 字体
;; nerd icon 字体：挑一个真的装了的
;;
;; 注意 `find-font' 对没安装的 family 通常也会返回一个替代字体（fontconfig 的
;; 兜底匹配），所以不能只看它是否非 nil，必须核对返回实体的 family 名与请求
;; 的一致。否则会把图标码位绑到一个并不存在的家族上，字形回退到宽度不同的
;; 字体，mode-line / header-line 的度量就会抖动。
(defvar my-nerd-font
  (or (and (display-graphic-p)
           (seq-find (lambda (family)
                       (when-let* ((entity (find-font (font-spec :family family)))
                                   (found (font-get entity :family)))
                         ;; neomacs 的 `font-get' 会把 :family 返回成 symbol，
                         ;; 先 format 成字符串再比，别直接 downcase（对 symbol 会
                         ;; 报 Wrong type argument: char-or-string-p）。
                         (string-equal (downcase (format "%s" found))
                                       (downcase family))))
                     '("Maple Mono NF CN" "UbuntuMono Nerd Font"
                       "Symbols Nerd Font" "Fira Code Nerd Font")))
      "Maple Mono NF CN")
  "Family name of the installed Nerd Font used for icons.")

;; 注意别用带 "Mono" 的 Nerd Font 变体：为了严格等宽，Mono 变体会把
;; 图标压进半个字符格（advance 500/1000 em，墨迹约 0.42em），比 Maple Mono
;; NF CN / 非 Mono 的 UbuntuMono Nerd Font（约 0.68em）小一大截。
;;
;; 必须在 nerd-icons 加载之前设置，所以 nerd-icons 的 use-package 放在这行之后
(when my-nerd-font
  (setq nerd-icons-font-family my-nerd-font))

(use-package nerd-icons)

(defconst my-nerd-icon-ranges
  '((#xe000 . #xe00a)   ; Pomicons
    (#xe0a0 . #xe0d7)   ; Powerline
    (#xe200 . #xe2a9)   ; Font Awesome Extension
    (#xe300 . #xe3e3)   ; Weather
    (#xe5fa . #xe6b9)   ; Seti-UI + Custom
    (#xe700 . #xe8ef)   ; Devicons
    (#xea60 . #xec1e)   ; Codicons
    (#xed00 . #xf2ff)   ; Font Awesome
    (#xf000 . #xf381)   ; Font Logos
    (#xf400 . #xf533)   ; Octicons
    (#xf500 . #xfd46)   ; Material Design Icons (BMP)
    (#xf0001 . #xf1af0) ; Material Design Icons (plane 15)
    (#x23fb . #x23fe) #x2b58 #x2665 #x26a1)
  "Code point ranges used by nerd fonts.")

(defun my/set-icon-font (&optional frame)
  "Bind `my-nerd-icon-ranges' to `my-nerd-font' on FRAME."
  (let ((frame (or frame (selected-frame))))
    (when (and my-nerd-font (display-graphic-p frame))
      ;; FONTSET 传 nil + FRAME，表示"这个 frame 的 fontset"。
      ;; `(frame-parameter frame 'font)' 拿到的是字体名而不是 fontset 名，
      ;; 直接传会报 "Fontset ... does not exist"。
      (let ((spec (font-spec :family my-nerd-font)))
        (dolist (range my-nerd-icon-ranges)
          (set-fontset-font nil range spec frame 'prepend)
          (set-fontset-font "fontset-default" range spec frame 'prepend))))))

(defun my/set-font (&optional frame)
  "在 FRAME 上应用 `my-font' 和 `my-cjk-font'，并把图标码位绑到 nerd 字体。"
  (let ((frame (or frame (selected-frame))))
    (when (display-graphic-p frame)
      (set-frame-font my-font nil (list frame))
      (dolist (charset '(han cjk-misc))
        (set-fontset-font nil charset
                          (font-spec :family my-cjk-font)
                          frame))
      (my/set-icon-font frame))))

(add-hook 'after-make-frame-functions #'my/set-font)

;;; 主题
(straight-use-package 'catppuccin-theme)
(setq catppuccin-flavor 'frappe) ;; 'frappe, 'latte, 'macchiato, or 'mocha
(use-package solaire-mode
  :config
  (solaire-global-mode +1))

(defun my/apply-modeline-faces ()
  "Apply custom modeline and header-line face attributes after theme load."
  (set-face-attribute 'font-lock-function-name-face nil :weight 'bold)
  ;; 用 set-face-attribute 而不是 custom-set-faces，避免和 Custom 管理的
  ;; custom.el 互相覆盖。
  (set-face-attribute 'mode-line nil
                      :box nil :underline nil
                      :background 'unspecified
                      :foreground "#BDBDBD"
                      :weight 'bold)
  (set-face-attribute 'mode-line-inactive nil
                      :box nil :underline nil
                      :background 'unspecified
                      :foreground "#BDBDBD"
                      :weight 'bold)
  (set-face-attribute 'mode-line-buffer-id nil
                      :foreground "violet"
                      :weight 'bold)
  (set-face-attribute 'header-line nil
                      :background "#626262"
                      :foreground 'unspecified)
  (set-face-attribute 'header-line-inactive nil
                      :background "#323233"
                      :foreground 'unspecified))

(defun my/apply-startup-theme (&optional _frame)
  (when (memq #'my/apply-startup-theme after-make-frame-functions)
    (remove-hook 'after-make-frame-functions #'my/apply-startup-theme)
    (condition-case err
        (load-theme 'catppuccin :no-confirm)
      (file-missing
       (display-warning 'initialization
                        (format "Could not load Catppuccin: %s"
                                (error-message-string err)))
       (load-theme 'wombat :no-confirm)))

    ;;(load-theme 'manoj-dark t)
    ;;(load-theme 'leuven-dark t)

    (my/apply-modeline-faces)))

(add-hook 'after-make-frame-functions #'my/apply-startup-theme)
(unless (or noninteractive (bound-and-true-p my/dumping-emacs))
  (if (daemonp)
      (run-with-idle-timer 0.2 nil #'my/apply-startup-theme)
    (my/apply-startup-theme)))

;; Apply the font once, after the theme has initialized the default face.
(my/set-font)

(use-package doom-modeline
  :demand t
  :config
  (setq doom-modeline-icon t)
  (setq doom-modeline-major-mode-icon t)
  (setq doom-modeline-major-mode-color-icon t)
  (setq doom-modeline-buffer-state-icon t)
  (setq doom-modeline-buffer-modification-icon t)
  (setq doom-modeline-lsp-icon t)
  (setq doom-modeline-persp-icon t)
  (setq doom-modeline-check-icon t)
  (setq doom-modeline-check 'auto)

  (setq doom-modeline-vcs-icon t)
  (setq doom-modeline-vcs-display-function #'doom-modeline-vcs-name)
  (setq doom-modeline-vcs-state-faces-alist
      '((needs-update . (doom-modeline-warning bold))
        (removed . (doom-modeline-urgent bold))
        (conflict . (doom-modeline-urgent bold))
        (unregistered . (doom-modeline-urgent bold))))

  (setq doom-modeline-buffer-name t)
  (setq doom-modeline-project-name t)
  (setq doom-modeline-workspace-name t)
  (setq doom-modeline-persp-name t)
  (setq doom-modeline-unicode-number t)
  (setq doom-modeline-highlight-modified-buffer-name t)

  (setq doom-modeline-column-zero-based t)
  (setq doom-modeline-position-column-format '("C%c"))
  (setq doom-modeline-enable-buffer-position t)
  (setq doom-modeline-position-column-line-format '("%l:%c"))

  (setq doom-modeline-minor-modes nil)

  (setq doom-modeline-selection-info t)
  (setq doom-modeline-enable-word-count nil)

  (add-hook 'doom-modeline-mode-hook
            (lambda ()
              (setq-default header-line-format
                            '("%e" (:eval (doom-modeline-format--main))))
              (setq-default mode-line-format nil)))
  (doom-modeline-mode 1))

(provide 'ui)
;;; ui.el ends here
