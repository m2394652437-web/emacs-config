;;; my-org-rails.el --- Org list rendering -*- lexical-binding: t; -*-
(defvar font-lock-beg)
(defvar font-lock-end)
(declare-function org-in-item-p "org-list" ())
(declare-function org-list-struct "org-list" ())
(declare-function org-list-get-top-point "org-list" (struct))
(declare-function org-list-get-bottom-point "org-list" (struct))
(declare-function org-parser-scan-rails "org-parser-native" (beg end))
(declare-function org-parser-scan-inline "org-parser-native" (beg end))

(defconst my/org-parser-so
  (expand-file-name "native/org-parser/org_parser.so" user-emacs-directory)
  "Path to the zero-dependency Rust Org parser dynamic module.")

(defvar my/dumping-emacs nil
  "When non-nil, skip loading dynamic modules so `dump-emacs-portable' succeeds.")

(defvar my/org-parser-native-loaded nil
  "Non-nil when the Rust Org parser dynamic module is loaded.")

(defun my/org-parser-load-native ()
  "Load the Rust Org parser dynamic module if available and not dumping."
  (when (and (not my/dumping-emacs)
             (not my/org-parser-native-loaded)
             (bound-and-true-p module-file-suffix)
             (file-readable-p my/org-parser-so))
    (setq my/org-parser-native-loaded
          (condition-case nil
              (progn (module-load my/org-parser-so)
                     (featurep 'org-parser-native))
            (error nil))))
  my/org-parser-native-loaded)

(my/org-parser-load-native)

(defsubst my/org-plus--indent-and-char (bol)
  "Move past indentation on line starting at BOL and return (INDENT . CHAR).
Uses `skip-chars-forward' for the common space-only case and falls back to
`current-indentation' only when a tab is present."
  (goto-char bol)
  (let* ((n (skip-chars-forward " "))
         (ch (char-after)))
    (if (eq ch ?\t)
        (progn
          (skip-chars-forward " \t")
          (cons (current-column) (char-after)))
      (cons n ch))))

(defsubst my/org-plus--other-marker-p (ch)
  "Return non-nil if point (at CH, first non-blank char) starts a non-`+' list item."
  (cond
   ((memq ch '(?- ?*))
    (memq (char-after (1+ (point))) '(?\s ?\t)))
   ((and ch (>= ch ?0) (<= ch ?9))
    (save-excursion
      (skip-chars-forward "0-9")
      (and (memq (char-after) '(?. ?\)))
           (memq (char-after (1+ (point))) '(?\s ?\t)))))
   (t nil)))

;; `+' 列表画成树：同级最后一项 └─，其余 ├──，上层还没完的画 │
(defun my/org-plus-last-item-p ()
  "当前行的 `+' 项后面没有同级 `+' 项时返回非 nil."
  (let ((ind (car (my/org-plus--indent-and-char (line-beginning-position)))))
    (save-excursion
      (catch 'done
        (while t
          (forward-line 1)
          (when (eobp) (throw 'done t))
          (let* ((info (my/org-plus--indent-and-char (point)))
                 (i (car info))
                 (ch (cdr info)))
            (unless (memq ch '(?\n nil))
              (cond ((> i ind))
                    ((and (= i ind)
                          (eq ch ?+)
                          (memq (char-after (1+ (point))) '(?\s ?\t)))
                     (throw 'done nil))
                    (t (throw 'done t))))))))))

(defun my/org-plus-tree-bullet ()
  (save-excursion
    (goto-char (match-beginning 0))
    `(face nil display ,(if (my/org-plus-last-item-p) "└─" "├─"))))

(defun my/org-plus-ancestors ()
  "往回找当前行的上层列表项，返回 ((列 . `+'项位置或 nil) ...)，内层在前."
  (let* ((info (my/org-plus--indent-and-char (line-beginning-position)))
         (cur (if (memq (cdr info) '(?\n nil)) most-positive-fixnum
                (car info)))
         (n 0) stack)
    (save-excursion
      (catch 'done
        (while (and (> cur 0) (< (setq n (1+ n)) 500) (zerop (forward-line -1)))
          (let* ((bol (point))
                 (linfo (my/org-plus--indent-and-char bol))
                 (i (car linfo))
                 (ch (cdr linfo)))
            (unless (memq ch '(?\n nil))
              (when (< i cur)
                (setq cur i)
                (cond ((and (eq ch ?+) (memq (char-after (1+ (point))) '(?\s ?\t)))
                       (push (cons i bol) stack))
                      ((my/org-plus--other-marker-p ch)
                       (push (cons i nil) stack))
                      (t (throw 'done nil)))))))))
    (nreverse stack)))

(defun my/org-plus-draw-rails (bol cols)
  "在 BOL 这一行的 COLS 列画 │。行太短（如空行）就画在行尾换行符上."
  (let (tail)
    (dolist (c (sort cols #'<))
      (goto-char bol)
      (let ((col (move-to-column c)))
        (cond ((and (= col c) (eq (char-after) ?\s))
               (put-text-property (point) (1+ (point)) 'display "│"))
              ((eolp)
               (setq tail (concat tail
                                  (make-string (- c (max col (+ (current-column) (length tail)))) ?\s)
                                  "│"))))))
    (when tail
      (goto-char bol)
      (end-of-line)
      (when (eq (char-after) ?\n)
        (put-text-property (point) (1+ (point)) 'display (concat tail "\n"))))))

(defun my/org-plus-tree-rails (limit)
  "把缩进里对应列显示成 │，连起同级的 `+' 项，空行也连.
优先使用单趟 Rust 动态模块（`org-parser-scan-rails'），否则回退到 Elisp 实现."
  (if (and my/org-parser-native-loaded
           (not (eq (line-beginning-position) my/org-plus-body-line)))
      (progn
        (beginning-of-line)
        (when (< (point) limit)
          (with-silent-modifications
            (org-parser-scan-rails (point) limit))
          (goto-char limit)))
    (let (stack started)
      (beginning-of-line)
      (while (< (point) limit)
        (let* ((bol (point))
               (i (skip-chars-forward " "))
               (ch (char-after))
               blank cols)
          (when (eq ch ?\t)
            (skip-chars-forward " \t")
            (setq i (current-column)
                  ch (char-after)))
          (setq blank (memq ch '(?\n nil)))
          (unless started
            (setq stack (my/org-plus-ancestors) started t)
            (goto-char bol)
            (setq i (skip-chars-forward " "))
            (when (eq (char-after) ?\t)
              (skip-chars-forward " \t")
              (setq i (current-column))))
          (when stack
            (unless blank
              (while (and stack (>= (caar stack) i)) (pop stack)))
            (dolist (e stack)
              ;; Each entry belongs to this traversal. Resolve it at most once.
              (when (integerp (cdr e))
                (setcdr e (save-excursion
                            (goto-char (cdr e))
                            (unless (my/org-plus-last-item-p) 'rail))))
              (when (cdr e) (push (car e) cols)))
            (when cols (my/org-plus-draw-rails bol cols)))
          (unless blank
            (when cols
              (goto-char bol)
              (skip-chars-forward " \t"))
            (cond ((and (eq ch ?+) (memq (char-after (1+ (point))) '(?\s ?\t)))
                   (when my/org-parser-native-loaded
                     (put-text-property (point) (1+ (point)) 'display
                                        (if (my/org-plus-last-item-p) "└─" "├─")))
                   (push (cons i bol) stack))
                  ((my/org-plus--other-marker-p ch)
                   (push (cons i nil) stack))))
          (goto-char bol)
          (unless (zerop (forward-line 1)) (goto-char limit))))))
  nil)

(defvar-local my/org-plus-body-line nil)

(defvar-local my/org-plus-old-range nil)

;; Cache only the last list line that Org itself indented.  A structural
;; change, a different line or a skipped change hook invalidates the entry.
(defvar-local my/org-list-prefix nil)
(defvar-local my/org-list-edit nil)

(defun my/org-indent-list-edit (original beg end &optional delay)
  "Reuse Org's prefixes for consecutive edits inside one list item."
  (let ((edit my/org-list-edit)
        (cached my/org-list-prefix))
    (setq my/org-list-edit nil my/org-list-prefix nil)
    (if (not (and edit (not delay) (= beg (car edit)) (= end (cdr edit))
                  my/org-plus-body-line (not (buffer-narrowed-p))))
        (funcall original beg end delay)
      (let ((bol my/org-plus-body-line))
        (if (and cached (= bol (cadr cached))
                 (not (eq (char-after bol) ?*)))
            (with-silent-modifications
              (add-text-properties beg end (cddr cached)))
          (funcall original beg end delay))
        (let ((line (get-text-property bol 'line-prefix))
              (wrap (get-text-property bol 'wrap-prefix)))
          (when (and line wrap)
            (setq my/org-list-prefix
                  (list (buffer-chars-modified-tick) bol 'line-prefix line 'wrap-prefix wrap))))))))

(with-eval-after-load 'org-indent
  (advice-add 'org-indent-add-properties :around #'my/org-indent-list-edit))

(defun my/org-plus-before-edit (beg end)
  "删除或替换前记录单行范围，避免将合并行误判为正文修改。"
  (unless (and my/org-list-prefix
               (= (car my/org-list-prefix) (buffer-chars-modified-tick)))
    (setq my/org-list-prefix nil))
  (setq my/org-plus-old-range
        (and (< beg end)
             (save-excursion
               (goto-char beg)
               (and (<= end (line-end-position))
                    (cons beg (- end beg)))))))

(defun my/org-plus-track-edit (beg end old-len)
  "仅在已有列表正文中修改单行文字时允许局部重绘。"
  (setq my/org-plus-body-line
        (and (if (zerop old-len)
                 (< beg end)
               (and my/org-plus-old-range
                    (= beg (car my/org-plus-old-range))
                    (= old-len (cdr my/org-plus-old-range))))
             (save-excursion
               (save-match-data
                 (goto-char beg)
                 (let ((bol (line-beginning-position)))
                   (and (<= end (line-end-position))
                        (goto-char bol)
                        (re-search-forward
                         "^[ \t]*\\(?:[-+*]\\|[0-9]+[.)]\\)[ \t]+[^ \t\n]" beg t)
                        bol))))))
  (unless (and my/org-plus-body-line (bound-and-true-p org-indent-mode))
    (setq my/org-list-prefix nil))
  (setq my/org-list-edit (and my/org-plus-body-line (cons beg end))
        my/org-plus-old-range nil))

(defun my/org-plus-tree-extend-region ()
  "列表结构可能改变时，重新绘制同一列表的符号和竖线。"
  (unless (eq font-lock-beg my/org-plus-body-line)
    (save-excursion
      (goto-char font-lock-beg)
      (skip-chars-backward " \t\n")
      (when-let* ((item (ignore-errors (org-in-item-p)))
                  (struct (progn (goto-char item) (org-list-struct)))
                  (top (org-list-get-top-point struct))
                  (bottom (org-list-get-bottom-point struct)))
        (when (or (< top font-lock-beg) (> bottom font-lock-end))
          (setq font-lock-beg (min top font-lock-beg)
                font-lock-end (max bottom font-lock-end))
          t)))))

(defun my/org-rust-inline-matcher (limit)
  "Single-pass Rust matcher replacing slow Org core font-lock matchers."
  (when (< (point) limit)
    (with-silent-modifications
      (org-parser-scan-inline (point) limit))
    (goto-char limit))
  nil)

(defconst my/org-rust-replaced-symbols
  '(org-do-emphasis-faces
    org-activate-links
    org-activate-tags
    org-activate-dates
    org-fontify-drawers
    org-font-lock-add-tag-faces)
  "Org font-lock matcher symbols replaced by the Rust single-pass scanner.")

(defconst my/org-rust-replaced-regex-prefixes
  '("\\<DEADLINE:"
    "\\<SCHEDULED:"
    "\\<CLOSED:"
    "\\<CLOCK:"
    "^\\(\\**\\)\\(\\* \\)\\(.*\\)"
    "^[ \t]*\\(\\(|\\|\\+-[-+]\\).*\\S-\\)"
    "^\\(?4:[ \t]*\\)\\(?1::\\(?2:\\S-+\\):\\)"
    "^\\(\\*+\\)\\(?: +\\(DONE\\|TODO\\)\\)"
    "^\\(\\*+\\)\\(?: +\\(?:DONE\\)\\)"
    "^[ \t]*\\(-\\)[ \t]"
    "^[ \t]+\\(*\\)[ \t]"
    "^\\(\\**\\)\\* "
    "\\(?:<\\|^\\[\\|[^]]\\[\\)\\([0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}")
  "Org font-lock regex prefixes replaced by the Rust single-pass scanner.")

(defun my/org-rust-keyword-replaced-p (kw)
  "Return non-nil when font-lock keyword KW is handled by Rust."
  (let ((h (and (consp kw) (car kw)))
        (body (and (consp kw) (format "%S" (cdr kw)))))
    (cond
     ;; Keep org-modern's border/pill callbacks; Rust handles stars/lists/dates/checkboxes.
     ((and body
           (string-search "org-modern--" body)
           (not (string-search "org-modern--star" body))
           (not (string-search "org-modern--checkbox" body)))
      nil)
     ((symbolp h) (memq h my/org-rust-replaced-symbols))
     ((stringp h)
      (cl-some (lambda (prefix) (string-prefix-p prefix h))
               my/org-rust-replaced-regex-prefixes))
     (t nil))))

(defvar-local my/org-rust-tagged-keywords nil
  "List of (REQUIRED-BITMASK . COMPILED-KEYWORD) pairs for short-circuit font-lock.")

(defun my/org-rust-keyword-mask (kw)
  "Return the conservative presence bitmask required for font-lock keyword KW."
  (let ((h (and (consp kw) (car kw))))
    (cond
     ((symbolp h)
      (cond
       ((memq h '(org-fontify-meta-lines-and-blocks
                  org-fontify-inline-src-blocks
                  org-fontify-macros))
        1)
       ((eq h 'org-activate-footnote-links) 2)
       ((memq h '(org-activate-target-links)) 64)
       ((memq h '(org-do-latex-and-related org-fontify-entities org-raise-scripts)) 1024)
       ((eq h 'org-font-lock-add-priority-faces) 32)
       (t 0)))
     ((stringp h)
      (cond
       ((string-search "#\\+" h) 1)
       ((string-search "[fn:" h) 2)
       ((string-search "-\\{5," h) 4)
       ((or (string-prefix-p "^[ \t]*|" h) (string-prefix-p "| *" h)) 8)
       ((string-search "\\[\\(?:" h) 256)
       ((string-search "\\[@" h) 16)
       ((string-search "\\[#." h) 32)
       ((string-search "<<" h) 64)
       ((string-search "@@" h) 128)
       ((string-search "::" h) 512)
       ((string-search ":ARCHIVE:" h) 2048)
       ((string-search "<[^>]+>" h) 4096)
       ((string-search "DONE\\|TODO" h) 32768)
       ((string-prefix-p "^\\(\\**\\)\\* " h) 8192)
       ((string-prefix-p "^\\*+" h) 8192)
       ((string-prefix-p "^[ \t]*\\(-\\)" h) 16384)
       ((string-prefix-p "^[ \t]+\\(*\\)" h) 16384)
       (t 0)))
     (t 0))))

(defun my/org-rust-fontify-region-fast (beg end &optional loudly)
  "Short-circuit `font-lock-default-fontify-region' using Rust presence bitmask."
  (if (not (and my/org-parser-native-loaded my/org-rust-tagged-keywords))
      (font-lock-default-fontify-region beg end loudly)
    (let ((save-point (point)))
      (save-match-data
        (save-restriction
          (widen)
          (let ((font-lock-beg beg)
                (font-lock-end end))
            (run-hooks 'font-lock-extend-region-functions)
            (setq beg (max (point-min) font-lock-beg)
                  end (min (point-max) font-lock-end))))
        (with-silent-modifications
          (font-lock-unfontify-region beg end)
          (let* ((mask (org-parser-scan-inline beg end))
                 (active (let (acc)
                           (dolist (pair my/org-rust-tagged-keywords)
                             (let ((req (car pair)))
                               (when (or (zerop req) (not (zerop (logand req mask))))
                                 (push (cdr pair) acc))))
                           (cons t (nreverse acc))))
                 (font-lock-keywords active))
            (goto-char beg)
            (font-lock-fontify-keywords-region beg end loudly))))
      (goto-char save-point)
      `(jit-lock-bounds ,beg . ,end))))

(defun my/org-rust-install-font-lock ()
  "Replace slow Org core regex matchers with the Rust single-pass scanner."
  (when my/org-parser-native-loaded
    (font-lock-add-keywords nil '((my/org-rust-inline-matcher)) 'append)
    (font-lock-set-defaults)
    (when (and (boundp 'font-lock-keywords) (consp font-lock-keywords))
      (let* ((compiled (eq (car font-lock-keywords) t))
             (body (if compiled (cdr font-lock-keywords) font-lock-keywords))
             (filtered (cl-remove-if #'my/org-rust-keyword-replaced-p body)))
        (setq font-lock-keywords (if compiled (cons t filtered) filtered))
        ;; Build tagged keyword table for `my/org-rust-fontify-region-fast'
        ;; (excluding `my/org-rust-inline-matcher' since we call Rust directly).
        (when compiled
          (setq my/org-rust-tagged-keywords
                (cl-loop for kw in filtered
                         unless (and (consp kw) (eq (car kw) 'my/org-rust-inline-matcher))
                         collect (cons (my/org-rust-keyword-mask kw) kw)))
          (setq-local font-lock-fontify-region-function
                      #'my/org-rust-fontify-region-fast))))))

;; Content-hash cache for `org-src-font-lock-fontify-block'.
;; Avoids switching to hidden ` *org-src-fontification:*' buffers and re-running
;; major-mode font-lock when a code block's (LANG . CODE) has already been seen.
(defvar my/org-src-fontify-cache (make-hash-table :test 'equal :size 128)
  "Cache mapping (LANG . CODE) to relative (START END . FACE) intervals.")

(defconst my/org-src-fontify-cache-max 512
  "Maximum entries retained in `my/org-src-fontify-cache'.")

(defun my/org-src-fontify-block-cached (orig lang start end)
  "Cache `org-src-font-lock-fontify-block' results by (LANG . CODE)."
  (if (or (null lang) (<= end start) (> (- end start) 16384))
      (funcall orig lang start end)
    (let* ((code (buffer-substring-no-properties start end))
           (key (cons lang code))
           (cached (gethash key my/org-src-fontify-cache 'miss)))
      (if (not (eq cached 'miss))
          (when cached
            (with-silent-modifications
              (dolist (span cached)
                (let ((s (+ start (car span)))
                      (e (+ start (cadr span)))
                      (f (cddr span)))
                  (put-text-property s e 'face f)))))
        (funcall orig lang start end)
        (let (spans
              (pos start))
          (while (< pos end)
            (let* ((next (next-single-property-change pos 'face nil end))
                   (f (get-text-property pos 'face)))
              (when (and f (not (eq f 'org-block)))
                (push (cons (- pos start) (cons (- next start) f)) spans))
              (setq pos next)))
          (when (>= (hash-table-count my/org-src-fontify-cache)
                    my/org-src-fontify-cache-max)
            (clrhash my/org-src-fontify-cache))
          (puthash key (nreverse spans) my/org-src-fontify-cache))))))

(with-eval-after-load 'org-src
  (advice-add 'org-src-font-lock-fontify-block :around
              #'my/org-src-fontify-block-cached))

(provide 'my-org-rails)
