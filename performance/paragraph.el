;;; paragraph.el --- Include pending excerpt work after each edit -*- lexical-binding: t; -*-
(dolist (edit '(newline paste replace))
  (with-temp-buffer
    (dotimes (_ 1000) (insert "<<tag>>正文<<end>>\n"))
    (insert "普通段落x")
    (org-mode)
    (garbage-collect)
    (let ((start (float-time)) (refreshes 0))
      (dotimes (i 20)
        (pcase edit
          ('newline (insert "\n"))
          ('paste (insert "第一段\n第二段\n"))
          ('replace (let ((from (char-before)))
                      (subst-char-in-region (1- (point)) (point) from
                                            (if (= from ?x) ?y ?x)))))
        (when my/org-tagged-refresh-timer
          (cancel-timer my/org-tagged-refresh-timer)
          (setq refreshes (1+ refreshes))
          (my/org-refresh-tagged-when-idle (current-buffer))))
      (princ (format "%s %d refreshes %.2f ms\n" edit refreshes
                     (* 1000 (- (float-time) start)))))))
