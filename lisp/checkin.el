;;; checkin.el --- Org daily check-ins -*- lexical-binding: t; -*-

(autoload 'browse-url-default-browser "browse-url")
(require 'json)
(require 'subr-x)

(defvar checkin-mode)
(defvar org-file-apps)

(declare-function org-link-make-string "ol" (link &optional description))
(declare-function org-link-preview-region "ol" (&optional include-linked refresh beg end))
(declare-function org-reveal "org" (&optional siblings))

(defgroup checkin nil "Daily Org check-ins." :group 'org)

(defcustom checkin-directory "~/Data/My_files/checkin/"
  "Directory containing the task list and daily Org files."
  :type 'directory)

(defconst checkin--chatgpt-url "https://chatgpt.com/")

(defconst checkin--script (expand-file-name "bin/checkin.py" user-emacs-directory))
(defvar-local checkin--visited-hash nil)

(defun checkin--arguments (action &optional day expected)
  (append (list checkin--script "--root" (expand-file-name checkin-directory))
          (when expected (list "--expected" expected))
          (list action) (when day (list day))))

(defun checkin--run (action &optional day expected input)
  (with-temp-buffer
    (let* ((args (checkin--arguments action day expected))
           (coding-system-for-read 'utf-8-unix)
           (coding-system-for-write 'utf-8-unix)
           (destination (list (current-buffer) t))
           (status (if input
                       (progn
                         (insert input)
                         (apply #'call-process-region (point-min) (point-max) "python3"
                                t destination nil args))
                     (apply #'call-process "python3" nil destination nil args))))
      (unless (equal status 0)
        (user-error "Check-in: %s" (string-trim (buffer-string))))
      (string-trim (buffer-string)))))

(defun checkin--date (choose-date)
  (if choose-date
      (progn (require 'org) (org-read-date nil nil nil "复盘日期："))
    (or (and buffer-file-name
             (string-match "\\`\\([0-9]\\{4\\}-[0-9][0-9]-[0-9][0-9]\\)\\.checkin\\.org\\'"
                           (file-name-nondirectory buffer-file-name))
             (match-string 1 (file-name-nondirectory buffer-file-name)))
        (format-time-string "%F"))))

(defun checkin-open-tasks ()
  "Open the independent recurring task list."
  (interactive)
  (checkin--run "init")
  (find-file (expand-file-name "tasks.checkin.org" checkin-directory)))

(defun checkin-open-today (&optional choose-date)
  "Open today's record; with prefix argument, prompt for a date."
  (interactive "P")
  (find-file (checkin--run "day" (if choose-date (checkin--date t) (format-time-string "%F")))))

(defun checkin-open-memory ()
  "Open the editable long-term memory used in check-in reviews."
  (interactive)
  (find-file (expand-file-name "memory.org" checkin-directory)))

(defun checkin--require-saved (relative-files)
  (dolist (file relative-files)
    (when-let* ((buffer (find-buffer-visiting (expand-file-name file checkin-directory))))
      (when (buffer-modified-p buffer)
        (user-error "请先保存 %s" (buffer-name buffer))))))

(defun checkin--require-saved-review (day)
  (checkin--require-saved (list "tasks.checkin.org" (format "days/%s.checkin.org" day))))

(defvar-local checkin--review-day nil)
(defvar-local checkin--review-version nil)

(define-derived-mode checkin-review-mode text-mode "Check-in Review"
  "Paste a ChatGPT review response and preview the proposed local edits."
  (setq-local header-line-format "在 ChatGPT 发送「导出签到复盘」，把 JSON 粘贴到这里，再按 C-c C-c 预览。")
  (setq-local buffer-offer-save nil))

(define-key checkin-review-mode-map (kbd "C-c C-c") #'checkin-review-import)

(defun checkin-review-import ()
  "Preview the pasted JSON and request confirmation before saving it."
  (interactive)
  (unless (and checkin--review-day checkin--review-version)
    (user-error "请先启动一次签到复盘"))
  (let* ((day checkin--review-day)
         (version checkin--review-version)
         (input (buffer-substring-no-properties (point-min) (point-max))))
    (checkin--require-saved-review day)
    (let* ((review (json-parse-string (checkin--run "preview-review" day version input)
                                      :null-object nil))
           (preview (gethash "preview" review))
           (memory (gethash "memory" review)))
      (with-help-window "*签到复盘预览*"
        (princ (format "签到复盘 %s · 待确认\n\n" day))
        (when preview (princ (concat preview "\n\n")))
        (unless (string-empty-p memory)
          (princ (concat "长期记忆（单独确认）：\n" memory "\n"))))
      (when (and preview (yes-or-no-p "保存预览中的签到修改？"))
        (checkin--require-saved-review day)
        (message "%s" (checkin--run "save-review" day version input)))
      (when (and (not (string-empty-p memory)) (yes-or-no-p "单独保存这条长期记忆？"))
        (checkin--require-saved '("memory.org"))
        (message "%s" (checkin--run "remember-review" day (gethash "memory_version" review) input))))))

(defun checkin-review (&optional choose-date)
  "Copy review context and open ChatGPT; prefix selects a date."
  (interactive "P")
  (let ((day (checkin--date choose-date)))
    (checkin--require-saved-review day)
    (checkin--require-saved '("memory.org"))
    (let* ((review (json-parse-string (checkin--run "review" day)))
           (select-enable-clipboard t))
      (kill-new (gethash "prompt" review))
      (pop-to-buffer (generate-new-buffer (format "*签到复盘 %s*" day)))
      (checkin-review-mode)
      (setq-local checkin--review-day day)
      (setq-local checkin--review-version (gethash "version" review))
      (browse-url-default-browser checkin--chatgpt-url)
      (message "复盘资料已复制（含日记和长期记忆）；请自行粘贴到 ChatGPT 并发送。"))))

(defconst checkin--completion-statuses '("完美完成" "部分完成"))
(defconst checkin--statuses
  (append '("未记录") checkin--completion-statuses '("未完成" "跳过")))
(defconst checkin--task-row
  (concat "^- " (regexp-opt (cons "已完成" checkin--statuses) t) " :: \\(.+\\)$"))
(defconst checkin--row-properties
  '(checkin-task-row t read-only checkin-task-row
    front-sticky (read-only) rear-nonsticky (read-only checkin-task-row)))

(defun checkin--daily-file-p ()
  (and buffer-file-name
       (string-match-p "\\`[0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}\\.checkin\\.org\\'"
                       (file-name-nondirectory buffer-file-name))))

(defun checkin--managed-view ()
  "Return the backend save action for a file in the CheckIn directory."
  (when (and buffer-file-name (not (file-remote-p buffer-file-name)))
    (let ((file (expand-file-name buffer-file-name))
          (root (file-name-as-directory (expand-file-name checkin-directory))))
      (cond ((equal file (expand-file-name "tasks.checkin.org" root)) "save-tasks")
            ((and (checkin--daily-file-p)
                  (equal (file-name-directory file) (expand-file-name "days/" root)))
             "save-day")))))

(defun checkin--remember-view ()
  "Remember the actual bytes of the Org view already visited by Emacs."
  (when (and (checkin--managed-view) (verify-visited-file-modtime (current-buffer)))
    (let ((file buffer-file-name))
      (setq checkin--visited-hash
            (when (file-exists-p file)
              (with-temp-buffer
                (set-buffer-multibyte nil)
                (insert-file-contents-literally file)
                (secure-hash 'sha256 (current-buffer))))))))

(defun checkin--save-view ()
  "Save an edited Org view via the JSON backend, rejecting stale edits."
  (when-let* ((action (checkin--managed-view)))
    (let ((args (checkin--arguments action
                                    (when (equal action "save-day") (checkin--date nil))
                                    checkin--visited-hash))
          (coding-system-for-write 'utf-8-unix)
          (coding-system-for-read 'utf-8-unix)
          (output (generate-new-buffer " *checkin-save*")))
      (unwind-protect
          (save-restriction
            (widen)
            (let ((status (apply #'call-process-region (point-min) (point-max) "python3"
                                 nil (list output t) nil args)))
              (unless (equal status 0)
                (user-error "Check-in 未保存：%s" (with-current-buffer output (string-trim (buffer-string)))))
              (set-visited-file-modtime)
              (checkin--remember-view)
              (set-buffer-modified-p nil)
              t))
        (kill-buffer output)))))

(defun checkin--protect-task-rows ()
  "Refresh the read-only markers in the daily checklist."
  (save-restriction
    (widen)
    (save-excursion
      (with-silent-modifications
        (let ((pos (point-min)))
          (while (< pos (point-max))
            (let ((next (next-single-property-change pos 'checkin-task-row nil (point-max))))
              (when (get-text-property pos 'checkin-task-row)
                (remove-text-properties pos next checkin--row-properties))
              (setq pos next))))
        (when (and checkin-mode (checkin--daily-file-p))
          (goto-char (point-min))
          (when (re-search-forward "^\\* 每日事项[ \t]*$" nil t)
            (forward-line 1)
            (let ((end (save-excursion
                         (if (re-search-forward "^\\* " nil t)
                             (line-beginning-position)
                           (point-max)))))
              (while (re-search-forward checkin--task-row end t)
                ;; Guard the preceding newline against joining another line into the task.
                (add-text-properties (max (point-min) (1- (match-beginning 0)))
                                     (min (point-max) (1+ (line-end-position)))
                                     checkin--row-properties)))))))))

(defun checkin--task-here-p ()
  (save-excursion
    (beginning-of-line)
    (and (get-text-property (point) 'checkin-task-row)
         (looking-at checkin--task-row))))

(defun checkin--read-task-detail (prompt prior)
  (string-trim (replace-regexp-in-string "[\r\n]+" " " (read-string prompt prior))))

(defun checkin-record-task ()
  "Prompt for the task status and an optional completion note or reason."
  (interactive)
  (barf-if-buffer-read-only)
  (unless (checkin--task-here-p) (user-error "请在每日记录的事项行操作"))
  (save-excursion
    (beginning-of-line)
    (unless (looking-at checkin--task-row) (user-error "当前行不是打卡事项"))
    (let* ((start (point))
           (old-status (match-string-no-properties 1))
           (title (match-string-no-properties 2))
           (status (completing-read (format "%s（当前：%s）：" title old-status)
                                    checkin--statuses nil t nil nil
                                    (and (member old-status checkin--statuses) old-status)))
           reason note)
      (unless (member status checkin--statuses)
        (user-error "请选择事项状态"))
      (forward-line 1)
      (while (looking-at "  \\(原因\\|记录\\)：\\(.*\\)$")
        (if (equal (match-string-no-properties 1) "原因")
            (setq reason (match-string-no-properties 2))
          (setq note (match-string-no-properties 2)))
        (forward-line 1))
      (let ((end (point)))
        (cond ((member status checkin--completion-statuses)
               (setq note (checkin--read-task-detail "完成记录（可留空）：" note)))
              ((member status '("未完成" "跳过"))
               (setq reason (checkin--read-task-detail "原因（可留空）：" reason))))
        (let ((replacement (concat "- " status " :: " title "\n"
                                   (when (and reason (not (string-empty-p reason)))
                                     (concat "  原因：" reason "\n"))
                                   (when (and note (not (string-empty-p note)))
                                     (concat "  记录：" note "\n")))))
          (unless (equal replacement (buffer-substring-no-properties start end))
            (let ((inhibit-read-only '(checkin-task-row)))
              (atomic-change-group
                (delete-region start end)
                (goto-char start)
                (insert replacement)))
            (checkin--protect-task-rows)))))))

(defun checkin-return ()
  "Record the task on this line, or use ordinary Org return."
  (interactive)
  (if (checkin--task-here-p)
      (call-interactively #'checkin-record-task)
    (call-interactively #'org-return)))

(defun checkin--export-xournal-preview (source)
  "Export the first page of SOURCE as a PNG beside the daily journal."
  (let* ((program (or (executable-find "xournalpp")
                      (user-error "找不到 Xournal++（xournalpp）")))
         (root (expand-file-name "previews/" (file-name-directory buffer-file-name))))
    (make-directory root t)
    (let* ((directory (make-temp-file (expand-file-name "xournal-" root) t))
           (png (expand-file-name "page-1.png" directory))
           (success nil))
      (unwind-protect
          (with-temp-buffer
            (let ((status (call-process program nil (list t t) nil
                                        "--export-range=1" "--export-png-width=800"
                                        (concat "--create-img=" png) source)))
              (unless (and (eq status 0) (file-regular-p png))
                (user-error "Xournal++ 预览导出失败：%s" (string-trim (buffer-string))))
              (setq success t)
              png))
        (unless success (delete-directory directory t))))))

(defun checkin-insert-xournal-note (&optional file)
  "Insert a link to FILE with a first-page PNG preview."
  (interactive)
  (unless (and checkin-mode (checkin--daily-file-p))
    (user-error "请先打开一份签到日记"))
  (let* ((path (expand-file-name
                (or file (read-file-name "Xournal++ 原稿（.xopp）： " nil nil t))))
         (case-fold-search nil))
    (unless (and (string-suffix-p ".xopp" path t) (file-regular-p path))
      (user-error "请选择现有的 .xopp 文件"))
    (barf-if-buffer-read-only)
    (widen)
    (goto-char (point-min))
    (unless (re-search-forward "^\\* 今天想记下的事[ \t]*$" nil t)
      (user-error "找不到「今天想记下的事」"))
    (forward-line 1)
    (if (re-search-forward "^\\* " nil t)
        (beginning-of-line)
      (goto-char (point-max)))
    (let* ((png (checkin--export-xournal-preview path))
           (relative (file-relative-name png (file-name-directory buffer-file-name)))
           (preview (org-link-make-string (concat "file:" relative)))
           (start (point)))
      (unless (bolp) (insert "\n"))
      (insert "** 手写笔记\n"
              (org-link-make-string (concat "file:" path)
                                    (file-name-nondirectory path))
              "\n"
              preview
              "\n\n")
      (save-excursion (insert "\n"))
      (org-reveal)
      (when (display-images-p)
        (save-excursion (org-link-preview-region nil nil start (point)))))))

(defvar checkin-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c , t") #'checkin-open-tasks)
    (define-key map (kbd "C-c , d") #'checkin-open-today)
    (define-key map (kbd "C-c , r") #'checkin-review)
    (define-key map (kbd "C-c , s") #'checkin-record-task)
    (define-key map (kbd "RET") #'checkin-return)
    (define-key map (kbd "<return>") #'checkin-return)
    map))

;; Also install this binding when reloading an existing Checkin keymap.
(define-key checkin-mode-map (kbd "C-c , x") #'checkin-insert-xournal-note)
(define-key checkin-mode-map (kbd "C-c x") #'checkin-insert-xournal-note)

(define-minor-mode checkin-mode
  "Add check-in commands to a daily Org buffer."
  :lighter " CheckIn"
  (if checkin-mode
      (progn
        (auto-revert-mode 1)
        (add-hook 'after-revert-hook #'checkin--protect-task-rows nil t)
        (add-hook 'after-revert-hook #'checkin--remember-view nil t)
        (add-hook 'write-contents-functions #'checkin--save-view nil t)
        (checkin--remember-view))
    (remove-hook 'after-revert-hook #'checkin--protect-task-rows t)
    (remove-hook 'after-revert-hook #'checkin--remember-view t)
    (remove-hook 'write-contents-functions #'checkin--save-view t))
  (checkin--protect-task-rows))

(defun checkin--maybe-enable ()
  (when (and buffer-file-name (string-suffix-p ".checkin.org" buffer-file-name))
    (when (checkin--daily-file-p)
      (setq-local org-file-apps (cons '("\\.[xX][oO][pP][pP]\\'" . system)
                                     org-file-apps)))
    (checkin-mode 1)))

(add-hook 'org-mode-hook #'checkin--maybe-enable)

(provide 'checkin)
;;; checkin.el ends here
