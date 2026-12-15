;;; init-dirs.el --- Where packages, state and caches live  -*- lexical-binding: t; -*-

;; user-emacs-directory (this repo) holds only the configuration.
;; Installed packages, state and caches go to the XDG base directories,
;; on Linux and macOS alike: $XDG_DATA_HOME, $XDG_STATE_HOME and
;; $XDG_CACHE_HOME if set to absolute paths, else ~/.local/share,
;; ~/.local/state and ~/.cache.
;;
;;   my/data-dir   packages (elpa/, elpa/gnupg/), tree-sitter grammars,
;;                 package-quickstart.el
;;   my/state-dir  no-littering's var/: history, recentf, backups,
;;                 auto-saves, custom.el, startup traces, ...
;;   my/cache-dir  native-comp .eln files
;;
;; no-littering's etc/ stays in user-emacs-directory (git-ignored).
;; scripts/migrate-to-xdg.sh moves the data of the old layout (elpa/,
;; var/, eln-cache/ in user-emacs-directory) to these directories.
;;
;; Loaded by early-init.el, before packages are activated, and by
;; my_compile.el, which runs in batch mode without early-init.el.
;; To try a branch with its own copies of packages and state, set the
;; XDG_* variables, e.g.
;;   XDG_DATA_HOME=/tmp/t/data XDG_STATE_HOME=/tmp/t/state \
;;   XDG_CACHE_HOME=/tmp/t/cache emacs --init-directory ~/emacs-init-xdg

(require 'xdg)

(defconst my/data-dir  (expand-file-name "emacs/" (xdg-data-home)))
(defconst my/state-dir (expand-file-name "emacs/" (xdg-state-home)))
(defconst my/cache-dir (expand-file-name "emacs/" (xdg-cache-home)))

;; State includes backups of files from all of $HOME, so keep it private.
(unless (file-directory-p my/state-dir)
  (make-directory my/state-dir t)
  (set-file-modes my/state-dir #o700))

;;;* Packages
;; package.el is not loaded yet; its defaults for these are computed from
;; user-emacs-directory.
(defvar package-gnupghome-dir)
(setq package-user-dir (expand-file-name "elpa" my/data-dir)
      package-gnupghome-dir (expand-file-name "gnupg" package-user-dir))

;; no-littering also sets package-quickstart-file (to its var/), so
;; init-packages.el sets it again from this after loading no-littering.
(defconst my/package-quickstart-file
  (expand-file-name "package-quickstart.el" my/data-dir))

;;;* Tree-sitter grammars
;; Searched before user-emacs-directory/tree-sitter. no-littering adds
;; its var/treesit/ too, when treesit.el loads.
(defconst my/treesit-dir (expand-file-name "tree-sitter" my/data-dir))
(defvar treesit-extra-load-path)
(setq treesit-extra-load-path (list my/treesit-dir))
;; Default directory offered by M-x treesit-install-language-grammar, and
;; used when it is called with OUT-DIR nil (otherwise
;; user-emacs-directory/tree-sitter).
(defvar treesit--install-language-grammar-out-dir-history)
(setq treesit--install-language-grammar-out-dir-history (list my/treesit-dir))

;;;* State
;; no-littering reads this when it is loaded (init-packages.el).
(defvar no-littering-var-directory)
(setq no-littering-var-directory my/state-dir)
;; no-littering sets these to the same files. Setting them here too keeps
;; runs where no-littering is not loaded (not yet installed, or failed)
;; from writing to user-emacs-directory.
(defvar savehist-file)
(defvar recentf-save-file)
(defvar save-place-file)
(setq auto-save-list-file-prefix
      (expand-file-name "auto-save/sessions/" my/state-dir)
      savehist-file (expand-file-name "savehist.el" my/state-dir)
      recentf-save-file (expand-file-name "recentf-save.el" my/state-dir)
      save-place-file (expand-file-name "save-place.el" my/state-dir))

;;;* Native compilation
;; .eln files are written here (they are not loaded: early-init.el sets
;; load-no-native). Must run before any package is loaded.
(when (and (fboundp 'startup-redirect-eln-cache)
           (fboundp 'native-comp-available-p)
           (native-comp-available-p))
  (startup-redirect-eln-cache (expand-file-name "eln-cache/" my/cache-dir)))

(provide 'init-dirs)
;;; init-dirs.el ends here
