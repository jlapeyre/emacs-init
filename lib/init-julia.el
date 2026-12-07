;;; init-julia.el --- Julia  -*- lexical-binding: t; -*-
;;;* julia mode
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;; JULIA
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; (autoload 'julia-mode "julia-mode" "Highlighting for Julia files" t)
;; (add-to-list 'auto-mode-alist '("\\.jl$" . julia-mode))
;; (add-to-list 'auto-mode-alist '("\\.sj$" . julia-mode)) ;; Obsolete. was for Symata

(use-package julia-repl
  :defer t
  :commands (julia-repl julia-repl-mode)
  :init (setq vterm-max-scrollback 100000))

(use-package julia-mode
  :defer t
  :ensure t
  :mode ("\\.jl\\'" . julia-mode) ;; associate julia-mode with .jl files
)

;; Language server: JETLS.jl through Emacs's built-in eglot.
;; JETLS needs Julia >= 1.12.2. It is a Julia "app", installed (and updated) with
;;   julia -e 'using Pkg; Pkg.Apps.add(; url="https://github.com/aviatesk/JETLS.jl", rev="release")'
;; The app is tied to the Julia version that installed it: rerun that after
;; changing the default julia. Docs: https://aviatesk.github.io/JETLS.jl/release/
(defvar my/jetls-program (expand-file-name "~/.julia/bin/jetls"))

(with-eval-after-load 'eglot
  (add-to-list 'eglot-server-programs
               `(((julia-mode :language-id "julia")
                  (julia-ts-mode :language-id "julia"))
                 . (,my/jetls-program "serve" "--socket" :autoport))))

(add-hook 'julia-mode-hook
          (lambda ()
            (when (file-executable-p my/jetls-program)
              (eglot-ensure))))
