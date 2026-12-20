;;; packages.el --- 补全/搜索以及其它第三方包的配置  -*- lexical-binding: t; -*-
;;
;; 分组：异步与编译、密码、窗口布局、补全（vertico 家族）、embark、小工具。
;; 键位统一在 keybindings.el 里绑，这里只用 use-package 的 :bind 绑"该包自己的"
;; minibuffer 局部键（比如 marginalia-cycle）。

;;; Code:

(defvar async-bytecomp-allowed-packages)
(defvar embark-collect-mode-hook)
(declare-function dired-async-mode "dired-async" (&optional arg))
(declare-function async-bytecomp-package-mode "async-bytecomp" (&optional arg))
(declare-function gcmh-mode "gcmh" (&optional arg))
(declare-function marginalia-mode "marginalia" (&optional arg))
(declare-function benchmark-init/activate "benchmark-init" ())
(declare-function benchmark-init/deactivate "benchmark-init" ())
(declare-function consult-preview-at-point-mode "consult" (&optional arg))

;;; 异步：dired 的异步复制 + 异步 byte-compile
(use-package async
  :init
  (setq async-bytecomp-allowed-packages '(all))
  :config
  (require 'dired-async)
  (dired-async-mode 1)
  (async-bytecomp-package-mode 1))

(use-package with-editor)

(use-package transient
  :defer t)

(use-package clipetty
  :hook (after-init . global-clipetty-mode))

(use-package bind-key)

;;; 密码
(use-package password-store
  :straight nil
  :commands password-store-copy)

;;; 窗口布局
(use-package golden-ratio
  :hook (after-init . golden-ratio-mode)
  :custom
  (golden-ratio-exclude-modes '(occur-mode))
  ;;(golden-ratio-exclude-buffer-names '("*SIDE*"))
  (golden-ratio-exclude-buffer-regexp '("*SIDE")))

(use-package ace-window)
(use-package avy
  :commands avy-goto-line)

;;; 补全：vertico + orderless + marginalia + consult
(use-package vertico
  :hook (after-init . vertico-mode)
  :config
  (require 'vertico-mouse)
  (vertico-mouse-mode 1))
(setq vertico-count 6)

(use-package orderless
  :init
  (setq completion-styles '(orderless)))

(use-package marginalia
  :bind (:map minibuffer-local-map
              ("M-A" . marginalia-cycle))
  :config
  (marginalia-mode))

(use-package consult
  :bind (("C-s" . consult-line)))

;;; embark
(use-package embark)
(use-package embark-consult
  :after embark)
(with-eval-after-load 'embark-collect
  (require 'embark-consult)
  (add-hook 'embark-collect-mode-hook #'consult-preview-at-point-mode))

(use-package wgrep)
(setq wgrep-auto-save-buffer t)

;;; 小工具
(use-package drag-stuff
  :straight ( :host github
      :repo "rejeep/drag-stuff.el"
      :branch "master")
  :bind (("<M-up>" . drag-stuff-up)
         ("<M-down>" . drag-stuff-down)))

(use-package restart-emacs)

;; EMACS_BENCHMARK_INIT=1 emacs 启用启动分析。
(use-package benchmark-init
  :if (equal (getenv "EMACS_BENCHMARK_INIT") "1")
  :init (benchmark-init/activate)
  :hook (after-init . benchmark-init/deactivate))

;; C-c C-e（minibuffer 里 export-write）统一绑在 keybindings.el，这里不再重复绑。

(provide 'packages)
;;; packages.el ends here
