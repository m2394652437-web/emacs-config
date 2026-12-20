;;; rails-check.el --- Compare list display properties across regions -*- lexical-binding: t; -*-
(with-temp-buffer
  (dotimes (_ 15)
    (insert "+ A\n  + B\n    - C\n      text\n\n  + D\n\t+ E\n+ F\n\nparagraph\n"))
  (dotimes (n 100)
    (set-text-properties 1 (point-max) nil)
    (goto-char 1)
    (forward-line n)
    (my/org-plus-tree-rails (line-beginning-position 24))
    (prin1 (buffer-substring 1 (point-max)))))
