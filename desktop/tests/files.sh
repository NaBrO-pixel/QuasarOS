#!/bin/sh
# quasaros-files tests: files.sh FILES WORKDIR.
#
# The command-line modes do what the window's actions do, with the same
# code (desktop/files/system.nc), so these tests cover reading folders,
# opening entries, copying, moving, the trash, new folders and renaming.
# The programs Files starts (foot, quasar, a file's default application)
# are stand-ins on PATH that record their arguments. The window itself is
# tested in the image (tests/image/guest-checks.sh). Negative cases: usage
# errors, missing and wrong paths, taken names, bad names, a folder pasted
# into itself, a failing cp, no default application, Quasar or foot not
# installed, broken links and special files, no display.
set -u
F=$1
W=$2
pass=0
fail=0
case $F in /*) ;; *) F=$(pwd)/$F ;; esac
rm -rf "$W"
mkdir -p "$W/bin" "$W/nobin" "$W/home" "$W/data/applications" "$W/config"
cd "$W" || exit 1
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

# stand DIR PROGRAM: a stand-in in DIR that records "PROGRAM ARGS" and
# its working directory in calls.
stand() {
    {
        echo '#!/bin/sh'
        echo "echo \"$2 \$* [in \$(pwd)]\" >> \"$W/calls\""
    } > "$1/$2"
    chmod +x "$1/$2"
}
stand "$W/bin" foot
stand "$W/bin" quasar
stand "$W/bin" viewer

# A default application for plain text, chosen as desktop sessions choose
# it: a desktop entry and mimeapps.list in the user's directories.
cat > "$W/data/applications/test-viewer.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Test Viewer
Exec=viewer %f
MimeType=text/plain;
EOF
printf '[Default Applications]\ntext/plain=test-viewer.desktop\n' > "$W/config/mimeapps.list"

# The system's shared-mime-info gives the types (".txt" is text/plain).
SYSDATA=${XDG_DATA_DIRS:-/usr/local/share:/usr/share}

# t ARGS...: Files with its own HOME, data and configuration directories,
# no display, and $BIN (default: the stand-ins) first on PATH.
t() {
    env -i PATH="${BIN:-$W/bin}:/usr/bin:/bin" HOME="$W/home" TZ=UTC LC_ALL=C.UTF-8 \
        XDG_DATA_HOME="$W/data" XDG_CONFIG_HOME="$W/config" XDG_DATA_DIRS="$SYSDATA" "$F" "$@"
}
# expect NAME STATUS STREAM PATTERN -- ARGS... (an empty PATTERN checks the status only)
expect() {
    name=$1 want=$2 stream=$3 pattern=$4
    shift 5
    : > "$W/calls"
    t "$@" >"$W/out" 2>"$W/err"
    got=$?
    if [ "$got" -eq "$want" ] && { [ -z "$pattern" ] || grep -qF -- "$pattern" "$W/$stream"; }; then ok; else
        bad "$name (status $got, want $want; want '$pattern' on std$stream)"
        sed 's/^/  out: /' "$W/out" | head -8
        sed 's/^/  err: /' "$W/err" | head -5
    fi
}
# fails NAME ARGS...: Files exits with a status other than 0.
fails() {
    name=$1
    shift
    : > "$W/calls"
    t "$@" >"$W/out" 2>"$W/err"
    got=$?
    if [ "$got" -ne 0 ]; then ok; else bad "$name (status 0, want a failure)"; fi
}
has() { # NAME FILE PATTERN
    if grep -qF -- "$3" "$2"; then ok; else bad "$1: no '$3' in $2"; sed 's/^/  /' "$2" | head -8; fi
}
hasnt() { # NAME FILE PATTERN
    if grep -qF -- "$3" "$2"; then bad "$1: '$3' in $2"; else ok; fi
}
is() { # NAME TEST...
    n=$1; shift
    if "$@"; then ok; else bad "$n"; fi
}

# ---- usage ----------------------------------------------------------------------------

expect "help" 0 out "usage: quasaros-files [FOLDER]" -- --help
expect "-h" 0 out "--list FOLDER" -- -h
expect "unknown option" 2 err "unknown option '--bogus'" -- --bogus
expect "two modes" 2 err "--list and --trash exclude each other" -- --list --trash x
expect "--all alone" 2 err "--all goes with --list" -- --all
expect "list without folder" 2 err "--list needs one FOLDER" -- --list
expect "list two folders" 2 err "--list needs one FOLDER" -- --list a b
expect "open without path" 2 err "--open needs one PATH" -- --open
expect "copy one argument" 2 err "--copy needs SOURCE... FOLDER" -- --copy a
expect "move one argument" 2 err "--move needs SOURCE... FOLDER" -- --move a
expect "trash nothing" 2 err "--trash needs PATH..." -- --trash
expect "rename one argument" 2 err "--rename needs PATH NAME" -- --rename a
expect "new folder three" 2 err "--new-folder needs FOLDER NAME" -- --new-folder a b c
expect "two folders" 2 err "one FOLDER at most" -- a b

# ---- --list ---------------------------------------------------------------------------

D=$W/home/Downloads
mkdir -p "$D/sub" "$D/Hello.app/Contents" "$D/Empty.app" "$D/.hidden-dir"
touch "$D/Hello.app/Contents/Info.plist" "$D/.dotfile"
: > "$D/zero"
printf x > "$D/one"
head -c 1500 /dev/zero > "$D/notes.txt"
ln -s sub "$D/sublink"
ln -s missing "$D/broken"
mkfifo "$D/pipe"
for f in sub Hello.app Empty.app zero one notes.txt pipe .dotfile .hidden-dir; do
    touch -d "2026-01-02 03:04:05 UTC" "$D/$f"
done
touch -h -d "2026-01-02 03:04:05 UTC" "$D/sublink" "$D/broken"

expect "list" 0 out "" -- --list "$D"
cut -f1-4 out > cols
printf '%s\n' \
    "folder	Empty.app		2026-01-02 03:04" \
    "folder	sub		2026-01-02 03:04" \
    "folder	sublink		2026-01-02 03:04" \
    "broken-link	broken		2026-01-02 03:04" \
    "application	Hello.app		2026-01-02 03:04" \
    "file	notes.txt	1.5 kB	2026-01-02 03:04" \
    "file	one	1 byte	2026-01-02 03:04" \
    "other	pipe		2026-01-02 03:04" \
    "file	zero	0 bytes	2026-01-02 03:04" > want
if cmp -s cols want; then ok; else bad "list: kinds, order, sizes and times"; diff want cols | head -20; fi
has "folder described" out "	sub		2026-01-02 03:04	Folder"
has "link marked" out "	sublink		2026-01-02 03:04	Folder (link)"
has "bundle without Info.plist is a folder" out "	Empty.app		2026-01-02 03:04	Folder"
has "application described" out "	Hello.app		2026-01-02 03:04	macOS application"
has "broken link described" out "	broken		2026-01-02 03:04	Broken link"
has "special file described" out "	pipe		2026-01-02 03:04	Special file"
has "type from shared-mime-info" out "	notes.txt	1.5 kB	2026-01-02 03:04	Plain text document"
hasnt "hidden left out" out ".dotfile"
expect "list --all" 0 out ".dotfile" -- --list --all "$D"
has "hidden folder first among folders" out "folder	.hidden-dir"
expect "list relative" 0 out "notes.txt" -- --list home/Downloads
expect "list ~" 0 out "folder	Downloads" -- --list "~"
expect "list missing" 1 err "quasaros-files: /nonexistent: No such file or directory" -- --list /nonexistent
expect "list a file" 1 err "Not a directory" -- --list "$D/one"
mkdir -p "$W/emptydir"
expect "list empty" 0 out "" -- --list "$W/emptydir"
is "list empty prints nothing" test ! -s out

# ---- --open ---------------------------------------------------------------------------

expect "open text" 0 out "Opened notes.txt with Test Viewer." -- --open "$D/notes.txt"
sleep 1
has "viewer started with the path" calls "viewer $D/notes.txt"
expect "open without default" 1 err "No application is set to open files of type" -- --open "$D/zero"
expect "open application" 0 out "Started Hello with Quasar." -- --open "$D/Hello.app"
sleep 1
has "application runs in foot with quasar" calls \
    "foot --title Hello --app-id quasar.app-Hello --hold quasar run $D/Hello.app [in $D]"
has "Quasar was asked for the bundle's identifier" calls "quasar list --tsv"
# When Quasar lists the bundle, its identifier gives the app ID.
mv "$W/bin/quasar" "$W/quasar-recorder"
T=$(printf '\t')
cat > "$W/bin/quasar" <<EOF
#!/bin/sh
"$W/quasar-recorder" "\$@"
[ "\$*" = "list --tsv" ] && echo "Hello${T}org.example.hello${T}1.0${T}x86_64${T}$D/Hello.app${T}$D/Hello.app/Contents/MacOS/hello"
exit 0
EOF
chmod +x "$W/bin/quasar"
expect "open a listed application" 0 out "Started Hello with Quasar." -- --open "$D/Hello.app"
sleep 1
has "a listed application runs under its identifier's app ID" calls \
    "foot --title Hello --app-id quasar.org.example.hello --hold quasar run $D/Hello.app [in $D]"
mv "$W/quasar-recorder" "$W/bin/quasar"
cd "$D" && { expect "open relative" 0 out "Started Hello with Quasar." -- --open Hello.app; cd "$W"; }
stand "$W/nobin" foot
BIN=$W/nobin expect "open without quasar" 1 err "Quasar is not installed (package quasar-emulator)." -- --open "$D/Hello.app"
rm "$W/nobin/foot"
stand "$W/nobin" quasar
# PATH keeps /usr/bin and /bin for cp and mv, so this case needs a system
# without foot there (the build chroot; not a machine with the session).
if [ -x /usr/bin/foot ] || [ -x /bin/foot ]; then
    echo "skipped: open without foot (foot is installed in /usr/bin)"
else
    BIN=$W/nobin expect "open without foot" 1 err "The terminal, foot, is not installed." -- --open "$D/Hello.app"
fi
rm "$W/nobin/quasar"
expect "open broken link" 1 err "No such file or directory" -- --open "$D/broken"
expect "open special file" 1 err "not a file, folder or application" -- --open "$D/pipe"
expect "open missing" 1 err "No such file or directory" -- --open "$D/nothing"
# a folder opens the window, which needs a display
fails "open folder without display" --open "$D/sub"
fails "open bundle without Info.plist (a folder)" --open "$D/Empty.app"
hasnt "no Quasar for a plain folder" calls "quasar"

# ---- --copy and --move ------------------------------------------------------------------

P=$W/home/paste
mkdir -p "$P/dest" "$P/tree/inner"
printf a > "$P/a.txt"
printf deep > "$P/tree/inner/deep"
ln -s a.txt "$P/alink"
expect "copy" 0 out "" -- --copy "$P/a.txt" "$P/tree" "$P/dest"
is "file copied" test -f "$P/dest/a.txt"
is "source kept" test -f "$P/a.txt"
has "folder copied with its contents" "$P/dest/tree/inner/deep" "deep"
expect "copy into the same folder" 0 out "" -- --copy "$P/a.txt" "$P"
is "copy name" test -f "$P/a (copy).txt"
expect "copy again" 0 out "" -- --copy "$P/a.txt" "$P"
is "second copy name" test -f "$P/a (copy 2).txt"
expect "copy folder into its folder" 0 out "" -- --copy "$P/tree" "$P"
is "folder copy name keeps the whole name" test -d "$P/tree (copy)"
expect "copy a link" 0 out "" -- --copy "$P/alink" "$P/dest"
is "link copied as a link" test -L "$P/dest/alink"
expect "copy taken name" 0 out "" -- --copy "$P/a.txt" "$P/dest"
is "nothing overwritten" test -f "$P/dest/a (copy).txt"
expect "copy into itself" 1 err "A folder cannot be copied into itself." -- --copy "$P/tree" "$P/tree/inner"
expect "move into itself" 1 err "A folder cannot be moved into itself." -- --move "$P/tree" "$P/tree"
expect "copy to a file" 1 err "not a folder" -- --copy "$P/a.txt" "$P/a (copy).txt"
expect "copy to nowhere" 1 err "No such file or directory" -- --copy "$P/a.txt" "$P/none"
expect "copy missing source" 1 err "no such file or folder" -- --copy "$P/none" "$P/dest"
is "nothing copied when a source is missing" test ! -e "$P/dest/none"
expect "move" 0 out "" -- --move "$P/a (copy 2).txt" "$P/dest"
is "moved" test -f "$P/dest/a (copy 2).txt"
is "move removes the source" test ! -e "$P/a (copy 2).txt"
expect "move within the folder does nothing" 0 out "" -- --move "$P/a.txt" "$P"
is "still there" test -f "$P/a.txt"
mkdir -p "$W/failbin"
printf '#!/bin/sh\necho "cp: cannot create regular file: Disk full" >&2\nexit 1\n' > "$W/failbin/cp"
chmod +x "$W/failbin/cp"
BIN=$W/failbin expect "failing cp" 1 err "cp failed: cp: cannot create regular file: Disk full" -- --copy "$P/a.txt" "$P/dest"

# ---- --trash ------------------------------------------------------------------------------

printf t > "$P/old.txt"
expect "trash" 0 out "" -- --trash "$P/old.txt"
is "gone from the folder" test ! -e "$P/old.txt"
is "in the trash" test -f "$W/data/Trash/files/old.txt"
has "trash info names it" "$W/data/Trash/info/old.txt.trashinfo" "Path=$P/old.txt"
expect "trash missing" 1 err "no such file or folder" -- --trash "$P/old.txt"
expect "trash folder" 0 out "" -- --trash "$P/tree (copy)"
is "folder in the trash" test -d "$W/data/Trash/files/tree (copy)"

# ---- --new-folder and --rename ---------------------------------------------------------------

expect "new folder" 0 out "" -- --new-folder "$P" "Projects"
is "made" test -d "$P/Projects"
expect "new folder taken" 1 err "There is already an item named \"Projects\"." -- --new-folder "$P" Projects
expect "new folder slash" 1 err "A name cannot contain \"/\"." -- --new-folder "$P" a/b
expect "new folder empty" 1 err "A name cannot be empty." -- --new-folder "$P" ""
expect "new folder dot dot" 1 err "cannot be used as names" -- --new-folder "$P" ..
expect "new folder in nowhere" 1 err "No such file or directory" -- --new-folder "$P/none" x
expect "rename" 0 out "" -- --rename "$P/a.txt" "b.txt"
is "renamed" test -f "$P/b.txt" -a ! -e "$P/a.txt"
expect "rename to the same name" 0 out "" -- --rename "$P/b.txt" "b.txt"
expect "rename onto another" 1 err "There is already an item named \"Projects\"." -- --rename "$P/b.txt" Projects
is "nothing replaced" test -f "$P/b.txt" -a -d "$P/Projects"
expect "rename bad name" 1 err "A name cannot contain \"/\"." -- --rename "$P/b.txt" "x/y"
expect "rename missing" 1 err "No such file or directory" -- --rename "$P/none" z

# ---- the window needs a display ------------------------------------------------------------

fails "the window without a display"
fails "a folder's window without a display" "$P"

echo "files tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
