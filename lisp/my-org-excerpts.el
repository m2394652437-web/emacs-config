;;; my-org-excerpts.el --- Org excerpt display and editing -*- lexical-binding: t; -*-
(require 'subr-x)
(defvar org-indent-indentation-per-level)

(defconst my/org-tagged-marker-regexp "<<\\([^<>\r\n]+\\)>>"
  "Match a single excerpt marker.")

(defun my/org-search-tagged-excerpt ()
  "Find the next complete excerpt and match its label, body, and closing marker."
  (catch 'found
    (let (opening label-start label-end body-start label)
      (while (re-search-forward my/org-tagged-marker-regexp nil t)
        (let ((marker-start (match-beginning 0))
              (marker-end (match-end 0))
              (name (match-string-no-properties 1)))
          (when (and opening (or (equal name "end") (equal name label)))
            (set-match-data (list opening marker-end label-start label-end
                                  body-start marker-start marker-start marker-end))
            (throw 'found t))
          (setq opening (unless (equal (save-match-data (string-trim name)) "end")
                          marker-start)
                label-start (match-beginning 1)
                label-end (match-end 1)
                body-start marker-end
                label name))))
    nil))

(defun my/org-display-tagged-body-indent (beg end)
  "Display the body from BEG to END one Org indentation level deeper."
  (let ((padding (make-string (if (boundp 'org-indent-indentation-per-level)
                                  org-indent-indentation-per-level
                                2)
                              ?\s)))
    (save-excursion
      (goto-char beg)
      (while (< (point) end)
        (let* ((start (point))
               (bol (line-beginning-position))
               (next (line-beginning-position 2))
               (body-line (and (= start bol)
                               (save-excursion
                                 (back-to-indentation)
                                 (< (point) end))))
               (prefix (make-overlay start (min next end))))
          (overlay-put prefix 'my/org-tagged-marker t)
          (when body-line
            (overlay-put prefix 'line-prefix
                         (concat (get-text-property bol 'line-prefix) padding)))
          (overlay-put prefix 'wrap-prefix
                       (concat (get-text-property bol 'wrap-prefix) padding))
          (goto-char next))))))

(defvar-local my/org-has-tag-prefix nil
  "Whether the last full scan found a possible excerpt delimiter.")

(defun my/org-refresh-tagged-markers (&rest _)
  "Display the paired excerpt markers with corner glyphs."
  (save-excursion
    (save-match-data
      (save-restriction
        (widen)
        (remove-overlays (point-min) (point-max) 'my/org-tagged-marker t)
        (goto-char (point-min))
        (setq my/org-has-tag-prefix (and (search-forward "<<" nil t) t))
        ;; Keep incomplete prefixes tracked, but skip regexp scanning when
        ;; no marker can close.  Start at the first possible opening.
        (when (and my/org-has-tag-prefix
                   (save-excursion (search-forward ">>" nil t)))
          (backward-char 2)
          (let ((case-fold-search nil))
            (while (my/org-search-tagged-excerpt)
              (let* ((opening-end (match-beginning 2))
                     (closing-start (match-beginning 3))
                     (opening (make-overlay (match-beginning 0) opening-end))
                     (closing (make-overlay closing-start (match-end 3))))
                (overlay-put opening 'my/org-tagged-marker t)
                (overlay-put closing 'my/org-tagged-marker t)
                (overlay-put opening 'display (concat "┌ " (match-string-no-properties 1)))
                (overlay-put closing 'display
                             (concat "└ " (substring (match-string-no-properties 3) 2 -2)))
                (my/org-display-tagged-body-indent opening-end closing-start)))))))))

(defun my/org-insert-tagged-end ()
  "Insert a closing marker after a newly typed opening marker."
  (when (and (eq last-command-event ?>)
             (eq (char-before) ?>))
    (save-match-data
      (let ((end (point))
            (case-fold-search nil))
        (when (and
               (save-excursion
                 (and (re-search-backward my/org-tagged-marker-regexp
                                          (line-beginning-position) t)
                      (= (match-end 0) end)
                      (not (eq (char-before) ?<))
                      (let ((tag (string-trim (match-string-no-properties 1))))
                        (and (not (string-empty-p tag))
                             (not (equal tag "end"))))))
               (not (looking-at-p "[ \t]*<<end>>")))
          (insert " ")
          (save-excursion (insert " <<end>>")))))))

(defvar-local my/org-tagged-refresh-timer nil)

(defun my/org-refresh-tagged-when-idle (buffer)
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (when (derived-mode-p 'org-mode)
        (setq my/org-tagged-refresh-timer nil)
        (my/org-refresh-tagged-markers)))))

(defun my/org-body-edit-p (beg end)
  "判断编辑是否严格位于同一摘录正文行的文字内部。"
  (let ((prefix (cdr (get-char-property-and-overlay beg 'my/org-tagged-marker))))
    (and prefix (overlay-get prefix 'wrap-prefix)
         (< (overlay-start prefix) beg)
         (< end (overlay-end prefix))
         ;; 保留左右文字，避免改变缩进、拼接分隔符或清空标签。
         (eq (char-syntax (char-before beg)) ?w)
         (eq (char-syntax (char-after end)) ?w)
         (not (re-search-forward "[<>\r\n]" end t)))))

(defun my/org-plain-insertion-p (beg end old-length)
  "跳过不会改变摘录显示的普通编辑。"
  (and (zerop old-length) (< beg end)
       (save-match-data
         (save-excursion
           (save-restriction
             (widen)
             (goto-char beg)
             (if (get-char-property beg 'my/org-tagged-marker)
                 (my/org-body-edit-p beg end)
               (and ;; Scan both boundary lines and all removed text before joining.
                    ;; 插入也可能拆开原有的 <<。
                    (not (and (eq (char-before beg) ?<) (eq (char-after end) ?<)))
                    (not (get-char-property end 'my/org-tagged-marker))
                    (or (= beg (point-min))
                        (not (get-char-property (1- beg) 'my/org-tagged-marker)))
                    (progn
                      (beginning-of-line)
                      ;; 包含粘贴内容及原行两端，避免拆开或新建标记。
                      (not (search-forward "<<" (save-excursion
                                                  (goto-char end)
                                                  (line-end-position)) t))))))))))

(defvar-local my/org-plain-deletion nil)

(defun my/org-check-deletion (beg end)
  "Record plain ranges before deletion removes the evidence of markers."
  (setq my/org-plain-deletion
        (and (< beg end) my/org-has-tag-prefix
             (not my/org-tagged-refresh-timer)
             ;; Also rejects ranges whose removal would join two < signs.
             (my/org-plain-insertion-p beg end 0)
             (cons beg (- end beg)))))

(defun my/org-schedule-tagged-refresh (beg end old-length)
  "连续编辑时只在空闲后重建一次摘录显示。"
  ;; Include both neighbours: deleting a character can join two single < signs.
  (when (and (not my/org-tagged-refresh-timer)
             (if my/org-has-tag-prefix
                 ;; A replacement must be safe on both sides of the change.
                 (not (and (or (zerop old-length)
                               (and my/org-plain-deletion
                                    (= beg (car my/org-plain-deletion))
                                    (= old-length (cdr my/org-plain-deletion))))
                           (or (= beg end)
                               (my/org-plain-insertion-p beg end 0))))
               (save-match-data
                 (save-excursion
                   (save-restriction
                     (widen)
                     (goto-char (max (point-min) (1- beg)))
                     (search-forward "<<" (min (point-max) (1+ end)) t))))))
    (setq my/org-tagged-refresh-timer
          (run-with-idle-timer 0.35 nil #'my/org-refresh-tagged-when-idle
                               (current-buffer)))))

(provide 'my-org-excerpts)
