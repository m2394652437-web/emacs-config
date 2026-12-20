#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
base=$root/.perf-build/${1:-lists}-build
src=$base/src
out=$src/user-full.pdmp
tmp=$src/user-full.pdmp.tmp.$$
trap 'rm -f "$tmp"' EXIT

"$src/emacs" --dump-file="$src/preload.pdmp" -Q --batch --eval '
(progn
  (defvar my/dumping-emacs t)
  (setq user-emacs-directory (file-name-as-directory (expand-file-name ".")))
  (load (expand-file-name "early-init.el" user-emacs-directory) nil t)
  (load (expand-file-name "init.el" user-emacs-directory) nil t)
  ;; Keep cached bytecode (.cache/lisp-elc/*.elc) and native edit modules fresh.
  (when (boundp '\''my/lisp-elc-dir)
    (make-directory my/lisp-elc-dir t)
    (dolist (f (directory-files (expand-file-name "lisp" user-emacs-directory) t "\\.el$"))
      (let* ((base (file-name-base f))
             (dest (expand-file-name (concat base ".elc") my/lisp-elc-dir)))
        (when (or (not (file-exists-p dest))
                  (file-newer-than-file-p f dest))
          (let ((byte-compile-dest-file-function (lambda (_) dest)))
            (ignore-errors (byte-compile-file f)))))))
  (when (fboundp '\''my/compile-edit-functions)
    (ignore-errors (my/compile-edit-functions)))
  ;; Preload org stack and doom-modeline so first frame and .org open are instant.
  (require '\''org)
  (require '\''org-modern)
  (require '\''phscroll)
  (require '\''doom-modeline)
  (defvar my/dumped-load-path nil)
  (setq my/dumped-load-path (copy-sequence load-path))
  ;; Restore load-path, Rust dynamic module, and UI hooks before user commands run.
  (add-hook '\''after-init-hook
            (lambda ()
              (setq my/dumping-emacs nil)
              (setq load-path my/dumped-load-path)
              (when (fboundp '\''my/org-parser-load-native)
                (my/org-parser-load-native))
              (unless noninteractive
                (global-font-lock-mode 1))
              (when (display-graphic-p)
                (setq org-modern-table t)
                (when (fboundp '\''org-modern--update-faces)
                  (org-modern--update-faces))
                (when (fboundp '\''org-modern--update-bitmaps)
                  (org-modern--update-bitmaps)))
              ;; Command-line files opened before after-init-hook finishes may
              ;; still be in fundamental-mode without font-lock/org-modern.
              (unless noninteractive
                (add-hook '\''emacs-startup-hook
                          (lambda ()
                            (dolist (buf (buffer-list))
                              (with-current-buffer buf
                                (when (and buffer-file-name
                                           (eq major-mode '\''fundamental-mode))
                                  (normal-mode)))))))
              (if (daemonp)
                  (progn
                    (add-hook '\''server-after-make-frame-hook #'\''my/client-dashboard)
                    (with-eval-after-load '\''dashboard
                      (add-hook '\''window-size-change-functions #'\''dashboard-resize-on-hook 100)))
                (when (and (not noninteractive)
                           (featurep '\''dashboard))
                  (unless command-line-args-left
                    (add-hook '\''window-size-change-functions #'\''dashboard-resize-on-hook 100)
                    (add-hook '\''window-setup-hook #'\''dashboard-resize-on-hook)
                    (add-hook '\''emacs-startup-hook #'\''dashboard-initialize)
                    (dashboard-insert-startupify-lists)))
                (when (display-graphic-p)
                  (add-hook '\''window-setup-hook #'\''my/set-font))))
            -100)
  (dolist (b (buffer-list))
    (with-current-buffer b (remove-overlays)))
  (dump-emacs-portable "'"$tmp"'")
  (kill-emacs 0))
'

# Smoke-test the new dump before swapping it in.
"$src/emacs" --dump-file="$tmp" -q --batch --eval '
(progn
  (when init-file-had-error (kill-emacs 1))
  (unless (and (featurep '\''straight) (featurep '\''org-mode-settings)
               (featurep '\''programming) (locate-library "vertico"))
    (kill-emacs 2)))
'

mv "$tmp" "$out"
trap - EXIT
echo "Wrote $out"
