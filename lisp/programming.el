;;; -*- lexical-binding: t; -*-
(setq process-connection-type t)

(defun my-compile-comint (cmd)
  "Compile in comint mode — buffer is editable, next-error still works."
  (interactive
   (list (read-shell-command "Compile: "
			     (if (functionp 'compile-command)
				 (funcall 'compile-command)
			       (eval compile-command)))))
  (compile cmd t))

(use-package magit
  :straight ( :host github
	      :repo "magit/magit"))

;;; ============================================================
;;; Formatters — unified via reformatter
;;; ============================================================

(use-package reformatter
  :config

  ;; C/C++ — astyle (supports stdin)
  (reformatter-define c-format
    :program "astyle"
    :args '("--style=kr" "--suffix=none")
    :lighter " CF")

  ;; Python — ruff (supports stdin)
  (reformatter-define python-format
    :program "ruff"
    :args '("format" "-")
    :lighter " PF")

  ;; Rust — rustfmt (supports stdin)
  (reformatter-define rust-format
    :program "rustfmt"
    :args '("--emit=stdout")
    :lighter " RF")

  ;; NASM assembly — nasfmt (no stdin, uses temp file)
  (reformatter-define asm-format
    :program "~/.cargo/bin/nasfmt"
    :args nil
    :stdin nil
    :lighter " AF"))

;;; -----------------------------------------------------------
;;; Mode hooks — format key + format-on-save
;;; -----------------------------------------------------------

(defun my/setup-format-keys (format-fn)
  "Bind C-S-f to FORMAT-FN and enable format-on-save for the buffer."
  (local-set-key (kbd "C-S-f") format-fn)
  (add-hook 'before-save-hook format-fn nil t))

;; C / C++
(dolist (hook '(c-mode-hook c++-mode-hook))
  (add-hook hook (lambda () (my/setup-format-keys #'c-format-buffer))))

;; Python
(add-hook 'python-mode-hook (lambda () (my/setup-format-keys #'python-format-buffer)))

;; Rust
(add-hook 'rust-mode-hook (lambda () (my/setup-format-keys #'rust-format-buffer)))

;; Zig — uses zig-mode's built-in reformatter definition
(add-hook 'zig-mode-hook (lambda () (my/setup-format-keys #'zig-format-buffer)))

;; NASM assembly
(add-hook 'asm-mode-hook
          (lambda ()
            (setq-local tab-width 4
                        indent-tabs-mode nil)
            (my/setup-format-keys #'asm-format-buffer)))

;;end style

(use-package projectile
  :ensure t
  :defer t
  :init
  (setq projectile-mode-line-prefix " Proj"
	projectile-enable-caching t)
  :config
  (projectile-mode +1)
  (setq projectile-switch-project-action 'projectile-vc))

(defun setup-local-compile-command ()
  "设置当前buffer的编译命令（根据文件类型）"
  (when buffer-file-name
    (let* ((dir (file-name-directory buffer-file-name))
           (ext (file-name-extension buffer-file-name))
           (proj-root (condition-case nil
                          (projectile-project-root)
                        (error nil)))
           (cd-prefix (if (and proj-root
                               (not (string= (expand-file-name dir)
                                             (expand-file-name proj-root))))
                          (concat "cd " (shell-quote-argument proj-root) " && ")
                        "")))

      (cond
       ;; C 文件
       ((string= ext "c")
        (let* ((current-file (file-name-nondirectory buffer-file-name))
               (output-name (file-name-sans-extension current-file))
               (c-files (directory-files dir nil "\\.c$")))
          (when c-files
            (setq-local compile-command
			(concat cd-prefix
                                "gcc "
                                (mapconcat #'shell-quote-argument c-files " ")
                                " -o " output-name)))))
 
       ;; C++ 文件
       ((string= ext "cpp")
        (let ((cpp-files (directory-files dir nil "\\.cpp$")))
          (when cpp-files
            (setq-local compile-command
                        (concat cd-prefix
                                "g++ "
                                (mapconcat #'shell-quote-argument cpp-files " ")
                                " -o main")))))

        
       ;; ;; Scheme 文件
       ;; ((string= ext "rkt")
       ;;  (let ((rkt-files (directory-files dir nil "\\.rkt$")))
       ;;    (when rkt-files
       ;;      (setq-local compile-command
       ;;                  (concat cd-prefix
       ;;                          "racket "
       ;;                          (mapconcat #'shell-quote-argument rkt-files " ")
       ;;                          )))))

       ;; Python 文件
       ((string= ext "py")
        (setq-local compile-command
                    (concat cd-prefix
                            "python3 "
                            (shell-quote-argument
                             (file-name-nondirectory buffer-file-name)))))))))



(add-hook 'c-mode-hook 'setup-local-compile-command)
(add-hook 'c++-mode-hook 'setup-local-compile-command)
;; (add-hook 'racket-mode-hook 'setup-local-compile-command) 
(add-hook 'python-mode-hook 'setup-local-compile-command)


;; Yasnippet
(use-package yasnippet
  :ensure t
  :defer nil
  :config
  (yas-global-mode 1)
  (add-hook 'snippet-mode-hook (lambda () (tree-sitter-mode -1))) ;
  )
;; end Yasnippet
                      
(unless (display-graphic-p)
  (straight-use-package
   '(popon :host nil :repo "https://codeberg.org/akib/emacs-popon.git"))
  (straight-use-package
   '(acm-terminal :host github :repo "twlz0ne/acm-terminal")))

;;; lsp-bridge
(use-package lsp-bridge
    :straight '(lsp-bridge :type git :host github :repo "manateelazycat/lsp-bridge"
            :files (:defaults "*.el" "*.py" "acm" "core" "langserver" "multiserver" "resources")
            :build (:not compile))
  :defer t
  :hook (prog-mode . lsp-bridge-mode)
  :config

  (setq lsp-bridge-python-command
	(expand-file-name "lsp-bridge-env/bin/python3" user-emacs-directory))

  ;; lang server
  (setq lsp-bridge-python-lsp-server "pyright"
	lsp-bridge-c-lsp-server "clangd"
	lsp-bridge-rust-lsp-server "rust-analyzer"
	
	)
 
  (setq lsp-bridge-enable-search-words t
	lsp-bridge-enable-diagnostics t
	lsp-bridge-enable-inlay-hint t
	lsp-bridge-enable-auto-import nil
	lsp-bridge-enable-log nil
	acm-enable-comment-parse nil
	;; zls puts full fn signatures in `detail' ("name => fn (...) T");
	;; a wide menu no longer fits after the cursor and acm-terminal
	;; pushes it to the right edge of the window.
	acm-backend-lsp-candidate-max-length 30
	)
  
  (with-eval-after-load 'lsp-bridge
    (add-to-list 'lsp-bridge-single-lang-server-mode-list
		 '(glsl-mode . "glsl_analyzer"))
    (add-to-list 'lsp-bridge-single-lang-server-mode-list
		 '(bash-mode . "bash-language-server")))
  
  ;; if in CLI
  (unless (display-graphic-p)
    (require 'acm-terminal))
  )

(defun my/toggle-acm-terminal ()
  "Toggle acm-terminal for terminal frames."
  (interactive)
  (if (featurep 'acm-terminal)
      (progn
        (ignore-errors (acm-hide))      ; clean up popon overlays
        (acm-terminal-deactive)          ; remove advices
        (setq acm-menu-frame nil         ; clear stale frame refs
              acm-doc-frame nil)
        (unload-feature 'acm-terminal)
        (message "acm-terminal disabled (child-frame mode)"))
    (require 'acm-terminal)
    (unless (display-graphic-p)
      (acm-terminal-active))
    (message "acm-terminal enabled (terminal mode)")))

;; lsp-bridge keeps the server's copy of a file in sync via before/after
;; change hooks, but it (1) drops any change whose after-range equals the
;; before-range, assuming only text properties changed -- so same-length
;; edits like `upcase-word' or a same-length `replace-match' never reach the
;; server -- and (2) sends the after-range text as the replacement for the
;; whole before-range, which is wrong when Emacs reports a smaller
;; after-range (e.g. `capitalize-word').  The server's copy then diverges:
;; diagnostics show up on code that is fine, and completion text edits
;; computed from the stale copy delete the wrong text.
(defvar-local my/lsp-bridge--before-change-text nil)
(defvar-local my/lsp-bridge--before-change-fresh nil
  "Non-nil until the first after-change following a before-change.")

(defun my/lsp-bridge-record-before-change-text (begin end)
  (setq my/lsp-bridge--before-change-fresh t)
  (setq my/lsp-bridge--before-change-text
        (when (< (- end begin) 4096)
          (buffer-substring-no-properties begin end))))

(defun my/lsp-bridge-sync-whole-change (orig begin end length)
  (let ((bb lsp-bridge--before-change-begin-point)
        (be lsp-bridge--before-change-end-point)
        (fresh my/lsp-bridge--before-change-fresh))
    (setq my/lsp-bridge--before-change-fresh nil)
    ;; Only widen to the before-change range once per before-change; some
    ;; primitives (e.g. `insert-file-contents' with REPLACE) report several
    ;; after-changes for one before-change, and the range is stale by then.
    (if (not (and fresh bb be (<= bb begin) (<= (+ begin length) be)
                  (<= (+ be (- end begin length)) (point-max))))
        (funcall orig begin end length)
      ;; Report the change as covering the whole before-change range.
      (let* ((new-end (+ be (- end begin length)))
             (unchanged (and (= new-end be)
                             my/lsp-bridge--before-change-text
                             (string= my/lsp-bridge--before-change-text
                                      (buffer-substring-no-properties bb new-end)))))
        (if unchanged
            (funcall orig begin end length)
          (let ((lsp-bridge--before-change-end-point nil))
            (funcall orig bb new-end (- be bb))))))))

;; lsp-bridge computes columns with `encode-coding-region' on the buffer
;; itself.  It also does this from `before-change-functions', and while
;; `insert-file-contents' with REPLACE (used by reformatter, i.e. zig fmt on
;; save) is running, encoding a buffer region that spans the gap moves the
;; gap and scrambles the pending file text: the formatted line comes out
;; garbled, e.g. "struct { d    overview_select: struct {},".  Encoding a
;; copy of the line avoids touching the buffer.
(defun my/lsp-bridge--calculate-column ()
  "Return the UTF-16 offset of point in the current line."
  (/ (- (length (encode-coding-string
                 (buffer-substring-no-properties (line-beginning-position)
                                                 (min (point) (point-max)))
                 'utf-16 t))
        2)
     2))

(with-eval-after-load 'lsp-bridge
  (advice-add 'lsp-bridge--calculate-column :override
              #'my/lsp-bridge--calculate-column)
  (advice-add 'lsp-bridge-monitor-before-change :after
              #'my/lsp-bridge-record-before-change-text)
  (advice-add 'lsp-bridge-monitor-after-change :around
              #'my/lsp-bridge-sync-whole-change))

;; If any function on `after-change-functions' signals, Emacs sets the whole
;; buffer-local list to nil: font-lock, tree-sitter and lsp-bridge all stop
;; tracking edits at once (highlighting and completion "disappear").  Catch
;; errors in those functions instead, and log them to find the culprit.
(defun my/change-hook-guard (orig &rest args)
  "Call ORIG with ARGS; on error log it and return `my/change-hook-failed'."
  (condition-case err
      (apply orig args)
    (error
     (let ((buf (current-buffer)))
       (with-current-buffer (get-buffer-create "*change-hook-errors*")
         (goto-char (point-max))
         (insert (format "\n==== %s  in %s  this-command=%s  args=%S\n%S\n"
                         (format-time-string "%F %T") (buffer-name buf)
                         this-command args err))
         (insert (with-output-to-string (backtrace)))))
     (message "Change hook error: %S (see *change-hook-errors*)" err)
     'my/change-hook-failed)))

(defun my/tree-sitter-change-guard (orig &rest args)
  ;; A failed incremental update leaves the syntax tree out of sync, so
  ;; rebuild it from scratch.
  (when (eq (apply #'my/change-hook-guard orig args) 'my/change-hook-failed)
    (setq tree-sitter-tree nil)
    (ignore-errors (tree-sitter--do-parse))))

(with-eval-after-load 'lsp-bridge
  (advice-add 'lsp-bridge-monitor-after-change :around #'my/change-hook-guard))
(with-eval-after-load 'tree-sitter
  (advice-add 'tree-sitter--after-change :around #'my/tree-sitter-change-guard))
(with-eval-after-load 'jit-lock
  (advice-add 'jit-lock-after-change :around #'my/change-hook-guard))

(defun my/edit-health ()
  "Report whether highlighting and lsp-bridge are still wired to this buffer.
Run it when highlighting or completion suddenly stops."
  (interactive)
  (message "change hooks: lsp-bridge=%s tree-sitter=%s jit-lock=%s | tree-sitter-hl=%s | lsp-bridge-mode=%s process=%s"
           (and (memq 'lsp-bridge-monitor-after-change after-change-functions) t)
           (and (memq 'tree-sitter--after-change after-change-functions) t)
           (and (memq 'jit-lock-after-change after-change-functions) t)
           (bound-and-true-p tree-sitter-hl-mode)
           (bound-and-true-p lsp-bridge-mode)
           (and (fboundp 'lsp-bridge-process-live-p) (lsp-bridge-process-live-p))))

;;end lsp bridge

;; multiple-cursors
(use-package multiple-cursors
  :defer t
  :bind (("C->" . mc/mark-next-like-this)
         ("C-<" . mc/mark-pruevious-like-this)
         ("C-c C-<" . mc/mark-all-like-this)))

;; 自动清理临时文件
(add-hook 'emacs-lisp-mode-hook
          (lambda ()
            (setq lexical-binding t)))

;;high light
;;need M-x tree-sitter-install-lang first
(use-package tree-sitter-langs)
(add-hook 'prog-mode-hook 'tree-sitter-hl-mode)

(add-hook 'prog-mode-hook 'hs-minor-mode)

(provide 'programming)
