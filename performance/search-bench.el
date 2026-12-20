;;; search-bench.el --- Test hits as well as misses -*- lexical-binding: t; -*-
(load-file (expand-file-name "bench.el" (file-name-directory load-file-name)))
(with-temp-buffer
  (dotimes (_ 120000) (insert "the quick brown fox jumps over the lazy dog.\n"))
  (perf-measure "frequent" (lambda () (goto-char 1) (while (search-forward "fox" nil t))))
  (perf-measure "backward" (lambda () (dotimes (_ 10) (goto-char (point-max)) (search-backward "xyz" nil t))))
  (perf-measure "common suffix" (lambda () (dotimes (_ 5) (goto-char 1) (search-forward "zze" nil t)))))
