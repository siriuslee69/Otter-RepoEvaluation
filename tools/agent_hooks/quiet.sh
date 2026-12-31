#!/bin/sh
# quiet.sh command...   builds, tests and measurements that nobody waits for with their hand on the mouse
#
#   quiet.sh nimble test         processor: only time nobody else wants.  disk: idle.  Alone on the machine it is as fast as ever.
#
# 2026-12-31: eight test windows and a few compilers at once made the user's desktop stutter. A nice level alone does not help:
# the processor is shared out between GROUPS of programs first, and a terminal is a group as heavy as the whole desktop.
# background.slice with the weight "idle" is a group that always gives way.
[ $# -gt 0 ] || { echo "quiet.sh command..."; exit 2; }
if [ -n "$XDG_RUNTIME_DIR" ] && command -v systemd-run > /dev/null && systemctl --user show-environment > /dev/null 2>&1; then
  exec systemd-run --user --scope --collect --quiet --slice=background.slice -p CPUWeight=idle -- nice -n 19 "$@"
fi
exec nice -n 19 "$@"
