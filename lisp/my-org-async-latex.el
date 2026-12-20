;;; my-org-async-latex.el --- Queue uncached Org previews -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'org)
(require 'subr-x)
(declare-function org-latex-make-preamble "ox-latex")

(defcustom my/org-latex-workers (max 1 (min 4 (/ (num-processors) 2)))
  "Maximum concurrent local dvisvgm jobs.  Zero uses normal Org previews."
  :type 'natnum :group 'org-latex)

(cl-defstruct my/org-latex-job file source options process-info directory targets)
(defvar my/org-latex-jobs (make-hash-table :test #'equal))
(defvar my/org-latex-queue nil)
(defvar my/org-latex-running 0)
(defconst my/org-latex-worker
  (expand-file-name "my-org-latex-worker.el" (file-name-directory load-file-name)))

(defun my/org-latex-finish (job success)
  "Complete JOB only where the original source is still awaiting preview."
  (remhash (my/org-latex-job-file job) my/org-latex-jobs)
  (dolist (ov (my/org-latex-job-targets job))
    (when-let* ((buffer (overlay-buffer ov)))
      (with-current-buffer buffer
        (save-restriction
          (widen)
          (let ((beg (overlay-start ov)) (end (overlay-end ov)))
            (delete-overlay ov)
            (when (and success (derived-mode-p 'org-mode)
                       (equal (my/org-latex-job-source job)
                              (buffer-substring-no-properties beg end)))
              (org--make-preview-overlay beg end (my/org-latex-job-file job) "svg"))))))))

(defun my/org-latex-log (proc output)
  (when-let* ((buf (process-buffer proc))
              ((buffer-live-p buf)))
    (with-current-buffer buf
      (buffer-disable-undo)
      (goto-char (point-max))
      (insert output)
      (when (> (buffer-size) 131072)
        (delete-region (point-min) (- (point-max) 98304))))))

(defun my/org-latex-direct-command (job dir)
  "Use Org's TeX writer but launch the stock SVG pipeline directly."
  (let ((info (my/org-latex-job-process-info job)))
    (when (and (eq system-type 'gnu/linux)
               (equal (plist-get info :latex-compiler)
                      '("latex -interaction nonstopmode -output-directory %o %f"))
               (equal (plist-get info :image-converter)
                      '("dvisvgm %f --no-fonts --exact-bbox --scale=%S --output=%O"))
               (not (plist-get info :transparent-image-converter))
               (equal (plist-get info :image-input-type) "dvi"))
      (let* ((org-preview-latex-process-alist (list (cons 'dvisvgm info)))
             (temporary-file-directory (file-name-as-directory dir))
             (options (my/org-latex-job-options job))
             ;; The queued scale already includes display DPI / 140.
             (scale (* (or (car (plist-get info :image-size-adjust)) 1.0)
                       (plist-get options :scale)))
             (tex (catch 'tex-ready
                    (cl-letf (((symbol-function 'org-compile-file)
                               (lambda (file &rest _) (throw 'tex-ready file))))
                      (org-create-formula-image
                       (copy-sequence (my/org-latex-job-source job))
                       nil options t 'dvisvgm)))))
        (list "sh" "-c"
              (concat "latex -halt-on-error -interaction nonstopmode -output-directory \"$1\" \"$2\""
                      " && exec dvisvgm \"$3\" --no-fonts --exact-bbox --scale=\"$4\" --output=\"$1/preview.svg\"")
              "org-preview" dir tex (concat (file-name-sans-extension tex) ".dvi")
              (number-to-string scale))))))

(defun my/org-latex-worker-command (job dir)
  "Prepare the batch worker for custom preview pipelines."
  (let ((coding-system-for-write 'utf-8-unix)
        (print-length nil) (print-level nil) (print-quoted t))
    (with-temp-file (expand-file-name "request" dir)
      (prin1 (list (my/org-latex-job-source job)
                   (my/org-latex-job-options job)
                   (my/org-latex-job-process-info job))
             (current-buffer))))
  (list "emacs" "-Q" "--batch" "-L"
        (file-name-directory (locate-library "org"))
        "-l" my/org-latex-worker dir))

(defun my/org-latex-start (job)
  (let* ((default-directory (my/org-latex-job-directory job))
         (file (my/org-latex-job-file job))
         (dir (make-temp-file (expand-file-name ".worker-" (file-name-directory file)) t))
         (result (expand-file-name "preview.svg" dir))
         (started nil))
    (unwind-protect
        (progn
          (make-process
           :name "org-latex" :filter #'my/org-latex-log :connection-type 'pipe :noquery t
           :buffer (get-buffer-create "*Org async LaTeX*")
           ;; Bound the whole compiler process group on systems with GNU timeout.
           :command (append (when (and (eq system-type 'gnu/linux) (executable-find "timeout"))
                              '("timeout" "-k" "5s" "60s"))
                            (or (my/org-latex-direct-command job dir)
                                (my/org-latex-worker-command job dir)))
           :sentinel
           (lambda (proc _event)
             (when (memq (process-status proc) '(exit signal))
               (let ((ok (and (eq (process-status proc) 'exit)
                              (zerop (process-exit-status proc))
                              (file-regular-p result)
                              (ignore-errors (rename-file result file t) t))))
                 (unwind-protect
                     (progn
                       (my/org-latex-finish job ok)
                       (unless ok (message "公式预览失败，详见 *Org async LaTeX*")))
                   (cl-decf my/org-latex-running)
                   (ignore-errors (delete-directory dir t))
                   (my/org-latex-pump))))))
          (setq started t)
          (cl-incf my/org-latex-running))
      (unless started (delete-directory dir t)))))

(defun my/org-latex-pump ()
  (while (and my/org-latex-queue (< my/org-latex-running (max 1 my/org-latex-workers)))
    (let ((job (pop my/org-latex-queue)))
      (condition-case err
          (cond
           ((not (cl-some #'overlay-buffer (my/org-latex-job-targets job)))
            (my/org-latex-finish job nil))
           ((file-exists-p (my/org-latex-job-file job))
            (my/org-latex-finish job t))
           (t (my/org-latex-start job)))
        (error (my/org-latex-finish job nil)
               (message "公式任务启动失败：%s" (error-message-string err)))))))

(defvar my/org-latex-preamble-cache (make-hash-table :test #'equal))

(defun my/org-latex-default-info ()
  "Return cached dvisvgm process info with preamble when no local headers exist."
  (let* ((has-local (save-excursion
                      (save-restriction
                        (widen)
                        (goto-char (point-min))
                        (re-search-forward "^[ \t]*#\\+\\(?:LATEX_\\|OPTIONS:\\)" nil t))))
         (base (cdr (assq 'dvisvgm org-preview-latex-process-alist)))
         (key (and (not has-local) (list base org-format-latex-header))))
    (or (and key (gethash key my/org-latex-preamble-cache))
        (progn
          (require 'ox-latex)
          (let ((info (copy-tree base)))
            (unless (plist-get info :latex-header)
              (setq info (plist-put info :latex-header
                                    (org-latex-make-preamble
                                     (org-export-get-environment 'latex)
                                     org-format-latex-header 'snippet))))
            (when key (puthash key info my/org-latex-preamble-cache))
            info)))))

(defun my/org-latex-region (original beg end)
  "Keep Org's parser, trust checks and cache hits.  Queue only missing SVGs."
  (if (or (not (eq org-preview-latex-default-process 'dvisvgm))
          (zerop my/org-latex-workers) (file-remote-p default-directory)
          (not (display-graphic-p)) (not (executable-find "emacs")))
      (funcall original beg end)
    (let ((dpi (org--get-display-dpi))
          (create (symbol-function 'org-create-formula-image))
          (place (symbol-function 'org-place-formula-image))
          info pending new)
      (unwind-protect
          (cl-letf
              (((symbol-function 'org-create-formula-image)
                (lambda (source file options buffer &optional process)
                  (if (not (and buffer (eq process 'dvisvgm)
                                (string-suffix-p ".svg" file) (not (file-remote-p file))))
                      (funcall create source file options buffer process)
                    ;; Batch Org assumes 140 DPI. Preserve the GUI scale.
                    (setq pending
                          (cons file (plist-put (copy-sequence options) :scale
                                                (* (/ dpi 140.0)
                                                   (or (plist-get options :scale) 1.0))))))))
               ((symbol-function 'org-place-formula-image)
                (lambda (link block start stop value overlays file type)
                  (if (not (and overlays (equal file (car pending))))
                      (funcall place link block start stop value overlays file type)
                    (unless info
                      (setq info (my/org-latex-default-info)))
                    (let* ((job (or (gethash file my/org-latex-jobs)
                                    (let ((item (make-my/org-latex-job
                                                 :file file :source value :options (cdr pending)
                                                 :process-info info :directory default-directory)))
                                      (push item new)
                                      (puthash file item my/org-latex-jobs))))
                           (ov (make-overlay start stop nil t)))
                      ;; Org's own clear/toggle command can cancel a pending preview.
                      (overlay-put ov 'org-overlay-type 'org-latex-overlay)
                      (overlay-put ov 'evaporate t)
                      (overlay-put ov 'modification-hooks
                                   (list (lambda (o &rest _) (delete-overlay o))))
                      (push ov (my/org-latex-job-targets job))
                      (setq pending nil)
                      (goto-char stop))))))
            (funcall original beg end))
        (when new
          (setq my/org-latex-queue (nconc my/org-latex-queue (nreverse new)))
          (my/org-latex-pump))))))

(advice-add 'org--latex-preview-region :around #'my/org-latex-region)
(provide 'my-org-async-latex)
