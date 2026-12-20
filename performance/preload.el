;;; preload.el --- Built-ins for the Emacs 31.1 startup image -*- lexical-binding: t; -*-
;; Dumping forbids implicit require/autoload.  Keep dependencies first.
(let* ((root (car load-path))
       (load-path (append (mapcar (lambda (dir) (expand-file-name dir root))
                                  '("emacs-lisp" "progmodes" "vc" "term"
                                    "international" "textmodes" "net" "url"
                                    "calendar"))
                          load-path))
       (purify-flag nil))
  (dolist (library '(cl-lib gv cl-macs pcase mule-util subr-x seq map ring
                     ansi-color cl-seq
                     imenu which-func hl-line
                     display-line-numbers pixel-scroll wid-edit icons cus-edit
                     thingatpt hideshow diff-mode vc-git
                     info tree-widget eieio-core eieio
                     help-mode cl-extra derived rx warnings
                     edmacro kmacro find-file filenotify rect recentf
                     autorevert password-cache url-vars url-parse
                     auth-source ffap json bytecomp
                     outline time-date iso8601 calendar cal-menu avl-tree
                     generator smie pcomplete ansi-osc comint sh-script
                     bibtex treesit xdg))
    (unless (featurep library)
      (load (symbol-name library)))))
