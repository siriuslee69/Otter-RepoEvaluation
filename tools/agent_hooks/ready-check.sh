#!/usr/bin/env bash
# May a stranger have this repository? (PROJECTS.md, "Production Readiness")
#
#   ready-check.sh [REPO]       -> findings on stdout, one heading per rule
#
# Exit: 0 nothing to report | 1 findings printed | 2 not a repo with a .nimble
#
#   heading        what it found
#   -------------  -----------------------------------------------------------
#   USER WORDS     text the user typed, still word for word (quotes, > blocks,
#                  *cursive*, "prompt:", "Asked:"). Named, never removed: keep the
#                  original with `prompts keep`, then reword the place
#   PERSONAL       a home folder, an e-mail address, this machine's own folders
#   PRIVATE FILE   a private key, .env, userconfig.toml, a database or a log
#   LICENCE        none, two, or another than configs/default.toml says
#   THIRD PARTY    fonts, vendored code, foreign submodules without a licence
#   BUILD FILE     compiler output in git; a .gitignore that lets it in
#   DEPENDENCY     a neighbour folder the build needs and no submodule pins
#   COMMAND        a document names a nimble task that does not exist
#   LINK           a document points to a file that is not there
#   DOCS           CONTRIBUTING, docs/ on tests, benchmarks, statistics, layout
#   VERSION        the version typed a second time
#   DEBUG          debugEcho or `when false:` in src/
#
# Keys are in otter-gate.sh (SECRETS), leftovers and borders in repo-check.sh.
# The program is Otter's own: otter-repo-graph ready (src/protocols/code_stats/ready.nim).
set -uo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

root="${1:-$PWD}"
root=$(git -C "$root" rev-parse --show-toplevel 2>/dev/null) || exit 2
ls "$root"/*.nimble >/dev/null 2>&1 || exit 2

bin=$("$here/otter-build.sh") || exit 2
out=$(timeout "${OTTER_TIMEOUT:-240}" "$bin" ready "$root" 2>&1); rc=$?
case "$rc" in
  0) exit 0 ;;
  1) printf '%s\n' "$out"; exit 1 ;;
  *) echo "ready-check: otter-repo-graph ready failed (exit $rc)" >&2; exit 2 ;;
esac
