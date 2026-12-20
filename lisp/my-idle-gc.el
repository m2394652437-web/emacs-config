;;; my-idle-gc.el --- Collect during pauses in editing -*- lexical-binding: t; -*-

(defvar my/idle-gc-timer nil)

(defun my/idle-gc ()
  "Collect after half the automatic allocation budget has been used."
  (unless (or (active-minibuffer-window) (input-pending-p))
    (garbage-collect-maybe 2)))

(when (and (not noninteractive) (fboundp 'garbage-collect-maybe))
  (when (timerp my/idle-gc-timer)
    (cancel-timer my/idle-gc-timer))
  (setq my/idle-gc-timer (run-with-idle-timer 1.5 t #'my/idle-gc)))

(provide 'my-idle-gc)
