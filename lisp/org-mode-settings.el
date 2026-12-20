;;; org-mode-settings.el --- org-mode、org-roam、导出与排版相关配置  -*- lexical-binding: t; -*-
;;
;; 这个文件很大，按主题分段：org 基础设置 / 链接与 babel / 列表竖线绘制 /
;; 第三方包（org-roam、org-modern-*、cdlatex 等）/ 导出。

;;; Code:

;;; 第三方变量/函数声明（只为消 byte-compile 告警）
(defvar org-modules)
(defvar org-startup-indented)
(defvar org-startup-with-inline-images)
(defvar org-yank-image-save-method)
(defvar org-link-file-path-type)
(defvar dnd-protocol-alist)
(defvar org-startup-with-latex-preview)
(defvar org-preview-latex-default-process)
(defvar org-preview-latex-image-directory)
(defvar org-format-latex-options)
(defvar org-log-done)
(defvar org-agenda-files)
(defvar org-id-method)
(defvar org-roam-directory)
(defvar org-src-lang-modes)
(defvar org-src-tab-acts-natively)
(defvar org-src-preserve-indentation)
(defvar font-lock-beg)
(defvar font-lock-end)
(defvar my-agenda-files)
(declare-function org-link-set-parameters "ol" (type &rest parameters))
(declare-function org-link-preview-region "ol" (&optional include-linked refresh beg end))
(declare-function org--image-yank-media-handler "org" (mimetype data))
(declare-function org--dnd-local-file-handler "org" (url action &optional separator))
(declare-function dnd-get-local-file-name "dnd" (uri &optional must-exist))
(declare-function mailcap-file-name-to-mime-type "mailcap" (file))
(declare-function org-babel-do-load-languages "ob" (sym languages))
(declare-function org-in-item-p "org-list" ())
(declare-function org-list-struct "org-list" ())
(declare-function org-list-get-top-point "org-list" (struct))
(declare-function org-list-get-bottom-point "org-list" (struct))
(declare-function org-escape-code-in-string "org" (s))
(declare-function org-end-of-subtree "org" (&optional invisible-ok to-heading))
(declare-function org-roam-db-autosync-mode "org-roam-db" (&optional arg))

(autoload 'org-mode "org" nil t)
(autoload 'org-agenda "org-agenda" nil t)

(setq org-modules nil)

(defun my/org-clipboard-image ()
  "Return the clipboard image as (MIME-TYPE . DATA), or nil."
  (let* ((wl-paste (and (eq window-system 'neo)
                        (getenv "WAYLAND_DISPLAY")
                        (executable-find "wl-paste")))
         (targets (if wl-paste
                      (with-temp-buffer
                        (when (eq 0 (call-process wl-paste nil '(t nil) nil "--list-types"))
                          (mapcar #'intern (split-string (buffer-string)))))
                    (gui-get-selection 'CLIPBOARD 'TARGETS)))
         (type (seq-find (lambda (type) (seq-contains-p targets type))
                         '(image/png image/jpeg image/webp image/gif
                           image/svg+xml image/bmp image/tiff))))
    (when type
      (let ((data (if wl-paste
                      (with-temp-buffer
                        (set-buffer-multibyte nil)
                        (let ((coding-system-for-read 'binary))
                          (when (eq 0 (call-process wl-paste nil '(t nil) nil
                                                   "--no-newline" "--type"
                                                   (symbol-name type)))
                            (buffer-string))))
                    (gui-get-selection 'CLIPBOARD type))))
        (when (and (stringp data) (not (string-empty-p data)))
          (cons type data))))))

(defun my/org-insert-image (type data)
  "Save image DATA of MIME TYPE beside this Org file and preview it."
  (barf-if-buffer-read-only)
  (unless buffer-file-name
    (user-error "Save this Org buffer to a file before inserting an image"))
  (let ((org-yank-image-save-method
         (concat (file-name-sans-extension buffer-file-name) ".images"))
        (org-link-file-path-type 'relative)
        (start (point)))
    (org--image-yank-media-handler type data)
    (org-link-preview-region nil nil start (point))))

(defun my/org-yank (arg)
  "Paste a clipboard image in Org, or yank text as usual.
With prefix ARG, use the usual text yank behavior."
  (interactive "*P")
  (let ((image (and (null arg) (my/org-clipboard-image))))
    (if image
        (my/org-insert-image (car image) (cdr image))
      (yank arg))))

(put 'my/org-yank 'delete-selection 'yank)

(defun my/org-drop-local-files (urls action)
  "Insert dropped local images from URLS and delegate other files to Org."
  (require 'dnd)
  (require 'mailcap)
  (let ((separator (if (cdr urls) " " "")))
    (dolist (url urls)
      (let* ((file (dnd-get-local-file-name url))
             (type (and file (file-regular-p file)
                        (mailcap-file-name-to-mime-type file))))
        (if (and type (string-prefix-p "image/" type))
            (let ((data (with-temp-buffer
                          (set-buffer-multibyte nil)
                          (insert-file-contents-literally file)
                          (buffer-string))))
              (my/org-insert-image (intern type) data)
              (insert separator))
          (org--dnd-local-file-handler url action separator)))))
  ;; The image is copied, so the source must remain in place.
  'private)

(put 'my/org-drop-local-files 'dnd-multiple-handler t)

(defun my/org-image-drop-setup ()
  "Handle image drops through the normal Org file drop entry point."
  (setq-local dnd-protocol-alist
              (append '(("^file:///" . my/org-drop-local-files)
                        ("^file:/[^/]" . my/org-drop-local-files)
                        ("^file:[^/]" . my/org-drop-local-files))
                      dnd-protocol-alist)))

(add-hook 'org-mode-hook #'my/org-image-drop-setup)

(defvar-local my/org-revealed-image nil
  "Preview overlay at point and the display properties to restore.")

(defvar-local my/org-revealed-image-region nil
  "Overlay tracking the editable link even if Org removes its preview.")

(defun my/org-mark-image-link-edited (overlay after &rest _)
  "Record a change inside the revealed link tracked by OVERLAY."
  (when after
    (overlay-put overlay 'my/org-image-link-edited t)))

(defun my/org-restore-image-preview (&optional rebuild)
  "Restore the revealed image preview, rebuilding an edited link if REBUILD."
  (when my/org-revealed-image
    (let* ((overlay (car my/org-revealed-image))
           (properties (cdr my/org-revealed-image))
           (region my/org-revealed-image-region)
           (beg (overlay-start region))
           (end (overlay-end region)))
      (setq my/org-revealed-image nil
            my/org-revealed-image-region nil)
      (delete-overlay region)
      (cond
       ((overlay-buffer overlay)
        (dolist (property properties)
          (overlay-put overlay (car property) (cdr property))))
       ((and rebuild (overlay-get region 'my/org-image-link-edited) (< beg end))
        ;; Preserve the preview if the edit added a link description.
        (org-link-preview-region t nil beg end))))))

(defun my/org-reveal-image-link-at-point ()
  "Show the raw Org image link while point is on its preview."
  (unless (and my/org-revealed-image-region
               (<= (overlay-start my/org-revealed-image-region) (point))
               (< (point) (overlay-end my/org-revealed-image-region)))
    (my/org-restore-image-preview t)
    (let ((overlay (cdr (get-char-property-and-overlay
                         (point) 'org-image-overlay))))
      (when (and overlay (eq (car-safe (overlay-get overlay 'display)) 'image))
        (setq my/org-revealed-image
              (cons overlay
                    (mapcar (lambda (property)
                              (cons property (overlay-get overlay property)))
                            '(display before-string keymap)))
              my/org-revealed-image-region
              (make-overlay (overlay-start overlay) (overlay-end overlay) nil nil t))
        (overlay-put overlay 'display nil)
        (overlay-put overlay 'before-string nil)
        (overlay-put overlay 'keymap nil)
        ;; A visible category overrides Org's hidden link delimiters here.
        (overlay-put my/org-revealed-image-region 'invisible 'my/org-visible-image-link)
        (overlay-put my/org-revealed-image-region 'modification-hooks
                     '(my/org-mark-image-link-edited))))))

(defun my/org-reveal-image-link-setup ()
  "Enable image link editing at point in the current Org buffer."
  (add-hook 'post-command-hook #'my/org-reveal-image-link-at-point nil t)
  (add-hook 'change-major-mode-hook #'my/org-restore-image-preview nil t))

(add-hook 'org-mode-hook #'my/org-reveal-image-link-setup)

(defun my/org-limit-image-preview-height (image)
  "Limit the height of an Org inline IMAGE while preserving its aspect ratio."
  (when image
    (append image '(:max-height 480))))

;;org basic setting
(with-eval-after-load 'org
  (define-key org-mode-map [remap yank] #'my/org-yank)
  (advice-add 'org--create-inline-image :filter-return #'my/org-limit-image-preview-height)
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

  ;; 懒加载 org-babel 各语言（ob-C 会拖入整个 cc-mode 200ms+，ob-shell 拖入 sh-script 90ms+）。
  ;; 仅在真正执行代码块时按需加载对应语言，打开第一个 .org 文件直接省掉 ~400ms。
  (defvar my/org-babel-languages-loaded nil)
  (defun my/org-ensure-babel-languages (&rest _)
    (unless my/org-babel-languages-loaded
      (setq my/org-babel-languages-loaded t)
      (org-babel-do-load-languages
       'org-babel-load-languages
       '((python . t)
         (C . t)
         (latex . t)
         (shell . t)
         (racket . t)
         (emacs-lisp . t)))))
  (advice-add 'org-babel-execute-src-block :before #'my/org-ensure-babel-languages)
  
  ;; Org 按公式、颜色和排版设置生成缓存键，不同笔记目录可复用预览。
  (let ((cache (expand-file-name ".cache/org-latex/" user-emacs-directory)))
    (with-file-modes #o700
      (make-directory cache t))
    (setq org-preview-latex-image-directory cache))
  (setq org-preview-latex-default-process 'dvisvgm)
  ;; 打开文件时不再同步扫描整篇公式；改为短暂空闲后先预览当前窗口可见区域，
  ;; 避免打开大文档或含大量 LaTeX 的 Org 文件时卡顿。
  (plist-put org-format-latex-options :scale 0.8)
  (setq org-startup-with-latex-preview nil)
  ;; 空闲时提前加载异步预览和 ox-latex，避免第一次打开含公式的 Org 文件时卡顿。
  (when (and (display-graphic-p) (not noninteractive))
    (run-with-idle-timer 1.0 nil #'require 'my-org-async-latex)
    (run-with-idle-timer 1.5 nil #'require 'ox-latex))
  (defun my/org-preview-visible-then-idle (buffer)
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (when (and (derived-mode-p 'org-mode)
                   (display-graphic-p))
          (require 'my-org-async-latex)
          (let ((win (get-buffer-window buffer t)))
            (if win
                (save-restriction
                  (widen)
                  (let* ((beg (max (point-min) (- (window-start win) 500)))
                         (end (min (point-max) (+ (window-end win t) 500))))
                    (org--latex-preview-region beg end)
                    (when (or (> beg (point-min)) (< end (point-max)))
                      (run-with-idle-timer
                       0.6 nil
                       (lambda (buf)
                         (when (buffer-live-p buf)
                           (with-current-buffer buf
                             (when (derived-mode-p 'org-mode)
                               (org--latex-preview-region (point-min) (point-max))))))
                       buffer))))
              (org--latex-preview-region (point-min) (point-max))))))))
  (defun my/org-schedule-latex-preview ()
    (when (and (display-graphic-p) (not noninteractive))
      (run-with-idle-timer 0.08 nil #'my/org-preview-visible-then-idle (current-buffer))))
  (add-hook 'org-mode-hook #'my/org-schedule-latex-preview)

  ;; (custom-set-faces
  ;;  '(org-block ((t (:background "#f0f0f0"))))) 

  ;; (add-hook 'org-mode-hook
  ;; 	    (lambda ()
  ;; 	      (face-remap-add-relative 'default
  ;; 				       '(:background "#fdf6e3" :foreground "#657b83"))))
  
  ;; my-agenda-files 可能来自 privacy-example.el（默认 nil），别把 agenda 清空
  (when my-agenda-files
    (setq org-agenda-files my-agenda-files))

  (setq org-log-done 'time)
 )

;;end org basic setting

;;; markdown / gfm 源码块里按 markdown 渲染（语法高亮）
;; 默认 #+BEGIN_SRC markdown 整块只有 org-block 的背景色：`org-src-lang-modes'
;; 里没有 markdown 这一项，`org-src-font-lock-fontify-block' 找不到对应的 major
;; mode，就不再往块里 fontify 了。
;;
;; 映射值写 `markdown' 而不是 `markdown-mode'：org 9.8 的
;; `org-src-get-lang-mode' 会自己补 "-mode" 后缀，写 markdown-mode 会变成
;; markdown-mode-mode。`md' / `gfm' 也指向同一个 mode。
;;
;; `org-src-fontify-natively' 由 org-modern 那段设成 t；开了以后块内的 #标题、
;; **粗体**、列表、> 引用、``` 围栏代码都按 markdown-mode 上色，C-c ' 编辑
;; 块内容时也是直接进 markdown-mode。
(with-eval-after-load 'org-indent
  ;; Make org-indent kick in immediately instead of waiting 0.4s-2.0s.
  (setq org-indent-agent-passive-delay '(0 0 50000)
        org-indent-agent-active-delay '(0 0 200000)
        org-indent-agent-resume-delay '(0 0 50000))
  (defun my/org-indent-first-frame ()
    "Apply `org-indent' immediately for the initial portion of a buffer."
    (when (and org-indent-mode
               (not noninteractive)
               (<= (buffer-size) 262144))
      (org-indent-add-properties (point-min) (min (point-max) 65536))))
  (add-hook 'org-indent-mode-hook #'my/org-indent-first-frame))

(with-eval-after-load 'org
  (dolist (lang '("markdown" "md" "gfm"))
    (add-to-list 'org-src-lang-modes (cons lang 'markdown)))
  ;; 块内 TAB 按 markdown-mode 的规则缩进，而不是 org 的
  (setq org-src-tab-acts-natively t)
  ;; C-c ' 进出块时别改缩进：markdown 里行首 4 个空格就是代码块，
  ;; org 默认 org-edit-src-content-indentation=2，加上块本身在列表里还有缩进，
  ;; 很容易把普通段落顶成代码块
  (setq org-src-preserve-indentation t)
  ;; 想让 ** 、# 这些标记也“渲染”掉、只留文字样式，就打开这行。
  ;; org 会把 markdown-mode 的 invisible 转成 org-src-invisible，不会和 org
  ;; 自己的折叠打架；代价是块里看不见标记，编辑时容易懵
  ;; (setq-default markdown-hide-markup t)
  )

;; ;; org ql
;; (use-package org-ql
;;   :defer t)
;; ;;end org ql


(use-package org-fragtog
  :hook (org-mode . org-fragtog-mode))

(use-package htmlize
  :defer t)

;; url
(use-package url
  :defer t
  :config
  (require 'url-handlers))

;; (add-hook 'org-mode-hook
;;           (lambda ()
;;             (setq prettify-symbols-alist
;;                   '(("->" . "→")
;;                     ("<-" . "←")
;;                     ("=>" . "⇒")))
;;             (prettify-symbols-mode 1)))

;; 正文按窗口宽度折行，宽表格单独横向滚动。
(use-package phscroll
  :straight (phscroll :type git :host github :repo "misohena/phscroll")
  :after org
  :demand t
  :config
  (require 'org-phscroll))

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
  ;; Only disable table prettification in true TTY sessions, not during --batch dump.
  (unless (or (display-graphic-p) (bound-and-true-p my/dumping-emacs))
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

  ;; Fast memoized replacements for org-modern hot callbacks (100% identical rendering).
  (defconst my/org-modern--lead-space-cache
    (let ((v (make-vector 128 nil)))
      (dotimes (c 128)
        (aset v c (concat " " (propertize (char-to-string c) 'cursor t))))
      v)
    "Cached \" %c\" display strings with cursor property for ASCII chars.")

  (defconst my/org-modern--trail-space-cache
    (let ((v (make-vector 128 nil)))
      (dotimes (c 128)
        (aset v c (string c ?\s)))
      v)
    "Cached \"%c \" display strings for ASCII chars.")

  (defsubst my/org-modern--lead-space (ch)
    (if (and ch (< ch 128))
        (aref my/org-modern--lead-space-cache ch)
      (format #(" %c" 1 3 (cursor t)) ch)))

  (defsubst my/org-modern--trail-space (ch)
    (if (and ch (< ch 128))
        (aref my/org-modern--trail-space-cache ch)
      (string ch ?\s)))

  (defun my/org-modern--tag-fast ()
    "Zero-regex, zero-allocation replacement for `org-modern--tag'."
    (save-excursion
      (let* ((default-face (get-text-property (match-beginning 1) 'face))
             (colon-props `(display #(":" 0 1 (face org-hide)) face ,default-face))
             (beg (match-beginning 2))
             (end (match-end 2))
             (faces org-modern-tag-faces)
             colon-beg colon-end)
        (goto-char beg)
        (while (search-forward ":" end t)
          (let ((cbeg (match-beginning 0))
                (cend (if (eq (char-after) ?:)
                          (progn (forward-char 1) (point))
                        (point))))
            (when colon-beg
              (put-text-property colon-end (1+ colon-end) 'display
                                 (my/org-modern--lead-space (char-after colon-end)))
              (put-text-property (1- cbeg) cbeg 'display
                                 (my/org-modern--trail-space (char-before cbeg)))
              (put-text-property
               colon-end cbeg 'face
               (if-let* ((_ faces)
                         (f (or (cdr (assoc (buffer-substring-no-properties colon-end cbeg) faces))
                                (cdr (assq t faces)))))
                   `(,f org-modern-tag)
                 'org-modern-tag)))
            (add-text-properties cbeg cend colon-props)
            (setq colon-beg cbeg colon-end cend))))))

  (defun my/org-modern--todo-fast ()
    "Allocation-free replacement for `org-modern--todo'."
    (let ((todo (match-string-no-properties 1))
          (beg (match-beginning 1))
          (end (match-end 1)))
      (put-text-property beg (1+ beg) 'display
                         (my/org-modern--lead-space (char-after beg)))
      (put-text-property (1- end) end 'display
                         (my/org-modern--trail-space (char-before end)))
      (put-text-property
       beg end 'face
       (if-let* ((face (or (cdr (assoc todo org-modern-todo-faces))
                           (cdr (assq t org-modern-todo-faces)))))
           `(,face org-modern-label)
         (if (string-match-p org-not-done-regexp todo)
             'org-modern-todo 'org-modern-done)))))

  (defun my/org-modern--timestamp-fast (orig)
    "Skip redundant `remove-list-of-text-properties' when no display prop is set."
    (let ((beg (1- (match-beginning 1)))
          (end (match-end 0)))
      (if (text-property-not-all beg end 'display nil)
          (funcall orig)
        (let* ((tbeg (match-beginning 2))
               (tend (match-end 2))
               (active (eq (char-after beg) ?<))
               (date-face (if active 'org-modern-date-active 'org-modern-date-inactive))
               (time-face (if active 'org-modern-time-active 'org-modern-time-inactive)))
          (if (consp org-modern-timestamp)
              (funcall orig)
            (put-text-property beg (1+ beg) 'display " ")
            (put-text-property (1- end) end 'display " ")
            (put-text-property beg (if (eq tbeg tend) end tbeg) 'face date-face)
            (unless (eq tbeg tend)
              (put-text-property (1- tbeg) tbeg 'display
                                 (my/org-modern--trail-space (char-before tbeg)))
              (put-text-property tbeg end 'face time-face)))))))

  (advice-add 'org-modern--tag :override #'my/org-modern--tag-fast)
  (advice-add 'org-modern--todo :override #'my/org-modern--todo-fast)
  (advice-add 'org-modern--timestamp :around #'my/org-modern--timestamp-fast)

  ;; Ensure toggling org-modern-mode does not restore the 15 regexes replaced by Rust.
  (add-hook 'org-modern-mode-hook
            (lambda ()
              (when (fboundp 'my/org-rust-install-font-lock)
                (my/org-rust-install-font-lock))))
  )

(setq global-org-modern-mode t)

(defun my/load-edit-module (feature)
  "Prefer native code matching the current source and Emacs ABI."
  (let* ((source (locate-library (concat (symbol-name feature) ".el")))
         (native (and source (fboundp 'comp-el-to-eln-filename)
                      (comp-el-to-eln-filename source))))
    (unless (and native (file-readable-p native)
                 (condition-case nil (load native nil t t)
                   (error nil)))
      (load source nil t t))))

(my/load-edit-module 'my-org-rails)

(defun my/org-plus-tree-setup ()
  (add-hook 'before-change-functions #'my/org-plus-before-edit nil t)
  (add-hook 'after-change-functions #'my/org-plus-track-edit nil t)
  (font-lock-add-keywords
   nil (if (bound-and-true-p my/org-parser-native-loaded)
           '((my/org-plus-tree-rails))
         '(("^[ \t]*\\(\\+\\)[ \t]" 1 (my/org-plus-tree-bullet))
           (my/org-plus-tree-rails)))
   'append)
  (setq-local font-lock-extra-managed-props
              (append '(display invisible mouse-face keymap) font-lock-extra-managed-props))
  (my/org-rust-install-font-lock)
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
  ;; org-roam-setup / org-roam-db-autosync-enable 都已 obsolete，
  ;; 现在的写法是直接开这个 minor mode。
  (org-roam-db-autosync-mode +1)
  (setq org-id-method 'ts)
  )

(use-package org-roam-ui
  :defer t)

;; cdlatex 要靠 AUCTeX 里的 texmathp.el 才能工作。`org-cdlatex-mode' 打开后第一件事
;; 就是 (org-require-package 'texmathp "Auctex")（见 straight/repos/org/lisp/org.el:16335），
;; 而它是在 org-mode-hook 里被调用的 —— 没装 AUCTeX 时每个 Org buffer 打开都会抛
;; user-error "failed to load required package \"Auctex\""，把 org-mode 的初始化打断。
;; 所以先探测 texmathp 是否存在，装不到就整个跳过这个 minor mode。
(use-package cdlatex
  :if (locate-library "texmathp")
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

(defcustom my/org-tagged-excerpts-file
  "~/Documents/My_files/notes/tagged-excerpts.org"
  "Org file that collects selected text under tag headings."
  :type 'file
  :group 'org)

(defun my/org-set-tagged-excerpts-file (file)
  "Set FILE as the destination for tagged excerpts and save the setting."
  (interactive
   (let ((current (expand-file-name my/org-tagged-excerpts-file)))
     (list (read-file-name "摘录保存到: " (file-name-directory current)
                           current nil (file-name-nondirectory current)))))
  (let ((path (expand-file-name file)))
    (when (or (directory-name-p path) (file-directory-p path))
      (user-error "请选择文件路径"))
    (customize-save-variable 'my/org-tagged-excerpts-file (abbreviate-file-name path))
    (message "摘录保存到 %s" path)))

(my/load-edit-module 'my-org-excerpts)

(defun my/org-setup-tagged-markers ()
  (add-hook 'before-change-functions #'my/org-check-deletion t t)
  (add-hook 'after-change-functions #'my/org-schedule-tagged-refresh t t)
  (add-hook 'post-self-insert-hook #'my/org-insert-tagged-end nil t)
  (my/org-refresh-tagged-markers))

(add-hook 'org-mode-hook #'my/org-setup-tagged-markers)

(defun my/org-refresh-tagged-markers-after-indent (buffer)
  (with-current-buffer buffer
    (my/org-refresh-tagged-markers)))

(with-eval-after-load 'org-indent
  (add-hook 'org-indent-post-buffer-init-functions
            #'my/org-refresh-tagged-markers-after-indent)
  (add-hook 'org-indent-mode-hook #'my/org-refresh-tagged-markers))

(defun my/org-tag-region (beg end tag)
  "Wrap the text between BEG and END in TAG and end markers."
  (interactive
   (progn
     (unless (use-region-p)
       (user-error "Select text to tag first"))
     (list (region-beginning) (region-end) (read-string "Tag: "))))
  (setq tag (string-trim tag))
  (when (or (string-empty-p tag) (equal tag "end")
            (string-match-p "[<>\r\n]" tag))
    (user-error "Enter a non-empty tag other than end, without angle brackets or newlines"))
  (save-excursion
    (goto-char end)
    (insert " <<end>>")
    (goto-char beg)
    (insert "<<" tag ">> ")))

(defun my/org-save-tagged-excerpt (tag number excerpt file &optional defer-save)
  "Save EXCERPT as NUMBER under TAG in FILE. Allocate NUMBER if nil.
With DEFER-SAVE, the caller saves the archive after all updates."
  (require 'org)
  (let ((heading (concat "^\\* " (regexp-quote tag) "[ \t]*$"))
        (block (concat "#+begin_example\n"
                       (org-escape-code-in-string excerpt)
                       "\n#+end_example\n")))
    (make-directory (file-name-directory file) t)
    (with-current-buffer (find-file-noselect file)
      (save-excursion
        (save-restriction
          (widen)
          (let ((case-fold-search nil)
                start)
            (goto-char (point-min))
            (if (re-search-forward heading nil t)
                (progn
                  (setq start (point))
                  (org-end-of-subtree t t))
              (goto-char (point-max))
              (unless (bolp) (insert "\n"))
              (unless (bobp) (insert "\n"))
              (insert "* " tag "\n")
              (setq start (point)))
            (let ((end (copy-marker (point)))
                  (highest 0)
                  entry)
              (goto-char start)
              (while (re-search-forward "^\\*\\* \\([1-9][0-9]*\\)[ \t]*$" end t)
                (let ((id (string-to-number (match-string 1))))
                  (setq highest (max highest id))
                  (when (eql number id)
                    (setq entry (line-beginning-position 2)))))
              (unless number
                (setq number (1+ highest))
                (goto-char start)
                (let ((body-end (if (re-search-forward "^\\*+ " end t)
                                    (line-beginning-position)
                                  end)))
                  (goto-char start)
                  (when (search-forward (concat "\n" block) body-end t)
                    (replace-match "" t t))))
              (if entry
                  (progn
                    (goto-char entry)
                    (when (looking-at "#\\+begin_example\n")
                      (let ((body-start (point)))
                        (when (re-search-forward "^#\\+end_example\n" end t)
                          (unless (equal block (buffer-substring-no-properties
                                                body-start (point)))
                            (delete-region body-start (point))
                            (insert block))
                          (setq block nil)))))
                (goto-char end)
                (unless (bolp) (insert "\n"))
                (insert "\n** " (number-to-string number) "\n"))
              (when block (insert block))
              (when (and (not defer-save) (buffer-modified-p)) (save-buffer)))))))
    number))

(defconst my/org-tagged-number-regexp "^\\(.+\\) \\([1-9][0-9]*\\)$"
  "Match a tag label with an assigned excerpt number.")

(defvar-local my/org-removed-tagged-excerpts nil
  "Numbered excerpts to remove after the current buffer is saved.")

(defun my/org-tagged-excerpt-ids ()
  "Return the tag and number pairs of complete excerpts in this buffer."
  (save-excursion
    (save-restriction
      (widen)
      (goto-char (point-min))
      (let ((case-fold-search nil)
            ids)
        (while (my/org-search-tagged-excerpt)
          (let ((label (string-trim (match-string-no-properties 1))))
            (when (string-match my/org-tagged-number-regexp label)
              (push (cons (match-string 1 label) (match-string 2 label)) ids))))
        ids))))

(defvar-local my/org-saved-excerpt-state nil
  "File name, visited modification time and excerpt IDs after a successful save.")

(defun my/org-remember-saved-excerpts ()
  (setq my/org-saved-excerpt-state
        (when (and buffer-file-name (not (buffer-modified-p))
                   (visited-file-modtime))
          (list buffer-file-name (visited-file-modtime)
                (my/org-tagged-excerpt-ids)))))

(defun my/org-save-tagged-excerpts-before-save ()
  "Update excerpts and detect removals from the last saved source."
  (setq my/org-removed-tagged-excerpts nil)
  (let ((source buffer-file-name)
        (archive (expand-file-name my/org-tagged-excerpts-file)))
    (when (and source (not (file-equal-p source archive)))
      (let ((previous
             (when (verify-visited-file-modtime (current-buffer))
               (cond
                ((and (equal source (car my/org-saved-excerpt-state))
                      (equal (visited-file-modtime) (cadr my/org-saved-excerpt-state)))
                 (nth 2 my/org-saved-excerpt-state))
                ((file-readable-p source)
                 (with-temp-buffer
                   (insert-file-contents source)
                   (my/org-tagged-excerpt-ids)))))))
        (my/org-collect-tagged-excerpts)
        (when previous
          (let ((current (make-hash-table :test #'equal)))
            (dolist (id (my/org-tagged-excerpt-ids))
              (puthash id t current))
            (setq my/org-removed-tagged-excerpts
                  (seq-remove (lambda (id) (gethash id current)) previous))))))))

(defun my/org-delete-removed-tagged-excerpts ()
  "Remove archive entries whose source markers were deleted."
  (when my/org-removed-tagged-excerpts
    (let ((ids my/org-removed-tagged-excerpts)
          (file (expand-file-name my/org-tagged-excerpts-file))
          (case-fold-search nil))
      (when (file-exists-p file)
        (with-current-buffer (find-file-noselect file)
          (save-excursion
            (save-restriction
              (widen)
              (let (changed)
                (dolist (id ids)
                  (goto-char (point-min))
                  (when (re-search-forward
                         (concat "^\\* " (regexp-quote (car id)) "[ \t]*$") nil t)
                    (let ((end (save-excursion (org-end-of-subtree t t) (point))))
                      (when (re-search-forward
                             (concat "^\\*\\* " (cdr id) "[ \t]*$") end t)
                        (let ((start (line-beginning-position)))
                          (org-end-of-subtree t t)
                          (delete-region start (point))
                          (setq changed t))))))
                (when changed (save-buffer)))))))
      (setq my/org-removed-tagged-excerpts nil))))

(defun my/org-collect-tagged-excerpts ()
  "Number and save excerpts between <<tag 1>> and <<end>>."
  (interactive)
  (let ((file (expand-file-name my/org-tagged-excerpts-file))
        (case-fold-search nil)
        updated)
    (unless (and buffer-file-name (file-equal-p buffer-file-name file))
      (save-excursion
        (save-restriction
          (widen)
          (goto-char (point-min))
          (while (my/org-search-tagged-excerpt)
            (let* ((start (match-beginning 1))
                   (opening-end (match-beginning 2))
                   (closing (match-beginning 3))
                   (finish (copy-marker (match-end 0) t))
                   (label (match-string-no-properties 1))
                   (excerpt (match-string-no-properties 2))
                   (label (string-trim label))
                   (excerpt (string-trim excerpt))
                   (number (when (string-match my/org-tagged-number-regexp label)
                             (string-to-number (match-string 2 label))))
                   (tag (if number (match-string 1 label) label)))
              (unless (or (string-empty-p tag) (string-empty-p excerpt))
                (let ((id (my/org-save-tagged-excerpt tag number excerpt file t)))
                  (setq updated t)
                  (unless number
                    (goto-char closing)
                    (delete-region closing finish)
                    (insert "<<end>>")
                    (goto-char start)
                    (delete-region start (- opening-end 2))
                    (insert tag " " (number-to-string id)))
                  (goto-char finish)))))))
      (when updated
        (with-current-buffer (find-file-noselect file)
          (when (buffer-modified-p) (save-buffer)))))))

(remove-hook 'after-save-hook #'my/org-collect-tagged-excerpts)
(remove-hook 'before-save-hook #'my/org-collect-tagged-excerpts)
(add-hook 'before-save-hook #'my/org-save-tagged-excerpts-before-save)
(add-hook 'after-save-hook #'my/org-delete-removed-tagged-excerpts)
(add-hook 'after-save-hook #'my/org-remember-saved-excerpts)

(message "org-mode-settings.el loaded successfully!")
(provide 'org-mode-settings)
