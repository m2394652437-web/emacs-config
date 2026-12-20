;;; native-edit.el --- Build optional source-matched editing modules -*- lexical-binding: t; -*-
(dolist (name '("my-org-rails" "my-org-excerpts"))
  (let* ((source (expand-file-name (concat "lisp/" name ".el")))
         (output (native-compile source)))
    (unless (equal output (comp-el-to-eln-filename source))
      (error "Unexpected native output %s" output))
    (message "Compiled %s" output)))
