;;; dashboard-settings.el --- 启动画面（dashboard）  -*- lexical-binding: t; -*-
;;
;; 原文件名 dashboard-setting.el，改成复数以和 org-mode-settings.el 一致。

;;; Code:

;; *scratch* 的欢迎语由 privacy.el / privacy-example.el 提供（隐私内容不入库），
;; 这里先给个默认值，避免漏配时 void-variable。
(defvar initial-message "欢迎回来！"
  "启动时写进 *scratch* buffer 的欢迎语，由 privacy.el 覆盖。")

(setq initial-scratch-message initial-message)

(defvar dashboard-items)
(defvar dashboard-item-generators)
(defvar dashboard-item-shortcuts)
(defvar dashboard-mode-map)
(defvar dashboard-navigator-buttons)
(defvar dashboard-startupify-list)
(defvar dashboard-startup-banner)
(defvar dashboard-banner-logo-title)
(defvar dashboard-image-banner-max-height)
(defvar dashboard-image-banner-max-width)
(defvar dashboard-center-content)
(defvar dashboard-vertically-center-content)
(defvar dashboard-display-icons-p)
(defvar dashboard-icon-type)
(defvar dashboard-set-heading-icons)
(defvar dashboard-set-file-icons)
(defvar dashboard-heading-icons)
(defvar dashboard-heading-icon-height)
(defvar dashboard-heading-icon-v-adjust)
(defvar dashboard-icon-file-height)
(defvar dashboard-icon-file-v-adjust)
(defvar dashboard-heading-shorcut-format)
(defvar dashboard-path-style)
(defvar dashboard-path-max-length)
(defvar dashboard-shorten-by-window-width)
(defvar dashboard-shorten-path-offset)
(defvar dashboard-recentf-show-base)
(defvar dashboard-projects-show-base)
(defvar dashboard-recentf-item-format)
(defvar dashboard-projects-item-format)
(defvar dashboard-footer-messages)

(declare-function dashboard-setup-startup-hook "dashboard" ())
(declare-function dashboard-insert-navigator "dashboard-widgets" ())
(declare-function dashboard-insert-heading "dashboard-widgets" (heading &optional shortcut icon))
(declare-function dashboard-insert-center "dashboard-widgets" (&rest strings))
(declare-function dashboard-icon-for-file "dashboard-widgets" (file &rest args))
(declare-function dashboard-refresh-buffer "dashboard" (&rest _))
(declare-function nerd-icons-mdicon "nerd-icons" (icon-name &rest args))
(declare-function checkin-open-today "checkin" (&optional choose-date))
(declare-function checkin-open-tasks "checkin" ())
(declare-function checkin-review "checkin" (&optional choose-date))

(use-package dashboard
  :straight ( :host github
      :repo "emacs-dashboard/dashboard"
      :branch "master")
  )

;;; Visual theme & layout (matched to Catppuccin Frappe + Maple Mono NF CN)
(defface my/dashboard-divider-face
  '((t (:foreground "#51576d")))
  "Subtle horizontal rule separating dashboard header and sections."
  :group 'dashboard)

(defun my/dashboard-apply-faces ()
  "Apply Catppuccin Frappe-tuned faces to dashboard elements."
  (set-face-attribute 'dashboard-text-banner nil
                      :foreground "#8caaee" :weight 'bold)
  (set-face-attribute 'dashboard-banner-logo-title nil
                      :foreground "#babbf1" :weight 'bold :height 1.15)
  (set-face-attribute 'dashboard-heading nil
                      :foreground "#ca9ee6" :weight 'bold :height 1.05)
  (set-face-attribute 'dashboard-navigator nil
                      :foreground "#85c1dc" :weight 'semi-bold :underline nil)
  (set-face-attribute 'dashboard-items-face nil
                      :foreground "#c6d0f5" :underline nil)
  (set-face-attribute 'dashboard-no-items-face nil
                      :foreground "#737994" :slant 'italic :underline nil)
  (set-face-attribute 'dashboard-footer-face nil
                      :foreground "#a5adce" :slant 'italic)
  (set-face-attribute 'dashboard-footer-icon-face nil
                      :foreground "#a6d189"))

(defun my/dashboard-setup-buffer ()
  "Keep the dashboard buffer clean by disabling distracting editor chrome."
  (when (fboundp 'display-line-numbers-mode)
    (display-line-numbers-mode -1))
  (when (fboundp 'hl-line-mode)
    (hl-line-mode -1))
  (setq-local line-spacing 0.15)
  (setq-local cursor-type 'box)
  (setq-local mode-line-format nil)
  (setq-local truncate-lines t))

(add-hook 'dashboard-mode-hook #'my/dashboard-setup-buffer)

(setq dashboard-startup-banner 'logo
      dashboard-image-banner-max-height 180
      dashboard-image-banner-max-width 320
      dashboard-banner-logo-title "Emacs  ·  Focused & Fast"
      dashboard-center-content t
      dashboard-vertically-center-content t
      dashboard-display-icons-p #'display-graphic-p
      dashboard-icon-type 'nerd-icons
      dashboard-set-heading-icons t
      dashboard-set-file-icons t
      dashboard-heading-icon-height 1.15
      dashboard-heading-icon-v-adjust -0.05
      dashboard-icon-file-height 1.0
      dashboard-icon-file-v-adjust -0.05
      dashboard-heading-shorcut-format "  [%s]"
      dashboard-path-style 'truncate-middle
      dashboard-path-max-length 60
      dashboard-shorten-by-window-width t
      dashboard-shorten-path-offset 12
      dashboard-recentf-show-base 'align
      dashboard-projects-show-base 'align
      dashboard-recentf-item-format "%s  %s"
      dashboard-projects-item-format "%s  %s"
      dashboard-footer-messages
      '("Less noise, deeper thought."
        "Small steps compound daily."
        "Keep it simple, keep it fast."))

(defun my/dashboard--heading-icon (name &rest args)
  "Return Nerd Font heading icon NAME with ARGS when icons are enabled."
  (if (and (display-graphic-p) (require 'nerd-icons nil t))
      (apply #'nerd-icons-mdicon name args)
    ""))

(with-eval-after-load 'dashboard
  (my/dashboard-apply-faces)
  (setq dashboard-heading-icons
        '((pins      . (my/dashboard--heading-icon "nf-md-pin"))
          (recents   . (my/dashboard--heading-icon "nf-md-history"))
          (bookmarks . (my/dashboard--heading-icon "nf-md-bookmark"))
          (agenda    . (my/dashboard--heading-icon "nf-md-calendar"))
          (projects  . (my/dashboard--heading-icon "nf-md-folder_open"))
          (registers . (my/dashboard--heading-icon "nf-md-database")))))

(defun my/dashboard--nav-icon (name)
  "Return Nerd Font icon NAME for navigator buttons on graphic frames."
  (when (and (display-graphic-p) (require 'nerd-icons nil t))
    (nerd-icons-mdicon name :height 1.05 :v-adjust -0.05)))

(defun my/dashboard--build-navigator-buttons ()
  "Build `dashboard-navigator-buttons' with frame-appropriate icons."
  `(((,(my/dashboard--nav-icon "nf-md-calendar_check")
      "今日签到" "打开今天的签到记录"
      (lambda (&rest _) (checkin-open-today))
      nil
      ,(propertize "  " 'face 'dashboard-navigator)
      ,(propertize "  " 'face 'dashboard-navigator))
     (,(my/dashboard--nav-icon "nf-md-chart_line")
      "签到复盘" "用网页版 ChatGPT 开始签到复盘"
      (lambda (&rest _) (checkin-review))
      nil
      ,(propertize "  " 'face 'dashboard-navigator)
      ,(propertize "  " 'face 'dashboard-navigator))
     (,(my/dashboard--nav-icon "nf-md-checkbox_marked_outline")
      "签到任务" "编辑每日签到任务"
      (lambda (&rest _) (checkin-open-tasks))
      nil
      ,(propertize "  " 'face 'dashboard-navigator)
      ,(propertize "  " 'face 'dashboard-navigator)))))

(setq dashboard-navigator-buttons
      '(((nil "今日签到" "打开今天的签到记录"
              (lambda (&rest _) (checkin-open-today)))
         (nil "签到复盘" "用网页版 ChatGPT 开始签到复盘"
              (lambda (&rest _) (checkin-review)))
         (nil "签到任务" "编辑每日签到任务"
              (lambda (&rest _) (checkin-open-tasks))))))

(defun my/dashboard-insert-divider ()
  "Insert a subtle centered divider rule."
  (dashboard-insert-center
   (propertize (make-string 46 ?─) 'face 'my/dashboard-divider-face))
  (insert "\n"))

(defun my/dashboard-move-checkin-button ()
  "Move left or right between buttons on the Checkin navigation line."
  (interactive)
  (let ((left (eq last-command-event 'left))
        (origin (point))
        (button (widget-at (point)))
        (start (line-beginning-position))
        (end (line-end-position)))
    (widget-forward (if left -1 1) t)
    (unless (and (<= start (point) end)
                 (not (eq button (widget-at (point))))
                 (if left (< (point) origin) (> (point) origin)))
      (goto-char origin))))

(defvar my/dashboard-checkin-navigation-map
  (let ((map (make-sparse-keymap)))
    (define-key map [left] #'my/dashboard-move-checkin-button)
    (define-key map [right] #'my/dashboard-move-checkin-button)
    map))

(defun my/dashboard-insert-checkin-navigation ()
  "Insert the Checkin navigation row with horizontal button movement."
  (setq dashboard-navigator-buttons (my/dashboard--build-navigator-buttons))
  (let ((start (point)))
    (dashboard-insert-navigator)
    (put-text-property start (point) 'keymap my/dashboard-checkin-navigation-map)))

(setq dashboard-startupify-list
      '(dashboard-insert-banner
        dashboard-insert-newline
        dashboard-insert-banner-title
        dashboard-insert-newline
        my/dashboard-insert-checkin-navigation
        dashboard-insert-newline
        dashboard-insert-init-info
        dashboard-insert-newline
        my/dashboard-insert-divider
        dashboard-insert-items
        dashboard-insert-newline
        my/dashboard-insert-divider
        dashboard-insert-footer))

;;; Pinned files panel (persisted in ~/.emacs.d/pinned-files.eld)
(defvar my/dashboard-pinned-files nil
  "List of pinned file paths displayed on the dashboard.")

(defun my/dashboard--pinned-storage ()
  "Return the path used to persist pinned files."
  (expand-file-name "pinned-files.eld" user-emacs-directory))

(defun my/dashboard--load-pins ()
  "Load `my/dashboard-pinned-files' from disk if available."
  (let ((file (my/dashboard--pinned-storage)))
    (when (file-readable-p file)
      (with-temp-buffer
        (insert-file-contents file)
        (goto-char (point-min))
        (setq my/dashboard-pinned-files
              (condition-case nil
                  (let ((data (read (current-buffer))))
                    (when (listp data) data))
                (error nil)))))))

(defun my/dashboard--save-pins ()
  "Persist `my/dashboard-pinned-files' to disk."
  (with-temp-file (my/dashboard--pinned-storage)
    (let ((print-length nil)
          (print-level nil))
      (prin1 my/dashboard-pinned-files (current-buffer))
      (terpri (current-buffer)))))

(defun my/dashboard--refresh-if-open ()
  "Refresh the dashboard buffer if it currently exists."
  (when (and (boundp 'dashboard-buffer-name)
             (get-buffer dashboard-buffer-name)
             (fboundp 'dashboard-refresh-buffer))
    (ignore-errors (dashboard-refresh-buffer))))

(defun my/dashboard-pin-file (file)
  "Pin FILE to the dashboard Pinned panel.
Interactively, defaults to the current buffer's file."
  (interactive
   (list (read-file-name "Pin file: " nil (buffer-file-name) t)))
  (let ((path (abbreviate-file-name (expand-file-name file))))
    (my/dashboard--load-pins)
    (setq my/dashboard-pinned-files
          (cons path (delete path my/dashboard-pinned-files)))
    (my/dashboard--save-pins)
    (my/dashboard--refresh-if-open)
    (message "Pinned: %s" path)))

(defun my/dashboard-unpin-file ()
  "Remove a pinned file from the dashboard Pinned panel."
  (interactive)
  (my/dashboard--load-pins)
  (unless my/dashboard-pinned-files
    (user-error "No pinned files"))
  (let ((choice (completing-read "Unpin file: " my/dashboard-pinned-files nil t)))
    (setq my/dashboard-pinned-files (delete choice my/dashboard-pinned-files))
    (my/dashboard--save-pins)
    (my/dashboard--refresh-if-open)
    (message "Unpinned: %s" choice)))

(defun my/dashboard-open-pinned-file ()
  "Select and open a pinned file via `completing-read'.
If no files are pinned yet, prompt to pin one."
  (interactive)
  (my/dashboard--load-pins)
  (if my/dashboard-pinned-files
      (find-file (completing-read "Open pinned file: " my/dashboard-pinned-files nil t))
    (call-interactively #'my/dashboard-pin-file)))

(defvar my/dashboard-pins-heading-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "RET") #'my/dashboard-open-pinned-file)
    (define-key map (kbd "<return>") #'my/dashboard-open-pinned-file)
    (define-key map [mouse-1] #'my/dashboard-open-pinned-file)
    map)
  "Keymap active on the dashboard Pinned heading line.")

(defun my/dashboard-insert-pins (list-size)
  "Insert up to LIST-SIZE pinned files into the dashboard."
  (my/dashboard--load-pins)
  (let ((heading-start (point))
        (heading-icon (when (and (fboundp 'dashboard-heading-icon)
                                 (display-graphic-p))
                        (dashboard-heading-icon 'pins))))
    (dashboard-insert-heading "Pinned:" "s" heading-icon)
    (add-text-properties heading-start (point)
                         `(keymap ,my/dashboard-pins-heading-map
                           mouse-face highlight
                           help-echo "RET: select pinned file")))
  (insert "\n")
  (let ((items (seq-take my/dashboard-pinned-files list-size)))
    (if (null items)
        (insert (propertize "    (no pinned files — M-x my/dashboard-pin-file)"
                            'face 'dashboard-no-items-face))
      (dolist (file items)
        (let ((target file)
              (icon (when (and (display-graphic-p)
                               (bound-and-true-p dashboard-set-file-icons)
                               (fboundp 'dashboard-icon-for-file))
                      (dashboard-icon-for-file
                       file
                       :height dashboard-icon-file-height
                       :v-adjust dashboard-icon-file-v-adjust))))
          (insert "    ")
          (when (and icon (not (string-empty-p icon)))
            (insert icon "  "))
          (widget-create 'item
                         :tag target
                         :action (lambda (&rest _) (find-file target))
                         :button-face 'dashboard-items-face
                         :mouse-face 'highlight
                         :follow-link "\C-m"
                         :button-prefix ""
                         :button-suffix ""
                         :format "%[%t%]")
          (unless (eq file (car (last items)))
            (insert "\n")))))))

(defun my/dashboard-jump-to-pins ()
  "Jump to the Pinned section in the dashboard buffer."
  (interactive)
  (unless (search-forward "Pinned:" (point-max) t)
    (search-backward "Pinned:" (point-min) t))
  (forward-line 1)
  (back-to-indentation))

(with-eval-after-load 'dashboard
  (add-to-list 'dashboard-item-generators '(pins . my/dashboard-insert-pins))
  (add-to-list 'dashboard-item-shortcuts '(pins . "s"))
  (define-key dashboard-mode-map (kbd "s") #'my/dashboard-jump-to-pins))

(setq dashboard-items '((pins      . 10)
                        (recents   . 5)
                        (projects  . 5)
                        ;;(bookmarks . 5)
                        ;;;(agenda    . 5)
                        ;;(registers . 5)
))

(unless (daemonp)
  (dashboard-setup-startup-hook))

(provide 'dashboard-settings)
;;; dashboard-settings.el ends here
