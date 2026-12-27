#!/bin/sh
# quasaros-launcher tests: launcher.sh LAUNCHER WORKDIR.
#
# The launcher reads desktop entries through GIO, so each run gets its own
# XDG data, configuration and state directories. `quasar` and `foot` are
# stand-ins on PATH: quasar prints $W/list (or fails when $W/quasar-fails
# exists), foot records its arguments. Started entries run $W/bin/rec,
# which records its arguments.
#
# Negative cases: usage errors, an unknown ID, entries GIO must hide
# (NoDisplay, OnlyShowIn another desktop, a missing TryExec), bundles
# Quasar cannot run or no longer lists, a failing or missing quasar, bad
# lines from quasar, a corrupt usage file, an unwritable state directory.
set -u
L=$1
W=$2
pass=0
fail=0
case $L in /*) ;; *) L=$(pwd)/$L ;; esac
rm -rf "$W"
mkdir -p "$W/bin" "$W/nobin" "$W/home" "$W/data/applications" "$W/config" "$W/apps/Hello.app" "$W/apps/Tool.app"
cd "$W" || exit 1
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

cat > "$W/bin/rec" <<EOF
#!/bin/sh
echo "rec \$*" >> "$W/calls"
EOF
cat > "$W/bin/foot" <<EOF
#!/bin/sh
echo "foot \$* [in \$(pwd)]" >> "$W/calls"
EOF
cat > "$W/bin/quasar" <<EOF
#!/bin/sh
[ "\$*" = "list --tsv" ] || { echo "quasar: unexpected arguments: \$*" >&2; exit 2; }
[ -e "$W/quasar-fails" ] && { echo "quasar: error" >&2; exit 3; }
cat "$W/list"
EOF
chmod +x "$W/bin/rec" "$W/bin/foot" "$W/bin/quasar"
TAB=$(printf '\t')
cat > "$W/list" <<EOF
Hello${TAB}org.example.hello${TAB}1.0${TAB}x86_64${TAB}$W/apps/Hello.app${TAB}$W/apps/Hello.app/Contents/MacOS/hello
Tool${TAB}org.example.tool${TAB}${TAB}x86_64${TAB}$W/apps/Tool.app${TAB}$W/apps/Tool.app/Contents/MacOS/tool
Phone${TAB}com.example.phone${TAB}2.1${TAB}arm64 (not supported)${TAB}$W/apps/Phone.app${TAB}
Hello${TAB}org.example.hello${TAB}0.9${TAB}shadowed${TAB}$W/other/Hello.app${TAB}
EOF

D=$W/data/applications
entry() { # FILE NAME EXTRA-LINES
    printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s/bin/rec %s\n%s\n' "$2" "$W" "$1" "$3" > "$D/$1.desktop"
}
entry editor "Text Editor" 'GenericName=Text Editor
Keywords=notepad;writing;'
entry terminal "Terminal" 'GenericName=Terminal Emulator
Keywords=shell;prompt;'
entry quasar-org.example.hello "Hello" "X-Quasar-Bundle=$W/apps/Hello.app"
entry quasar-gone "Gone" "X-Quasar-Bundle=$W/apps/Gone.app"
entry hidden "Hidden" 'NoDisplay=true'
entry gnome-only "Gnome Only" 'OnlyShowIn=GNOME;'
entry not-here "Not Here" 'NotShowIn=QuasarOS;'
entry tryexec "Try Exec" 'TryExec=/nonexistent/program'

# t ARGS...: the launcher with its own directories and $BIN (default: the
# stand-ins) as PATH's first entry.
t() {
    env -i PATH="${BIN:-$W/bin}:/usr/bin:/bin" HOME="$W/home" LC_ALL=C.UTF-8 XDG_CURRENT_DESKTOP=QuasarOS:wlroots \
        XDG_DATA_HOME="$W/home/.local/share" XDG_CONFIG_HOME="$W/config" XDG_CONFIG_DIRS="$W/config" \
        XDG_DATA_DIRS="$W/data" ${STATE:+XDG_STATE_HOME=$STATE} "$L" "$@"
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
same() { # NAME FILE TEXT: FILE holds exactly TEXT
    if [ "$(cat "$2")" = "$3" ]; then ok; else bad "$1"; echo "  got:"; sed 's/^/    /' "$2"; echo "  want:"; echo "$3" | sed 's/^/    /'; fi
}
has() { # NAME FILE PATTERN
    if grep -qF -- "$3" "$2"; then ok; else bad "$1: no '$3' in $2"; sed 's/^/  /' "$2" | head -8; fi
}
hasnt() { # NAME FILE PATTERN
    if grep -qF -- "$3" "$2"; then bad "$1: '$3' in $2"; else ok; fi
}
# called PATTERN: within five seconds, a started program recorded PATTERN.
called() {
    i=0
    while [ $i -lt 50 ]; do
        grep -qF -- "$2" "$W/calls" 2>/dev/null && { ok; return; }
        sleep 0.1
        i=$((i + 1))
    done
    bad "$1: no '$2' in calls"; sed 's/^/  /' "$W/calls" | head -5
}

# ---- usage ----------------------------------------------------------------------------

expect "help" 0 out "Without an option it opens the launcher window" -- --help
expect "-h" 0 out "--search WORD..." -- -h
expect "no option, no display" 1 err "Failed to open display" --
expect "unknown option" 2 err "unknown option: --bogus" -- --bogus
expect "--list with an argument" 2 err "--list takes no arguments" -- --list x
expect "--search alone" 2 err "--search needs WORD..." -- --search
expect "--launch alone" 2 err "--launch needs one ID" -- --launch
expect "--launch with two IDs" 2 err "--launch needs one ID" -- --launch a b
expect "--help with an argument" 2 err "--help takes no arguments" -- --help x

# ---- --list ---------------------------------------------------------------------------

expect "list" 0 out "" -- --list
same "list: runnable first, by name; then those that cannot run" "$W/out" "quasar-org.example.hello.desktop${TAB}Hello${TAB}macos${TAB}runs${TAB}0
terminal.desktop${TAB}Terminal${TAB}native${TAB}runs${TAB}0
editor.desktop${TAB}Text Editor${TAB}native${TAB}runs${TAB}0
quasar:$W/apps/Tool.app${TAB}Tool${TAB}macos${TAB}runs${TAB}0
quasar-gone.desktop${TAB}Gone${TAB}macos${TAB}Quasar does not list this application any more.${TAB}0
quasar:$W/other/Hello.app${TAB}Hello${TAB}macos${TAB}Another application with the same name or identifier is used instead.${TAB}0
quasar:$W/apps/Phone.app${TAB}Phone${TAB}macos${TAB}Quasar cannot run it: arm64 (not supported).${TAB}0"
same "list: nothing on standard error" "$W/err" ""
for h in hidden gnome-only not-here tryexec; do hasnt "list hides $h" "$W/out" "$h.desktop"; done

# Quasar fails, prints bad lines, or is not installed.
touch "$W/quasar-fails"
expect "quasar fails" 0 err "warning: 'quasar list --tsv' failed; macOS applications are not shown" -- --list
has "quasar fails: entries still listed" "$W/out" "editor.desktop${TAB}Text Editor${TAB}native${TAB}runs"
has "quasar fails: bundle entries cannot run" "$W/out" "quasar-org.example.hello.desktop${TAB}Hello${TAB}macos${TAB}Quasar does not list this application any more."
hasnt "quasar fails: no bundles of its own" "$W/out" "quasar:"
rm "$W/quasar-fails"
cp "$W/list" "$W/list.good"
printf 'not a row\n' >> "$W/list"
expect "bad line" 0 err "printed lines that are not six or seven tab-separated fields" -- --list
has "bad line: the other rows count" "$W/out" "quasar:$W/apps/Tool.app${TAB}Tool"
cp "$W/list.good" "$W/list"
BIN=$W/nobin expect "no quasar" 0 out "editor.desktop" -- --list
same "no quasar: no warning" "$W/err" ""
hasnt "no quasar: no bundles of its own" "$W/out" "quasar:"

# ---- --search -------------------------------------------------------------------------

expect "search by name" 0 out "editor.desktop${TAB}Text Editor" -- --search edit
same "search by name: only it" "$W/out" "editor.desktop${TAB}Text Editor${TAB}native${TAB}runs${TAB}0"
expect "search by generic name" 0 out "terminal.desktop" -- --search emulator
expect "search by keyword" 0 out "editor.desktop" -- --search WRITING
expect "search by identifier" 0 out "quasar:$W/apps/Tool.app" -- --search org.example.tool
expect "search, two words" 0 out "terminal.desktop" -- --search term shell
same "search, two words: only it" "$W/out" "terminal.desktop${TAB}Terminal${TAB}native${TAB}runs${TAB}0"
expect "search, one word missing" 0 out "" -- --search term zebra
same "search, one word missing: nothing" "$W/out" ""
expect "search te" 0 out "" -- --search te
same "search te: equal scores by name" "$W/out" "terminal.desktop${TAB}Terminal${TAB}native${TAB}runs${TAB}0
editor.desktop${TAB}Text Editor${TAB}native${TAB}runs${TAB}0"
expect "search hidden entry" 0 out "" -- --search hidden
same "hidden entries are not found" "$W/out" ""

# ---- --launch and the usage counts --------------------------------------------------------

expect "launch an entry" 0 out "Started Text Editor." -- --launch editor.desktop
called "the entry's program ran" "rec editor"
same "the start was counted" "$W/home/.local/state/quasaros/launcher-uses" "1${TAB}editor.desktop"
expect "launch it again" 0 out "" -- --launch editor.desktop
expect "launch the terminal" 0 out "" -- --launch terminal.desktop
same "counts" "$W/home/.local/state/quasaros/launcher-uses" "2${TAB}editor.desktop
1${TAB}terminal.desktop"
expect "list after starts" 0 out "" -- --list
first=$(head -2 "$W/out" | cut -f1,5 | tr '\n' ' ')
[ "$first" = "editor.desktop${TAB}2 terminal.desktop${TAB}1 " ] && ok || bad "order after starts: $first"
expect "search after starts" 0 out "" -- --search e
[ "$(head -1 "$W/out" | cut -f1)" = "editor.desktop" ] && ok || bad "search e: $(head -1 "$W/out")"
expect "launch a bundle's entry" 0 out "Started Hello with Quasar." -- --launch quasar-org.example.hello.desktop
called "a bundle's entry runs in foot under the identifier's app ID" "foot --title Hello --app-id quasar.org.example.hello --hold quasar run $W/apps/Hello.app [in $W/apps]"
hasnt "not through the entry's Exec" "$W/calls" "rec quasar-org.example.hello"
expect "launch a bundle without an entry" 0 out "Started Tool with Quasar." -- --launch "quasar:$W/apps/Tool.app"
called "the bundle runs in foot with quasar" "foot --title Tool --app-id quasar.org.example.tool --hold quasar run $W/apps/Tool.app [in $W/apps]"
has "its start was counted" "$W/home/.local/state/quasaros/launcher-uses" "1${TAB}quasar:$W/apps/Tool.app"
expect "launch what cannot run" 1 err "Quasar cannot run it: arm64 (not supported)." -- --launch "quasar:$W/apps/Phone.app"
expect "launch a shadowed bundle" 1 err "Another application with the same name or identifier is used instead." -- --launch "quasar:$W/other/Hello.app"
expect "launch an entry Quasar no longer lists" 1 err "Quasar does not list this application any more." -- --launch quasar-gone.desktop
same "nothing ran" "$W/calls" ""
hasnt "failed starts are not counted" "$W/home/.local/state/quasaros/launcher-uses" "Phone"
expect "launch an unknown ID" 1 err "no application has the ID nothing.desktop" -- --launch nothing.desktop
expect "launch a hidden entry" 1 err "no application has the ID hidden.desktop" -- --launch hidden.desktop
rm "$W/bin/foot"
# PATH keeps /usr/bin and /bin, so this case needs a system without foot
# there (the build chroot; not a machine with the session).
if [ -x /usr/bin/foot ] || [ -x /bin/foot ]; then
    echo "skipped: launch a bundle without foot (foot is installed in /usr/bin)"
else
    expect "launch a bundle without foot" 1 err "The terminal, foot, is not installed." -- --launch "quasar:$W/apps/Tool.app"
fi
printf '#!/bin/sh\necho "foot $* [in $(pwd)]" >> "%s/calls"\n' "$W" > "$W/bin/foot" && chmod +x "$W/bin/foot"

# A corrupt usage file is read as far as it is good, and rewritten.
printf 'garbage\n5\tterminal.desktop\n\t\n' > "$W/home/.local/state/quasaros/launcher-uses"
expect "corrupt usage file" 0 out "terminal.desktop${TAB}Terminal${TAB}native${TAB}runs${TAB}5" -- --list
expect "launch with a corrupt usage file" 0 out "" -- --launch editor.desktop
same "rewritten without the bad lines" "$W/home/.local/state/quasaros/launcher-uses" "5${TAB}terminal.desktop
1${TAB}editor.desktop"

# XDG_STATE_HOME: used when absolute, ignored when relative.
STATE=$W/state expect "XDG_STATE_HOME" 0 out "" -- --launch editor.desktop
same "counted under XDG_STATE_HOME" "$W/state/quasaros/launcher-uses" "1${TAB}editor.desktop"
STATE=relative expect "relative XDG_STATE_HOME" 0 out "" -- --launch editor.desktop
has "counted in the default place" "$W/home/.local/state/quasaros/launcher-uses" "2${TAB}editor.desktop"
# A file where the state directory should be: the start still happens.
: > "$W/state-file"
STATE=$W/state-file expect "state directory is a file" 0 err "warning: the start was not counted" -- --launch editor.desktop
has "still started" "$W/out" "Started Text Editor."

echo "launcher tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
