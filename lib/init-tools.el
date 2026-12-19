;;; init-tools.el --- Terminal, magit  -*- lexical-binding: t; -*-

(use-package vterm
  :commands vterm
  :ensure t
  :config
  ;; Kill a vterm buffer without asking whether to kill its shell.
  ;; `vterm-mode' starts the process before its hook runs.
  (add-hook 'vterm-mode-hook
            (lambda ()
              (when-let* ((proc (get-buffer-process (current-buffer))))
                (set-process-query-on-exit-flag proc nil))))
  ;; Remap C-q, so that C-q C-y sends C-y to the terminal (libvterm).
  (define-key vterm-mode-map (kbd "C-q")
    (lambda ()
      (interactive)
      (vterm-send-string (char-to-string (read-key))))))


;(define-key vterm-mode-map (kbd "C-q") #'vterm-send-next-key)

(bind-key "C-x m" #'magit-status)  ;; Overwrite compose-mail binding

;;; vterm in the current directory (e.g. the directory listed in dired)

(declare-function vterm--internal "vterm")
(declare-function vterm-send-return "vterm")
(declare-function vterm-send-string "vterm")
(defvar dired-mode-map)

(defun my/vterm--buffer-name (dir)
  "Return the name of the dedicated vterm buffer for directory DIR."
  (format "*vterm: %s*" (abbreviate-file-name (file-name-as-directory dir))))

(defun my/vterm--most-recent ()
  "Return the most recently selected live vterm buffer, or nil."
  (seq-find (lambda (b) (eq (buffer-local-value 'major-mode b) 'vterm-mode))
            (buffer-list)))

(defun my/vterm--here (display cd-in-existing)
  "Show a vterm in `default-directory' using DISPLAY to show the buffer.
DISPLAY is a function such as `pop-to-buffer-same-window'.  If
CD-IN-EXISTING is non-nil, send `cd DIR' to the most recent vterm
instead of using a dedicated per-directory buffer."
  (require 'vterm)
  (let* ((dir (expand-file-name default-directory))
         (recent (and cd-in-existing (my/vterm--most-recent))))
    (if recent
        (with-current-buffer recent
          ;; For a remote dir, cd to its local part; this is only
          ;; meaningful if that vterm runs on the same host.
          (vterm-send-string
           (concat "cd " (shell-quote-argument
                          (or (file-remote-p dir 'localname) dir))))
          (vterm-send-return)
          (funcall display recent))
      (let ((name (my/vterm--buffer-name dir)))
        (if (buffer-live-p (get-buffer name))
            (funcall display name)
          (let ((default-directory dir))
            ;; A string argument makes `vterm--internal' create a
            ;; new buffer with that name, inheriting `default-directory'.
            (vterm--internal display name)))))))

(defun my/vterm-here (&optional arg)
  "Open a vterm in the current buffer's `default-directory'.
In dired this is the listed directory.  Use a dedicated buffer
named \"*vterm: DIR*\", reusing it if it exists.  With prefix ARG,
instead send `cd DIR' to the most recently used vterm buffer."
  (interactive "P")
  (my/vterm--here #'pop-to-buffer-same-window arg))

(defun my/vterm-here-other-window (&optional arg)
  "Like `my/vterm-here', but show the vterm in another window."
  (interactive "P")
  (my/vterm--here #'pop-to-buffer arg))

(bind-key "C-c v" #'my/vterm-here)
(bind-key "C-c V" #'my/vterm-here-other-window)
(with-eval-after-load 'dired
  (bind-key "`" #'my/vterm-here dired-mode-map))
