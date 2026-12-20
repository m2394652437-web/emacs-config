;;; privacy-example.el --- 个人设置的模板（没有 privacy.el 时使用）  -*- lexical-binding: t; -*-
;;
;; privacy.el 里是真实信息，已被 .gitignore 忽略；init.el 发现 privacy.el 不存在时
;; 加载本文件。下面这些变量是"个人设置"的唯一接口，其它模块只读取它们，别在别处 setq。

;;; Code:

(defvar my-qq-email "xxx@qq.com"
  "QQ 邮箱地址，mu4e 的 context 里用。")

(defvar my-gmail-email "xxx@gmail.com"
  "Gmail 地址，mu4e 的 context 里用。")

(defvar my-name "xxx"
  "署名，用于邮件签名等处。")

(defvar my-font "Fira Code-11"
  "默认等宽字体（含字号）。")

(defvar my-cjk-font "LXGW WenKai Mono"
  "默认中文字体。")

(defvar my-agenda-files nil
  "org-agenda 要扫描的文件列表；nil 表示沿用 org 自己的 org-agenda-files。")

(defvar initial-message "M-x open-init-file RET ;;open init.el
Press <M-f2> to open the configuration content
check hotkey in keybindings.el
"
  "启动时写进 *scratch* buffer 的欢迎语。")

(provide 'privacy-example)
;;; privacy-example.el ends here
