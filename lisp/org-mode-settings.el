;;; -*- lexical-binding: t; -*-
(autoload 'org-mode "org" nil t)
(autoload 'org-agenda "org-agenda" nil t)

(setq org-modules nil)

;;org basic setting
(with-eval-after-load 'org
  (setq org-startup-indented t)
  (setq org-startup-with-inline-images t)

  ;; (setq org-pretty-entities t)
  ;; (setq org-entities-user
  ;;       '(
  ;; 	  ))
  
  ;; arXiv link
  (org-link-set-parameters "arXiv"
			   :follow (lambda (id) (browse-url (format "https://arxiv.org/abs/%s" id)))
			   :export (lambda (id desc backend)
				     (cond
				      ((eq backend 'html)
				       (format "<a href=\"https://arxiv.org/abs/%s\">%s</a>" id (or desc id)))
				      ((eq backend 'latex)
				       (format "\\href{https://arxiv.org/abs/%s}{%s}" id (or desc id)))
				      (t (or desc id)))))
(use-package ob-racket
  :straight
  (:host github
   :repo "hasu/emacs-ob-racket"
   :files ("*.el" "*.rkt")))

  (org-babel-do-load-languages
   'org-babel-load-languages
   '((python . t)
     (C . t)
     (latex . t)
     (shell . t)
     (racket . t)
     (emacs-lisp . t)))
  
  (setq org-preview-latex-default-process 'dvisvgm)
  (setq org-latex-preview-mode-display-live t)
  (setq org-latex-preview-mode-update-delay 0.25)
  (plist-put org-format-latex-options :scale 1)
  (setq org-startup-with-latex-preview t)

  ;; (custom-set-faces
  ;;  '(org-block ((t (:background "#f0f0f0"))))) 

  ;; (add-hook 'org-mode-hook
  ;; 	    (lambda ()
  ;; 	      (face-remap-add-relative 'default
  ;; 				       '(:background "#fdf6e3" :foreground "#657b83"))))
  
  (setq org-agenda-files my-agenda-files)

  (setq org-log-done 'time)
  
  
  )  

;;end org basic setting

;; ;; org ql
;; (use-package org-ql
;;   :defer t)
;; ;;end org ql

(use-package htmlize
  :defer t)

;; url
(use-package url
  :defer t
  :config
  (require 'url-handlers))

;; org-modern
(use-package org-modern
  :after org
  :hook (org-mode . org-modern-mode)
  :config
  (setq org-modern-star ["◉" "○" "◆" "✳" "✜" "◇" "✿" "❀" "*"])
  (setq-default line-spacing 0.1)
  (setq org-modern-label-border 1)
  
  ;; table
  (setq org-modern-table-vertical 3)
  (setq org-modern-table-horizontal 0)
  (unless (display-graphic-p)
    (setq org-modern-table nil))
  ;; end table
  
  (setq org-modern-checkbox
	'((?X . #("▢✓" 0 2 (composition ((2)))))
	  (?- . #("▢–" 0 2 (composition ((2)))))
	  (?\s . #("▢" 0 1 (composition ((1)))))))

  ;; `+' 由下面的 my/org-plus-tree-* 处理：最后一项 └─，其余 ├──
  (setq org-modern-list '((?- . "•") (?* . "▹")))
  (setq org-modern-block-name t)
  (setq org-modern-keyword t)
  (setq org-src-fontify-natively t)
  )

(setq global-org-modern-mode t)

;; `+' 列表画成树：同级最后一项 └─，其余 ├──，上层还没完的画 │
(defun my/org-plus-last-item-p ()
  "当前行的 `+' 项后面没有同级 `+' 项时返回非 nil."
  (let ((ind (current-indentation)))
    (save-excursion
      (catch 'done
        (while t
          (forward-line 1)
          (when (eobp) (throw 'done t))
          (unless (looking-at-p "[ \t]*$")
            (let ((i (current-indentation)))
              (cond ((> i ind))
                    ((and (= i ind) (looking-at-p "[ \t]*\\+[ \t]"))
                     (throw 'done nil))
                    (t (throw 'done t))))))))))

(defun my/org-plus-tree-bullet ()
  (save-excursion
    (goto-char (match-beginning 0))
    `(face nil display ,(if (my/org-plus-last-item-p) "└─" "├─"))))

(defun my/org-plus-ancestors ()
  "往回找当前行的上层列表项，返回 ((列 . `+'项位置或 nil) ...)，内层在前."
  (let ((cur (if (looking-at-p "[ \t]*$") most-positive-fixnum
               (current-indentation)))
        (n 0) stack)
    (save-excursion
      (catch 'done
        (while (and (> cur 0) (< (setq n (1+ n)) 500) (zerop (forward-line -1)))
          (unless (looking-at-p "[ \t]*$")
            (let ((i (current-indentation)))
              (when (< i cur)
                (setq cur i)
                (cond ((looking-at-p "[ \t]*\\+[ \t]")
                       (push (cons i (point)) stack))
                      ((looking-at-p "[ \t]*\\([-*]\\|[0-9]+[.)]\\)[ \t]")
                       (push (cons i nil) stack))
                      (t (throw 'done nil)))))))))
    (nreverse stack)))

(defun my/org-plus-draw-rails (bol cols)
  "在 BOL 这一行的 COLS 列画 │。行太短（如空行）就画在行尾换行符上."
  (let (tail)
    (dolist (c (sort cols #'<))
      (goto-char bol)
      (let ((col (move-to-column c)))
        (cond ((and (= col c) (eq (char-after) ?\s))
               (put-text-property (point) (1+ (point)) 'display "│"))
              ((eolp)
               (setq tail (concat tail
                                  (make-string (- c (max col (+ (current-column) (length tail)))) ?\s)
                                  "│"))))))
    (when tail
      (goto-char bol)
      (end-of-line)
      (when (eq (char-after) ?\n)
        (put-text-property (point) (1+ (point)) 'display (concat tail "\n"))))))

(defun my/org-plus-tree-rails (limit)
  "把缩进里对应列显示成 │，连起同级的 `+' 项，空行也连.
从上往下扫一遍，用栈记住上层项，不逐行往回找."
  (let ((last (make-hash-table)) stack started)
    (beginning-of-line)
    (while (< (point) limit)
      (let ((bol (point))
            (blank (looking-at-p "[ \t]*$"))
            (i (current-indentation))
            cols)
        (unless started
          (setq stack (my/org-plus-ancestors) started t))
        (unless blank
          (while (and stack (>= (caar stack) i)) (pop stack)))
        (dolist (e stack)
          (when-let* ((pos (cdr e)))
            (unless (gethash pos last)
              (puthash pos (if (save-excursion (goto-char pos) (my/org-plus-last-item-p))
                               'yes 'no)
                       last))
            (when (eq (gethash pos last) 'no) (push (car e) cols))))
        (when cols (my/org-plus-draw-rails bol cols))
        (goto-char bol)
        (unless blank
          (cond ((looking-at-p "[ \t]*\\+[ \t]") (push (cons i bol) stack))
                ((looking-at-p "[ \t]*\\([-*]\\|[0-9]+[.)]\\)[ \t]")
                 (push (cons i nil) stack))))
        (unless (zerop (forward-line 1)) (goto-char limit)))))
  nil)

(defun my/org-plus-tree-extend-region ()
  "改动一项时，同列表其他行的符号和竖线可能要变，所以整个列表重画."
  (save-excursion
    (goto-char font-lock-beg)
    (skip-chars-backward " \t\n")
    (when-let* ((item (ignore-errors (org-in-item-p)))
                (struct (progn (goto-char item) (org-list-struct)))
                (top (org-list-get-top-point struct))
                (bottom (org-list-get-bottom-point struct)))
      (when (or (< top font-lock-beg) (> bottom font-lock-end))
        (setq font-lock-beg (min top font-lock-beg)
              font-lock-end (max bottom font-lock-end))
        t))))

(defun my/org-plus-tree-setup ()
  (font-lock-add-keywords
   nil '(("^[ \t]*\\(\\+\\)[ \t]" 1 (my/org-plus-tree-bullet))
         (my/org-plus-tree-rails))
   'append)
  (setq-local font-lock-extra-managed-props
              (cons 'display font-lock-extra-managed-props))
  (add-hook 'font-lock-extend-region-functions
            #'my/org-plus-tree-extend-region nil t))

(add-hook 'org-mode-hook #'my/org-plus-tree-setup)
;; end org modern

(use-package org-modern-indent
  :defer t
  :straight ( :host github
	      :repo "jdtsmith/org-modern-indent")
  :hook (org-mode . org-modern-indent-mode))

(use-package hyperbole
  :defer t
  :commands (hyperbole-mode))

(use-package org-roam
  :defer t
  :config
  (make-directory "~/Documents/My_files/notes" t)
  (setq org-roam-directory (file-truename "~/Documents/My_files/notes"))
  (org-roam-setup)
  (org-roam-db-autosync-mode)
  (setq org-id-method 'ts)
  )

(use-package org-roam-ui
  :defer t)

(use-package cdlatex
  :hook (org-mode . org-cdlatex-mode))

;;export typest
(use-package ox-typst
  :commands (org-typst-export-as-typst
             org-typst-export-to-typst
             org-typst-export-to-pdf))

;; (use-package olivetti
;;   :straight ( :host github
;; 	      :repo "rnkn/olivetti")
;;   :hook ((text-mode org-mode) . olivetti-mode)
;;   :config
;;   (add-hook 'org-mode-hook (lambda () (olivetti-set-width 100))))

(message "org-mode-settings.el loaded successfully!")
(provide 'org-mode-settings)
