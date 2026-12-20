;;; train-search.el --- Exercise sparse matches in both directions -*- lexical-binding: t; -*-
(with-temp-buffer
  (let ((block (concat (make-string 4095 ?x) "\n")))
    (dotimes (_ 2048) (insert block)))
  (let ((case-fold-search nil))
    (dotimes (_ 80)
      (goto-char 1)
      (search-forward "needle" nil t)
      (goto-char (point-max))
      (search-backward "lost" nil t))))
