;;; programming.el --- 编程相关的包、格式化、lsp-bridge、tree-sitter  -*- lexical-binding: t; -*-
;;
;; 分段：编译命令 / 格式化（reformatter）/ 项目管理 / 补全（lsp-bridge+acm）
;; / 变更钩子的防御性 advice / Haskell / multiple-cursors。

;;; Code:

;;; 第三方变量/函数声明（只为消 byte-compile 告警，运行时由各包提供）
(defvar lsp-bridge-python-command)
(defvar lsp-bridge-python-lsp-server)
(defvar lsp-bridge-c-lsp-server)
(defvar lsp-bridge-rust-lsp-server)
(defvar lsp-bridge-user-langserver-dir)
(defvar lsp-bridge-get-project-path-by-filepath)
(defvar lsp-bridge-enable-search-words)
(defvar lsp-bridge-enable-diagnostics)
(defvar lsp-bridge-enable-inlay-hint)
(defvar lsp-bridge-enable-auto-import)
(defvar lsp-bridge-log-level)
(defvar lsp-bridge-single-lang-server-mode-list)
(defvar lsp-bridge--before-change-begin-point)
(defvar lsp-bridge--before-change-end-point)
(defvar lsp-bridge--before-change-begin-pos)
(defvar lsp-bridge--before-change-end-pos)
(defvar acm-enable-comment-parse)
(defvar acm-backend-lsp-candidate-max-length)
(defvar acm-backend-lsp-fetch-completion-item-func)
(defvar acm-menu-frame)
(defvar acm-doc-frame)
(defvar tree-sitter-tree)
(declare-function straight-use-package "straight" (package &rest _))
(declare-function projectile-mode "projectile" (&optional arg))
(declare-function projectile-project-root "projectile" (&optional dir))
(declare-function yas-global-mode "yasnippet" (&optional arg))
(declare-function tree-sitter-mode "tree-sitter" (&optional arg))
(declare-function tree-sitter--do-parse "tree-sitter" ())
(declare-function lsp-bridge-find-def "lsp-bridge" ())
(declare-function lsp-bridge-find-def-return "lsp-bridge" ())
(declare-function lsp-bridge-find-references "lsp-bridge" ())
(declare-function lsp-bridge-rename "lsp-bridge" ())
(declare-function lsp-bridge-popup-documentation "lsp-bridge" ())
(declare-function lsp-bridge--point-position "lsp-bridge" (point))
(declare-function acm-hide "lsp-bridge" ())
(declare-function acm-terminal-active "acm-terminal" ())
(declare-function acm-terminal-deactive "acm-terminal" ())
(declare-function mc/load-lists "multiple-cursors-core" ())
(declare-function my/haskell-project-root "programming" (filepath))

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

;; reformatter 的宏会生成 defcustom / defun，必须写在顶层：放进
;; `use-package :config` 会被包进 eval-after-load，编译器看不到那些定义，
;; 而且会报 "make-variable-buffer-local not called at toplevel"。
(use-package reformatter :demand t)

;; C/C++ — astyle (supports stdin)
(reformatter-define c-format
  :program "astyle"
  :args '("--style=kr" "--suffix=none")
  :group 'convenience
  :lighter " CF")

;; Python — ruff (supports stdin)
(reformatter-define python-format
  :program "ruff"
  :args '("format" "-")
  :group 'convenience
  :lighter " PF")

;; Rust — rustfmt (supports stdin)
(reformatter-define rust-format
  :program "rustfmt"
  :args '("--emit=stdout")
  :group 'convenience
  :lighter " RF")

;; NASM assembly — nasfmt (no stdin, uses temp file)
(reformatter-define asm-format
  :program "~/.cargo/bin/nasfmt"
  :args nil
  :stdin nil
  :group 'convenience
  :lighter " AF")

;; Haskell — fourmolu (stdin, but told the real path so that it picks up
;; the project's .cabal/stack flags and language extensions).
;; `bin/fourmolu' is a thin wrapper around the copy shipped in the local
;; HLS bundle; see bin/fourmolu for why LD_LIBRARY_PATH is needed.
(reformatter-define haskell-format
  :program (expand-file-name "bin/fourmolu" user-emacs-directory)
  :args (list "--stdin-input-file"
              (or buffer-file-name
                  (expand-file-name "stdin.hs" temporary-file-directory)))
  :group 'convenience
  :lighter " HF")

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

(defconst my/c-header-extension-regexp "\\.\\(?:h\\|hh\\|hpp\\|hxx\\)\\'"
  "File extension pattern for C and C++ headers.")

(defun my/c-header-guard-stem (file)
  "Return the uppercase macro stem for header FILE."
  (let ((stem (upcase (replace-regexp-in-string
                       "[^a-zA-Z0-9_]" "_" (file-name-nondirectory file)))))
    (if (string-match-p "\\`[0-9]" stem) (concat "HEADER_" stem) stem)))

(defun my/c-insert-new-header-guard ()
  "Insert an include guard when a visited C or C++ header is empty."
  (when (and buffer-file-name
             (not buffer-read-only)
             (derived-mode-p 'c-mode 'c++-mode 'c-ts-mode 'c++-ts-mode)
             (string-match-p my/c-header-extension-regexp buffer-file-name)
             (zerop (buffer-size)))
    (let ((guard (my/c-header-guard-stem buffer-file-name)))
      (insert (format "#ifndef %s\n#define %s\n\n" guard guard))
      (save-excursion
        (insert (format "\n#endif /* %s */\n" guard))))))

(add-hook 'find-file-hook #'my/c-insert-new-header-guard)
(add-hook 'ff-file-created-hook #'my/c-insert-new-header-guard)
(add-hook 'after-set-visited-file-name-hook #'my/c-insert-new-header-guard)

(defun my/c-update-header-guard (old-file new-file)
  "Update the enclosing include guard after renaming OLD-FILE to NEW-FILE."
  (let* ((case-fold-search nil)
         (old-stem (my/c-header-guard-stem old-file))
         (new-stem (my/c-header-guard-stem new-file))
         (guard-pattern (concat "\\(" (regexp-quote old-stem) "_?\\)"))
         edits)
    (save-excursion
      (save-restriction
        (widen)
        (goto-char (point-min))
        (forward-comment (buffer-size))
        (when (looking-at "#[ \t]*pragma[ \t]+once[ \t]*$")
          (goto-char (match-end 0))
          (forward-comment (buffer-size)))
        (when (looking-at (concat "#[ \t]*ifndef[ \t]+" guard-pattern "\\_>"))
          (let* ((guard (match-string-no-properties 1))
                 (replacement (concat new-stem (substring guard (length old-stem))))
                 (depth 1))
            (push (list (match-beginning 1) (match-end 1) replacement) edits)
            (goto-char (match-end 0))
            (forward-comment (buffer-size))
            (when (looking-at (concat "#[ \t]*define[ \t]+\\("
                                      (regexp-quote guard) "\\)[ \t]*$"))
              (push (list (match-beginning 1) (match-end 1) replacement) edits)
              (goto-char (match-end 0))
              (while (and (> depth 0)
                          (re-search-forward
                           "^[ \t]*\\(#[ \t]*\\(?:if\\|ifdef\\|ifndef\\|endif\\)\\_>\\)" nil t))
                (unless (save-excursion
                          (save-match-data
                            (nth 8 (syntax-ppss (match-beginning 1)))))
                  (setq depth (+ depth (if (string-suffix-p "endif" (match-string 1)) -1 1)))))
              (when (zerop depth)
                (let ((endif-end (point)))
                  (cond
                   ((looking-at (concat "[ \t]*\\(?://\\|/\\*\\)[ \t]*\\("
                                        (regexp-quote guard) "\\)\\_>"))
                    (push (list (match-beginning 1) (match-end 1) replacement) edits))
                   ((looking-at "[ \t]*\\(/\\*[ \t]*\\*/\\)")
                    (push (list (match-beginning 1) (match-end 1)
                                (format "/* %s */" replacement))
                          edits)))
                  (goto-char endif-end)
                  (forward-comment (buffer-size)))
                (when (and (eobp) (not (string= guard replacement)))
                  (atomic-change-group
                    (pcase-dolist (`(,start ,end ,text) edits)
                      (goto-char start)
                      (delete-region start end)
                      (insert text))))))))))))

(defun my/c-sync-header-guard-after-rename (set-name &rest args)
  "Call SET-NAME with ARGS and synchronize a renamed header's include guard."
  (let ((old-file buffer-file-name))
    (prog1 (apply set-name args)
      (when (and old-file buffer-file-name (not buffer-read-only)
                 (derived-mode-p 'c-mode 'c++-mode 'c-ts-mode 'c++-ts-mode)
                 (string-match-p my/c-header-extension-regexp old-file)
                 (string-match-p my/c-header-extension-regexp buffer-file-name)
                 (not (equal (file-name-nondirectory old-file)
                             (file-name-nondirectory buffer-file-name))))
        (my/c-update-header-guard old-file buffer-file-name)))))

(advice-add 'set-visited-file-name :around #'my/c-sync-header-guard-after-rename)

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

;; Haskell — fourmolu
(add-hook 'haskell-mode-hook (lambda () (my/setup-format-keys #'haskell-format-buffer)))

;;end style

(use-package projectile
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
        (let* ((src (file-relative-name buffer-file-name (or proj-root dir)))
               (out (file-name-sans-extension src)))
          (setq-local compile-command
                      (concat cd-prefix
                              "gcc " (shell-quote-argument src)
                              " -o " (shell-quote-argument out)))))

       ;; C++ 文件
       ((string= ext "cpp")
        (let* ((src (file-relative-name buffer-file-name (or proj-root dir)))
               (out (file-name-sans-extension src)))
          (setq-local compile-command
                      (concat cd-prefix
                              "g++ " (shell-quote-argument src)
                              " -o " (shell-quote-argument out)))))

        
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
                             (file-relative-name buffer-file-name
                                                 (or proj-root dir))))))))))



(add-hook 'c-mode-hook 'setup-local-compile-command)
(add-hook 'c++-mode-hook 'setup-local-compile-command)
;; (add-hook 'racket-mode-hook 'setup-local-compile-command) 
(add-hook 'python-mode-hook 'setup-local-compile-command)


;; Yasnippet
(use-package yasnippet
  :defer t
  :config
  (unless (bound-and-true-p yas-global-mode)
    (yas-global-mode 1))
  (add-hook 'snippet-mode-hook (lambda () (tree-sitter-mode -1))) ;
  )
;; A dashboard has no editable file.  Keep snippets ready immediately
;; for daemon clients, terminal sessions and command-line file visits.
(if (and (display-graphic-p) (not (daemonp)) (null (cdr command-line-args)))
    (run-with-idle-timer 0.4 nil #'require 'yasnippet)
  (require 'yasnippet))
;; end Yasnippet
                      
(unless (or (display-graphic-p) noninteractive (bound-and-true-p my/dumping-emacs))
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
  :commands lsp-bridge-mode
  :config

  (setq lsp-bridge-python-command
	(expand-file-name "lsp-bridge-env/bin/python3" user-emacs-directory))

  ;; Jump/rename keys: M-. and M-, are already other-window / ace-window
  ;; in lisp/keybindings.el, so use a C-c C-j prefix map instead.
  (defvar my-lsp-bridge-map (make-sparse-keymap)
    "Keymap for lsp-bridge navigation commands.")
  (define-key my-lsp-bridge-map "d" #'lsp-bridge-find-def)
  (define-key my-lsp-bridge-map "b" #'lsp-bridge-find-def-return)
  (define-key my-lsp-bridge-map "r" #'lsp-bridge-find-references)
  (define-key my-lsp-bridge-map "n" #'lsp-bridge-rename)
  (define-key my-lsp-bridge-map "h" #'lsp-bridge-popup-documentation)
  (define-key lsp-bridge-mode-map (kbd "C-c C-j") my-lsp-bridge-map)
  (define-key lsp-bridge-mode-map (kbd "M-?") #'lsp-bridge-find-references)

  ;; lsp-bridge falls back to "project root = the file itself" when a file
  ;; has no .dir-locals.el and is not inside a git repo.  That gives every
  ;; file its own language server workspace, so require()/cross-file jumps
  ;; never work.  For Lua, use the LÖVE project directory (the one holding
  ;; conf.lua or main.lua) as the root instead.  For Haskell, HLS needs the
  ;; cabal/stack project root to load the build plan.
  (defun my/haskell-project-root (filepath)
    "Return the cabal/stack project root for FILEPATH, or nil."
    (locate-dominating-file
     filepath
     (lambda (dir)
       (seq-some (lambda (re) (directory-files dir nil re))
                 '("\\`cabal\\.project\\'" "\\`cabal\\.file\\'"
                   "\\`stack\\.yaml\\'" "\\`hie\\.yaml\\'"
                   "\\`package\\.yaml\\'" "\\.cabal\\'")))))

  (setq lsp-bridge-get-project-path-by-filepath
	(lambda (filepath)
	  (pcase (file-name-extension filepath)
	    ("lua"
	     (expand-file-name
	      (or (locate-dominating-file filepath "conf.lua")
		  (locate-dominating-file filepath "main.lua")
		  (file-name-directory filepath))))
	    ((or "hs" "lhs")
	     ;; HLS also works on a lone .hs file (single-file mode) as long as
	     ;; the server is given a directory as its workspace root.  Fall back
	     ;; to the file's own directory instead of returning nil: nil makes
	     ;; lsp-bridge use the file itself as the root, and HLS was declared
	     ;; "support-single-file": false in hls.json, so lsp-bridge simply
	     ;; switched LSP off for standalone .hs files (no completion at all).
	     (expand-file-name
	      (or (my/haskell-project-root filepath)
		  (file-name-directory filepath)))))))

  ;; lang server
  (setq lsp-bridge-python-lsp-server "pyright"
	lsp-bridge-c-lsp-server "clangd"
	lsp-bridge-rust-lsp-server "rust-analyzer"
	;; /home is mounted read-only here, so lua-language-server can't be
	;; installed into a PATH directory; it lives under user-emacs-directory
	;; and its config in lsp-bridge-langserver/ overrides langserver/sumneko.json
	lsp-bridge-user-langserver-dir
	(expand-file-name "lsp-bridge-langserver" user-emacs-directory)
	)

  (add-to-list 'exec-path
	       (expand-file-name "lsp-servers/lua-language-server/bin"
				 user-emacs-directory))
 
  (setq lsp-bridge-enable-search-words t
	lsp-bridge-enable-diagnostics t
	lsp-bridge-enable-inlay-hint t
	lsp-bridge-enable-auto-import nil
	lsp-bridge-log-level 'warning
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
  
  ;; if in CLI (never load during --batch dump)
  (unless (or (display-graphic-p) noninteractive (bound-and-true-p my/dumping-emacs))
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
    (cond
     ;; Later after-changes of one before-change (Emacs 31 `insert-file-contents'
     ;; with REPLACE, i.e. reformatter on save, reports a deletion and then an
     ;; empty insertion) would resend the stale before-change range: clangd
     ;; deletes the text twice, drifts, and finally drops the document
     ;; ("trying to get preamble for non-added document").
     ((and (not fresh) (= length 0))
      (unless (= begin end)
        (let* ((pos (lsp-bridge--point-position begin))
               (lsp-bridge--before-change-begin-pos pos)
               (lsp-bridge--before-change-end-pos pos)
               (lsp-bridge--before-change-end-point nil))
          (funcall orig begin end length))))
     ((not (and fresh bb be (<= bb begin) (<= (+ begin length) be)
                (<= (+ be (- end begin length)) (point-max))))
      (funcall orig begin end length))
     (t
      ;; Report the change as covering the whole before-change range.
      (let* ((new-end (+ be (- end begin length)))
             (unchanged (and (= new-end be)
                             my/lsp-bridge--before-change-text
                             (string= my/lsp-bridge--before-change-text
                                      (buffer-substring-no-properties bb new-end)))))
        (if unchanged
            (funcall orig begin end length)
          (let ((lsp-bridge--before-change-end-point nil))
            (funcall orig bb new-end (- be bb)))))))))

;; lsp-bridge computes columns with `encode-coding-region' on the buffer
;; itself.  It also does this from `before-change-functions', and while
;; `insert-file-contents' with REPLACE (used by reformatter, i.e. zig fmt on
;; save) is running, encoding a buffer region that spans the gap moves the
;; gap and scrambles the pending file text: the formatted line comes out
;; garbled, e.g. "struct { d    overview_select: struct {},".  Encoding a
;; copy of the line avoids touching the buffer.
(defun my/lsp-bridge--calculate-column ()
  "Return the UTF-16 offset of point in the current line."
  (let* ((end (point))
         (start (line-beginning-position))
         (width (- end start)))
    ;; ASCII and BMP characters each take one UTF-16 code unit.
    (if (and enable-multibyte-characters
             (or (= width (- (position-bytes end) (position-bytes start)))
                 (save-excursion
                   (goto-char start)
                   (= width (skip-chars-forward "\0-\uffff" end)))))
        width
      ;; Preserve the original encoding for surrogate pairs and raw bytes.
      (/ (- (length (encode-coding-string
                     (buffer-substring-no-properties start end) 'utf-16 t))
            2)
         2))))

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
         (buffer-disable-undo)
         (let ((print-length 40) (print-level 8))
           (insert (with-output-to-string (backtrace))))
         ;; Trim in chunks so a repeated error cannot grow the log forever.
         (when (> (buffer-size) 1048576)
           (delete-region (point-min) (- (point-max) 786432)))))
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

;;; ============================================================
;;; Haskell — haskell-mode + LSP via lsp-bridge/hls
;;; ============================================================

(defun my/haskell-disable-completion-resolve ()
  "Stop lsp-bridge from sending `completionItem/resolve' to HLS.

HLS advertises `completionProvider.resolveProvider = true' but no enabled
plugin implements the method, so every candidate selection answers with

  No plugin enabled for SMethod_CompletionItemResolve,
  potentially available: ghcide-completions

lsp-bridge only auto-disables resolve when the server replies with the
literal \"Unhandled method ...\" text, so it would keep re-sending the
request and echoing that message on every completion.  With the fetch hook
cleared lsp-bridge falls back to the `detail' / `additionalTextEdits'
fields HLS already sends inline in the CompletionItem, which is all
HLS ever provides anyway (ghcide has no resolve step)."
  (setq-local acm-backend-lsp-fetch-completion-item-func #'ignore))

(use-package haskell-mode
  :mode (("\\.hs\\'" . haskell-mode)
	 ("\\.lhs\\'" . haskell-literate-mode))
  :hook ((haskell-mode . haskell-indentation-mode)
	 (haskell-mode . haskell-decl-scan-mode)
	 (haskell-mode . haskell-doc-mode)
	 (haskell-mode . my/haskell-disable-completion-resolve))
  :config
  ;; Completion, diagnostics and navigation come from lsp-bridge +
  ;; haskell-language-server; these are haskell-mode's own helpers.
  (setq haskell-process-type 'cabal-repl
	haskell-tags-on-save t))

;; multiple-cursors
(use-package multiple-cursors
  :defer t
  :bind (("C->" . mc/mark-next-like-this)
         ("C-<" . mc/mark-previous-like-this)
         ("C-c C-<" . mc/mark-all-like-this))
  :config
  ;; hydra 里的 head 实际执行的是 `hydra-buffer-menu/<cmd>' 这种被重命名的
  ;; 命令，跟裸命令 mc/mark-next-like-this 不是同一个符号，因此
  ;; multiple-cursors 自带的 mc--default-cmds-to-run-once 保护不到它们。
  ;; 一旦这些名字被记进 mc/cmds-to-run-for-all，按一次 `n' 就会"对每个已有
  ;; 光标各执行一次" mc/mark-next-like-this，光标数变成 1 -> 2 -> 4 -> 8。
  ;; 这里强制把它们留在 run-once（run-once 优先判断，也不用再弹提问）。
  (mc/load-lists)
  (dolist (cmd '(hydra-buffer-menu/body
                 hydra-buffer-menu/mc/edit-lines
                 hydra-buffer-menu/mc/mark-all-like-this
                 hydra-buffer-menu/mc/mark-next-like-this
                 hydra-buffer-menu/mc/mark-previous-like-this
                 hydra-buffer-menu/nil))
    (setq mc/cmds-to-run-for-all (delq cmd mc/cmds-to-run-for-all))
    (add-to-list 'mc/cmds-to-run-once cmd)))

;; 自动清理临时文件
(add-hook 'emacs-lisp-mode-hook
          (lambda ()
            (setq lexical-binding t)))

;;high light
;;need M-x tree-sitter-install-lang first
(use-package tree-sitter-langs)
(defun my/start-programming-tools ()
  (unwind-protect
      (unless (bound-and-true-p tree-sitter-hl-mode)
        (tree-sitter-hl-mode 1))
    ;; Missing grammars should not prevent completion.
    (unless (bound-and-true-p lsp-bridge-mode)
      (lsp-bridge-mode 1))))

(defun my/setup-programming-tools ()
  ;; Never start LSP/tree-sitter in hidden internal buffers (e.g. Org src
  ;; fontification buffers like " *org-src-fontification:python-mode*").
  (unless (string-prefix-p " " (buffer-name))
    ;; Keep the first Lisp buffer usable during cold package loading.
    (if (and (derived-mode-p 'emacs-lisp-mode)
             (not (and (featurep 'lsp-bridge) (featurep 'tree-sitter-hl))))
        (let ((buffer (current-buffer)))
          (run-with-idle-timer
           0.3 nil
           (lambda ()
             (when (buffer-live-p buffer)
               (with-current-buffer buffer
                 (when (derived-mode-p 'emacs-lisp-mode)
                   (my/start-programming-tools)))))))
      (my/start-programming-tools))))

(add-hook 'prog-mode-hook #'my/setup-programming-tools)

(defun my/enable-hs-minor-mode ()
  (unless (string-prefix-p " " (buffer-name))
    (hs-minor-mode 1)))
(add-hook 'prog-mode-hook #'my/enable-hs-minor-mode)

;;; ============================================================
;;; Brackets — C-<up> / C-<down> (global)
;;; ============================================================
;; Point on a bracket:
;;   left  bracket + C-<up>   -> previous left bracket of the same level
;;   right bracket + C-<down> -> next right bracket of the same level
;;   when there is no bracket of that level: the enclosing one
;;   the other way round      -> the matching bracket (cross the block)
;; Point anywhere else, or a bracket that does not balance: plain
;; `forward-paragraph'/`backward-paragraph'.

(defconst my/bracket-open-chars "([{")
(defconst my/bracket-close-chars ")]}")
(defconst my/bracket-pairs '((?\( . ?\)) (?\[ . ?\]) (?\{ . ?\})))

(defun my/bracket--p (char)
  "Non-nil when CHAR is one of ()[]{}."
  (and char
       (or (string-search (char-to-string char) my/bracket-open-chars)
           (string-search (char-to-string char) my/bracket-close-chars))))

(defun my/bracket--open-p (char)
  "Non-nil when CHAR is an opening bracket."
  (and char (string-search (char-to-string char) my/bracket-open-chars)))

(defun my/bracket--mate (char)
  "The bracket that pairs with CHAR."
  (or (cdr (assq char my/bracket-pairs))
      (car (rassq char my/bracket-pairs))))

(defun my/bracket--inner-p (pos)
  "Non-nil when POS is inside a string or a comment."
  (let ((st (syntax-ppss pos)))
    (or (nth 3 st) (nth 4 st))))

(defun my/bracket--at-point ()
  "Cons of (CHAR . POS) for the bracket at point, or nil.
Prefers the character after point, then the one before it, and ignores
brackets inside strings and comments."
  (let ((pos (cond ((my/bracket--p (char-after)) (point))
                   ((my/bracket--p (char-before)) (1- (point))))))
    (when (and pos (not (my/bracket--inner-p pos)))
      (cons (char-after pos) pos))))

(defun my/bracket--match-manual (char pos)
  "Bracket matching CHAR at POS without relying on the syntax table.
Used by modes where brackets are not paren syntax."
  (let* ((open (my/bracket--open-p char))
         (mate (my/bracket--mate char))
         (dir (if open 1 -1))
         (depth 0)
         (p pos)
         (found nil))
    (save-excursion
      (catch 'done
        (while t
          (setq p (+ p dir))
          (when (or (>= p (point-max)) (< p (point-min)))
            (throw 'done nil))
          (let ((c (char-after p)))
            ;; Only brackets are worth a (comparatively slow) syntax check.
            (when (and (or (eq c char) (eq c mate))
                       (not (my/bracket--inner-p p)))
              (cond
               ((eq c char) (setq depth (1+ depth)))
               ((zerop depth) (setq found p) (throw 'done p))
               (t (setq depth (1- depth))))))))
      found)))

(defun my/bracket--match (char pos)
  "Position of the bracket matching CHAR at POS, or nil."
  (or (condition-case nil
          ;; `scan-lists' returns the position just past the closer.
          (if (my/bracket--open-p char)
              (1- (scan-lists pos 1 0))
            (scan-lists (1+ pos) -1 0))
        (scan-error nil))
      (my/bracket--match-manual char pos)))

(defun my/bracket--same-level (char pos dir)
  "Position of the nearest CHAR bracket to POS at POS's level, or nil.
DIR 1 searches forward, -1 backward.  A bracket of the same level wins;
anything deeper is skipped, so a struct literal's `};' cannot stop the
walk.  Falling back to a shallower level means the enclosing block, e.g.
the `}' that closes the function.  Brackets in strings and comments are
ignored."
  (let* ((depth (car (syntax-ppss pos)))
         (re (regexp-quote (char-to-string char)))
         (forward (> dir 0))
         (found nil)
         (cand nil)
         ;; Where the next search starts.  `syntax-ppss' moves point to
         ;; its argument, so point cannot be used to remember this.
         (start (if forward (min (point-max) (1+ pos)) pos)))
    (save-excursion
      (while (and (not found)
                  (if forward (< start (point-max)) (> start (point-min))))
        (goto-char start)
        (setq cand nil)
        (if (if forward (re-search-forward re nil t)
              (re-search-backward re nil t))
            ;; Continue past CAND so it is never matched twice.
            (setq cand (if forward (1- (point)) (point))
                  start (if forward (1+ cand) cand))
          (setq start (if forward (point-max) (point-min))))
        (when cand
          (let ((st (syntax-ppss cand)))
            (when (and (not (nth 3 st)) (not (nth 4 st)) (<= (car st) depth))
              (setq found cand))))))
    found))

(defun my/bracket-forward (&optional arg)
  "C-<down> on a bracket.
On a right bracket: the next right bracket of the same level.  On a
left bracket, or when no such bracket is found: the matching bracket.
Otherwise `forward-paragraph'."
  (interactive "p")
  (let* ((bp (my/bracket--at-point))
         (char (car-safe bp))
         (pos (cdr-safe bp))
         (target (when bp
                   (if (my/bracket--open-p char)
                       (my/bracket--match char pos)
                     (or (my/bracket--same-level char pos 1)
                         (my/bracket--match char pos))))))
    (if target
        (goto-char target)
      (forward-paragraph arg))))

(defun my/bracket-backward (&optional arg)
  "C-<up> on a bracket.
On a left bracket: the previous left bracket of the same level.  On a
right bracket, or when no such bracket is found: the matching bracket.
Otherwise `backward-paragraph'."
  (interactive "p")
  (let* ((bp (my/bracket--at-point))
         (char (car-safe bp))
         (pos (cdr-safe bp))
         (target (when bp
                   (if (my/bracket--open-p char)
                       (or (my/bracket--same-level char pos -1)
                           (my/bracket--match char pos))
                     (my/bracket--match char pos)))))
    (if target
        (goto-char target)
      (backward-paragraph arg))))

(defun my/bracket-navigation-setup ()
  "Bind C-<up>/C-<down> to bracket navigation in every buffer."
  (define-key global-map (kbd "C-<down>") #'my/bracket-forward)
  (define-key global-map (kbd "C-<up>") #'my/bracket-backward))

(my/bracket-navigation-setup)

 (use-package symbol-overlay
     :custom ((symbol-overlay-idle-time 0.1)
              (symbol-overlay-temp-highlight-single t))
     :hook ((prog-mode . symbol-overlay-mode)
            (conf-mode . symbol-overlay-mode))
     :config
     (set-face-attribute 'symbol-overlay-default-face nil
                         :background 'unspecified
                         :foreground "#e5c890"
			 ;;:weight 'bold
			 ))

(provide 'programming)
