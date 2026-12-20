;;; join-lines.el --- Measure isolated newline deletions including deferred work -*- lexical-binding: t; -*-
(defvar my/bench-excerpts 1000)
(with-temp-buffer
  (dotimes (_ my/bench-excerpts) (insert "<<tag>>正文<<end>>\n"))
  (insert "* Notes\n普通段落" (apply #'concat (make-list 12 "paragraph text\n")))
  (org-mode)
  ;; Warm up first-edit hooks before timing steady-state editing.
  (insert "x")
  (delete-char -1)
  (garbage-collect)
  (let ((start (float-time)) (refreshes 0))
    (dotimes (_ 10)
      (search-backward "\n")
      (forward-char)
      (delete-char -1)
      (when my/org-tagged-refresh-timer
        (cancel-timer my/org-tagged-refresh-timer)
        (setq refreshes (1+ refreshes))
        (my/org-refresh-tagged-when-idle (current-buffer))))
    (princ (format "%d refreshes %.2f ms\n" refreshes (* 1000 (- (float-time) start))))))
