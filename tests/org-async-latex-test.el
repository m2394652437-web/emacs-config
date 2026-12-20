;;; org-async-latex-test.el --- Run in a fresh graphical Emacs -*- lexical-binding: t; -*-
(require 'ert)
(require 'my-org-async-latex)

(defun my/test-latex-wait ()
  (let ((deadline (+ (float-time) 20)))
    (while (and (> (hash-table-count my/org-latex-jobs) 0)
                (< (float-time) deadline))
      (accept-process-output nil 0.05))
    (should (zerop (hash-table-count my/org-latex-jobs)))
    (should (zerop my/org-latex-running))
    (should-not my/org-latex-queue)))

(defun my/test-latex-count ()
  (cl-count-if (lambda (ov) (and (eq (overlay-get ov 'org-overlay-type) 'org-latex-overlay)
                                 (overlay-get ov 'display)))
               (overlays-in (point-min) (point-max))))

(defmacro my/test-with-previews (&rest body)
  (declare (indent 0))
  `(progn
     (skip-unless (and (display-graphic-p) (executable-find "dvisvgm")
                       (executable-find "latex") (zerop my/org-latex-running)))
     (let* ((dir (make-temp-file "org-preview-test-" t))
            (org-preview-latex-image-directory (file-name-as-directory dir))
            (org-startup-with-latex-preview t)
            (my/org-latex-workers 2))
       (unwind-protect (progn ,@body)
         (my/test-latex-wait)
         (delete-directory dir t)))))

(ert-deftest my/preview-queue-edit-clear-and-cache ()
  (my/test-with-previews
    (with-temp-buffer
      (insert "$x_1$ $x_2$ $x_3$ $x_1$ $x_4$\n")
      (org-mode)
      (should (= 2 my/org-latex-running))
      (should (= 2 (length my/org-latex-queue)))
      (goto-char 3)
      (insert "X")
      (org-clear-latex-preview (- (point-max) 5) (point-max))
      (my/test-latex-wait)
      (should (= 3 (my/test-latex-count)))
      (should (= 3 (length (directory-files dir nil "svg$")))))
    (with-temp-buffer
      (insert "$x_1$ $x_2$ $x_3$")
      (org-mode)
      (should (= 3 (my/test-latex-count)))
      (should (zerop my/org-latex-running)))))

(ert-deftest my/preview-failure-and-closed-buffer ()
  (my/test-with-previews
    (let ((my/org-latex-workers 1))
      (with-temp-buffer
        (insert "$\\undefinedTestMacro$ $y_2$\n")
        (org-mode)
        (with-temp-buffer
          (insert "$y_3$")
          (org-mode))
        (my/test-latex-wait)
        (should (= 1 (my/test-latex-count)))
        (should (= 1 (length (directory-files dir nil "svg$"))))
        (should-not (directory-files dir nil "^\\.worker-"))))))

(ert-deftest my/preview-sync-opt-out ()
  (my/test-with-previews
    (let ((my/org-latex-workers 0))
      (with-temp-buffer
        (insert "$z^2$")
        (org-mode)
        (should (= 1 (my/test-latex-count)))
        (should (zerop my/org-latex-running))))))
