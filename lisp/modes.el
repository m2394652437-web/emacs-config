;;; modes.el --- 各语言的 major mode 与 cargo 集成  -*- lexical-binding: t; -*-
;;
;; 语言相关的重大配置在 programming.el；这里只负责装 mode、关联扩展名，
;; 以及 cargo-mode 的 comint 行为。

;;; Code:

(defvar cargo-mode-use-comint)
(defvar cargo-mode--last-command)
(declare-function cargo-mode--start-cmd "cargo-mode" (name cmd project-root))
(declare-function cargo-mode-last-command "cargo-mode" ())

(use-package glsl-mode
  :defer t)

(use-package rust-mode
  :defer t)
(add-to-list 'auto-mode-alist '("\\.rs\\'" . rust-mode))

(use-package racket-mode
  :defer t)
(add-to-list 'auto-mode-alist '("\\.rkt\\'" . racket-mode))

(use-package cargo-mode
  :hook
  (rust-mode . cargo-minor-mode)
  :config
  (setq compilation-scroll-output t)
  (when cargo-mode-use-comint
    (advice-add 'cargo-mode--start-cmd :override
                (lambda (name cmd project-root)
                  (let* ((buffer-name (concat "*cargo-mode " name "*"))
                         (default-directory (or project-root default-directory)))
                    (save-some-buffers
                     (not compilation-ask-about-save)
                     (lambda ()
                       (and project-root
                            buffer-file-name
                            (string-prefix-p project-root
                                             (file-truename buffer-file-name)))))
                    (setq cargo-mode--last-command (list name cmd project-root))
                    (when-let* ((buf (get-buffer buffer-name)))
                      (kill-buffer buf))
                    (compile cmd t)
                    (with-current-buffer "*compilation*"
                      (rename-buffer buffer-name)
                      (setq-local truncate-lines t)
                      (local-set-key (kbd "q") 'kill-buffer-and-window)
                      (local-set-key (kbd "g") 'cargo-mode-last-command))
                    (get-buffer-process buffer-name)))))
  :custom
  (cargo-mode-use-comint t))


(use-package zig-mode)

;; (add-to-list 'auto-mode-alist '("\\.cpp\\'" . c++-ts-mode))
;; (add-to-list 'auto-mode-alist '("\\.hpp\\'" . c++-ts-mode))
;; (setq treesit-font-lock-level 4)

;;(require 'simpc-mode)
;; (add-to-list 'auto-mode-alist '("\\.[hc]?\\'" . simpc-mode))

(use-package textui
  :straight (:type git :host github :repo "yibie/textui"))

(use-package md-mode
  :straight (:type git :host github :repo "yibie/md-mode")
  :mode ("\\.md\\'" . md-mode))

(provide 'modes)
