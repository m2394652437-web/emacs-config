;;; file-management.el --- 文件、dired 与 dirvish 侧边栏  -*- lexical-binding: t; -*-
;;
;; 内容分两块：
;;   1. dired / 自动刷新等基础设置
;;   2. dirvish 侧边栏及其辅助命令

;;; Code:

;; 第三方包里的变量与函数，声明一下只为消 byte-compile 告警；
;; 运行时由下面的 use-package 负责加载。
(defvar dired-omit-files)
(defvar dirvish-attributes)
(defvar dirvish-side-attributes)
(defvar dirvish-side-auto-expand)
(defvar dirvish-side-open-file-action)
(declare-function dirvish-override-dired-mode "dirvish" (&optional arg))
(declare-function dirvish-side-follow-mode "dirvish" (&optional arg))
(declare-function dirvish-side "dirvish-side" (&rest _))
(declare-function dirvish--find-entry "dirvish" (cmd dir))
(declare-function dirvish-side--session-visible-p "dirvish" ())
(declare-function dired-goto-file "dired" (file))
(declare-function dired-get-marked-files "dired" (&optional localp arg filter distinguish-one-marked error))
(global-auto-revert-mode 1)

(setq dired-omit-files 
      (concat "\\`[#.]"      
              "\\|" 
              "\\`.*[~#]\\'" 
              "\\|" 
              "\\`\\.\\.\\'\\'" 
              ))

(add-hook 'dired-mode-hook 'dired-omit-mode)
(add-hook 'dired-mode-hook 'auto-revert-mode)

;;解决无法打开中文名文件夹
(setq dired-listing-switches
      "-l --almost-all --human-readable --group-directories-first --quoting-style=literal")

(use-package dirvish
  :straight ( :host github
      :repo "alexluigit/dirvish"
      :branch "main")
  :after dired
  :demand t
  :config
  (dirvish-override-dired-mode)
  (dirvish-side-follow-mode -1)
  (setq dirvish-side-auto-expand nil)
  (setq dirvish-attributes '(nerd-icons
     file-size
     ))
  (setq dirvish-side-attributes '(nerd-icons))

  ;; 打开文件后自动收起侧边栏（函数本身定义在下面，这里只记符号）
  (setq dirvish-side-open-file-action #'my-dirvish-side-close-after-open)

  (run-with-idle-timer
   1 nil
   (lambda ()
     (require 'dirvish-icons)
     (require 'nerd-icons)
     (require 'vc-git)
     (require 'recentf))))

;; `preload.pdmp' is built in a temporary directory, which can bake a bogus
;; path into `recentf-save-file'. Always pin it to the real user file.
(setq recentf-save-file (expand-file-name "recentf" user-emacs-directory))

;;; dirvish 侧边栏的辅助命令
;; 这些原来写在 (use-package dirvish :config ...) 里面，只要 dirvish 没加载成功，
;; keybindings.el 里绑到 my-dirvish-side-toggle 的键就是 void-function。
;; 挪到顶层后，dirvish 缺失只是调用时报错，键位本身仍然存在。

(defcustom my-dirvish-side-dir nil
  "Dirvish 侧边栏的默认目录；nil 表示用 ~。"
  :group 'dirvish
  :type '(choice (directory :tag "Directory")
                 (const :tag "Home" nil)))

(defun my-dirvish-side-close-after-open ()
  "Close the visible Dirvish sidebar after opening a file."
  (when-let* ((window (dirvish-side--session-visible-p)))
    (delete-window window)))

(defun my-dirvish-side-dir-or-home ()
  "Return `my-dirvish-side-dir', or the home directory when unset/empty."
  (or (and my-dirvish-side-dir (not (string-empty-p my-dirvish-side-dir))
           my-dirvish-side-dir)
      "~"))

(defun my-dirvish-side-toggle ()
  "Toggle the Dirvish sidebar, starting it in the current file's directory."
  (interactive)
  (require 'dirvish-side)
  (if (eq (selected-window) (dirvish-side--session-visible-p))
      (dirvish-side)
    (let* ((file buffer-file-name)
           (dir (file-name-as-directory
                 (expand-file-name
                  (if file
                      (file-name-directory file)
                    (my-dirvish-side-dir-or-home))))))
      (dirvish-side dir)
      (unless (equal (expand-file-name default-directory) dir)
        (dirvish--find-entry 'find-alternate-file dir))
      (when file (dired-goto-file file)))))

(defun my-dirvish-side-set-dir ()
  "Read a directory and save it as `my-dirvish-side-dir'."
  (interactive)
  (let ((new-dir (read-directory-name "Dir: " "~")))
    (setq my-dirvish-side-dir
          (unless (string-empty-p (string-trim new-dir)) new-dir))
    (customize-save-variable 'my-dirvish-side-dir my-dirvish-side-dir)))

(provide 'file-management)
