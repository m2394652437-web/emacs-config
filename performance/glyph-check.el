;;; glyph-check.el --- Compare cached glyph IDs and metrics -*- lexical-binding: t; -*-
(setq inhibit-startup-screen t)
(run-at-time
 0.3 nil
 (lambda ()
   (let ((text (concat "ABC正文🙂é " (apply #'string (number-sequence #x4e00 #x57ff))
                       "AȁA一倀一正文ABC一帀一𠀀😀𠀀")))
     (with-temp-buffer
       (dolist (family '("Source Han Sans CN" "Maple Mono NF CN" "DejaVu Sans"))
         (dolist (size '(14 21))
           (let ((font (open-font (find-font (font-spec :family family :size size)) size)))
             (unless font (error "Missing %s" family))
             (dotimes (_ 2)
               (prin1 (font-get-glyphs font 0 (length text) text) (current-buffer))))))
       (write-region (point-min) (point-max) (getenv "GLYPH_RESULT") nil 'silent)))
   (kill-emacs)))
