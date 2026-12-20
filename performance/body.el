;;; body.el --- Isolated edits within an excerpt -*- lexical-binding: t; -*-
(with-temp-buffer
  (dotimes (_ 1000) (insert "<<tag>>摘录正文<<end>>\n"))
  (org-mode)
  (search-backward "正文")
  (garbage-collect)
  (let ((start (float-time)) (refreshes 0))
    (dotimes (i 40)
      (if (zerop (% i 2)) (insert "字") (delete-char -1))
      (when my/org-tagged-refresh-timer
        (cancel-timer my/org-tagged-refresh-timer)
        (setq refreshes (1+ refreshes))
        (my/org-refresh-tagged-when-idle (current-buffer))))
    (princ (format "%d refreshes %.2f ms\n" refreshes (* 1000 (- (float-time) start))))))
