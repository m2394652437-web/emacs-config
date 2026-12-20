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
(declare-function dired-move-to-filename "dired" (&optional raise-error eol))
(declare-function dirvish-narrow "dirvish-narrow" ())
(declare-function dirvish-subtree-clear "dirvish" (&optional arg))
(declare-function dirvish-subtree-toggle "dirvish" (&optional arg))
(declare-function avy-goto-line "avy" (&optional arg))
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

;;; 智能词移动：遇到分隔符就停在分隔符上，中文按词边界移动（ICU）
;; 分隔符既包括括号/\\s( \\s)，也包括这里的 ?. ?\" ?\;
(defvar my-word-stop-chars '(?. ?\" ?\;))

(defconst my/cjk-tokenizer-module-path
  (expand-file-name "native/cjk-tokenizer/cjk_tokenizer.so" user-emacs-directory))

(defvar my/cjk-tokenizer--loaded nil)

(defconst my/cjk-char-range
  "\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\U00020000-\U0002ebef")

(declare-function cjk-tokenizer-boundaries "cjk-tokenizer-module" (string))

(defun my/cjk-char-p (ch)
  "Return non-nil if character CH is a CJK unified ideograph."
  (and ch
       (or (<= #x3400 ch #x4dbf)
           (<= #x4e00 ch #x9fff)
           (<= #xf900 ch #xfaff)
           (<= #x20000 ch #x2ebef))))

(defun my/cjk-tokenizer-ensure ()
  "Load the ICU CJK tokenizer module once, returning non-nil when available."
  (unless my/cjk-tokenizer--loaded
    (setq my/cjk-tokenizer--loaded
          (if (and (fboundp 'module-load)
                   (file-exists-p my/cjk-tokenizer-module-path))
              (condition-case nil
                  (progn
                    (module-load my/cjk-tokenizer-module-path)
                    'ok)
                (error 'unavailable))
            'unavailable)))
  (eq my/cjk-tokenizer--loaded 'ok))

(defun my/cjk-region-has-cjk-p (beg end)
  "Return non-nil if the buffer region BEG..END contains a CJK ideograph."
  (save-excursion
    (goto-char beg)
    (skip-chars-forward (concat "^" my/cjk-char-range) end)
    (< (point) end)))

(defun my/cjk-word-boundary (orig target fwd)
  "Find the next (FWD=t) or previous (FWD=nil) CJK word boundary.
Searches between ORIG and TARGET, returning a buffer position or nil."
  (when (my/cjk-tokenizer-ensure)
    (let ((probe (if fwd
                     (save-excursion
                       (goto-char orig)
                       (skip-chars-forward (concat "^" my/cjk-char-range) target)
                       (and (< (point) target)
                            (my/cjk-char-p (char-after))
                            (point)))
                   (save-excursion
                     (goto-char orig)
                     (skip-chars-backward (concat "^" my/cjk-char-range) target)
                     (and (> (point) target)
                          (my/cjk-char-p (char-before))
                          (point))))))
      (when probe
        (let* ((run-beg (save-excursion
                          (goto-char probe)
                          (skip-chars-backward my/cjk-char-range (max (point-min) (- probe 512)))
                          (point)))
               (run-end (save-excursion
                          (goto-char probe)
                          (skip-chars-forward my/cjk-char-range (min (point-max) (+ probe 512)))
                          (point)))
               (text (buffer-substring-no-properties run-beg run-end))
               (bounds (cjk-tokenizer-boundaries text))
               (ref probe)
               result)
          (when bounds
            (if fwd
                (dolist (b bounds)
                  (let ((pos (+ run-beg b)))
                    (when (and (not result) (> pos ref))
                      (setq result pos))))
              (dolist (b bounds)
                (let ((pos (+ run-beg b)))
                  (when (< pos ref)
                    (setq result pos)))))
            result))))))

(defun my--word-move (fwd)
  "Move one step forward (FWD=t) or backward (FWD=nil),
stopping at delimiters, `my-word-stop-chars', and CJK word boundaries."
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
                 (target (if fwd (min stop bound) (max stop bound)))
                 (cjk-target (my/cjk-word-boundary orig target fwd)))
            (goto-char (or cjk-target target))))))))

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

(defun my--kill-word-advice (orig-fun arg)
  "Kill ARG words, respecting Chinese word boundaries when crossing CJK text."
  (let* ((beg (point))
         (n (or arg 1))
         (fwd (> n 0))
         (std-end (save-excursion
                    (forward-word n)
                    (point))))
    (if (and (my/cjk-tokenizer-ensure)
             (/= beg std-end)
             (my/cjk-region-has-cjk-p (min beg std-end) (max beg std-end)))
        (kill-region beg (save-excursion
                           (dotimes (_ (abs n))
                             (my--word-move fwd))
                           (point)))
      (funcall orig-fun n))))

(advice-add 'right-word :around #'my--right-word-advice)
(advice-add 'left-word  :around #'my--left-word-advice)
(advice-add 'kill-word  :around #'my--kill-word-advice)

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
(defun my/dirvish-jump-down (&optional n)
  "Jump down N file lines (default 5) in Dirvish/Dired."
  (interactive "p")
  (forward-line (* 5 (or n 1)))
  (when (eobp) (forward-line -1))
  (dired-move-to-filename))

(defun my/dirvish-jump-up (&optional n)
  "Jump up N file lines (default 5) in Dirvish/Dired."
  (interactive "p")
  (forward-line (* -5 (or n 1)))
  (when (bobp) (dired-move-to-filename))
  (or (dired-move-to-filename)
      (progn
        (forward-line 1)
        (dired-move-to-filename))))

(defun my/dirvish-mouse-find-file (event)
  "Open the clicked entry in Dirvish/side menu without splitting a window."
  (interactive "e")
  (mouse-set-point event)
  (dired-find-file))

(with-eval-after-load 'dirvish
  (bind-key "C-h" #'dired-omit-mode dirvish-mode-map)
  (bind-key "<left>" #'dired-up-directory dirvish-mode-map)
  (bind-key "<right>" #'dired-find-file dirvish-mode-map)
  (bind-key "<mouse-2>" #'my/dirvish-mouse-find-file dirvish-mode-map)
  (bind-key "C-<tab>" #'dirvish-subtree-clear dirvish-mode-map)
  (bind-key "TAB" #'dirvish-subtree-toggle dirvish-mode-map)
  (bind-key "/" #'dirvish-narrow dirvish-mode-map)
  (bind-key "C-j" #'avy-goto-line dirvish-mode-map)
  (bind-key "C-<up>" #'my/dirvish-jump-up dirvish-mode-map)
  (bind-key "C-<down>" #'my/dirvish-jump-down dirvish-mode-map))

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

;;; 鼠标侧键（后退 / 前进切换 buffer）
(bind-key "<mouse-8>" #'previous-buffer)
(bind-key "<mouse-9>" #'next-buffer)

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

(defun my/password-store-copy-recursive ()
  "Run `password-store-copy' even from inside an active minibuffer."
  (interactive)
  (let ((enable-recursive-minibuffers t))
    (call-interactively #'password-store-copy)))

(define-key minibuffer-local-map (kbd "M-p") #'my/password-store-copy-recursive)

(defun my/minibuffer-maybe-close (&optional _frame)
  "Abort the active minibuffer when focus leaves it for a normal window."
  (when-let* ((mb-win (active-minibuffer-window)))
    (when (and (> (recursion-depth) 0)
               (not (eq (selected-window) mb-win))
               (not (minibufferp))
               (not (derived-mode-p 'completion-list-mode 'embark-collect-mode)))
      ;; Defer so transient `with-selected-window' calls (e.g. consult preview)
      ;; and window selection itself finish before we abort.
      (run-at-time
       0 nil
       (lambda (win)
         (when (and (window-live-p win)
                    (eq win (active-minibuffer-window))
                    (> (recursion-depth) 0)
                    (not (eq (selected-window) win))
                    (not (minibufferp))
                    (not (derived-mode-p 'completion-list-mode 'embark-collect-mode)))
           (abort-minibuffers)))
       mb-win))))

(add-hook 'window-selection-change-functions #'my/minibuffer-maybe-close)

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
