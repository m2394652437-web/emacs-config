;;; list-edit.el --- Exercise Org fontification after isolated edits -*- lexical-binding: t; -*-
(with-temp-buffer
  (dotimes (_ 500) (insert "+ 项目正文测试\n  + 子项正文\n"))
  (org-mode)
  (font-lock-ensure)
  (goto-char 1)
  (forward-line 500)
  (end-of-line)
  (dolist (edit '(insert delete replace))
    (garbage-collect)
    (let ((start (float-time)))
      (dotimes (i 10)
        (pcase edit
          ('insert (insert "字"))
          ('delete (delete-char -1))
          ('replace (subst-char-in-region (1- (point)) (point) (char-before)
                                          (if (zerop (% i 2)) ?甲 ?乙))))
        (font-lock-ensure (line-beginning-position) (line-end-position)))
      (princ (format "%s %.2f ms\n" edit (* 1000 (- (float-time) start)))))))
