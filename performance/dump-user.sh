#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
base=$root/.perf-build/${1:-lists}-build
src=$base/src
out=$src/user-full.pdmp
tmp=$src/user-full.pdmp.tmp.$$
trap 'rm -f "$tmp"' EXIT

if [[ ! -r "$src/preload.pdmp" || "$src/emacs" -nt "$src/preload.pdmp" ]]; then
  echo "Rebuilding stale preload.pdmp for ${1:-lists}..."
  bash "$root/performance/preload.sh" "${1:-lists}"
fi

# Compile stale lisp/*.el into .cache/lisp-elc in a separate batch process
# (with straight initialized so use-package macros expand properly) so
# compile-time requires (e.g. tree-sitter-langs / tsc-dyn.so) cannot load
# dynamic modules into the dumping process.
"$src/emacs" --dump-file="$src/preload.pdmp" -Q --batch --eval '
(progn
  (setq user-emacs-directory (file-name-as-directory (expand-file-name ".")))
  (add-to-list '\''load-path (expand-file-name "lisp" user-emacs-directory))
  (add-to-list '\''load-path (expand-file-name "lisp/static-packages" user-emacs-directory))
  (load (expand-file-name "early-init.el" user-emacs-directory) nil t)
  (load (expand-file-name "lisp/startup.el" user-emacs-directory) nil t)
  (let ((build-dir (expand-file-name "straight/build" user-emacs-directory)))
    (when (file-directory-p build-dir)
      (dolist (d (directory-files build-dir t "^[^.]"))
        (when (file-directory-p d)
          (add-to-list '\''load-path d)))))
  (let ((dest-dir (expand-file-name ".cache/lisp-elc" user-emacs-directory)))
    (make-directory dest-dir t)
    (dolist (f (directory-files (expand-file-name "lisp" user-emacs-directory) t "\\.el$"))
      (let* ((base (file-name-base f))
             (dest (expand-file-name (concat base ".elc") dest-dir)))
        (when (or (not (file-exists-p dest))
                  (file-newer-than-file-p f dest))
          (let ((byte-compile-dest-file-function (lambda (_) dest)))
            (ignore-errors (byte-compile-file f))))))))
'

"$src/emacs" --dump-file="$src/preload.pdmp" -Q --batch --eval '
(progn
  (defvar my/dumping-emacs t)
  (setq user-emacs-directory (file-name-as-directory (expand-file-name ".")))
  (load (expand-file-name "early-init.el" user-emacs-directory) nil t)
  (load (expand-file-name "init.el" user-emacs-directory) nil t)
  (when (fboundp '\''my/compile-edit-functions)
    (ignore-errors (my/compile-edit-functions)))
  ;; Preload org stack, doom-modeline, and truecolor catppuccin theme so first
  ;; frame and .org open are instant (enable-theme takes ~1 ms vs ~57 ms).
  (require '\''org)
  (require '\''org-modern)
  (require '\''phscroll)
  (require '\''doom-modeline)
  (require '\''cl-lib)
  (cl-letf (((symbol-function '\''display-color-cells) (lambda (&optional _) 16777216)))
    (my/apply-startup-theme))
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
                    (add-hook '\''server-after-make-frame-hook
                              (defun my/daemon-enable-theme ()
                                (when (display-graphic-p)
                                  (remove-hook '\''server-after-make-frame-hook
                                               #'\''my/daemon-enable-theme)
                                  (when (memq '\''catppuccin custom-enabled-themes)
                                    (enable-theme '\''catppuccin))
                                  (my/apply-modeline-faces))))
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
                  (add-hook '\''window-setup-hook
                            (lambda ()
                              (when (memq '\''catppuccin custom-enabled-themes)
                                (enable-theme '\''catppuccin))
                              (my/apply-modeline-faces)))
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
  (when init-file-had-error
    (princ "FAIL: init-file-had-error\n")
    (kill-emacs 1))
  (unless (and (featurep '\''straight) (featurep '\''org-mode-settings)
               (featurep '\''programming) (locate-library "vertico"))
    (princ "FAIL: missing core features\n")
    (kill-emacs 2))
  (unless (memq '\''catppuccin custom-enabled-themes)
    (princ (format "FAIL: catppuccin not preloaded in dump: %S\n" custom-enabled-themes))
    (kill-emacs 3))
  (let ((spec (format "%S" (get '\''default '\''theme-face))))
    (unless (string-match-p "#303446" spec)
      (princ (format "FAIL: default face missing truecolor catppuccin frappe: %s\n" spec))
      (kill-emacs 4)))
  (unless (memq '\''my/set-font after-make-frame-functions)
    (princ "FAIL: my/set-font missing from after-make-frame-functions\n")
    (kill-emacs 5))
  (when (featurep '\''acm-terminal)
    (princ "FAIL: acm-terminal leaked into dump\n")
    (kill-emacs 6))
  (when (and (boundp '\''recentf-save-file)
             (string-match-p "/preload\\." recentf-save-file))
    (princ (format "FAIL: recentf-save-file points into temp preload dir: %S\n" recentf-save-file))
    (kill-emacs 7)))
'

mv "$tmp" "$out"
trap - EXIT
echo "Wrote $out"
