;;; startup-bench.el --- Measure a disposable daemon -*- lexical-binding: t; -*-
;; emacs --fg-daemon=bench-$$ -l performance/startup-bench.el
(unless (and (stringp (daemonp)) (string-prefix-p "bench-" (daemonp)))
  (error "Use a disposable bench- daemon"))
(defun my/bench-startup-step (label fn)
  (let ((start (current-time)))
    (funcall fn)
    (message "%s %.2f ms" label (* 1000 (float-time (time-subtract (current-time) start))))))
(when init-file-had-error (kill-emacs 1))
(message "INIT %.2f ms" (* 1000 (float-time (time-subtract after-init-time before-init-time))))
(let ((source (expand-file-name "lisp/programming.el" user-emacs-directory)))
  (my/bench-startup-step "OPEN" (lambda () (find-file-noselect source)))
  (my/bench-startup-step "LOAD" (lambda () (load source))))
(kill-emacs)
