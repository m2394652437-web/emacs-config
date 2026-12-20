;;; rails.el --- Compare Org list rendering -*- lexical-binding: t; -*-
(require 'benchmark)
(with-temp-buffer
  (dotimes (_ 2000) (insert "+ 父项\n  + 子项\n    内容\n"))
  (let (times)
    (dotimes (_ 7)
      (goto-char 1)
      (set-text-properties 1 (point-max) nil)
      (garbage-collect)
      (push (car (benchmark-run 1 (my/org-plus-tree-rails (point-max)))) times))
    (princ (format "rails %.3f ms\n" (* 1000 (nth 3 (sort times #'<)))))))
