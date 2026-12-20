;;; insert.el --- 输入法（rime）、ligature、插入类命令  -*- lexical-binding: t; -*-
;;
;; 这里的东西都跟"往 buffer 里输入字符"有关：输入法、连字、时间戳、
;; 自动把句首字母大写。

;;; Code:

(defvar org-mode-map)
(declare-function org-timestamp "org" (&optional arg))
(declare-function org-read-date "org" (&optional with-time to-time from-string prompt))
(declare-function ligature-set-ligatures "ligature" (characters ligatures))
(declare-function global-ligature-mode "ligature" (&optional arg))

;;; rime
(use-package rime
  :custom
  (rime-user-data-dir "~/.local/share/fcitx5/rime"))
(setq rime-show-candidate 'posframe)
(setq default-input-method "rime")

(defvar pgtk-preedit-overlay)

(defun my/org-pgtk-preedit (original event)
  "在 Org 中直接给预编辑文本添加样式，避免逐键定义全局 face。"
  (if (not (derived-mode-p 'org-mode))
      (funcall original event)
    (when (overlayp pgtk-preedit-overlay)
      (delete-overlay pgtk-preedit-overlay))
    (setq pgtk-preedit-overlay nil)
    (when (cadr event)
      (let ((text
             (mapconcat
              (lambda (part)
                (let (attrs)
                  (dolist (pair '((fg . :foreground) (bg . :background) (ul . :underline)))
                    (when-let* ((value (alist-get (car pair) (cdr part))))
                      (setq attrs (plist-put attrs (cdr pair) value))))
                  (propertize (car part) 'face attrs)))
              (cadr event) "")))
        (setq pgtk-preedit-overlay (make-overlay (point) (point)))
        (overlay-put pgtk-preedit-overlay 'before-string text)))))

(with-eval-after-load 'pgtk-win
  (advice-add 'pgtk-preedit-text :around #'my/org-pgtk-preedit))

;;; 自动大写句首字母
(defun capitalize-last-word ()
  "Capitalize the first letter of the word just completed at point.
Does nothing when the previous character is whitespace, \".\" or \"/\"
(i.e. already at a sentence start)."
  (save-excursion
    (skip-syntax-backward "^w")
    (skip-syntax-backward "w")
    (let ((word-start (point)))
      (when (looking-at "\\w")
        (let ((prev-char (if (> word-start 1)
                             (buffer-substring (1- word-start) word-start)
                           ""))
              (first-char (buffer-substring word-start (1+ word-start))))
          (unless (or (string-empty-p prev-char)
                      (member prev-char '("." "/")))
            (delete-region word-start (1+ word-start))
            (insert (upcase first-char))))))))

(defun auto-capitalize-post-self-insert ()
  "Capitalize the word just before a sentence-ending character."
  (when (memq last-command-event
              '(? ?. ?- ?! ?? ?, ?\; ?: ?\) ?\] ?\} ?\n ?\: ?\?))
    (capitalize-last-word)))

(define-minor-mode auto-capitalize-mode
  "自动把句首单词的首字母大写（按空格、标点触发）。"
  :global t
  :lighter " AC"
  :group 'editing
  (if auto-capitalize-mode
      (add-hook 'post-self-insert-hook #'auto-capitalize-post-self-insert)
    (remove-hook 'post-self-insert-hook #'auto-capitalize-post-self-insert)))

(global-set-key (kbd "C-c c") #'auto-capitalize-mode)

;;; ligature（连字显示，只影响显示不影响内容）
(use-package ligature
  :straight t
  :demand t
  :config
  (ligature-set-ligatures
   't
   '("|||>" "<|||" "<==>" "<!--" "####" "~~>" "***" "||=" "||>"
     ":::" "::=" "=:=" "===" "==>" "=!=" "=>>" "=<<" "=/=" "!=="
     "!!." ">=>" ">>=" ">>>" ">>-" ">->" "->>" "-->" "---" "-<<"
     "<~~" "<~>" "<*>" "<||" "<|>" "<$>" "<==" "<=>" "<=<" "<->"
     "<--" "<-<" "<<=" "<<-" "<<<" "<+>" "</>" "###" "#_(" "..<"
     "..." "+++" "/==" "///" "_|_" "www" "&&" "^=" "~~" "~@" "~="
     "~>" "~-" "**" "*>" "*/" "||" "|}" "|]" "|=" "|>" "|-" "{|"
     "[|" "]#" "::" ":=" ":>" ":<" "$>" "==" "=>" "!=" "!!" ">:"
     ">=" ">>" ">-" "-~" "-|" "->" "--" "-<" "<~" "<*" "<|" "<:"
     "<$" "<=" "<>" "<-" "<<" "<+" "</" "#{" "#[" "#:" "#=" "#!"
     "##" "#(" "#?" "#_" "%%" ".=" ".-" ".." ".?" "+>" "++" "?:"
     "?=" "?." "??" ";;" "/*" "/=" "/>" "//" "__" "~~" "(*" "*)"
     "\\\\" "://"))
  (global-ligature-mode 1))

;;; 时间戳：C-c .
(defcustom my/timestamp-format "%Y-%m-%d"
  "Format used by `my/insert-timestamp'."
  :type 'string
  :group 'org)

(defun my/insert-timestamp (&optional arg)
  "Insert today's date at point, in any buffer, with no prompting.
Works in the minibuffer too, so it never blocks input there.
With \\[universal-argument], pick another date instead: in Org buffers
via `org-timestamp' (inactive timestamp), elsewhere via `org-read-date'."
  (interactive "P")
  (cond
   ((not arg)
    (insert (format-time-string my/timestamp-format)))
   ((derived-mode-p 'org-mode)
    (org-timestamp '(4)))
   (t
    (insert (format-time-string my/timestamp-format
                                (org-read-date nil t))))))

(global-set-key (kbd "C-c .") #'my/insert-timestamp)
;; org-mode-map 自己绑了 C-c .，会把全局键遮住（又变成弹日期选择器），
;; 所以 org 里要再覆盖一次。
(with-eval-after-load 'org
  (define-key org-mode-map (kbd "C-c .") #'my/insert-timestamp))

(provide 'insert)
;;; insert.el ends here
