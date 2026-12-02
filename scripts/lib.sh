# shellcheck shell=bash
#
# orca lib — the shared machinery under the orca CLI (orca.sh and the
# verbs it dispatches to) and any bundled script that sources it. One
# holder for the conventions every verb must agree on: typed failures,
# the framed-output contract, base64 encoding, repository
# resolution, the symlink canonicalizer, the path and marker guards,
# the branch key, and the banned-attribution regex.
#
# Sourced, never executed. bash has textual inclusion, not modules, so
# the rules are conventions, enforced by review: this file owns its
# function names (fail, emit_frame, b64_encode, b64_decode,
# resolve_repo, default_worktree, canonicalize, is_run_dir,
# is_worktree_root, is_marker, worktree_tree, notes_key, is_banned) and
# verbs never redefine them;
# callers source it via an absolute path ("$PLUGIN_ROOT/scripts/lib.sh"
# — `source` resolves relative paths against the working directory, not
# the sourcing script); and a sourced file's `exit` kills the caller —
# by design for fail() (typed failure then exit is the wanted
# behavior); everything else here returns and lets the verb decide.
#
# Runtime envelope: bash 3.2 + git (>= 2.31) + coreutils. Nothing else.

# Sentinel guard: sourcing twice (dispatcher plus a verb that sources
# defensively) must be a no-op, not a redefinition pass.
[ -n "${ORCA_LIB_LOADED:-}" ] && return
ORCA_LIB_LOADED=1

fail() { # <reason> <detail> — typed failure, exit 1
  printf 'FAIL:\t%s\t%s\n' "$1" "$2"
  exit 1
}

# ---- framed output ----------------------------------------------------
# The frame contract: a verb's machine-readable result is one frame —
# @@ORCA@@, one key=value line per fact, @@ORCA_END@@ — and arbitrary
# content crosses only base64-encoded under a `.b64` key, so whatever
# surrounds the frame (a caller's preamble, pass-through lines) can
# never contaminate what gets parsed or attribution-checked. The work
# loop's decoder is strict — every line between the markers must open
# one of the verb's declared keys — so emission's job is never to emit
# an undeclared key or a value containing a newline.

emit_frame() { # key=value ... — one frame on stdout
  printf '@@ORCA@@\n'
  local kv
  for kv in "$@"; do
    printf '%s\n' "$kv"
  done
  printf '@@ORCA_END@@\n'
}

# Encode: `base64 | tr -d '\n'` because GNU base64 wraps at 76 columns
# by default and macOS lacks -w0. Decode: `--decode` is the one spelling
# both userlands accept (GNU -d, older macOS -D).
b64_encode() { # stdin -> one-line base64 on stdout
  base64 | tr -d '\n'
}

b64_encode_str() { # <string> -> one-line base64 on stdout
  printf '%s' "$1" | b64_encode
}

b64_decode() { # stdin (whitespace already stripped) -> raw bytes on stdout
  base64 --decode
}

# ---- repository resolution --------------------------------------------
# Resolve repo state in either layout (bare-with-worktrees or a
# conventional checkout): the parent of the git common dir is the
# directory that holds (or will hold) .orca/. Sets common_dir,
# repo_root, is_bare. Typed OLD_GIT before NOT_GIT: an empty
# --path-format result can mean old git, and misreporting that sends
# users chasing the wrong problem.
resolve_repo() {
  # shellcheck disable=SC2034  # set for the sourcing caller
  common_dir="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
  if [ -z "$common_dir" ] && git rev-parse --git-dir >/dev/null 2>&1; then
    fail OLD_GIT "git $(git --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+[0-9.]*' | head -1) lacks --path-format (orca needs git >= 2.31) — upgrade git"
  fi
  if [ -z "$common_dir" ]; then
    fail NOT_GIT "not inside a git repository"
  fi
  # shellcheck disable=SC2034  # set for the sourcing caller
  is_bare="$(git --git-dir="$common_dir" rev-parse --is-bare-repository 2>/dev/null || true)"
  # shellcheck disable=SC2034  # set for the sourcing caller
  repo_root="$(dirname "$common_dir")"
}

# default_worktree — the default worktree's path on stdout, nothing when
# there is none. Reads common_dir, is_bare, and repo_root (resolve_repo,
# or a verb's own resolution). A conventional checkout is its own; in the
# bare layout it is wherever the bare HEAD's branch is checked out,
# whatever that directory is called — so a user who switched main/ to
# another branch has none.
default_worktree() {
  if [ "$is_bare" != "true" ]; then
    printf '%s\n' "$repo_root"
    return 0
  fi
  local dbranch cur="" found="" line
  dbranch="$(git --git-dir="$common_dir" symbolic-ref --short HEAD 2>/dev/null || true)"
  [ -n "$dbranch" ] || return 0
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) cur="${line#worktree }" ;;
      "branch refs/heads/$dbranch") found="$cur" ;;
    esac
  done < <(git --git-dir="$common_dir" worktree list --porcelain 2>/dev/null)
  [ -n "$found" ] && printf '%s\n' "$found"
  return 0
}

# ---- symlink canonicalizer --------------------------------------------
# canonicalize <path> — the canonical absolute path, every symlink
# component resolved, existence NOT required (realpath -m semantics:
# dangling links must still resolve so ownership sweeps can judge
# them). Pure bash because realpath -m is not portable to macOS.
# Symlink hops are bounded at 40 (the kernel's own bound); past it the
# partially resolved path is returned as-is — a loop can never equal a
# real canonical path, which is all the ownership test needs.
canonicalize() { # <path> -> canonical absolute path on stdout
  local target="$1" result="" remaining comp candidate link hops=0
  case "$target" in
    /*) ;;
    *) target="$PWD/$target" ;;
  esac
  remaining="${target#/}"
  while [ -n "$remaining" ]; do
    comp="${remaining%%/*}"
    if [ "$comp" = "$remaining" ]; then remaining=""; else remaining="${remaining#*/}"; fi
    case "$comp" in
      ''|.) continue ;;
      ..)
        result="${result%/*}"
        continue
        ;;
    esac
    candidate="$result/$comp"
    if [ -L "$candidate" ]; then
      hops=$((hops + 1))
      if [ "$hops" -gt 40 ]; then
        result="$candidate${remaining:+/$remaining}"
        break
      fi
      link="$(readlink "$candidate")"
      case "$link" in
        /*) result=""; remaining="${link#/}${remaining:+/$remaining}" ;;
        *)  remaining="$link${remaining:+/$remaining}" ;;
      esac
    else
      result="$candidate"
    fi
  done
  printf '%s\n' "${result:-/}"
}

# ---- path guards ------------------------------------------------------
# The work loop's verbs take their paths from workflow args, and several
# of them mutate what a path names (mv, reset --hard, worktree remove) —
# so a path is checked against what it must be before anything touches
# it. Predicates: they return, and the verb picks the typed failure.

is_run_dir() { # <path> — an absolute, existing directory inside a .orca/
  case "$1" in
    /*) ;;
    *) return 1 ;;
  esac
  [ -d "$1" ] || return 1
  case "$(canonicalize "$1")/" in
    */.orca/?*) return 0 ;;
  esac
  return 1
}

is_worktree_root() { # <path> — an absolute directory that is the top level of a git work tree
  local top
  case "$1" in
    /*) ;;
    *) return 1 ;;
  esac
  [ -d "$1" ] || return 1
  top="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || return 1
  [ -n "$top" ] && [ "$(canonicalize "$top")" = "$(canonicalize "$1")" ]
}

# ---- markers ----------------------------------------------------------
# A marker is a value one verb hands back for another to consume — a
# spec mark, a merge/commit base, a worktree head — or for the run's
# result to carry (a commit hash). The workflow passes it along verbatim
# and never interprets it; the producing verb checks it before emitting
# and the consuming verb on arrival, so a garbled marker fails
# typed instead of reaching git. Every kind is an object id today: 40
# hex (sha1) or 64 (sha256).
is_marker() { # <value>
  [[ $1 =~ ^[0-9a-f]{40}([0-9a-f]{24})?$ ]]
}

# worktree_tree <worktree> — the tree `git add -A` would commit right
# now, built in a throwaway copy of the index (blobs land in the object
# store, nothing else changes); sets worktree_tree_id. Returns 1 when git
# cannot build it.
worktree_tree() {
  local index tmp
  index="$(git -C "$1" rev-parse --path-format=absolute --git-path index 2>/dev/null)" || return 1
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/orca-tree.XXXXXX" 2>/dev/null)" || return 1
  if [ -f "$index" ] && ! cp "$index" "$tmp/index" 2>/dev/null; then
    rm -rf "$tmp"
    return 1
  fi
  if GIT_INDEX_FILE="$tmp/index" git -C "$1" add -A >/dev/null 2>&1 \
    && worktree_tree_id="$(GIT_INDEX_FILE="$tmp/index" git -C "$1" write-tree 2>/dev/null)"; then
    rm -rf "$tmp"
    is_marker "$worktree_tree_id"
    return
  fi
  rm -rf "$tmp"
  return 1
}

# ---- branch key -------------------------------------------------------
# notes_key <branch> — a branch as a filename: anything outside
# [A-Za-z0-9._-] replaced by '-' — orca.nvim's rule for review-notes
# files, mirrored exactly.
# Known limitation: the sanitization can collide (feature/foo and
# feature-foo share a key). Disambiguating (e.g. a branch-hash suffix) must
# land in LOCKSTEP with orca.nvim and orca.vscode — they write review-notes
# files under the same rule — so it is deliberately not fixed unilaterally
# here; a key change on one side alone would silently orphan the other
# side's comments. Tracked as a cross-repo change.
notes_key() { printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '-'; }

# ---- config: vocabulary, parser, canonical writer ---------------------
# The config file is <repo-root>/.orca/config — flat dotted key=value,
# a closed lowercase-token vocabulary:
#
#   reviewer=codex
#   editor=nvim
#   council=opus,fable,astra
#   agents.plan.model=sonnet
#   agents.review.effort=high
#
# Grammar: a line is blank, a # comment, or matches
# ^[a-z][a-z.]*=[a-z]+(,[a-z]+)*$ — anything else is PARSE_ERROR (the
# comma list exists for council alone; every other key's vocabulary is
# single tokens, so a list there fails its value check); a key outside
# the vocabulary is UNKNOWN_KEY; a key seen twice is DUPLICATE_KEY. The
# grammar cannot express an invalid shape: no quoting, no escaping, no
# type confusion, and each line validates independently.
#
# One shared validation vocabulary kept in lockstep across four code
# validators: this file (the config verb's parse and the run skills' launch
# validation via its validate subcommand), work-loop.workflow.js, and —
# MODELS/EFFORTS only — the one-agent
# workflows spec.workflow.js and research.workflow.js.
# The workflow scripts run sandboxed with no filesystem access, so they
# carry their own literal copies; a value accepted here but rejected
# there bricks that verb's launches until the config file is
# hand-edited. CI's lockstep-check.py fails when the lists drift.
ORCA_STAGES="research spec plan implement review fix commit merge integrate"
ORCA_MODELS="haiku sonnet opus fable"
ORCA_EFFORTS="low medium high xhigh max"
ORCA_REVIEWERS="codex claude"
ORCA_EDITORS="nvim vscode none"
ORCA_TERMINALS="tmux none"
# orca:council's seats: every Claude model, plus astra — Codex on
# ORCA_ASTRA_MODEL. Derived from ORCA_MODELS, so the Claude half can
# never drift from it. The council workflow validates Claude seats
# against its own MODELS copy, which the lockstep check holds to
# ORCA_MODELS like the others.
ORCA_COUNCIL_MEMBERS="$ORCA_MODELS astra"
# shellcheck disable=SC2034  # read by verbs/council.sh
ORCA_COUNCIL_DEFAULT="opus,fable,astra"
ORCA_COUNCIL_MIN=2
ORCA_COUNCIL_MAX=5
# shellcheck disable=SC2034  # read by verbs/council.sh
ORCA_ASTRA_MODEL="gpt-6-astra"

in_list() { # <value> <space-separated-list>
  case " $2 " in
    *" $1 "*) return 0 ;;
    *) return 1 ;;
  esac
}

commas() { # <words...> — "a, b, c" for error details
  printf '%s' "$*" | sed 's/ /, /g'
}

# config_allowed_values <key> — the key's allowed-values list on
# stdout; return 1 when the key is not in the vocabulary.
config_allowed_values() {
  local stage
  case "$1" in
    reviewer) printf '%s' "$ORCA_REVIEWERS" ;;
    editor)   printf '%s' "$ORCA_EDITORS" ;;
    terminal) printf '%s' "$ORCA_TERMINALS" ;;
    council)  printf '%s' "$ORCA_COUNCIL_MEMBERS" ;;
    agents.*.model)
      stage="${1#agents.}"; stage="${stage%.model}"
      case "$stage" in *.*) return 1 ;; esac
      in_list "$stage" "$ORCA_STAGES" || return 1
      printf '%s' "$ORCA_MODELS" ;;
    agents.*.effort)
      stage="${1#agents.}"; stage="${stage%.effort}"
      case "$stage" in *.*) return 1 ;; esac
      in_list "$stage" "$ORCA_STAGES" || return 1
      printf '%s' "$ORCA_EFFORTS" ;;
    *) return 1 ;;
  esac
}

# config_fail_reason <key> — the typed reason a bad VALUE under this
# (known-valid) key fails with.
config_fail_reason() {
  case "$1" in
    reviewer) printf 'UNKNOWN_REVIEWER' ;;
    editor)   printf 'UNKNOWN_EDITOR' ;;
    terminal) printf 'UNKNOWN_TERMINAL' ;;
    council)  printf 'BAD_COUNCIL' ;;
    *.model)  printf 'UNKNOWN_MODEL' ;;
    *)        printf 'UNKNOWN_EFFORT' ;;
  esac
}

# config_value_ok <key> <value> — the value is legal under the (known)
# key. Every key takes one token from its allowed list, except council:
# a comma list of ORCA_COUNCIL_MIN..MAX members, repeats allowed.
config_value_ok() {
  local allowed member n=0 rest
  allowed="$(config_allowed_values "$1")" || return 1
  if [ "$1" != council ]; then
    in_list "$2" "$allowed"
    return
  fi
  rest="$2,"
  while [ -n "$rest" ]; do
    member="${rest%%,*}"
    rest="${rest#*,}"
    in_list "$member" "$allowed" || return 1
    n=$((n + 1))
  done
  [ "$n" -ge "$ORCA_COUNCIL_MIN" ] && [ "$n" -le "$ORCA_COUNCIL_MAX" ]
}

# config_allowed_hint <key> — the "allowed values" detail for a bad value.
config_allowed_hint() {
  if [ "$1" = council ]; then
    printf '%s to %s of %s, comma-separated, repeats allowed' \
      "$ORCA_COUNCIL_MIN" "$ORCA_COUNCIL_MAX" "$(commas "$ORCA_COUNCIL_MEMBERS")"
  else
    commas "$(config_allowed_values "$1")"
  fi
}

# config_parse <file> — strict parse. On success: the file's key=value
# lines on stdout (file order), exit 0. On any error: one typed
# FAIL:<TAB><reason><TAB><detail> line per problem on stdout — ALL of
# them — and exit 1, valid lines suppressed. A missing file is an empty
# valid config.
config_parse() {
  local file="$1" line key value allowed reason out="" errs="" seen=" "
  if [ ! -f "$file" ]; then return 0; fi
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      ''|'#'*) continue ;;
    esac
    if ! [[ $line =~ ^[a-z][a-z.]*=[a-z]+(,[a-z]+)*$ ]]; then
      errs="$errs$(printf 'FAIL:\t%s\t%s' PARSE_ERROR "invalid line in $file: \"$line\" — a line is blank, a # comment, or lowercase key=value; fix by hand or orca.sh config reset")
"
      continue
    fi
    key="${line%%=*}"
    value="${line#*=}"
    if ! allowed="$(config_allowed_values "$key")"; then
      errs="$errs$(printf 'FAIL:\t%s\t%s' UNKNOWN_KEY "$key in $file — keys are reviewer, editor, terminal, council, agents.<stage>.<model|effort>; stages are $(commas "$ORCA_STAGES")")
"
      continue
    fi
    if in_list "$key" "$seen"; then
      errs="$errs$(printf 'FAIL:\t%s\t%s' DUPLICATE_KEY "duplicate key \"$key\" in $file — fix by hand or orca.sh config reset")
"
      continue
    fi
    seen="$seen$key "
    if ! config_value_ok "$key" "$value"; then
      reason="$(config_fail_reason "$key")"
      errs="$errs$(printf 'FAIL:\t%s\t%s' "$reason" "$key=$value — allowed values: $(config_allowed_hint "$key")")
"
      continue
    fi
    out="$out$line
"
  done <"$file"
  if [ -n "$errs" ]; then
    printf '%s' "$errs"
    return 1
  fi
  printf '%s' "$out"
}

# config_lookup <cfg-lines> <key> — the key's value on stdout, empty
# when absent.
config_lookup() {
  printf '%s\n' "$1" | awk -F= -v k="$2" '$1 == k { print $2; exit }'
}

# config_write <file> — canonical write of the key=value lines on
# stdin: fixed order (reviewer, editor, terminal, council, then stages in
# vocabulary order, model before effort), atomic (temp file + rename,
# so a concurrent grep-reader never observes a truncated file), and a
# file that would be empty is deleted instead. Emits WROTE:/DELETED:.
config_write() {
  local file="$1" cfg out="" k s f v dir tmp
  cfg="$(cat)"
  for k in reviewer editor terminal council; do
    v="$(config_lookup "$cfg" "$k")"
    [ -n "$v" ] && out="$out$k=$v
"
  done
  for s in $ORCA_STAGES; do
    for f in model effort; do
      v="$(config_lookup "$cfg" "agents.$s.$f")"
      [ -n "$v" ] && out="${out}agents.$s.$f=$v
"
    done
  done
  if [ -z "$out" ]; then
    if [ -e "$file" ]; then
      rm -f "$file"
      printf 'DELETED:\t%s\n' "$file"
    fi
    return 0
  fi
  dir="$(dirname "$file")"
  mkdir -p "$dir"
  if ! tmp="$(mktemp "$dir/.config.XXXXXX" 2>/dev/null)"; then
    fail WRITE_ERROR "could not create a temp file beside $file"
  fi
  if ! printf '%s' "$out" >"$tmp" 2>/dev/null || ! mv -f "$tmp" "$file" 2>/dev/null; then
    rm -f "$tmp" 2>/dev/null
    fail WRITE_ERROR "could not write $file"
  fi
  printf 'WROTE:\t%s\n' "$file"
}

# ---- codex binary ------------------------------------------------------
# codex_binary_check — is the global codex on PATH at >= the minimum
# version? Sets codex_binary_ok (1|0), codex_binary_reason (why not),
# and codex_version. Binary-at-version is the whole of DETECTION for
# both the reviewer (preflight) and the council (council resolve): an
# installed codex that is unauthenticated or speaks the wrong interface
# is a loud failure in each verb, never a silent downgrade.
ORCA_CODEX_MIN_VERSION="0.142.5"
codex_binary_check() {
  local oldest
  # shellcheck disable=SC2034  # set for the sourcing caller
  codex_binary_ok=0
  # shellcheck disable=SC2034  # set for the sourcing caller
  codex_binary_reason="codex not on PATH"
  codex_version=""
  command -v codex >/dev/null 2>&1 || return 0
  codex_version="$(codex --version 2>/dev/null </dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)"
  oldest="$(printf '%s\n%s\n' "$ORCA_CODEX_MIN_VERSION" "${codex_version:-0}" | sort -V | head -1)"
  # shellcheck disable=SC2034  # set for the sourcing caller
  if [[ -n "$codex_version" && "$oldest" == "$ORCA_CODEX_MIN_VERSION" ]]; then
    codex_binary_ok=1
  else
    codex_binary_reason="codex ${codex_version:-unknown} < required $ORCA_CODEX_MIN_VERSION"
  fi
}

# ---- banned-attribution check -----------------------------------------
# The one holder of the regex (work-loop's JS copy is deleted in the
# verb switchover): unambiguous attribution markers only — "ai",
# "agent", and "orca" are legitimate domain vocabulary that
# false-positives constantly, and keeping them out of prose is the
# stage agents' own instruction, not something a regex can decide.
# "generated with|by" ends at a word boundary, spelled for POSIX ERE (no
# \b): a non-alphanumeric byte or the end of the line, so "generated
# without" is prose, not attribution.
ORCA_BANNED_RE='claude|anthropic|co-authored-by|generated (with|by)([^[:alnum:]]|$)'

is_banned() { # <text> — exit 0 iff the text trips the attribution regex
  printf '%s' "$1" | grep -iEq "$ORCA_BANNED_RE"
}

# ---- lease reading ----------------------------------------------------
# The read side of the per-run lease (atomic mkdir <run-dir>/.lock with
# a machine-readable owner file inside) and of an objective's `owner`
# claim, which carries the same host=/machine=/pid=/pidstart=/taken=
# fields. Writing — the run lease's claim, release, and steal — lives
# solely in verbs/triage.sh, the lease's single home, and the objective
# claim in verbs/objective.sh; the verdict, the machine identity, and the
# pid-capture rule live here so both writers and every reader share one
# implementation.
#
# Same machine? is judged by machine=, a stable machine ID, never by
# host=: on macOS with no HostName set, `hostname` is whatever the
# current network's DHCP or reverse DNS hands out, so a session's own
# claims would read "another host" after a move between networks. host=
# is still written, for people to read. Owner files written before
# machine= existed carry only host= and are judged by it, as they were.
# The ID comes from ioreg on macOS — outside the bash + git + coreutils
# envelope, like the ps and kill -0 the verdict already relies on, and
# base macOS; hostname is the fallback when nothing else answers.
lease_owner_field() { # <owner-file> <key> — the value, verbatim (leading padding kept)
  sed -n "s/^$2=//p" "$1" 2>/dev/null | head -1
}

# This machine's ID, first source that answers: ORCA_MACHINE_ID (the
# test seam; also a container sharing its host's machine-id), macOS's
# IOPlatformUUID (bound to the hardware), Linux's /etc/machine-id or
# /var/lib/dbus/machine-id, then hostname. Cached in orca_machine:
# lease_machine_load assigns it in the calling shell, so a verb that
# judges many owners in a loop loads it once before the loop and every
# $(lease_verdict ...) subshell inherits it.
orca_machine=""
lease_machine_load() {
  [ -n "$orca_machine" ] && return 0
  local id="${ORCA_MACHINE_ID:-}" f
  if [ -z "$id" ] && [ "$(uname -s 2>/dev/null)" = Darwin ]; then
    id="$(ioreg -rd1 -c IOPlatformExpertDevice 2>/dev/null \
      | sed -n 's/.*"IOPlatformUUID" = "\([^"]*\)".*/\1/p' | head -1)"
  fi
  if [ -z "$id" ]; then
    for f in /etc/machine-id /var/lib/dbus/machine-id; do
      [ -r "$f" ] && id="$(head -1 "$f" 2>/dev/null | tr -d '[:space:]')"
      [ -n "$id" ] && break
    done
  fi
  [ -n "$id" ] || id="$(hostname)"
  orca_machine="$id"
}

lease_machine() { # prints this machine's ID
  lease_machine_load
  printf '%s' "$orca_machine"
}

# The verdict on one owner file: "<verdict>\tpid:<n|->\tsince:<iso|->",
# verdict live | stale | unknown. Same machine? by machine= when present;
# a legacy file without it, by host= against hostname.
lease_verdict() { # <owner-file>
  local owner="$1" host machine pid pidstart taken cur
  host="$(lease_owner_field "$owner" host)"
  machine="$(lease_owner_field "$owner" machine)"
  pid="$(lease_owner_field "$owner" pid)"
  pidstart="$(lease_owner_field "$owner" pidstart)"
  taken="$(lease_owner_field "$owner" taken)"
  if [[ -z "$machine" && -z "$host" || -z "$pid" ]] || ! [[ "$pid" =~ ^[0-9]+$ ]]; then
    # A pre-verb prose owner file or a hand-mangled one — nothing testable.
    printf 'unknown\tpid:%s\tsince:%s' "${pid:--}" "${taken:--}"
    return
  fi
  if [[ -n "$machine" && "$machine" != "$(lease_machine)" ]] \
    || [[ -z "$machine" && "$host" != "$(hostname)" ]]; then
    printf 'unknown\tpid:%s\tsince:%s' "$pid" "${taken:--}"
    return
  fi
  # kill -0 on another user's pid fails EPERM and reads stale — accepted:
  # irrelevant on a single-user dev machine.
  if kill -0 "$pid" 2>/dev/null; then
    # pidstart is compared VERBATIM, leading padding included — reader and
    # writer run the identical `ps -o lstart=` and never parse the date.
    # The match defeats pid reuse inside the bash 3.2 + coreutils envelope.
    cur="$(ps -o lstart= -p "$pid" 2>/dev/null)"
    if [[ -n "$pidstart" && "$cur" == "$pidstart" ]]; then
      printf 'live\tpid:%s\tsince:%s' "$pid" "${taken:--}"
      return
    fi
  fi
  printf 'stale\tpid:%s\tsince:%s' "$pid" "${taken:--}"
}

# The LEASE: payload for a run dir: "<verdict>\tpid:<n|->\tsince:<iso|->".
lease_read() { # <run-dir>
  if [[ ! -e "$1/.lock" ]]; then
    printf 'none'
    return
  fi
  lease_verdict "$1/.lock/owner"
}

# The session's process, found by WALKING, never by a pinned depth: start
# at $$ and step up past every ancestor whose comm is a shell
# (sh/bash/zsh/dash — login '-' prefix and path prefix stripped),
# recording the first non-shell ancestor. The common chain is
# claude -> tool shell -> orca.sh, but shells exec-optimize their last
# command in some configurations and the intermediate layer collapses; a
# pinned grandparent rule would then record the terminal app — a lease
# that reads live essentially forever, the worst failure direction.
# ORCA_SESSION_PID, when set, is taken as the answer: the test seam, as
# ORCA_MACHINE_ID is for the machine.
lease_session_pid() {
  local pid=$$ parent comm
  if [ -n "${ORCA_SESSION_PID:-}" ]; then
    printf '%s' "$ORCA_SESSION_PID"
    return
  fi
  while :; do
    parent="$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d '[:space:]')"
    case "$parent" in '' | 0 | 1) break ;; esac
    comm="$(ps -o comm= -p "$parent" 2>/dev/null | tr -d '[:space:]')"
    comm="${comm##*/}"
    comm="${comm#-}"
    case "$comm" in
      sh | bash | zsh | dash) pid="$parent" ;;
      *)
        printf '%s' "$parent"
        return
        ;;
    esac
  done
  # Every ancestor to the process-tree root was a shell (or ps failed):
  # record the topmost shell examined rather than pid 1/0.
  printf '%s' "$pid"
}
