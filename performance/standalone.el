;;; standalone.el --- Time configured first redisplay -*- lexical-binding: t; -*-
(add-hook 'emacs-startup-hook
          (lambda ()
            (when (or init-file-had-error (daemonp) (not (display-graphic-p)))
              (kill-emacs 1))
            (redisplay t)
            (write-region (format "%.3f" (* 1000 (float-time (time-since before-init-time))))
                          nil (getenv "DISPLAY_RESULT") nil 'silent)
            (kill-emacs)) 99)
