;;; init-completion.el --- Minibuffer completion  -*- lexical-binding: t; -*-

;; Vertical completion list in the minibuffer
(use-package vertico
  :ensure t
  :init (vertico-mode))

;; In file name prompts, DEL right after a "/" deletes the whole last
;; directory; otherwise it deletes one character.
(use-package vertico-directory
  :ensure nil ; ships with vertico
  :after vertico
  :bind (:map vertico-map
              ("DEL" . vertico-directory-delete-char)
              ("M-DEL" . vertico-directory-delete-word))
  ;; Typing ~/ or / after a path clears the old part
  :hook (rfn-eshadow-update-overlay . vertico-directory-tidy))

;; Type several space-separated patterns; each one narrows further
(use-package orderless
  :ensure t
  :custom
  (completion-styles '(orderless basic))
  (completion-category-overrides '((file (styles basic partial-completion)))))

;; Remember minibuffer history across restarts. vertico lists recently
;; used candidates first, so M-x puts your frequent commands at the top.
(use-package savehist
  :init (savehist-mode))

;; Show a one-line description next to each candidate
(use-package marginalia
  :ensure t
  :init (marginalia-mode))

;; consult: search and selection commands whose candidates are shown by
;; vertico. These replace the helm commands used before.
;; C-h b is back to the built-in describe-bindings.

(use-package consult
  :bind (("M-s l" . consult-line) ; lines in this buffer matching input, like occur (M-s o)
         ("C-x b" . consult-buffer)
         ("M-y"   . consult-yank-pop)
         ("M-g g" . consult-goto-line)
         ("M-g i" . consult-imenu)
         ("M-g o" . consult-outline)
         ("M-g m" . consult-mark)
         ("M-s r" . consult-ripgrep)))

;; (use-package consult
;;   :bind (("M-y" . consult-yank-pop)  ; browse the kill ring
;;          ("M-s l" . consult-line))) ; lines in this buffer matching input, like occur (M-s o)
