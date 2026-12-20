;;; keybindings.el --- 全局键位  -*- lexical-binding: t; -*-
;;
;; 约定：
;;   * 全局键用 `bind-key'（底层是 `keymap-global-set'）；
;;   * 只在某个 major mode 生效的键放进 `with-eval-after-load'；
;;   * 同一功能只在这里绑一次，别在别的文件里重复绑（C-c C-e 曾经在
;;     packages.el 里也绑了一遍）。
;; 查键：C-h k，最近按过的键：C-h l。

;;; Code:

;;; 第三方变量/命令声明（只为消 byte-compile 告警，运行时由各包自己提供）
(defvar org-mode-map)
(defvar dirvish-mode-map)
(defvar rust-mode-map)
(declare-function hs-toggle-hiding "hideshow" (&optional arg))
(declare-function ace-window "ace-window" (&optional arg))
(declare-function symbol-overlay-put "symbol-overlay" (&optional arg))
(declare-function symbol-overlay-switch-forward "symbol-overlay" (&optional arg))
(declare-function symbol-overlay-switch-backward "symbol-overlay" (&optional arg))
(declare-function symbol-overlay-remove-all "symbol-overlay" (&optional arg))
(declare-function org-insert-todo-heading-respect-content "org" (&optional arg))
(declare-function org-latex-preview "org" (&optional arg))
(declare-function org-next-visible-heading "org" (arg))
(declare-function org-previous-visible-heading "org" (arg))
(declare-function dired-omit-mode "dired-x" (&optional arg))
(declare-function dired-up-directory "dired" (&optional other-window))
(declare-function dirvish-subtree-clear "dirvish" (&optional arg))
(declare-function dirvish-subtree-toggle "dirvish" (&optional arg))
(declare-function password-store-copy "password-store" (&optional entry))
(declare-function hydra-buffer-menu/body "menus" ())
(declare-function lsp-bridge-peek "lsp-bridge" ())
(declare-function lsp-bridge-find-def "lsp-bridge" ())
(declare-function lsp-bridge-find-def-return "lsp-bridge" ())
(declare-function cargo-mode-execute-task "cargo-mode" (&rest _))
(declare-function my-compile-comint "programming" (&optional arg))
(declare-function my-dirvish-side-toggle "file-management" ())
(declare-function ghostel "ghostel" (&rest _))
(declare-function embark-export-write "embark" ())

;;; 基础编辑
(defalias 'yes-or-no-p 'y-or-n-p)

(bind-key "C-V" #'yank)
(bind-key "C-Z" #'undo)
(bind-key "C-k" #'kill-line)
(bind-key "C-a" #'back-to-indentation)
(bind-key "C-<tab>" #'hs-toggle-hiding)
(bind-key "C-\\" #'toggle-input-method)

;; 数字 +1
(defun my/increment-number-at-point ()
  "Add 1 to the number at point."
  (interactive)
  (let ((bounds (bounds-of-thing-at-point 'number)))
    (if bounds
        (let* ((beg (car bounds))
               (end (cdr bounds))
               (num-str (buffer-substring-no-properties beg end))
               (num (string-to-number num-str)))
          (delete-region beg end)
          (insert (number-to-string (1+ num))))
      (message "No number found at cursor"))))
(bind-key "C-+" #'my/increment-number-at-point)

;;; 智能词移动：遇到分隔符就停在分隔符上
;; 分隔符既包括括号/\\s( \\s)，也包括这里的 ?. ?\" ?\;
(defvar my-word-stop-chars '(?. ?\" ?\;))

(defun my--word-move (fwd)
  "Move one step forward (FWD=t) or backward (FWD=nil),
stopping at delimiters and `my-word-stop-chars'."
  (let* ((stop-p (lambda (c) (and c (or (memq c my-word-stop-chars)
                                       (memq (char-syntax c) '(?\( ?\)))))))
         (on-delim (and (not (if fwd (eobp) (bobp)))
                        (if fwd
                            (funcall stop-p (char-after))
                          (or (funcall stop-p (char-before))
                              (funcall stop-p (char-after)))))))
    (if on-delim
        (funcall (if fwd #'forward-char #'backward-char) 1)
      (let* ((orig (point))
             (bound (save-excursion
                      (funcall (if fwd #'forward-word #'backward-word) 1)
                      (point)))
             (stuck (if fwd (<= bound orig) (>= bound orig))))
        (if stuck
            (funcall (if fwd #'forward-char #'backward-char) 1)
          (let* ((regex (concat "\\s(\\|\\s)\\|"
                                (regexp-opt (mapcar #'char-to-string my-word-stop-chars))))
                 (stop (save-excursion
                         (if fwd
                             (if (re-search-forward regex bound t) (match-beginning 0) bound)
                           (if (re-search-backward regex bound t) (point) bound))))
                 (target (if fwd (min stop bound) (max stop bound))))
            (goto-char target)))))))

;; 这两个 advice 是"整体替换" right-word/left-word 的实现，故意不调用 ORIG-FUN，
;; 因此参数名用 _ORIG-FUN 表明它被忽略。
(defun my--right-word-advice (_orig-fun &rest args)
  "Move right by ARGS words using `my--word-move'."
  (let* ((arg (or (car args) 1))
        (fwd (< arg 0)))              ; negative arg → backward
    (dotimes (_ (abs arg))
      (my--word-move (not fwd)))))

(defun my--left-word-advice (_orig-fun &rest args)
  "Move left by ARGS words using `my--word-move'."
  (let* ((arg (or (car args) 1))
        (rev (< arg 0)))              ; negative arg → forward
    (dotimes (_ (abs arg))
      (my--word-move rev))))

(advice-add 'right-word :around #'my--right-word-advice)
(advice-add 'left-word  :around #'my--left-word-advice)

;;; 删除
(defun my/backspace-region ()
  "Return the backward deletion range in reverse order, or nil at buffer start."
  (unless (bobp)
    (let ((end (point))
          (bol (line-beginning-position)))
      (save-excursion
        (when (zerop (skip-chars-backward " \t"))
          (save-restriction
            ;; Ignore delimiters after point when finding the previous word.
            (narrow-to-region (point-min) end)
            (my--word-move nil)))
        (if (< (point) bol)
            (cons bol (1- bol))
          (cons end (point)))))))

(defun my/control-backspace ()
  "Delete the previous space run, word, delimiter or newline without copying."
  (interactive)
  (when-let* ((range (my/backspace-region)))
    (delete-region (cdr range) (car range))))

(defun my/meta-backspace ()
  "Kill the same text as `my/control-backspace' for later yanking."
  (interactive)
  (when-let* ((range (my/backspace-region)))
    (kill-region (car range) (cdr range))))

(bind-key "C-<backspace>" #'my/control-backspace)
(bind-key "C-DEL" #'my/control-backspace)
(bind-key "M-<backspace>" #'my/meta-backspace)
(bind-key "M-DEL" #'my/meta-backspace)

;;; 窗口
(bind-key "C-}" #'shrink-window-horizontally)
(bind-key "C-{" #'enlarge-window-horizontally)
(bind-key "C-:" #'enlarge-window)
(bind-key "C-\"" #'shrink-window)
(bind-key "M-," #'ace-window)
(bind-key "M-." #'other-window)

;;; buffer
(defun my/kill-buffer-and-window ()
  "Kill the current buffer and delete its window."
  (interactive)
  (kill-current-buffer)
  (delete-window))

(bind-key "C-x <down>" #'my/kill-buffer-and-window)
(bind-key "C-x C-<down>" #'my/kill-buffer-and-window)
(bind-key "<f1>" #'dired)
(bind-key "<f2>" #'ibuffer)

;;; 符号高亮（只在 prog-mode）
(with-eval-after-load 'symbol-overlay
  (bind-key "C-<return>" #'symbol-overlay-put prog-mode-map)
  (bind-key "C-S-<up>" #'symbol-overlay-switch-forward prog-mode-map)
  (bind-key "C-S-<down>" #'symbol-overlay-switch-backward prog-mode-map)
  (bind-key "<f8>" #'symbol-overlay-remove-all prog-mode-map))

;;; org
(with-eval-after-load 'org
  ;; 折行时 C-a 与 Home 一样按屏幕行移动，和 C-e 保持一致。
  (bind-key "C-a" #'org-beginning-of-line org-mode-map)
  (bind-key "C-<return>" #'org-insert-todo-heading-respect-content org-mode-map)
  (bind-key "C-`" #'org-latex-preview org-mode-map)
  (bind-key "C-S-<down>" #'org-next-visible-heading org-mode-map)
  (bind-key "C-S-<up>" #'org-previous-visible-heading org-mode-map))

;;; dirvish
(with-eval-after-load 'dirvish
  (bind-key "C-h" #'dired-omit-mode dirvish-mode-map)
  (bind-key "<left>" #'dired-up-directory dirvish-mode-map)
  (bind-key "<right>" #'dired-find-file dirvish-mode-map)
  (bind-key "C-<tab>" #'dirvish-subtree-clear dirvish-mode-map)
  (bind-key "TAB" #'dirvish-subtree-toggle dirvish-mode-map))

;;; 书签 / 寄存器 / 密码
(bind-key "C-c m" #'bookmark-set)
(bind-key "C-c g" #'bookmark-jump)
(bind-key "C-c s" #'point-to-register)
(bind-key "C-c f" #'jump-to-register)
(bind-key "M-p" #'password-store-copy)

;;; hydra 菜单（定义在 menus.el）
(bind-key "M-b" #'hydra-buffer-menu/body)

;;; lsp-bridge
(bind-key "<f3>" #'lsp-bridge-peek)
(bind-key "<f4>" #'lsp-bridge-find-def)

(defun my/find-def-return ()
  "Jump back after a `lsp-bridge-find-def' style jump.
Use `lsp-bridge-find-def-return' when this buffer has a lsp-bridge mark
ring (i.e. you jumped into it), otherwise fall back to `xref-go-back'."
  (interactive)
  (cond
   ((and (fboundp 'lsp-bridge-find-def-return)
         (bound-and-true-p lsp-bridge-mark-ring))
    (lsp-bridge-find-def-return))
   ((fboundp 'xref-go-back) (xref-go-back))
   ((fboundp 'pop-tag-mark) (pop-tag-mark))
   (t (user-error "Nothing to jump back to"))))

(bind-key "<S-f4>" #'my/find-def-return)
(bind-key "<C-f4>" #'my/find-def-return)

;;; 编译 / 宏 / 其它
(bind-key "<f5>" #'my-compile-comint)
(with-eval-after-load 'rust-mode
  (bind-key "<f5>" #'cargo-mode-execute-task rust-mode-map))
(bind-key "<f7>" #'kmacro-start-macro-or-insert-counter)

(defun my-kill-then-yank ()
  "Kill the whole line and yank it back (i.e. move the line)."
  (interactive)
  (kill-whole-line)
  (yank))

(bind-key "M-k" #'my-kill-then-yank)
(bind-key "M-s" #'ghostel)

;; 必须在此处 require：ff-search-directories 只有被 defvar 后，
;; 下面的 let 在 lexical-binding 下才会做动态绑定，ff-find-other-file 才看得到。
(require 'find-file)
(bind-key "M-]"
          (lambda ()
            (interactive)
            (let ((ff-search-directories '("." "src" "include" ".." "../src" "../include")))
              (ff-find-other-file t)
              (delete-other-windows))))

;;; minibuffer
(define-key minibuffer-local-map (kbd "C-c C-e") #'embark-export-write)

;;; 打开配置本身
(defun open-init-file()
  "Open init.el."
  (interactive)
  (find-file "~/.emacs.d/init.el"))

(defun hotkeys()
  "Open keybindings.el."
  (interactive)
  (find-file "~/.emacs.d/lisp/keybindings.el"))

(bind-key "M-<f2>"
          (lambda ()
            (interactive)
            (dired "~/.emacs.d/lisp/")))

;;; dirvish 侧边栏（命令定义在 file-management.el）
(bind-key "s-a" #'my-dirvish-side-toggle)
(bind-key "M-a" #'my-dirvish-side-toggle)

;;; 求值并插入结果
(defun my/eval-and-insert ()
  "Evaluate the preceding sexp and insert its value at point."
  (interactive)
  (with-syntax-table emacs-lisp-mode-syntax-table
    (eval-last-sexp t)))

(bind-key* "C-x e" #'my/eval-and-insert)

(provide 'keybindings)
;;; keybindings.el ends here
