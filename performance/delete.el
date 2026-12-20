;;; delete.el --- Measure isolated backspaces including deferred work -*- lexical-binding: t; -*-
(with-temp-buffer
  (dotimes (_ 1000) (insert "<<tag>>正文<<end>>\n"))
  (insert "普通段落" (make-string 20 ?x))
  (org-mode)
  (garbage-collect)
  (let ((start (float-time)) (refreshes 0))
    (dotimes (_ 10)
      (delete-char -1)
      (when my/org-tagged-refresh-timer
        (cancel-timer my/org-tagged-refresh-timer)
        (setq refreshes (1+ refreshes))
        (my/org-refresh-tagged-when-idle (current-buffer))))
    (princ (format "%d refreshes %.2f ms\n" refreshes (* 1000 (- (float-time) start))))))
