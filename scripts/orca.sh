#!/usr/bin/env bash
#
# orca CLI — the single entry point for the plugin's deterministic
# verbs. The call contract is one stable string in agent prompts and
# the verb hook (hooks/relay.ts, as an argv):
#
#   bash "$PLUGIN_ROOT/scripts/orca.sh" <verb> [args...]
#
# The dispatcher is a case statement and nothing more (no
# option-parsing framework, no plugin system for the plugin): it
# sources lib.sh once via its own absolute location, then sources the
# verb file with the remaining arguments in place. Sourcing over
# exec'ing verbs is deliberate — every verb is a short-lived process
# already, so process isolation buys nothing, and lib.sh's fail()
# exiting the whole process is exactly the wanted typed-failure shape.
# `orca.sh help` prints every verb's usage lines, read from the Usage:
# block of its header comment, so the headers stay the one source.
#
# Runtime envelope: bash 3.2 + git (>= 2.31) + coreutils.

set -uo pipefail

orca_scripts_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh disable=SC1091
source "$orca_scripts_dir/lib.sh"

verb="${1:-}"
[ $# -gt 0 ] && shift

# The verbs with a file under verbs/, in the order help lists them.
orca_verbs="commit-verify merge-finalize worktree-item merge-prepare commit-prepare salvage archive spec notes secrets setup provision config preflight triage review codex council init-convert init-link decisions loop rounds objective"

case "$verb" in
  commit-verify|merge-finalize|worktree-item|merge-prepare|commit-prepare|salvage|archive|spec|notes|secrets|setup|provision|config|preflight|triage|review|codex|council|init-convert|init-link|decisions|loop|rounds|objective)
    # shellcheck disable=SC1090
    source "$orca_scripts_dir/verbs/$verb.sh"
    ;;
  help)
    # Each verb's `orca.sh` lines from its header's Usage: block (with
    # their continuation lines: after a trailing backslash, or opening
    # with `[`), then the verbs without a file.
    for help_verb in $orca_verbs; do
      LC_ALL=C awk '
        /^# Usage:/ { inside = 1; next }
        inside && /^#[[:space:]]*$/ { exit }
        inside && (/orca\.sh / || (kept && (more || /^#[[:space:]]+\[/))) {
          line = $0; sub(/^#[[:space:]]*/, "", line)
          print ((/orca\.sh /) ? "  " : "      ") line
          kept = 1; more = /\\$/; next
        }
        { kept = 0; more = 0 }' "$orca_scripts_dir/verbs/$help_verb.sh"
    done
    printf '  orca.sh self-test\n  orca.sh help\n\nverbs: %s self-test help\n' "$orca_verbs"
    ;;
  self-test)
    # Smoke verb: proves dispatch, lib loading, and the frame path
    # end-to-end without touching a repository.
    emit_frame rc=0 verb=self-test "probe.b64=$(b64_encode_str 'orca self-test')"
    ;;
  *)
    fail UNKNOWN_VERB "unknown verb '${verb}' — usage: orca.sh <verb> [args...]; verbs: $orca_verbs self-test help — \`orca.sh help\` prints each verb's usage"
    ;;
esac
