#!/usr/bin/env bash
#
# Offline regression test for sr_insects issue #33.
#
# flow_setup.sh converts the flow-test include files (*fNN.inc) into the sr3
# config directory. sr3 remove only deletes .conf files, so removing the flow
# configs used to leave the converted includes installed. A second run of
# flow_setup.sh then failed with:
#   "convert .../cno_trouble_f00.inc already exists in v3"
#
# This test sources the cleanup helpers from flow_utils.sh (without running the
# script's setup code) and checks that removing flow configs also removes the
# converted includes, while leaving unrelated files alone.

set -u

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(dirname "$here")"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Pull out only the function definitions needed for the test. Strip CR so the
# test also runs on a Windows checkout with autocrlf enabled.
awk '
    /^function remove_flow_includes \{/ { copy = 1 }
    /^function sr_action \{/            { copy = 1 }
    copy { print }
    copy && /^\}/ { copy = 0 }
' "$root/flow_utils.sh" | tr -d '\r' > "$tmp/functions.sh"
. "$tmp/functions.sh"

confdir="$tmp/home/.config/sr3"
mkdir -p "$confdir/cpump" "$confdir/shovel" "$confdir/subscribe"
touch "$confdir/cpump/cno_trouble_f00.inc"
touch "$confdir/shovel/no_trouble_f00.inc"
touch "$confdir/cpump/cno_trouble_f00.conf"
touch "$confdir/cpump/unrelated.inc"
touch "$confdir/keep_f00.inc"

mkdir -p "$tmp/bin"
cat > "$tmp/bin/sr3" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$SR3_LOG"
exit 0
EOF
chmod +x "$tmp/bin/sr3"

export PATH="$tmp/bin:$PATH"
export SR3_LOG="$tmp/sr3.log"
export HOME="$tmp/home"
export CONFDIR="$confdir"
export SARRA_LIB=""
sarra_py_version="3.12.0"

failures=0
check() {
    local description="$1"
    shift
    if "$@"; then
        echo "ok - $description"
    else
        echo "FAIL - $description"
        failures=$((failures + 1))
    fi
}

# Removing flow configs (what flow_cleanup.sh does) must remove includes too.
sr_action "Removing flow configs..." remove " " "" "cpump/cno_trouble_f00.conf" >/dev/null
check "sr3 remove was invoked for the flow config" grep -q "remove cpump/cno_trouble_f00.conf" "$SR3_LOG"
check "converted cpump include is removed" test ! -e "$confdir/cpump/cno_trouble_f00.inc"
check "converted shovel include is removed" test ! -e "$confdir/shovel/no_trouble_f00.inc"
check "regular flow config is left for sr3 to handle" test -e "$confdir/cpump/cno_trouble_f00.conf"
check "unrelated include is not removed" test -e "$confdir/cpump/unrelated.inc"
check "include outside a subdirectory is not removed" test -e "$confdir/keep_f00.inc"

# Other actions must not touch the installed includes.
touch "$confdir/cpump/cno_trouble_f00.inc"
sr_action "Stopping sr..." stop " " "" "cpump/cno_trouble_f00.conf" >/dev/null
check "stop action leaves includes installed" test -e "$confdir/cpump/cno_trouble_f00.inc"

if [ "$failures" -ne 0 ]; then
    echo "$failures check(s) failed"
    exit 1
fi
echo "All include cleanup checks passed"
