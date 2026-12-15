#!/usr/bin/env bash
# migrate-to-xdg.sh --- Move packages, state and caches out of the config repo
#
# lib/init-dirs.el keeps installed packages, state and caches outside the
# configuration directory, in the XDG base directories. This script moves
# the data of a machine that still has the old layout (elpa/, var/,
# eln-cache/ and older state files inside the config directory) to where
# init-dirs.el now looks for it. Run it once per machine after pulling the
# commits that added lib/init-dirs.el, and before starting Emacs.
#
# Usage: scripts/migrate-to-xdg.sh [-n] [-d CONFIG_DIR]
#   -n  Dry run: print what would be done and change nothing. Allowed
#       while Emacs is running; a real run refuses to start then.
#   -d  Config directory holding the old data (default: the repository
#       containing this script).
#
# Target directories, computed as lib/init-dirs.el does (Linux and macOS):
#   DATA  = $XDG_DATA_HOME/emacs   (if absolute, else ~/.local/share/emacs)
#   STATE = $XDG_STATE_HOME/emacs  (if absolute, else ~/.local/state/emacs)
#   CACHE = $XDG_CACHE_HOME/emacs  (if absolute, else ~/.cache/emacs)
#
# What goes where (paths on the left are in the config directory):
#   elpa/ (packages, gnupg/, archives/)  -> DATA/elpa/
#   tree-sitter/                         -> DATA/tree-sitter/
#   var/ (no-littering: custom.el, savehist.el, recentf-save.el,
#         backup/, auto-save/, transient/, lsp/, ...)
#                                        -> STATE/ (created with mode 700)
#   var/package-quickstart.el{,c}        deleted; regenerated in DATA/
#   eln-cache/                           deleted; Emacs rebuilds it in CACHE/
#   Files from before no-littering, under their no-littering names:
#     recentf -> STATE/recentf-save.el, history -> STATE/savehist.el,
#     places -> STATE/save-place.el, bookmarks -> STATE/bookmark-default.el,
#     projects -> STATE/project-list.el,
#     ido.last -> STATE/ido-save-directory-list.el,
#     network-security.data -> STATE/nsm-settings.el,
#     org-clock-save.el -> STATE/org/clock-persist.el,
#     tramp -> STATE/tramp/persistency.el, smex-items -> STATE/smex-save.el,
#     ac-comphist.dat -> STATE/ac-comphist.el,
#     .lsp-session-v1 -> STATE/lsp/session.el,
#     transient/history.el -> STATE/transient/history.el,
#     auto-save-list/ -> STATE/auto-save/sessions/, backups/ -> STATE/backup/
#
# Nothing is overwritten. Directories are merged entry by entry. A file
# whose target exists is deleted if the two are identical, merged if it is
# transient/history.el (commands missing from the target are added; needs
# Emacs), and otherwise left where it is and listed at the end. A package
# in elpa/ whose directory already exists in DATA/elpa/ is left too.
# Running the script again, or on a machine already migrated, changes
# nothing.
#
# Afterwards it regenerates DATA/package-quickstart.el with batch Emacs
# ($EMACS, else emacs on PATH, else /Applications/Emacs.app on macOS).
# It never stops or kills any process.

set -u

prog=${0##*/}
usage() {
    sed -n 's/^# \{0,1\}//; /^Usage:/,/^$/p' "$0" | sed '/^$/d'
}
die() { printf '%s: %s\n' "$prog" "$*" >&2; exit 1; }

DRY=0
CONFIG=
while getopts ":nd:h" opt; do
    case $opt in
        n) DRY=1 ;;
        d) CONFIG=$OPTARG ;;
        h) usage; exit 0 ;;
        :) die "option -$OPTARG needs an argument" ;;
        *) usage >&2; exit 2 ;;
    esac
done
shift $((OPTIND - 1))
[ $# -eq 0 ] || { usage >&2; exit 2; }

[ -n "${HOME:-}" ] || die "HOME is not set"

# Physical path of an existing directory.
phys() { (CDPATH='' cd -- "$1" 2>/dev/null && pwd -P); }

if [ -z "$CONFIG" ]; then
    script_dir=$(phys "$(dirname "$0")") || die "cannot locate this script"
    CONFIG=$(phys "$script_dir/..") || die "cannot locate the config dir"
else
    CONFIG=$(phys "$CONFIG") || die "not a directory: $CONFIG"
fi
[ -f "$CONFIG/lib/init-dirs.el" ] ||
    die "$CONFIG/lib/init-dirs.el not found: pull the config first, or use -d"

# As xdg.el's xdg--dir-home: the variable if it is an absolute file name
# ("~" counts, as in Emacs), else the default.
xdg_home() {
    local v
    eval "v=\${$1-}"
    # shellcheck disable=SC2088  # a literal ~ in the value
    case $v in
        /*) ;;
        '~' | '~/'*) v=$HOME${v#\~} ;;
        *) v=$2 ;;
    esac
    while [ "${#v}" -gt 1 ] && [ "${v%/}" != "$v" ]; do v=${v%/}; done
    printf '%s' "$v"
}
DATA=$(xdg_home XDG_DATA_HOME "$HOME/.local/share")/emacs
STATE=$(xdg_home XDG_STATE_HOME "$HOME/.local/state")/emacs
CACHE=$(xdg_home XDG_CACHE_HOME "$HOME/.cache")/emacs

# Display a path: relative to the config dir, or with ~ for $HOME.
# shellcheck disable=SC2088  # ~ is for display
pp() {
    case $1 in
        "$CONFIG"/*) printf '%s' "${1#"$CONFIG"/}" ;;
        "$HOME"/*) printf '~/%s' "${1#"$HOME"/}" ;;
        *) printf '%s' "$1" ;;
    esac
}

# ---------------------------------------------------------------------------
# Running Emacs processes of this user (pid and name), one per line.
emacs_procs() {
    ps -A -o uid= -o pid= -o comm= 2>/dev/null |
        awk -v uid="$(id -u)" '
            $1 == uid {
                name = $3
                for (i = 4; i <= NF; i++) name = name " " $i
                n = split(name, part, "/")
                base = tolower(part[n])
                if (base == "emacs" || base ~ /^emacs-[0-9]/ ||
                    base ~ /^emacs-(nox|gtk|pgtk|lucid|motif|x11|arm64|x86_64)/)
                    print "  pid " $2 ": " name
            }'
}

running=$(emacs_procs)
if [ -n "$running" ]; then
    if [ "$DRY" = 1 ]; then
        printf 'Emacs is running; a real run would refuse to start:\n%s\n\n' \
            "$running"
    else
        printf '%s: Emacs is running. Quit it (all frames and any daemon), then run this again:\n%s\n' \
            "$prog" "$running" >&2
        exit 1
    fi
fi

# ---------------------------------------------------------------------------
# Emacs for batch jobs: the transient history merge and the quickstart file.
find_emacs() {
    local e
    for e in "${EMACS:-}" emacs /Applications/Emacs.app/Contents/MacOS/Emacs; do
        [ -n "$e" ] || continue
        if command -v "$e" >/dev/null 2>&1; then
            command -v "$e"
            return 0
        fi
    done
    return 1
}
EMACS_BIN=$(find_emacs) || EMACS_BIN=
if [ -n "$EMACS_BIN" ]; then
    emacs_major=$("$EMACS_BIN" -Q --batch --eval '(princ emacs-major-version)' \
                      </dev/null 2>/dev/null)
    case $emacs_major in
        '' | *[!0-9]*) EMACS_BIN= ;;
        *) if [ "$emacs_major" -lt 29 ]; then
               printf 'Note: %s is Emacs %s; lib/init-dirs.el needs Emacs 29 or later.\n\n' \
                   "$EMACS_BIN" "$emacs_major"
               EMACS_BIN=
           fi ;;
    esac
fi

# ---------------------------------------------------------------------------
# Actions. In a dry run nothing changes, so planned moves and removals are
# recorded and later checks consult them (vexists, resolve, is_gone).

N_MOVED=0 N_DELETED=0 N_MERGED=0 N_OTHER=0 N_LEFT=0
LEFT_LIST=
PLANNED_MOVES=   # lines "DST<TAB>SRC"
PLANNED_GONE=    # lines "PATH"
TAB=$(printf '\t')
NL='
'
REGEN_QUICKSTART=0

say() {
    if [ "$DRY" = 1 ]; then printf '  would %s\n' "$*"; else printf '  %s\n' "$*"; fi
}

# The real path a planned path stands for in a dry run.
resolve() {
    local p=$1 best='' bestlen=0 dst src line
    if [ "$DRY" = 1 ] && [ -n "$PLANNED_MOVES" ]; then
        while IFS= read -r line; do
            dst=${line%%"$TAB"*} src=${line#*"$TAB"}
            if [ "$p" = "$dst" ] && [ "${#dst}" -gt "$bestlen" ]; then
                best=$src bestlen=${#dst}
            else
                case $p in
                    "$dst"/*) if [ "${#dst}" -gt "$bestlen" ]; then
                                  best=$src/${p#"$dst"/} bestlen=${#dst}
                              fi ;;
                esac
            fi
        done <<EOF
$PLANNED_MOVES
EOF
    fi
    if [ -n "$best" ]; then printf '%s' "$best"; else printf '%s' "$p"; fi
}

is_gone() {
    local p=$1 g
    [ "$DRY" = 1 ] && [ -n "$PLANNED_GONE" ] || return 1
    while IFS= read -r g; do
        case $p in "$g" | "$g"/*) return 0 ;; esac
    done <<EOF
$PLANNED_GONE
EOF
    return 1
}

vexists() {
    local r
    r=$(resolve "$1")
    if [ "$r" = "$1" ] && is_gone "$1"; then return 1; fi
    [ -e "$r" ] || [ -L "$r" ]
}
vdir() { local r; r=$(resolve "$1"); [ -d "$r" ] && [ ! -L "$r" ]; }

plan_gone() { PLANNED_GONE=$PLANNED_GONE${PLANNED_GONE:+$NL}$1; }

do_move() {   # SRC DST
    say "move   $(pp "$1") -> $(pp "$2")"
    N_MOVED=$((N_MOVED + 1))
    if [ "$DRY" = 1 ]; then
        PLANNED_MOVES=$PLANNED_MOVES${PLANNED_MOVES:+$NL}$2$TAB$1
        plan_gone "$1"
        return
    fi
    mkdir -p "$(dirname "$2")" || die "cannot create $(dirname "$2")"
    mv "$1" "$2" || die "cannot move $1 to $2"
}

do_rm() {     # PATH [REASON]
    say "delete $(pp "$1")${2:+ ($2)}"
    N_DELETED=$((N_DELETED + 1))
    if [ "$DRY" = 1 ]; then plan_gone "$1"; return; fi
    rm -rf "$1" || die "cannot delete $1"
}

do_rmdir() {  # DIR, empty once its entries are moved
    N_DELETED=$((N_DELETED + 1))
    if [ "$DRY" = 1 ]; then
        plan_gone "$1"
    elif ! rmdir "$1" 2>/dev/null; then
        N_DELETED=$((N_DELETED - 1))
        left "$1" "not empty"
        return
    fi
    say "remove $(pp "$1")/ (now empty)"
}

left() {      # PATH REASON
    N_LEFT=$((N_LEFT + 1))
    LEFT_LIST="$LEFT_LIST  $(pp "$1")  ($2)$NL"
}

# Merge transient's history file SRC into the existing DST: add the
# commands that DST has no entry for, keep DST's entries.
merge_transient_history() {
    local src=$1 dst=$2 out
    if [ -z "$EMACS_BIN" ]; then
        left "$src" "$(pp "$dst") exists; merging it needs Emacs"
        return
    fi
    say "merge  $(pp "$src") into $(pp "$dst")"
    N_MERGED=$((N_MERGED + 1))
    if [ "$DRY" = 1 ]; then plan_gone "$src"; return; fi
    out=$("$EMACS_BIN" -Q --batch --eval '
(let* ((dst (pop command-line-args-left))
       (src (pop command-line-args-left))
       (read-alist (lambda (file)
                     (with-temp-buffer
                       (insert-file-contents file)
                       (let ((v (read (current-buffer))))
                         (unless (listp v) (error "%s is not a list" file))
                         (dolist (e v)
                           (unless (consp e) (error "%s is not an alist" file)))
                         v))))
       (new (funcall read-alist dst))
       (old (funcall read-alist src))
       (added 0))
  (dolist (e old)
    (unless (assoc (car e) new)
      (setq new (append new (list e)) added (1+ added))))
  (setq new (sort new (lambda (a b) (string< (format "%s" (car a))
                                             (format "%s" (car b))))))
  (with-temp-file dst
    (let ((print-level nil) (print-length nil))
      (pp new (current-buffer))))
  (princ (format "%d" added)))' "$dst" "$src" </dev/null 2>&1)
    case $out in
        *[!0-9]* | '')
            printf '    merge failed: %s\n' "$out"
            N_MERGED=$((N_MERGED - 1))
            left "$src" "merge into $(pp "$dst") failed" ;;
        *)
            printf '    (entries added: %s)\n' "$out"
            rm -f "$src" || die "cannot delete $src" ;;
    esac
}

# Move SRC to DST, or merge it into DST if DST exists. DEPTH limits how
# many directory levels are merged; below that an existing DST is left.
merge() {     # SRC DST DEPTH
    local src=$1 dst=$2 depth=$3 before e
    is_gone "$src" && return
    if ! vexists "$dst"; then
        do_move "$src" "$dst"
        return
    fi
    if [ -d "$src" ] && [ ! -L "$src" ] && vdir "$dst"; then
        if [ "$depth" -le 0 ]; then
            left "$src" "$(pp "$dst") exists"
            return
        fi
        before=$N_LEFT
        for e in "$src"/* "$src"/.[!.]* "$src"/..?*; do
            [ -e "$e" ] || [ -L "$e" ] || continue
            merge "$e" "$dst/${e##*/}" $((depth - 1))
        done
        [ "$N_LEFT" = "$before" ] && do_rmdir "$src"
        return
    fi
    if [ -f "$src" ] && [ ! -L "$src" ] && [ -f "$(resolve "$dst")" ] &&
        cmp -s "$src" "$(resolve "$dst")"; then
        do_rm "$src" "same as $(pp "$dst")"
        return
    fi
    case $dst in
        */transient/history.el)
            if [ -f "$src" ] && [ -f "$(resolve "$dst")" ]; then
                merge_transient_history "$src" "$dst"
                return
            fi ;;
    esac
    left "$src" "$(pp "$dst") exists"
}

# Top-level source: skip if absent, leave if a symlink.
top() {       # SRC DST DEPTH
    [ -e "$1" ] || [ -L "$1" ] || return 0
    if [ -L "$1" ]; then
        left "$1" "a symbolic link; move it by hand"
        return
    fi
    merge "$@"
}

# ---------------------------------------------------------------------------
printf 'Config dir: %s\n' "$CONFIG"
printf 'Data:       %s\nState:      %s\nCache:      %s\n' "$DATA" "$STATE" "$CACHE"
emacs_d=$(phys "$HOME/.emacs.d") || emacs_d=
if [ -n "$emacs_d" ] && [ "$emacs_d" != "$CONFIG" ]; then
    printf 'Note: ~/.emacs.d is %s, not the config dir above.\n' "$emacs_d"
fi
[ "$DRY" = 1 ] && printf 'Dry run: nothing is changed.\n'
echo

for d in "$DATA" "$STATE" "$CACHE"; do
    case $d in "$CONFIG" | "$CONFIG"/*) die "target $d is inside the config dir" ;; esac
done

# State dir, private: it holds backups of files from all of $HOME.
if [ -e "$STATE" ] || [ -L "$STATE" ]; then
    [ -d "$STATE" ] || die "$STATE exists and is not a directory"
    # shellcheck disable=SC2012  # portable way to read the mode
    mode=$(ls -ld "$STATE" | cut -c1-10)
    if [ "$mode" != drwx------ ]; then
        say "chmod  700 $(pp "$STATE") (was ${mode#d})"
        N_OTHER=$((N_OTHER + 1))
        [ "$DRY" = 1 ] || chmod 700 "$STATE" || die "cannot chmod $STATE"
    fi
else
    need_state=0
    for f in var recentf history places bookmarks projects ido.last \
             network-security.data org-clock-save.el tramp smex-items \
             ac-comphist.dat .lsp-session-v1 transient/history.el \
             auto-save-list backups; do
        [ -e "$CONFIG/$f" ] && need_state=1
    done
    if [ "$need_state" = 1 ]; then
        say "create $(pp "$STATE")/ (mode 700)"
        N_OTHER=$((N_OTHER + 1))
        if [ "$DRY" = 1 ]; then
            # Stand-in for the new, empty STATE in later checks.
            empty=$(mktemp -d "${TMPDIR:-/tmp}/migrate-xdg.XXXXXX") ||
                die "mktemp failed"
            trap 'rmdir "$empty" 2>/dev/null' EXIT
            PLANNED_MOVES=$STATE$TAB$empty
        else
            if ! { mkdir -p "$(dirname "$STATE")" && mkdir -m 700 "$STATE"; }; then
                die "cannot create $STATE"
            fi
        fi
    fi
fi

# Quickstart files: regenerated in DATA from the packages there.
for f in var/package-quickstart.el var/package-quickstart.elc \
         package-quickstart.el package-quickstart.elc; do
    if [ -f "$CONFIG/$f" ]; then
        do_rm "$CONFIG/$f" "regenerated in $(pp "$DATA")"
        REGEN_QUICKSTART=1
    fi
done

# no-littering's var/ (includes custom.el).
top "$CONFIG/var" "$STATE" 20

# Packages. Merge only the top level: a package directory present in both
# places is left.
before=$N_MOVED
top "$CONFIG/elpa" "$DATA/elpa" 1
[ "$N_MOVED" != "$before" ] && REGEN_QUICKSTART=1

top "$CONFIG/tree-sitter" "$DATA/tree-sitter" 5

# Native-comp cache: its file names depend on the source paths, which
# have changed.
if [ -e "$CONFIG/eln-cache" ]; then
    do_rm "$CONFIG/eln-cache" "cache, rebuilt in $(pp "$CACHE")"
fi

# State files from before no-littering, under their no-littering names.
while read -r old new; do
    [ -n "$old" ] || continue
    top "$CONFIG/$old" "$STATE/$new" 10
done <<'EOF'
recentf                recentf-save.el
history                savehist.el
places                 save-place.el
bookmarks              bookmark-default.el
projects               project-list.el
ido.last               ido-save-directory-list.el
network-security.data  nsm-settings.el
org-clock-save.el      org/clock-persist.el
tramp                  tramp/persistency.el
smex-items             smex-save.el
ac-comphist.dat        ac-comphist.el
.lsp-session-v1        lsp/session.el
transient/history.el   transient/history.el
auto-save-list         auto-save/sessions
backups                backup
EOF
# transient/levels.el and values.el belong in no-littering's etc/, which
# stays in the config dir; they are listed below if present.
tdir=$CONFIG/transient
transient_rest=
if [ -d "$tdir" ] && [ ! -L "$tdir" ]; then
    for e in "$tdir"/* "$tdir"/.[!.]* "$tdir"/..?*; do
        [ -e "$e" ] || [ -L "$e" ] || continue
        [ "${e##*/}" = history.el ] || transient_rest="$transient_rest ${e##*/}"
    done
    if [ -z "$transient_rest" ] &&
        { [ ! -e "$tdir/history.el" ] || is_gone "$tdir/history.el"; }; then
        do_rmdir "$tdir"
    fi
fi

# Package quickstart file.
QS=$DATA/package-quickstart.el
if vdir "$DATA/elpa" && ! vexists "$QS"; then REGEN_QUICKSTART=1; fi
qs_cmd="emacs --batch --no-site-file -l $(pp "$CONFIG")/lib/init-dirs.el --eval '(progn (require (quote package)) (setq package-quickstart-file my/package-quickstart-file) (package-quickstart-refresh))'"
qs_note=
if [ "$REGEN_QUICKSTART" = 1 ] && vdir "$DATA/elpa"; then
    N_OTHER=$((N_OTHER + 1))
    if [ -z "$EMACS_BIN" ]; then
        say "skip   regenerating $(pp "$QS"): no Emacs 29+ found"
        qs_note="Regenerate the quickstart file: in Emacs, M-x package-quickstart-refresh, then restart Emacs."
    elif [ "$DRY" = 1 ]; then
        say "regenerate $(pp "$QS") with $EMACS_BIN --batch"
    else
        say "regenerate $(pp "$QS") with $EMACS_BIN --batch"
        log=$(mktemp "${TMPDIR:-/tmp}/migrate-xdg-quickstart.XXXXXX") || die "mktemp failed"
        if "$EMACS_BIN" --batch --no-site-file -l "$CONFIG/lib/init-dirs.el" \
               --eval '(progn (require (quote package)) (setq package-quickstart-file my/package-quickstart-file) (package-quickstart-refresh))' \
               </dev/null >"$log" 2>&1 && [ -f "$QS" ]; then
            rm -f "$log"
        else
            printf '    failed; output in %s\n' "$log"
            qs_note="Quickstart file not regenerated (see the log above). Run: $qs_cmd
  or in Emacs M-x package-quickstart-refresh, then restart Emacs."
        fi
    fi
fi

# ---------------------------------------------------------------------------
total=$((N_MOVED + N_DELETED + N_MERGED + N_OTHER))
if [ "$total" = 0 ]; then
    if [ "$N_LEFT" = 0 ]; then
        echo "Nothing to do: no old-layout data in $(pp "$CONFIG")."
    else
        echo "Nothing to change."
    fi
else
    if [ "$DRY" = 1 ]; then w="Would do"; else w="Done"; fi
    printf '\n%s: %d moved, %d deleted, %d merged, %d other.\n' \
        "$w" "$N_MOVED" "$N_DELETED" "$N_MERGED" "$N_OTHER"
fi
if [ "$N_LEFT" != 0 ]; then
    printf '\nLeft in place (nothing was overwritten; compare, then move or delete by hand):\n%s' \
        "$LEFT_LIST"
fi

# Old data this script does not handle.
others=
for f in .cache .python-environments dirvish elpy eshell image-dired request url; do
    [ -e "$CONFIG/$f" ] && others="$others $f"
done
[ -n "$transient_rest" ] && others="$others transient/{${transient_rest# }}"
if [ -n "$others" ]; then
    printf '\nNot handled, still in %s (old data; delete if not wanted):%s\n' \
        "$(pp "$CONFIG")" "$others"
fi

[ -n "$qs_note" ] && printf '\n%s\n' "$qs_note"

# Reminders about compiled package parts.
elpa_real=$(resolve "$DATA/elpa")
notes=
for d in "$elpa_real"/vterm-*; do
    [ -f "$d/build/CMakeCache.txt" ] || continue
    target=$DATA/elpa/${d##*/}
    home=$(sed -n 's/^CMAKE_HOME_DIRECTORY:INTERNAL=//p' "$d/build/CMakeCache.txt")
    if [ "$home" != "$target" ] && [ "$home" != "$(phys "$target")" ]; then
        notes="$notes
- vterm: $(pp "$target")/build/
  was configured in $home.
  vterm-module.so still works. Before rebuilding it (M-x vterm-module-compile)
  delete that dir: rm -rf $(pp "$target")/build"
    fi
done
for d in "$elpa_real"/pdf-tools-*; do
    [ -d "$d" ] || continue
    [ -x "$d/epdfinfo" ] && continue
    notes="$notes
- pdf-tools: epdfinfo is not built in $(pp "$DATA/elpa/${d##*/}"),
  so PDFs open in doc-view-mode. M-x pdf-tools-install builds it; it needs
  autoconf automake gcc libpng-devel make poppler-devel poppler-glib-devel
  zlib-devel pkgconf (Fedora), or brew install pkg-config poppler autoconf
  automake (macOS)."
done
[ -n "$notes" ] && printf '\nReminders:%s\n' "$notes"
exit 0
