;;; buffer-management.el --- ibuffer 配置与自动清理 buffer  -*- lexical-binding: t; -*-
;;
;; 两块：
;;   1. ibuffer 的显示格式、filter groups（按语言分组）
;;   2. auto-kill-buffer-mode：隐藏一段时间后自动杀掉指定的 buffer

;;; Code:

(require 'cl-lib)

(defvar ibuffer-show-empty-filter-groups)
(defvar ibuffer-saved-filter-groups)
(defvar nerd-icons-ibuffer-formats)
(declare-function ibuffer-switch-to-saved-filter-groups "ibuffer" (groups))
(declare-function nerd-icons-ibuffer-mode "nerd-icons-ibuffer" (&optional arg))

;;; ibuffer
(use-package nerd-icons-ibuffer
  :hook (ibuffer-mode . nerd-icons-ibuffer-mode))
(with-eval-after-load 'ibuffer

  (bind-key "<tab>" 'ibuffer-toggle-filter-group ibuffer-mode-map)
  (setq ibuffer-display-summary nil)
  (setq ibuffer-show-empty-filter-groups nil)
  
  (setq nerd-icons-ibuffer-formats
        '((mark modified locked " "
            (icon 2 2)
            (name 18 18 :left :elide)
            " "
            (size-h 9 -1 :right)
            " "
            (mode+ 16 16 :left :elide))
          (mark " " (name 16 -1))))

  (setq ibuffer-saved-filter-groups
	'(("group"
	   ("dir" (or (mode . dired-mode)))
	   ("assembly" (or (mode . asm-mode)))
	   ("c" (or (mode . c-mode)))
	   ("cpp" (or (mode . c++-mode)))
	   ("zig" (or (mode . zig-mode)))
	   ("rust" (or (mode . rust-mode)))
	   ("python" (or (mode . python-mode)))
	   ("sh" (or (mode . sh-mode)))	 
	   ("elisp" (or (mode . emacs-lisp-mode)))	 
	   ("lua" (or (mode . lua-mode)))
	   ("other programs" (or (derived-mode . prog-mode)))
	   ("shell" (or (mode . ghostel-mode)))	   
           ("org" (or (mode . org-mode)))
           ("markdown" (or (mode . md-mode)))
           ("racket" (or (mode . racket-mode)))
           ("magit" (or (mode . magit-status-mode)))
	   )))

  (add-hook 'ibuffer-hook
            (lambda ()
              (ibuffer-switch-to-saved-filter-groups "group")))

  )
;;end ibuffer

;;auto kill buffers
(defcustom auto-kill-buffer-modes '()
  "List of major modes whose buffers are auto-killed when hidden."
  :type '(repeat symbol)
  :group 'convenience)

(defcustom auto-kill-buffer-names '()
  "List of regexp patterns matching buffer names to auto-kill when hidden."
  :type '(repeat regexp)
  :group 'convenience)

(defvar auto-kill-buffer--cleanup-timer nil)

;;;###autoload
(define-minor-mode auto-kill-buffer-mode
  "自动杀掉已经不再显示且匹配条件的 buffer。
条件见 `auto-kill-buffer-modes' 和 `auto-kill-buffer-names'。"
  :global t
  :lighter " AKB"
  :group 'convenience
  (if auto-kill-buffer-mode
      (add-hook 'window-configuration-change-hook #'auto-kill-buffer--schedule-cleanup)
    (remove-hook 'window-configuration-change-hook #'auto-kill-buffer--schedule-cleanup)
    (when (timerp auto-kill-buffer--cleanup-timer)
      (cancel-timer auto-kill-buffer--cleanup-timer)
      (setq auto-kill-buffer--cleanup-timer nil))))

(defun auto-kill-buffer--schedule-cleanup ()
  "Schedule hidden-buffer cleanup after window changes finish."
  (unless (timerp auto-kill-buffer--cleanup-timer)
    (setq auto-kill-buffer--cleanup-timer
          (run-with-idle-timer 0.2 nil #'auto-kill-buffer--run-cleanup))))

(defun auto-kill-buffer--run-cleanup ()
  "Run the hidden-buffer cleanup once the idle timer fires."
  (setq auto-kill-buffer--cleanup-timer nil)
  (when auto-kill-buffer-mode
    (auto-kill-buffer--cleanup)))

(defun auto-kill-buffer--cleanup ()
  "Kill hidden buffers matching `auto-kill-buffer-modes'/`auto-kill-buffer-names'."
  (dolist (buf (buffer-list))
    (when (and (buffer-live-p buf)
               (or (memq (buffer-local-value 'major-mode buf) auto-kill-buffer-modes)
                   (and auto-kill-buffer-names
                        (cl-some (lambda (re) (string-match-p re (buffer-name buf)))
                                 auto-kill-buffer-names)))
               (not (get-buffer-process buf))
               (not (get-buffer-window buf 'visible)))
      (kill-buffer buf))))

;;(add-to-list 'auto-kill-buffer-modes 'dired-mode)
(add-to-list 'auto-kill-buffer-modes 'help-mode)
;; Native compiler sentinels still write to hidden compilation buffers.
(setq auto-kill-buffer-modes (delq 'emacs-lisp-compilation-mode auto-kill-buffer-modes))
(add-to-list 'auto-kill-buffer-modes 'ibuffer-mode)
;;(add-to-list 'auto-kill-buffer-names "\\*scratch\\*")

(auto-kill-buffer-mode 1)
;;end auto kill buffers

(provide 'buffer-management)
