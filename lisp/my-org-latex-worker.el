;;; my-org-latex-worker.el --- Batch preview worker -*- lexical-binding: t; -*-
(unless (and noninteractive command-line-args-left)
  (error "This file is only for batch preview workers"))
(require 'org)
(require 'ox-latex)
(let* ((dir (file-name-as-directory (pop command-line-args-left)))
       (temporary-file-directory dir)
       (request (with-temp-buffer
                  (let ((coding-system-for-read 'utf-8-unix))
                    (insert-file-contents (expand-file-name "request" dir)))
                  (read (current-buffer))))
       (org-preview-latex-process-alist (list (cons 'dvisvgm (nth 2 request)))))
  ;; Org accepts any DVI left by nonstopmode, even after a TeX error.
  (let ((info (cdar org-preview-latex-process-alist)))
    (when (equal (plist-get info :latex-compiler)
                 '("latex -interaction nonstopmode -output-directory %o %f"))
      (plist-put info :latex-compiler
                 '("latex -halt-on-error -interaction nonstopmode -output-directory %o %f"))))
  (condition-case err
      (org-create-formula-image (car request) (expand-file-name "preview.svg" dir)
                                (cadr request) t 'dvisvgm)
    (error
     (message "%s" (error-message-string err))
     (when-let* ((log (get-buffer "*Org Preview LaTeX Output*")))
       (message "%s" (with-current-buffer log (buffer-string))))
     (kill-emacs 1))))
