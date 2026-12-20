;;; compare.el --- Compare motion across builds -*- lexical-binding: t; -*-
(dolist (text '("\n" "abc\n" "中文😀\n\n" "without newline" "1234567890123456789012345678901\n"))
  (dolist (cache '(t nil))
    (with-temp-buffer
      (setq-local cache-long-scans cache)
      (dotimes (_ 1000) (insert text))
      (goto-char (/ (point-max) 2))
      (insert "X\nY")
      (narrow-to-region 4 (- (point-max) 7))
      (dolist (start (list (point-min) (1+ (point-min)) (point) (1- (point-max)) (point-max)))
        (dolist (n '(-3000 -512 -257 -256 -64 -33 -32 -1 0 1 32 33 64 256 257 512 3000))
          (goto-char start)
          (princ (format "%s %s %s %s %s\n" (forward-line n) (point) (position-bytes (point)) (line-number-at-pos) (line-number-at-pos nil t))))))))
