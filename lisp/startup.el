;;; startup.el --- 启动流程：straight 引导、custom-file、编码、环境变量  -*- lexical-binding: t; -*-
;;
;; 这个文件在 init.el 里紧跟个人设置加载，位置很靠前：后面的模块都用 use-package，
;; 而 use-package + straight 必须先在这里装好。

;;; Code:

(defvar straight-check-for-modifications)
(defvar straight-use-package-by-default)
(declare-function straight-use-package "straight" (package &rest _))
(declare-function exec-path-from-shell-initialize "exec-path-from-shell" ())

(setq ring-bell-function 'ignore)

(setq undo-auto-current-boundary-timer nil)

(setq initial-major-mode 'fundamental-mode)

;;(setq load-prefer-newer t)

;;; straight 引导
;; 变量要在 bootstrap 之前设好：defcustom 不会覆盖已经 setq 过的值。
(setq straight-check-for-modifications '(check-on-save find-when-checking))

(defvar bootstrap-version)
(let* ((bootstrap-file
        (expand-file-name "straight/repos/straight.el/bootstrap.el" user-emacs-directory))
       (straight-el
        (expand-file-name "straight/repos/straight.el/straight.el" user-emacs-directory))
       (straight-elc (concat straight-el "c"))
       (bootstrap-version 7))
  (unless (file-exists-p bootstrap-file)
    (with-current-buffer
        (url-retrieve-synchronously
         "https://raw.githubusercontent.com/radian-software/straight.el/develop/install.el"
         'silent 'inhibit-cookies)
      (goto-char (point-max))
      (eval-print-last-sexp)))
  ;; Avoid invoking the byte-compiler when straight.elc is up to date.
  (if (and (file-exists-p straight-elc)
           (not (file-newer-than-file-p straight-el straight-elc)))
      (progn
        (require 'cl-lib)
        (cl-letf (((symbol-function #'byte-recompile-file) #'ignore))
          (load bootstrap-file nil 'nomessage)))
    (load bootstrap-file nil 'nomessage)))

(straight-use-package 'use-package)
(setq use-package-always-defer t)

(setq straight-use-package-by-default t)

;;; 编码
(setenv "PYTHON_BASIC_REPL" "1")
(prefer-coding-system 'utf-8)
(set-default-coding-systems 'utf-8)
(set-terminal-coding-system 'utf-8)
(set-keyboard-coding-system 'utf-8)
(setq buffer-file-coding-system 'utf-8)

;;; 从 shell 继承 PATH 等环境变量（GUI 启动时 Emacs 拿不到）
(defun my/cached-exec-path-from-shell ()
  "Restore cached PATH/exec-path unless shell startup files changed."
  (let* ((cache (expand-file-name ".cache/exec-path-cache.el" user-emacs-directory))
         (rc-files (delq nil (mapcar (lambda (f)
                                       (let ((p (expand-file-name f "~")))
                                         (and (file-exists-p p) p)))
                                     '(".bashrc" ".bash_profile" ".profile" ".zshrc" ".zprofile"))))
         (cache-valid (and (file-exists-p cache)
                           (cl-every (lambda (rc)
                                       (not (file-newer-than-file-p rc cache)))
                                     rc-files))))
    (if cache-valid
        (load cache nil 'nomessage)
      (require 'exec-path-from-shell)
      (exec-path-from-shell-initialize)
      (make-directory (file-name-directory cache) t)
      (with-temp-file cache
        (insert ";;; -*- lexical-binding: t; -*-\n")
        (prin1 `(progn
                  (setenv "PATH" ,(getenv "PATH"))
                  (setq exec-path ',exec-path))
               (current-buffer))))))

(use-package exec-path-from-shell
  :defer t)
(my/cached-exec-path-from-shell)

;;; Custom
;; 注意：init.el 里的 (require 'custom) 是空操作（custom 是内建特性），
;; 用户用 customize 保存的设置就是靠这里加载的。
(setq custom-file (expand-file-name "custom.el" user-emacs-directory))
(when (file-exists-p custom-file)
  (load custom-file))

(provide 'startup)
;;; startup.el ends here
