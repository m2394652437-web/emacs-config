;;; scroll-check.el --- Capture Xvfb output after bidirectional scrolls -*- lexical-binding: t; -*-
(setq inhibit-startup-screen t)
(run-at-time
 0.3 nil
 (lambda ()
   (switch-to-buffer (get-buffer-create "check"))
   (setq mode-line-format nil cursor-type nil truncate-lines t)
   (dotimes (i 500)
     (insert (propertize (format "%06d   示例 %s\n" i (make-string 115 (+ 65 (% i 26))))
                         'face (if (zerop (% i 3)) 'highlight 'default))))
   (goto-char 1)
   (recenter 0)
   (redisplay t)
   (dolist (n '(1 17 -8 3 -13))
     (scroll-up n)
     (redisplay t)
     (sit-for 0.12)
     (call-process "import" nil nil nil "-window" "root"
                   (format "%s-%d.png" (getenv "CAPTURE_PREFIX") n)))
   (kill-emacs)))
