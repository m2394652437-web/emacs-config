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
(defvar dashboard-navigator-buttons)
(defvar dashboard-startupify-list)

(declare-function dashboard-setup-startup-hook "dashboard" ())
(declare-function dashboard-insert-navigator "dashboard-widgets" ())
(declare-function checkin-open-today "checkin" (&optional choose-date))
(declare-function checkin-open-tasks "checkin" ())
(declare-function checkin-review "checkin" (&optional choose-date))

(use-package dashboard
  :straight ( :host github
      :repo "emacs-dashboard/dashboard"
      :branch "master")
  )

(setq dashboard-navigator-buttons
      '(((nil "今日签到" "打开今天的签到记录"
              (lambda (&rest _) (checkin-open-today)))
         (nil "签到复盘" "用网页版 ChatGPT 开始签到复盘"
              (lambda (&rest _) (checkin-review)))
         (nil "签到任务" "编辑每日签到任务"
              (lambda (&rest _) (checkin-open-tasks))))))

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
  (let ((start (point)))
    (dashboard-insert-navigator)
    (put-text-property start (point) 'keymap my/dashboard-checkin-navigation-map)))

(setq dashboard-startupify-list
      '(dashboard-insert-banner
        dashboard-insert-newline
        dashboard-insert-banner-title
        dashboard-insert-newline
        my/dashboard-insert-checkin-navigation
        dashboard-insert-init-info
        dashboard-insert-items
        dashboard-insert-newline
        dashboard-insert-footer))

(setq dashboard-items '((recents   . 5)
                        (projects  . 5)
                        ;;(bookmarks . 5)
                        ;;;(agenda    . 5)
                        ;;(registers . 5)
))

(unless (daemonp)
  (dashboard-setup-startup-hook))

(provide 'dashboard-settings)
;;; dashboard-settings.el ends here
