#!/usr/bin/env bats
# orca.sh objective — new (the files and its refusals), open (the claim,
# worktree arrival without provisioning, idempotence), current, list (derived
# states, counts, owner verdicts), and digest (its bound, never a body).

load helpers

orca() { bash "$SCRIPTS/orca.sh" "$@"; }

# helpers.bash's setup, then a bare-layout repository and a session id
# the test controls (the developer's own session must never leak in).
eval "helpers_$(declare -f setup)"
setup() {
  helpers_setup
  R="$BATS_TEST_TMPDIR/r"
  make_bare_layout "$R"
  export CLAUDE_CODE_SESSION_ID=sess-mine
}

teardown() {
  [ -z "${SPID:-}" ] || kill "$SPID" 2>/dev/null || true
  [ -z "${SPID2:-}" ] || kill "$SPID2" 2>/dev/null || true
  local p
  for p in ${SPIDS:-}; do kill "$p" 2>/dev/null || true; done
}

# live_proc — prints the pid of a fresh live process outside this shell's
# job table (no reaping noise on kill); the caller kills it in teardown.
live_proc() { (sleep 60 >/dev/null 2>&1 & echo $!); }

# frame_value <key> — the value of <key>= in $output's frame.
frame_value() {
  printf '%s\n' "$output" | sed -n "s/^$1=//p" | head -1
}

# new_objective <slug> — `objective new` off main; sets D to its directory.
new_objective() {
  run orca objective new "$R" "$1" main
  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&2; return 1; }
  D="$(frame_value dir)"
}

# decision <id> <state> <question> [source] — one decisions.md entry.
decision() {
  printf '\n## %s — %s\n**State:** %s\n**Source:** %s\n**Options:** a · b\n**Why:** BODY-TEXT-why-%s\n' \
    "$1" "$3" "$2" "${4:-discussion}" "$1" >>"$D/decisions.md"
}

# phase <id> <state> <title> [commit|blocked-on] [spec] — one phases.md
# entry; a fifth argument is its `**Spec:**` line's value.
phase() {
  {
    printf '\n## %s — %s\n**State:** %s\n**Source:** plan\n**Decisions:** D1\n' "$1" "$3" "$2"
    [ -z "${5:-}" ] || printf '**Spec:** %s\n' "$5"
    printf '**Goal:** BODY-TEXT-goal-%s\n**Acceptance:**\n- BODY-TEXT-acceptance\n' "$1"
    case "$2" in
      done) printf '**Commit:** %s\n' "${4:-0123456789abcdef0123456789abcdef01234567}" ;;
      blocked) printf '**Blocked on:** %s\n' "${4:-D9}" ;;
    esac
  } >>"$D/phases.md"
}

# write_owner <dir> <session> <pid> <pidstart> — a hand-built claim whose
# liveness the test controls.
write_owner() {
  printf 'session=%s\nhost=%s\nmachine=%s\npid=%s\npidstart=%s\ntaken=2026-01-01T00:00:00+0000\n' \
    "$2" "$(hostname)" "$ORCA_MACHINE_ID" "$3" "$4" >"$1/owner"
}

# list_line — the OBJECTIVE: line for $D from `list --all`.
list_line() {
  run orca objective list "$R" --all
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -F "OBJECTIVE:	$D	"
}

state_is() { # <state> — $D's derived state in `list --all`
  local line
  line="$(list_line)"
  [ "$(printf '%s' "$line" | cut -f4)" = "$1" ] || { echo "expected $1, got: $line" >&2; return 1; }
}

# ---- new --------------------------------------------------------------

@test "new: writes the skeleton files and the branch at the base, frames dir/worktree/branch/base, creates no worktree" {
  new_objective rate-limit
  [[ "${D##*/}" =~ ^[0-9]{8}-[0-9]{6}-rate-limit$ ]] || return 1
  [ "$(dirname "$D")" = "$R/.orca/objectives" ]
  [ "$(frame_value worktree)" = "$R/orca-rate-limit" ]
  [ "$(frame_value branch)" = feature/rate-limit ]
  grep -qx '# rate-limit' "$D/objective.md"
  grep -qx '\*\*Base:\*\* `main`' "$D/objective.md"
  grep -qx "\*\*Base commit:\*\* \`$(git -C "$R" rev-parse main)\`" "$D/objective.md"
  grep -qx '\*\*Branch:\*\* `feature/rate-limit`' "$D/objective.md"
  grep -qx "\*\*Worktree:\*\* \`$R/orca-rate-limit\`" "$D/objective.md"
  ! grep -q '^## Outcome' "$D/objective.md" || return 1
  [ "$(tail -1 "$D/objective.md")" = '## Idea' ]
  printf '# Spec\n\n## Outcome\n\n## Non-goals\n\n## Constraints\n\n## Design\n' | cmp - "$D/spec.md"
  printf '# rate-limit\n\n**Base:** `main`\n**Base commit:** `%s`\n**Branch:** `feature/rate-limit`\n**Worktree:** `%s`\n\n## Idea\n' \
    "$(git -C "$R" rev-parse main)" "$R/orca-rate-limit" | cmp - "$D/objective.md"
  grep -qx '# Decisions' "$D/decisions.md"
  grep -qx '# Phases' "$D/phases.md"
  [ ! -e "$D/owner" ]
  [ ! -e "$R/orca-rate-limit" ]
  # the branch is born at the base commit, owned by this objective
  [ "$(frame_value base)" = "$(git -C "$R" rev-parse main)" ]
  [ "$(git -C "$R" rev-parse refs/heads/feature/rate-limit)" = "$(git -C "$R" rev-parse main)" ]
}

@test "new: a branch that appears after new and before open cannot be another's — it exists already; an unrelated one is BRANCH_FOREIGN" {
  new_objective alpha
  # another run trying to take the name now collides
  ! git -C "$R/main" branch feature/alpha main 2>/dev/null
  # someone replaces it with an unrelated history before the first open
  git -C "$R/main" branch -D feature/alpha >/dev/null
  git -C "$R/main" checkout -q --orphan other
  git -C "$R/main" commit -q --allow-empty -m 'unrelated'
  git -C "$R/main" branch feature/alpha other
  git -C "$R/main" checkout -q main
  run orca objective open "$D"
  assert_fail_reason BRANCH_FOREIGN
  [ ! -e "$R/orca-alpha" ]
  decision D1 decided 'Per key?'
  phase P1 pending 'Bucket'
  run orca objective phase-start "$D" P1
  assert_fail_reason BRANCH_FOREIGN
  grep -qx '\*\*State:\*\* pending' "$D/phases.md"
  # put back at (or past) the base, it is the objective's again
  git -C "$R/main" branch -f feature/alpha main
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value arrival)" = branch_resumed ]
}

@test "new: refuses a conventional checkout typed" {
  make_repo "$BATS_TEST_TMPDIR/conv"
  run orca objective new "$BATS_TEST_TMPDIR/conv" alpha main
  assert_fail_reason NOT_BARE
  [ ! -e "$BATS_TEST_TMPDIR/conv/.orca/objectives" ]
}

@test "new: refuses an existing branch, objective, or worktree path, writing nothing" {
  git -C "$R" branch feature/taken main
  run orca objective new "$R" taken main
  assert_fail_reason BRANCH_EXISTS
  [ -z "$(ls "$R/.orca/objectives" 2>/dev/null)" ]
  new_objective alpha
  run orca objective new "$R" alpha main
  assert_fail_reason OBJECTIVE_EXISTS
  mkdir "$R/orca-beta"
  run orca objective new "$R" beta main
  assert_fail_reason WORKTREE_EXISTS
  [ "$(ls "$R/.orca/objectives" | wc -l | tr -d ' ')" = 1 ]
}

@test "new: a bad slug, a bad base, bad arguments, outside git fail typed" {
  run orca objective new "$R" Not_Kebab main
  assert_fail_reason BAD_SLUG
  run orca objective new "$R" ok-slug no-such-ref
  assert_fail_reason BAD_REF
  run orca objective new "$R" ok-slug
  assert_fail_reason BAD_ARGS
  mkdir "$BATS_TEST_TMPDIR/plain"
  run orca objective new "$BATS_TEST_TMPDIR/plain" ok-slug main
  assert_fail_reason NOT_GIT
  run orca objective frobnicate
  assert_fail_reason BAD_ARGS
}

@test "new: an empty base is the default branch, recorded by name; a detached bare HEAD is BAD_REF" {
  git -C "$R/main" branch develop
  ( cd "$R/main" && echo more >more.txt && git add more.txt && git commit -qm more )
  tip="$(git -C "$R/main" rev-parse HEAD)"
  run orca objective new "$R" alpha ''
  [ "$status" -eq 0 ]
  [ "$(frame_value base)" = "$tip" ]
  D="$(frame_value dir)"
  grep -qxF '**Base:** `main`' "$D/objective.md"
  grep -qxF "**Base commit:** \`$tip\`" "$D/objective.md"
  [ "$(git -C "$R/main" rev-parse feature/alpha)" = "$tip" ]
  # the bare HEAD names the default branch, wherever the shell stands
  git --git-dir="$R/.bare" symbolic-ref HEAD refs/heads/develop
  run orca objective new "$R/main" beta ''
  [ "$status" -eq 0 ]
  [ "$(frame_value base)" = "$(git -C "$R/main" rev-parse develop)" ]
  grep -qxF '**Base:** `develop`' "$(frame_value dir)/objective.md"
  # detached: nothing to build on, nothing written
  git --git-dir="$R/.bare" update-ref --no-deref HEAD "$tip"
  run orca objective new "$R" gamma ''
  assert_fail_reason BAD_REF
  [ -z "$(ls -d "$R"/.orca/objectives/*-gamma 2>/dev/null)" ]
  ! git -C "$R/main" rev-parse -q --verify refs/heads/feature/gamma
}

@test "new: a skeleton file that cannot be written is WRITE_ERROR, nothing is left, and the slug can be retried" {
  # mktemp fails on its second call: objective.md is written, spec.md is not
  local real
  real="$(command -v mktemp)"
  mkdir -p "$BATS_TEST_TMPDIR/stub"
  cat >"$BATS_TEST_TMPDIR/stub/mktemp" <<EOF
#!/bin/sh
n=\$(cat "$BATS_TEST_TMPDIR/stub/n" 2>/dev/null || echo 0)
n=\$((n + 1)); echo "\$n" >"$BATS_TEST_TMPDIR/stub/n"
[ "\$n" -eq 2 ] && exit 1
exec "$real" "\$@"
EOF
  chmod +x "$BATS_TEST_TMPDIR/stub/mktemp"
  PATH="$BATS_TEST_TMPDIR/stub:$PATH" run orca objective new "$R" alpha main
  assert_fail_reason WRITE_ERROR
  [ "$(cat "$BATS_TEST_TMPDIR/stub/n")" = 2 ]
  [ -z "$(ls "$R/.orca/objectives")" ]
  ! git -C "$R/main" rev-parse -q --verify refs/heads/feature/alpha
  new_objective alpha
  [ -f "$D/spec.md" ] && [ -f "$D/phases.md" ]
}

@test "new: --idea writes the idea verbatim under ## Idea, from a file or stdin" {
  printf 'add `dark mode` to $HOME\n\nsecond paragraph\n\n\n' >"$BATS_TEST_TMPDIR/idea"
  run orca objective new "$R" alpha main --idea "$BATS_TEST_TMPDIR/idea"
  [ "$status" -eq 0 ]
  D="$(frame_value dir)"
  [ "$(sed -n '/^## Idea$/,$p' "$D/objective.md"; echo x)" = "$(printf '## Idea\n\nadd `dark mode` to $HOME\n\nsecond paragraph\nx')" ]
  run bash -c "printf 'from stdin\n' | bash '$SCRIPTS/orca.sh' objective new '$R' beta main --idea -"
  [ "$status" -eq 0 ]
  D="$(frame_value dir)"
  [ "$(sed -n '/^## Idea$/,$p' "$D/objective.md"; echo x)" = "$(printf '## Idea\n\nfrom stdin\nx')" ]
}

@test "new: an unreadable idea or a stray option fails BAD_ARGS, writing nothing" {
  run orca objective new "$R" alpha main --idea "$BATS_TEST_TMPDIR/missing"
  assert_fail_reason BAD_ARGS
  run orca objective new "$R" alpha main --notes x
  assert_fail_reason BAD_ARGS
  [ -z "$(ls "$R/.orca/objectives" 2>/dev/null)" ]
  run git -C "$R" rev-parse -q --verify refs/heads/feature/alpha
  [ "$status" -ne 0 ]
}

# ---- open -------------------------------------------------------------

@test "open: claims, creates the worktree off the base, frames the list line" {
  new_objective alpha
  git -C "$R/main" commit -q --allow-empty -m 'trunk moves after new'
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  has_line $'OBJECTIVE:\t'"$D"$'\talpha\tdiscussing\topen:0\tpending:0\tblocked:0\tfollowups:0\towner:mine'
  [ "$(frame_value claim)" = claimed ]
  [ "$(frame_value arrival)" = branch_resumed ]
  [ "$(frame_value worktree)" = "$R/orca-alpha" ]
  [ "$(frame_value branch)" = feature/alpha ]
  # the worktree starts at the base commit recorded by new, not today's trunk
  local base
  base="$(sed -n 's/^\*\*Base commit:\*\* `\(.*\)`$/\1/p' "$D/objective.md")"
  [ "$(frame_value base)" = "$base" ]
  [ "$(frame_value head)" = "$base" ]
  [ "$(git -C "$R/orca-alpha" rev-parse HEAD)" = "$base" ]
  [ "$(git -C "$R/orca-alpha" symbolic-ref --short HEAD)" = feature/alpha ]
  grep -qx 'session=sess-mine' "$D/owner"
  grep -qx "host=$(hostname)" "$D/owner"
  grep -qx 'machine=test-machine' "$D/owner"
  grep -qE '^pid=[0-9]+$' "$D/owner"
  grep -q '^pidstart=' "$D/owner"
  grep -q '^taken=' "$D/owner"
}

@test "open and phase-start provision nothing: no secrets, no setup run, no setup keys" {
  mkdir -p "$R/.orca/secrets"
  echo 'SECRET=1' >"$R/.orca/secrets/.env"
  printf 'echo "provisioned $ORCA_ARRIVAL" >>prov.log\n' >"$BATS_TEST_TMPDIR/cand"
  ( cd "$R/main" && bash "$SCRIPTS/orca.sh" setup install "$BATS_TEST_TMPDIR/cand" --sources - ) >/dev/null
  new_objective alpha
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value arrival)" = branch_resumed ]
  [ ! -e "$R/orca-alpha/.env" ] && [ ! -L "$R/orca-alpha/.env" ]
  [ ! -e "$R/orca-alpha/prov.log" ]
  ! printf '%s\n' "$output" | grep -qE '^(LINKED|SETUP|SETUP_TAIL):|^setup' || return 1
  decision D1 decided 'Per key?'
  phase P1 pending 'Bucket'
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  [ "$(frame_value arrival)" = reused ]
  [ ! -e "$R/orca-alpha/prov.log" ]
  ! printf '%s\n' "$output" | grep -qE '^(LINKED|SETUP|SETUP_TAIL):|^setup' || return 1
  # provisioning is the caller's own call, with the arrival the frame named
  run orca provision "$R/orca-alpha" reused
  [ "$status" -eq 0 ]
  [ -L "$R/orca-alpha/.env" ]
  [ "$(cat "$R/orca-alpha/prov.log")" = 'provisioned reused' ]
}

@test "open: run twice is reused and kept, the owner file untouched" {
  new_objective alpha
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  cp "$D/owner" "$BATS_TEST_TMPDIR/owner.before"
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value claim)" = kept ]
  [ "$(frame_value arrival)" = reused ]
  cmp "$D/owner" "$BATS_TEST_TMPDIR/owner.before"
}

@test "open and phase-start: a saved worktree on another branch, detached, or not a worktree is WORKTREE_MISMATCH" {
  new_objective alpha
  decision D1 decided 'Per key?'
  phase P1 pending 'Bucket'
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  local W="$R/orca-alpha"
  git -C "$W" checkout -q -b elsewhere
  run orca objective open "$D"
  assert_fail_reason WORKTREE_MISMATCH
  [[ "$output" == *'elsewhere checked out, not feature/alpha'* ]] || return 1
  run orca objective phase-start "$D" P1
  assert_fail_reason WORKTREE_MISMATCH
  grep -qx '\*\*State:\*\* pending' "$D/phases.md"
  [ ! -e "$D/phases/P1" ]
  git -C "$W" checkout -q --detach
  run orca objective phase-start "$D" P1
  assert_fail_reason WORKTREE_MISMATCH
  [[ "$output" == *'a detached HEAD'* ]] || return 1
  # back on its branch, both pass
  git -C "$W" checkout -q feature/alpha
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  [ "$(frame_value arrival)" = reused ]
  # a plain directory where the worktree should be
  new_objective beta
  mkdir -p "$R/orca-beta"
  run orca objective open "$D"
  assert_fail_reason WORKTREE_MISMATCH
  [[ "$output" == *'not a git worktree root'* ]] || return 1
  [ ! -e "$R/orca-beta/.git" ]
}

@test "open: a hand-deleted worktree resumes on its branch" {
  new_objective alpha
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  rm -rf "$R/orca-alpha"
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value arrival)" = branch_resumed ]
  [ -d "$R/orca-alpha" ]
}

@test "open: a live other session's claim is OWNED_ELSEWHERE — nothing done" {
  new_objective alpha
  SPID="$(live_proc)"
  write_owner "$D" sess-other "$SPID" "$(ps -o lstart= -p "$SPID")"
  cp "$D/owner" "$BATS_TEST_TMPDIR/owner.before"
  run orca objective open "$D"
  assert_fail_reason OWNED_ELSEWHERE
  [[ "$output" == *sess-other* ]] || return 1
  cmp "$D/owner" "$BATS_TEST_TMPDIR/owner.before"
  [ ! -e "$R/orca-alpha" ]
  run orca objective list "$R"
  has_line $'OBJECTIVE:\t'"$D"$'\talpha\tdiscussing\topen:0\tpending:0\tblocked:0\tfollowups:0\towner:live'
}

@test "open: another machine's claim reads unknown and is never taken" {
  new_objective alpha
  printf 'session=sess-other\nhost=%s\nmachine=elsewhere\npid=%s\npidstart=x\ntaken=t\n' "$(hostname)" "$$" >"$D/owner"
  run orca objective open "$D"
  assert_fail_reason OWNED_ELSEWHERE
  grep -qx 'session=sess-other' "$D/owner"
  run orca objective list "$R"
  has_line $'OBJECTIVE:\t'"$D"$'\talpha\tdiscussing\topen:0\tpending:0\tblocked:0\tfollowups:0\towner:unknown'
}

@test "open: a legacy claim without machine= is judged by host= — another host unknown, this host live" {
  new_objective alpha
  printf 'session=sess-other\nhost=elsewhere.invalid\npid=1234\npidstart=x\ntaken=t\n' >"$D/owner"
  run orca objective open "$D"
  assert_fail_reason OWNED_ELSEWHERE
  grep -qx 'session=sess-other' "$D/owner"
  SPID="$( (sleep 60 >/dev/null 2>&1 & echo $!) )"
  printf 'session=sess-other\nhost=%s\npid=%s\npidstart=%s\ntaken=t\n' \
    "$(hostname)" "$SPID" "$(ps -o lstart= -p "$SPID")" >"$D/owner"
  run orca objective list "$R"
  has_line $'OBJECTIVE:\t'"$D"$'\talpha\tdiscussing\topen:0\tpending:0\tblocked:0\tfollowups:0\towner:live'
}

@test "open: this machine's claim under another network's hostname — live is OWNED_ELSEWHERE, stale is stolen" {
  new_objective alpha
  SPID="$( (sleep 60 >/dev/null 2>&1 & echo $!) )"
  printf 'session=sess-other\nhost=elsewhere.invalid\nmachine=%s\npid=%s\npidstart=%s\ntaken=t\n' \
    "$ORCA_MACHINE_ID" "$SPID" "$(ps -o lstart= -p "$SPID")" >"$D/owner"
  run orca objective list "$R"
  has_line $'OBJECTIVE:\t'"$D"$'\talpha\tdiscussing\topen:0\tpending:0\tblocked:0\tfollowups:0\towner:live'
  run orca objective open "$D"
  assert_fail_reason OWNED_ELSEWHERE
  printf 'session=sess-other\nhost=elsewhere.invalid\nmachine=%s\npid=%s\npidstart=%s\ntaken=t\n' \
    "$ORCA_MACHINE_ID" "$SPID" "not the real lstart" >"$D/owner"
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value claim)" = stolen ]
  grep -qx 'session=sess-mine' "$D/owner"
}

@test "open: a stale claim is taken over without asking, and the frame says so" {
  new_objective alpha
  # stale: a live pid whose recorded start time does not match (pid reuse shape)
  write_owner "$D" sess-other "$$" "not the real lstart"
  run orca objective list "$R"
  has_line $'OBJECTIVE:\t'"$D"$'\talpha\tdiscussing\topen:0\tpending:0\tblocked:0\tfollowups:0\towner:stale'
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value claim)" = stolen ]
  [ "$(frame_value arrival)" = branch_resumed ]
  grep -qx 'session=sess-mine' "$D/owner"
}

@test "open: this session's claim with a dead process is refreshed, not refused" {
  new_objective alpha
  write_owner "$D" sess-mine "$$" "not the real lstart"
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value claim)" = claimed ]
  ! grep -q 'not the real lstart' "$D/owner"
}

@test "open: a claim this session's own process holds under another session id (a /clear) reads stale and is taken over" {
  new_objective alpha
  SPID="$(live_proc)"
  write_owner "$D" sess-cleared "$SPID" "$(ps -o lstart= -p "$SPID")"
  # from any other process it is a live session's claim
  run orca objective list "$R"
  has_line $'OBJECTIVE:\t'"$D"$'\talpha\tdiscussing\topen:0\tpending:0\tblocked:0\tfollowups:0\towner:live'
  run orca objective open "$D"
  assert_fail_reason OWNED_ELSEWHERE
  # from that process, under the id it goes on with, the claiming session is gone
  export ORCA_SESSION_PID="$SPID"
  run orca objective list "$R"
  has_line $'OBJECTIVE:\t'"$D"$'\talpha\tdiscussing\topen:0\tpending:0\tblocked:0\tfollowups:0\towner:stale'
  run orca objective current "$R"
  [ "$(frame_value dir)" = none ]
  run orca objective idle "$D"
  assert_fail_reason NOT_OWNER
  [[ "$output" == *'owner: stale'* ]] || return 1
  # with no session id to compare against, nothing is judged gone
  CLAUDE_CODE_SESSION_ID='' run orca objective list "$R"
  has_line $'OBJECTIVE:\t'"$D"$'\talpha\tdiscussing\topen:0\tpending:0\tblocked:0\tfollowups:0\towner:live'
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value claim)" = stolen ]
  grep -qx 'session=sess-mine' "$D/owner"
  grep -qx "pid=$SPID" "$D/owner"
  run orca objective list "$R"
  has_line $'OBJECTIVE:\t'"$D"$'\talpha\tdiscussing\topen:0\tpending:0\tblocked:0\tfollowups:0\towner:mine'
}

@test "open: no session id, an archived objective, a bad dir fail typed with nothing written" {
  new_objective alpha
  CLAUDE_CODE_SESSION_ID='' run orca objective open "$D"
  assert_fail_reason NO_SESSION_ID
  [ ! -e "$D/owner" ]
  printf 'state=abandoned\n' >"$D/archived"
  run orca objective open "$D"
  assert_fail_reason ARCHIVED
  [ ! -e "$D/owner" ]
  [ ! -e "$R/orca-alpha" ]
  run orca objective open "$R/.orca"
  assert_fail_reason BAD_DIR
  mkdir -p "$R/.orca/objectives/not-an-objective"
  run orca objective open "$R/.orca/objectives/not-an-objective"
  assert_fail_reason BAD_DIR
  run orca objective open relative/path
  assert_fail_reason BAD_DIR
  run orca objective open "$D" --force
  assert_fail_reason BAD_ARGS
  run orca objective open "$D" --steal
  assert_fail_reason BAD_ARGS
}

# lock_ref — the objective's claim lock ref; lock_by <pid> <lstart> — a
# claim lock held by that process, on this machine; lock_held — the lock
# exists; lock_blob <pid> <lstart> [<machine>] — the blob such a holder
# writes.
lock_ref() { printf 'refs/orca/claim/%s' "${D##*/}"; }
lock_blob() {
  printf '%s\t%s\t%s' "${3:-$ORCA_MACHINE_ID}" "$1" "$2" | git -C "$R/main" hash-object -w --stdin
}
lock_by() {
  git -C "$R/main" update-ref "$(lock_ref)" "$(lock_blob "$1" "$2")"
}
lock_held() { git -C "$R/main" rev-parse -q --verify "$(lock_ref)" >/dev/null; }

@test "open: two sessions opening at once — exactly one claims, the other is OWNED_ELSEWHERE" {
  new_objective alpha
  local n
  # each session in a process of its own
  SPID="$(live_proc)" SPID2="$(live_proc)"
  for n in 1 2 3; do
    rm -f "$D/owner" "$BATS_TEST_TMPDIR"/[ab].rc
    ( rc=0; ORCA_SESSION_PID=$SPID CLAUDE_CODE_SESSION_ID=sess-a bash "$SCRIPTS/orca.sh" objective open "$D" >"$BATS_TEST_TMPDIR/a.out" 2>&1 || rc=$?; echo "$rc" >"$BATS_TEST_TMPDIR/a.rc" ) &
    local pa=$!
    ( rc=0; ORCA_SESSION_PID=$SPID2 CLAUDE_CODE_SESSION_ID=sess-b bash "$SCRIPTS/orca.sh" objective open "$D" >"$BATS_TEST_TMPDIR/b.out" 2>&1 || rc=$?; echo "$rc" >"$BATS_TEST_TMPDIR/b.rc" ) &
    local pb=$!
    wait "$pa" "$pb" || true
    local winner loser
    if [ "$(cat "$BATS_TEST_TMPDIR/a.rc")" = 0 ]; then winner=a loser=b; else winner=b loser=a; fi
    [ "$(cat "$BATS_TEST_TMPDIR/$winner.rc")" = 0 ] || { cat "$BATS_TEST_TMPDIR"/*.out >&2; return 1; }
    [ "$(cat "$BATS_TEST_TMPDIR/$loser.rc")" = 1 ] || { cat "$BATS_TEST_TMPDIR"/*.out >&2; return 1; }
    grep -q $'^FAIL:\tOWNED_ELSEWHERE\t' "$BATS_TEST_TMPDIR/$loser.out"
    grep -qx "session=sess-$winner" "$D/owner"
    ! lock_held
  done
}

@test "open: a claim lock held by a live process waits, then CLAIM_BUSY with nothing written" {
  new_objective alpha
  SPID="$( (sleep 60 >/dev/null 2>&1 & echo $!) )"
  lock_by "$SPID" "$(ps -o lstart= -p "$SPID")"
  ORCA_OBJ_LOCK_TRIES=2 run orca objective open "$D"
  assert_fail_reason CLAIM_BUSY
  [ ! -e "$D/owner" ] && [ ! -e "$R/orca-alpha" ]
  lock_held
  ORCA_OBJ_LOCK_TRIES=2 run orca objective archive "$D" --abandon
  assert_fail_reason CLAIM_BUSY
}

@test "open: a claim lock left by a gone process is cleared and the claim proceeds" {
  new_objective alpha
  # stale: a live pid whose recorded start time does not match
  lock_by "$$" "not the real lstart"
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value claim)" = claimed ]
  ! lock_held
  # and the archive's lock goes on a typed failure too
  run orca objective archive "$D"
  assert_fail_reason NOT_LANDED
  ! lock_held
}

@test "open: a claim lock left by a dead pid — another machine's is waited on, this machine's is recovered" {
  new_objective alpha
  sleep 0.01 &
  local dpid=$!
  wait "$dpid"
  git -C "$R/main" update-ref "$(lock_ref)" "$(lock_blob "$dpid" gone elsewhere)"
  ORCA_OBJ_LOCK_TRIES=2 run orca objective open "$D"
  assert_fail_reason CLAIM_BUSY
  [[ "$output" == *elsewhere* ]] || return 1
  [ ! -e "$D/owner" ]
  lock_held
  lock_by "$dpid" gone
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value claim)" = claimed ]
  ! lock_held
}

# behind_lock <cmd...> — run an objective verb in the background while a
# live process holds the claim lock; the caller releases it with
# release_lock and collects the result with behind_result.
behind_lock() {
  SPID="$( (sleep 60 >/dev/null 2>&1 & echo $!) )"
  lock_by "$SPID" "$(ps -o lstart= -p "$SPID")"
  ( rc=0; ORCA_OBJ_LOCK_TRIES=200 bash "$SCRIPTS/orca.sh" "$@" >"$BATS_TEST_TMPDIR/behind.out" 2>&1 || rc=$?
    echo "$rc" >"$BATS_TEST_TMPDIR/behind.rc" ) &
  BPID=$!
  # time for it to pass its argument checks and start waiting on the lock
  perl -e 'select(undef,undef,undef,1.0)'
}
release_lock() { git -C "$R/main" update-ref -d "$(lock_ref)"; wait "$BPID" || true; output="$(cat "$BATS_TEST_TMPDIR/behind.out")"; status="$(cat "$BATS_TEST_TMPDIR/behind.rc")"; }

@test "open: an open waiting behind an archive is ARCHIVED once it gets the lock — no claim, no worktree" {
  new_objective alpha
  behind_lock objective open "$D"
  # the archive it waited on finishes: the archived file is written
  printf 'state=abandoned\ndate=d\ntip=-\nnote=\n' >"$D/archived"
  release_lock
  [ "$status" -eq 1 ]
  assert_fail_reason ARCHIVED
  [ ! -e "$D/owner" ] && [ ! -e "$R/orca-alpha" ]
  [ "$(git -C "$R/main" rev-parse refs/heads/feature/alpha)" = "$(git -C "$R/main" rev-parse main)" ]
}

@test "archive: an archive waiting behind another one is a no-op once it gets the lock" {
  opened alpha
  behind_lock objective archive "$D" --abandon --note second
  printf 'state=landed\ndate=d\ntip=-\nnote=first\n' >"$D/archived"
  cp "$D/archived" "$BATS_TEST_TMPDIR/archived.before"
  release_lock
  [ "$status" -eq 0 ]
  [ "$(frame_value already)" = yes ]
  [ "$(frame_value state)" = archived ]
  cmp "$D/archived" "$BATS_TEST_TMPDIR/archived.before"
  # nothing was removed by the waiting archive
  [ -d "$W" ]
}

@test "unarchive: waits on the claim lock, and one behind an unarchive is a no-op" {
  opened alpha
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  behind_lock objective unarchive "$D"
  rm -f "$D/archived"
  release_lock
  [ "$status" -eq 0 ]
  [ "$(frame_value restored)" = no ]
  ! git -C "$R/main" rev-parse -q --verify refs/heads/feature/alpha
}

@test "open: contenders recovering one stale lock at once — exactly one claims" {
  new_objective alpha
  local n x pids
  # each session in a process of its own
  for x in a b c d; do SPIDS="${SPIDS:-} $(live_proc)"; done
  for n in 1 2; do
    rm -f "$D/owner" "$BATS_TEST_TMPDIR"/[abcd].rc
    lock_by "$$" "not the real lstart"
    pids=""
    set -- $SPIDS
    for x in a b c d; do
      ( rc=0; ORCA_SESSION_PID=$1 CLAUDE_CODE_SESSION_ID=sess-$x bash "$SCRIPTS/orca.sh" objective open "$D" \
          >"$BATS_TEST_TMPDIR/$x.out" 2>&1 || rc=$?
        echo "$rc" >"$BATS_TEST_TMPDIR/$x.rc" ) &
      pids="$pids $!"
      shift
    done
    # shellcheck disable=SC2086
    wait $pids || true
    [ "$(cat "$BATS_TEST_TMPDIR"/[abcd].rc | grep -c '^0$')" -eq 1 ] || { cat "$BATS_TEST_TMPDIR"/[abcd].out >&2; return 1; }
    [ "$(grep -l $'^FAIL:\tOWNED_ELSEWHERE\t' "$BATS_TEST_TMPDIR"/[abcd].out | wc -l | tr -d ' ')" -eq 3 ]
    ! lock_held
  done
}

@test "open: a claim moves this session off its previous objective" {
  new_objective alpha
  local a="$D"
  new_objective beta
  local b="$D"
  run orca objective open "$a"
  [ "$status" -eq 0 ]
  run orca objective open "$b"
  [ "$status" -eq 0 ]
  [ ! -e "$a/owner" ]
  run orca objective current "$R"
  [ "$(frame_value dir)" = "$b" ]
}

# ---- current ----------------------------------------------------------

@test "idle: this session's objective with no active phase passes; another session's, none, or an active phase does not" {
  new_objective alpha
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  run orca objective idle "$D"
  assert_fail_reason NOT_OWNER
  [[ "$output" == *'owner: none'* ]] || return 1
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  run orca objective idle "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value state)" = verify ]
  CLAUDE_CODE_SESSION_ID=sess-other run orca objective idle "$D"
  assert_fail_reason NOT_OWNER
  [[ "$output" == *'session sess-mine'* ]] || return 1
  phase P2 active 'Middleware'
  run orca objective idle "$D"
  assert_fail_reason PHASE_ACTIVE
  CLAUDE_CODE_SESSION_ID='' run orca objective idle "$D"
  assert_fail_reason NO_SESSION_ID
}

@test "idle: a blocked phase, or a restarted one waiting with its base, refuses too — a commit then would fall inside that base" {
  new_objective alpha
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  decision D1 decided 'Per key?'
  phase P1 pending 'Store'
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  decision D2 open 'Which store?'
  run orca objective phase-block "$D" P1 D2
  [ "$status" -eq 0 ]
  run orca objective idle "$D"
  assert_fail_reason PHASE_BLOCKED
  sed -i.bak 's/^\*\*State:\*\* open$/**State:** decided/' "$D/decisions.md"
  mkdir -p "$D/plan"
  P="$D/plan/proposed.md"
  printf '# Phases\n' >"$P"
  block "$P" P1 pending 'Store, decided' 'D1, D2'
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ] || { echo "$output" >&2; return 1; }
  run orca objective idle "$D"
  assert_fail_reason RESTART_PENDING
  [[ "$output" == *'P1 restarts from its earlier base'* ]] || return 1
}

@test "current: none, then the owned objective; another session's claim and archived ones are not current" {
  new_objective alpha
  run orca objective current "$R"
  [ "$status" -eq 0 ]
  [ "$(frame_value dir)" = none ]
  write_owner "$D" sess-other "$$" x
  run orca objective current "$R"
  [ "$(frame_value dir)" = none ]
  write_owner "$D" sess-mine "$$" x
  run orca objective current "$R/main"
  [ "$(frame_value dir)" = "$D" ]
  printf 'state=landed\n' >"$D/archived"
  run orca objective current "$R"
  [ "$(frame_value dir)" = none ]
  CLAUDE_CODE_SESSION_ID='' run orca objective current "$R"
  assert_fail_reason NO_SESSION_ID
}

# ---- release ----------------------------------------------------------

@test "release: removes only the owner files naming the session, archived ones included; nothing left is a no-op" {
  new_objective alpha
  local a="$D"
  new_objective beta
  local b="$D"
  new_objective gamma
  local c="$D"
  write_owner "$a" sess-gone 1 x
  write_owner "$b" sess-other 1 x
  write_owner "$c" sess-gone 1 x
  printf 'state=abandoned\n' >"$c/archived"
  run orca objective release "$R" --session sess-gone
  [ "$status" -eq 0 ]
  [ "$(frame_value released)" = 2 ]
  [ ! -e "$a/owner" ] && [ ! -e "$c/owner" ]
  grep -qx 'session=sess-other' "$b/owner"
  D="$a"; ! lock_held
  run orca objective release "$R" --session sess-gone
  [ "$status" -eq 0 ]
  [ "$(frame_value released)" = 0 ]
  # without --session: this session's own claims
  write_owner "$a" sess-mine 1 x
  run orca objective release "$R/main"
  [ "$status" -eq 0 ]
  [ "$(frame_value released)" = 1 ]
  [ ! -e "$a/owner" ]
  grep -qx 'session=sess-other' "$b/owner"
  CLAUDE_CODE_SESSION_ID='' run orca objective release "$R"
  assert_fail_reason NO_SESSION_ID
  CLAUDE_CODE_SESSION_ID='' run orca objective release "$R" --session sess-other
  [ "$status" -eq 0 ]
  [ "$(frame_value released)" = 1 ]
  [ ! -e "$b/owner" ]
  run orca objective release "$R" --session
  assert_fail_reason BAD_ARGS
  run orca objective release "$R" --session ''
  assert_fail_reason BAD_ARGS
  run orca objective release "$R" --steal x
  assert_fail_reason BAD_ARGS
}

@test "release: waits on the claim lock, then keeps a claim another session took meanwhile" {
  new_objective alpha
  write_owner "$D" sess-gone 1 x
  behind_lock objective release "$R" --session sess-gone
  write_owner "$D" sess-other 1 x
  release_lock
  [ "$status" -eq 0 ]
  [ "$(frame_value released)" = 0 ]
  grep -qx 'session=sess-other' "$D/owner"
  # unchallenged, it removes the claim
  write_owner "$D" sess-gone 1 x
  behind_lock objective release "$R" --session sess-gone
  release_lock
  [ "$status" -eq 0 ]
  [ "$(frame_value released)" = 1 ]
  [ ! -e "$D/owner" ]
}

@test "release: a claim lock held past the wait is CLAIM_BUSY, the claim kept" {
  new_objective alpha
  write_owner "$D" sess-gone 1 x
  SPID="$(live_proc)"
  lock_by "$SPID" "$(ps -o lstart= -p "$SPID")"
  ORCA_OBJ_LOCK_TRIES=2 run orca objective release "$R" --session sess-gone
  assert_fail_reason CLAIM_BUSY
  grep -qx 'session=sess-gone' "$D/owner"
}

# ---- list: derived states ---------------------------------------------

@test "list: discussing with no phases or with an open decision" {
  new_objective alpha
  state_is discussing
  decision D1 decided 'Per key?'
  phase P1 pending 'Bucket'
  state_is ready
  decision D2 open 'Where do bodies come from?'
  state_is discussing
  [ "$(list_line | cut -f5)" = open:1 ]
}

@test "list: planning, ready, active, blocked, idle" {
  new_objective alpha
  decision D1 decided 'Per key?'
  mkdir -p "$D/plan"
  echo proposal >"$D/plan/proposed.md"
  state_is planning
  rm "$D/plan/proposed.md"
  phase P1 done 'Bucket'
  phase P2 pending 'Middleware'
  state_is ready
  sed -i.bak 's/^\*\*State:\*\* pending$/**State:** active/' "$D/phases.md"
  state_is active
  sed -i.bak 's/^\*\*State:\*\* active$/**State:** blocked/' "$D/phases.md"
  printf '**Blocked on:** D2\n' >>"$D/phases.md"
  decision D2 open 'Which store?'
  state_is blocked
  [ "$(list_line | cut -f7)" = blocked:1 ]
  # decided and a new proposal written: replanning
  sed -i.bak 's/^\*\*State:\*\* open$/**State:** decided/' "$D/decisions.md"
  echo proposal >"$D/plan/proposed.md"
  state_is planning
  rm "$D/plan/proposed.md"
  sed -i.bak 's/^\*\*State:\*\* blocked$/**State:** done/' "$D/phases.md"
  # every phase done: verify until a final verification covers the last one
  state_is verify
  printf '# Report: alpha\n\n**Deliverable state:** verified\n**Final verification:** pass after P1 (0123456)\n' >"$D/report.md"
  state_is verify
  sed -i.bak 's/after P1/after P2/' "$D/report.md"
  state_is idle
  sed -i.bak 's/pass after P2/fail after P2/' "$D/report.md"
  state_is idle
  sed -i.bak 's/fail after P2/later after P2/' "$D/report.md"
  state_is verify
}

@test "list: landed once the branch moved and merged into trunk; archived and abandoned only with --all" {
  new_objective alpha
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  # every phase done but the branch still at its base: never landed
  state_is verify
  echo work >"$R/orca-alpha/work.txt"
  git -C "$R/orca-alpha" add work.txt
  git -C "$R/orca-alpha" commit -qm 'add work'
  state_is verify
  git -C "$R/main" merge -q --no-ff -m 'land alpha' feature/alpha
  state_is landed
  printf 'state=landed\ndate=2026-11-03\n' >"$D/archived"
  state_is archived
  run orca objective list "$R"
  [ "$status" -eq 0 ]
  refute_line $'OBJECTIVE:\t'"$D"
  new_objective beta
  printf 'state=abandoned\n' >"$D/archived"
  state_is abandoned
}

@test "list: counts open follow-ups, a decision citing one takes it; owner none" {
  new_objective alpha
  phase P1 done 'Bucket'
  phase P2 pending 'Middleware'
  phase P3 blocked 'Docs' D2
  decision D1 decided 'Per key?' F2
  decision D2 open 'Which store?'
  cat >"$D/report.md" <<'EOF'
# Report: alpha

## Phases

### P1 — Bucket — 0123456

## Follow-ups

- F1 · P1 · out of scope · a — x.sh
- F2 · P1 · gap · b — why
- F3 · P1 · left unfixed (Medium) · c — reason

## Landing
- F9 · not a follow-up, wrong section
EOF
  run orca objective list "$R"
  [ "$status" -eq 0 ]
  has_line $'OBJECTIVE:\t'"$D"$'\talpha\tblocked\topen:1\tpending:1\tblocked:1\tfollowups:2\towner:none'
}

@test "list: one line per objective, oldest first; nothing for a repo without objectives" {
  run orca objective list "$R"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  mkdir -p "$R/.orca/objectives/20250101-000000-older" "$R/.orca/objectives/stray"
  cp /dev/null "$R/.orca/objectives/20250101-000000-older/objective.md"
  new_objective newer
  run orca objective list "$R"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" = 2 ]
  [ "$(printf '%s\n' "$output" | head -1 | cut -f3)" = older ]
  [ "$(printf '%s\n' "$output" | tail -1 | cut -f3)" = newer ]
  run orca objective list "$R" --everything
  assert_fail_reason BAD_ARGS
}

# ---- spec.md: the split and its migration -------------------------------

# legacy_objective <slug> — an objective as `new` wrote it before the
# split: the three sections at the end of objective.md, no spec.md.
legacy_objective() {
  new_objective "$1"
  rm "$D/spec.md"
  printf '\nMake it so.\n\n## Outcome\n\nRoutes answer 429.\nMore outcome.\n\n## Non-goals\n\n- No UI.\n\n## Constraints\n\n- bash 3.2\n' >>"$D/objective.md"
}

legacy_spec='# Spec

## Outcome

Routes answer 429.
More outcome.

## Non-goals

- No UI.

## Constraints

- bash 3.2

## Design'

@test "open: an objective from before the split is migrated once" {
  legacy_objective alpha
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value spec)" = migrated ]
  printf '%s\n' "$legacy_spec" | cmp - "$D/spec.md"
  [ "$(sed -n '/^## Idea$/,$p' "$D/objective.md"; echo x)" = "$(printf '## Idea\n\nMake it so.\nx')" ]
  ! grep -q '^## Outcome\|^## Non-goals\|^## Constraints' "$D/objective.md" || return 1
  grep -qx '# alpha' "$D/objective.md"
  grep -qx '\*\*Branch:\*\* `feature/alpha`' "$D/objective.md"
  [ ! -e "$D/spec.md.migrating" ]
  local md spec
  md="$(cat "$D/objective.md")" spec="$(cat "$D/spec.md")"
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value spec)" = present ]
  [ "$(cat "$D/objective.md")" = "$md" ]
  [ "$(cat "$D/spec.md")" = "$spec" ]
}

@test "open: a missing spec.md with nothing to migrate is created" {
  new_objective alpha
  local md
  md="$(cat "$D/objective.md")"
  rm "$D/spec.md"
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value spec)" = created ]
  printf '# Spec\n\n## Outcome\n\n## Non-goals\n\n## Constraints\n\n## Design\n' | cmp - "$D/spec.md"
  [ "$(cat "$D/objective.md"; echo x)" = "${md}
x" ]
  # an unarchived-era objective whose spec.md is not a regular file is refused
  rm "$D/spec.md" && mkdir "$D/spec.md"
  run orca objective open "$D"
  assert_fail_reason WRITE_ERROR
}

@test "migration: a spec.md.migrating left by an interrupted move is SPEC_INTERRUPTED everywhere, nothing touched; the hand fix it names opens" {
  legacy_objective alpha
  decision D1 decided 'Per key?'
  phase P1 pending 'First'
  mkdir -p "$D/plan"
  printf '# Phases\n\n## P1 — First\n**State:** pending\n**Source:** plan\n**Decisions:** D1\n**Goal:** g\n**Acceptance:**\n- a\n' >"$D/plan/proposed.md"
  printf '## P1 — Small\n**State:** pending\n**Source:** loop\n**Decisions:** none\n**Goal:** g\n**Acceptance:**\n- a\n' >"$BATS_TEST_TMPDIR/block"
  # whatever the staged file holds — the right text, nothing, or an
  # unreadable file — and whether or not objective.md was already cut
  local staged
  for staged in right empty unreadable; do
    case "$staged" in
      right) printf '%s\n' "$legacy_spec" >"$D/spec.md.migrating" ;;
      empty) : >"$D/spec.md.migrating" ;;
      unreadable) printf '%s\n' "$legacy_spec" >"$D/spec.md.migrating"; chmod 000 "$D/spec.md.migrating" ;;
    esac
    cp "$D/objective.md" "$BATS_TEST_TMPDIR/md.before"
    run orca objective open "$D"
    assert_fail_reason SPEC_INTERRUPTED
    [[ "$output" == *"$D/spec.md.migrating"* ]] || return 1
    run orca objective plan-accept "$D" --check
    assert_fail_reason SPEC_INTERRUPTED
    run orca objective phase-add "$D" "$BATS_TEST_TMPDIR/block"
    assert_fail_reason SPEC_INTERRUPTED
    run orca objective phase-start "$D" P1
    assert_fail_reason SPEC_INTERRUPTED
    cmp "$D/objective.md" "$BATS_TEST_TMPDIR/md.before"
    [ ! -e "$D/spec.md" ] && [ -f "$D/spec.md.migrating" ] && [ ! -e "$R/orca-alpha" ]
    ! lock_held
    chmod 644 "$D/spec.md.migrating"
    rm "$D/spec.md.migrating"
  done
  # the read-only verbs still answer
  run orca objective digest "$D"
  [ "$status" -eq 0 ]
  has_line 'Outcome: Routes answer 429.'
  # by hand, as the detail says: objective.md still ends in the
  # sections, so the staged file goes and the next open moves them
  printf 'half\n' >"$D/spec.md.migrating"
  run orca objective open "$D"
  assert_fail_reason SPEC_INTERRUPTED
  [[ "$output" == *"delete $D/spec.md.migrating"* ]] || return 1
  rm "$D/spec.md.migrating"
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value spec)" = migrated ]
  printf '%s\n' "$legacy_spec" | cmp - "$D/spec.md"
}

@test "migration: an already-cut objective.md beside spec.md.migrating is SPEC_INTERRUPTED; renaming the staged file keeps an idea with its own \"## Outcome\" byte for byte" {
  new_objective alpha
  rm "$D/spec.md"
  printf '\nThe idea.\n\n## Outcome\n\nthe idea'"'"'s own heading\n' >>"$D/objective.md"
  printf '%s\n' "$legacy_spec" >"$D/spec.md.migrating"
  cp "$D/objective.md" "$BATS_TEST_TMPDIR/md.before"
  run orca objective open "$D"
  assert_fail_reason SPEC_INTERRUPTED
  [[ "$output" == *"rename it to spec.md"* ]] || return 1
  run orca objective phase-add "$D" "$BATS_TEST_TMPDIR/none"
  assert_fail_reason SPEC_INTERRUPTED
  cmp "$D/objective.md" "$BATS_TEST_TMPDIR/md.before"
  printf '%s\n' "$legacy_spec" | cmp - "$D/spec.md.migrating"
  [ ! -e "$D/spec.md" ]
  # the staged file is the only copy: it becomes the spec
  mv "$D/spec.md.migrating" "$D/spec.md"
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value spec)" = present ]
  cmp "$D/objective.md" "$BATS_TEST_TMPDIR/md.before"
  printf '%s\n' "$legacy_spec" | cmp - "$D/spec.md"
  run orca objective digest "$D"
  has_line 'Outcome: Routes answer 429.'
}

@test "migration: an idea ending in the very sections the skeleton holds loses only the last set, once" {
  new_objective alpha
  rm "$D/spec.md"
  printf '\nThe idea.\n\n## Outcome\n\n## Non-goals\n\n## Constraints\n\n## Outcome\n\n## Non-goals\n\n## Constraints\n' >>"$D/objective.md"
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value spec)" = migrated ]
  printf '# Spec\n\n## Outcome\n\n## Non-goals\n\n## Constraints\n\n## Design\n' | cmp - "$D/spec.md"
  [ "$(sed -n '/^## Idea$/,$p' "$D/objective.md"; echo x)" = "$(printf '## Idea\n\nThe idea.\n\n## Outcome\n\n## Non-goals\n\n## Constraints\nx')" ]
}

@test "migration: an objective.md it cannot read, or that is a symlink, is WRITE_ERROR and loses nothing" {
  [ "$(id -u)" -ne 0 ] || skip "root reads every file"
  legacy_objective alpha
  decision D1 decided 'Per key?'
  phase P1 pending 'First'
  cp "$D/objective.md" "$BATS_TEST_TMPDIR/md.before"
  chmod 000 "$D/objective.md"
  run orca objective phase-start "$D" P1
  chmod 644 "$D/objective.md"
  assert_fail_reason WRITE_ERROR
  cmp "$D/objective.md" "$BATS_TEST_TMPDIR/md.before"
  [ ! -e "$D/spec.md" ] && [ ! -e "$D/spec.md.migrating" ]
  ! lock_held
  # a symlinked objective.md is never replaced by a regular file
  mv "$D/objective.md" "$BATS_TEST_TMPDIR/md.real"
  ln -s "$BATS_TEST_TMPDIR/md.real" "$D/objective.md"
  run orca objective phase-start "$D" P1
  assert_fail_reason WRITE_ERROR
  run orca objective open "$D"
  assert_fail_reason WRITE_ERROR
  [ -L "$D/objective.md" ]
  cmp "$BATS_TEST_TMPDIR/md.real" "$BATS_TEST_TMPDIR/md.before"
  [ ! -e "$D/spec.md" ] && [ ! -e "$D/spec.md.migrating" ]
  rm "$D/objective.md" && mv "$BATS_TEST_TMPDIR/md.real" "$D/objective.md"
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  printf '%s\n' "$legacy_spec" | cmp - "$D/spec.md"
}

@test "migration: empty legacy sections move as migrated, and leave no staged file" {
  new_objective alpha
  rm "$D/spec.md"
  printf '\nThe idea.\n\n## Outcome\n\n## Non-goals\n\n## Constraints\n' >>"$D/objective.md"
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value spec)" = migrated ]
  printf '# Spec\n\n## Outcome\n\n## Non-goals\n\n## Constraints\n\n## Design\n' | cmp - "$D/spec.md"
  [ "$(tail -1 "$D/objective.md")" = 'The idea.' ]
  [ ! -e "$D/spec.md.migrating" ]
}

@test "migration: callers racing on a legacy objective move its sections once; a held claim lock is CLAIM_BUSY only while spec.md is missing" {
  local n i pids
  for n in 1 2 3; do
    legacy_objective "race$n"
    decision D1 decided 'Per key?'
    mkdir -p "$D/plan"
    printf '# Phases\n\n## P1 — First\n**State:** pending\n**Source:** plan\n**Decisions:** D1\n**Goal:** g\n**Acceptance:**\n- a\n' >"$D/plan/proposed.md"
    pids=""
    for i in 1 2 3 4 5 6; do
      ( rc=0; bash "$SCRIPTS/orca.sh" objective plan-accept "$D" --check >"$BATS_TEST_TMPDIR/race.$i.out" 2>&1 || rc=$?; echo "$rc" >"$BATS_TEST_TMPDIR/race.$i.rc" ) &
      pids="$pids $!"
    done
    # shellcheck disable=SC2086
    wait $pids || true
    for i in 1 2 3 4 5 6; do
      [ "$(cat "$BATS_TEST_TMPDIR/race.$i.rc")" = 0 ] || { cat "$BATS_TEST_TMPDIR/race.$i.out" >&2; return 1; }
    done
    [ "$(cat "$D/spec.md")" = "$legacy_spec" ]
    [ "$(tail -1 "$D/objective.md")" = 'Make it so.' ]
    [ ! -e "$D/spec.md.migrating" ]
    ! lock_held
  done

  legacy_objective held
  decision D1 decided 'Per key?'
  phase P1 pending 'First'
  cp "$D/objective.md" "$BATS_TEST_TMPDIR/md.before"
  SPID="$(live_proc)"
  lock_by "$SPID" "$(ps -o lstart= -p "$SPID")"
  ORCA_OBJ_LOCK_TRIES=2 run orca objective phase-start "$D" P1
  assert_fail_reason CLAIM_BUSY
  cmp "$D/objective.md" "$BATS_TEST_TMPDIR/md.before"
  [ ! -e "$D/spec.md" ]
  # with spec.md there, the phase verbs never touch the lock
  printf '%s\n' "$legacy_spec" >"$D/spec.md"
  ORCA_OBJ_LOCK_TRIES=2 run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
}

@test "migration: an idea with its own \"## Outcome\" line keeps it; only the last such section moves" {
  new_objective alpha
  rm "$D/spec.md"
  printf '\nThe idea.\n\n## Outcome\n\nidea text\n\n## Outcome\n\nThe real one.\n\n## Non-goals\n\n## Constraints\n' >>"$D/objective.md"
  # the digest reads the section a migration will move, before and after
  run orca objective digest "$D"
  has_line 'Outcome: The real one.'
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value spec)" = migrated ]
  printf '# Spec\n\n## Outcome\n\nThe real one.\n\n## Non-goals\n\n## Constraints\n\n## Design\n' | cmp - "$D/spec.md"
  run orca objective digest "$D"
  has_line 'Outcome: The real one.'
  [ "$(sed -n '/^## Idea$/,$p' "$D/objective.md")" = "$(printf '## Idea\n\nThe idea.\n\n## Outcome\n\nidea text')" ]
}

@test "digest: an Outcome heading ending in a tab reads the same before and after the migration" {
  new_objective alpha
  rm "$D/spec.md"
  printf '\nThe idea.\n\n## Outcome\t\n\nTabbed outcome.\n\n## Non-goals\n\n## Constraints\n' >>"$D/objective.md"
  run orca objective digest "$D"
  has_line 'Outcome: Tabbed outcome.'
  run orca objective open "$D"
  [ "$(frame_value spec)" = migrated ]
  run orca objective digest "$D"
  has_line 'Outcome: Tabbed outcome.'
}

@test "digest and list read a legacy objective's outcome without writing" {
  legacy_objective alpha
  local md
  md="$(cat "$D/objective.md")"
  run orca objective digest "$D"
  [ "$status" -eq 0 ]
  has_line 'Outcome: Routes answer 429.'
  run orca objective list "$R"
  [ "$status" -eq 0 ]
  [[ "$output" == *"$D"* ]] || return 1
  run orca objective current "$R"
  [ "$status" -eq 0 ]
  [ ! -e "$D/spec.md" ] && [ ! -e "$D/spec.md.migrating" ]
  [ "$(cat "$D/objective.md")" = "$md" ]
}

@test "plan-accept --check and phase-start migrate too" {
  legacy_objective alpha
  decision D1 decided 'Per key?'
  mkdir -p "$D/plan"
  printf '# Phases\n\n## P1 — First\n**State:** pending\n**Source:** plan\n**Decisions:** D1\n**Goal:** g\n**Acceptance:**\n- a\n' >"$D/plan/proposed.md"
  run orca objective plan-accept "$D" --check
  [ "$status" -eq 0 ]
  [ "$(cat "$D/spec.md")" = "$legacy_spec" ]
  [ "$(tail -1 "$D/objective.md")" = 'Make it so.' ]

  legacy_objective beta
  decision D1 decided 'Per key?'
  phase P1 pending 'First'
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  [ "$(cat "$D/spec.md")" = "$legacy_spec" ]
  [ "$(tail -1 "$D/objective.md")" = 'Make it so.' ]

  legacy_objective gamma
  printf '## P1 — Small\n**State:** pending\n**Source:** loop\n**Decisions:** none\n**Goal:** g\n**Acceptance:**\n- a\n' >"$BATS_TEST_TMPDIR/block"
  run orca objective phase-add "$D" "$BATS_TEST_TMPDIR/block"
  [ "$status" -eq 0 ]
  [ "$(cat "$D/spec.md")" = "$legacy_spec" ]
}

# ---- digest -----------------------------------------------------------

@test "digest: title, outcome, state, tree, decisions, phases, action, follow-ups, last entry" {
  new_objective alpha
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  sed -i.bak 's/^# alpha$/# Rate limit the public API/' "$D/objective.md"
  sed -i.bak 's/^## Outcome$/## Outcome\
\
Public routes answer 429 past a per-key budget.\
A second outcome line never shown./' "$D/spec.md"
  decision D1 decided 'Per key or per IP?'
  decision D2 open 'Where do 429 bodies come from?'
  decision D3 deferred 'Burst size?'
  phase P1 done 'Token bucket' abcdef0123456789abcdef0123456789abcdef01
  phase P2 active 'Middleware on public routes'
  phase P3 pending '429 responses'
  mkdir -p "$D/phases/P2"
  printf '@@ORCA@@\nrc=0\naction=review\nround=2\ngating=1\nminor=0\nout_of_scope=3\n@@ORCA_END@@\n' >"$D/phases/P2/action"
  printf '# Report: alpha\n\n## Phases\n\n### P1 — Token bucket — abcdef0\n- Review: codex\n\n## Follow-ups\n\n- F1 · P1 · gap · x — y\n' >"$D/report.md"
  echo dirt >"$R/orca-alpha/dirt.txt"
  run orca objective digest "$D"
  [ "$status" -eq 0 ]
  local want
  want="# Rate limit the public API
Outcome: Public routes answer 429 past a per-key budget.
Spec: no design points
State: active
Worktree: $R/orca-alpha (dirty)
Branch: feature/alpha
Decisions: 1 decided, 1 open, 1 deferred
  D2  open  Where do 429 bodies come from?
Phases: 1 of 3 done
  P1  done abcdef0  Token bucket
  P2  active  Middleware on public routes
  P3  pending  429 responses
Action: P2 · review round 2 · gating 1, minor 0, out of scope 3
Final verification: none
Baseline: none
Spikes: none
Follow-ups: 1 open
Last report entry: P1 — Token bucket — abcdef0"
  if [ "$output" != "$want" ]; then
    printf 'expected:\n%s\nactual:\n%s\n' "$want" "$output" >&2
    return 1
  fi
}

@test "digest: stays within 40 lines on a large objective, never quotes a body, keeps every unfinished phase" {
  new_objective alpha
  local i
  for i in $(seq 1 60); do
    if [ $((i % 3)) -eq 0 ]; then decision "D$i" open "Open question number $i"; else decision "D$i" decided "Settled question $i"; fi
  done
  for i in $(seq 1 45); do phase "P$i" done "Finished phase $i"; done
  phase P46 blocked 'Blocked phase' D3
  for i in $(seq 47 55); do phase "P$i" pending "Pending phase $i"; done
  {
    printf '# Report: alpha\n\n## Phases\n\n'
    for i in $(seq 1 45); do printf '### P%s — Finished phase %s — 0123456\n- Review: codex\n\n' "$i" "$i"; done
    printf '## Follow-ups\n\n'
    for i in $(seq 1 35); do printf -- '- F%s · P1 · gap · t%s — BODY-TEXT-why\n' "$i" "$i"; done
  } >"$D/report.md"
  run orca objective digest "$D"
  [ "$status" -eq 0 ]
  local lines
  lines="$(printf '%s\n' "$output" | wc -l | tr -d ' ')"
  [ "$lines" -le 40 ] || { printf '%s lines:\n%s\n' "$lines" "$output" >&2; return 1; }
  [[ "$output" != *BODY-TEXT* ]] || return 1
  [[ "$output" != *"Settled question"* ]] || return 1
  has_line 'Decisions: 40 decided, 20 open, 0 deferred'
  has_line '  D3  open  Open question number 3'
  has_line '  … 12 more open'
  has_line 'Phases: 45 of 55 done'
  has_line '  P46  blocked on D3  Blocked phase'
  has_line '  P55  pending  Pending phase 55'
  has_line '  P45  done 0123456  Finished phase 45'
  has_line '  … 42 more: 42 done'
  has_line 'Follow-ups: 35 open'
  has_line 'Last report entry: P45 — Finished phase 45 — 0123456'
}

@test "digest: the active phase is listed even when more unfinished phases come before it than fit" {
  new_objective alpha
  decision D1 decided 'Per key?'
  local n
  for n in $(seq 1 13); do phase "P$n" pending "Pending $n"; done
  phase P14 active 'The loop phase'
  run orca objective digest "$D"
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -qE '^  P14  active  The loop phase$'
  [ "$(printf '%s\n' "$output" | grep -cE '^  P[0-9]+  ')" -eq 13 ]
  # the rest still listed in file order, one pending counted
  printf '%s\n' "$output" | grep -qE '^  P1  pending  Pending 1$'
  ! printf '%s\n' "$output" | grep -qE '^  P13  ' || return 1
  printf '%s\n' "$output" | grep -qx '  … 1 more: 1 pending'
  [ "$(printf '%s\n' "$output" | wc -l)" -le 40 ]
}

@test "digest: truncates long titles on a character boundary; a missing worktree reads absent" {
  new_objective alpha
  local long
  long="$(printf 'é%.0s' $(seq 1 80))"
  decision D1 open "$long"
  run orca objective digest "$D"
  [ "$status" -eq 0 ]
  has_line "Worktree: $R/orca-alpha (absent)"
  has_line 'Outcome: not written yet'
  local row
  row="$(printf '%s\n' "$output" | grep '^  D1  open  ')"
  [[ "$row" == *… ]] || return 1
  [ "${#row}" -le 80 ]
  # valid UTF-8 throughout: iconv rejects a split sequence
  printf '%s' "$row" | iconv -f UTF-8 -t UTF-8 >/dev/null
}

@test "digest: a bad dir and bad arguments fail typed" {
  run orca objective digest "$R/.orca"
  assert_fail_reason BAD_DIR
  run orca objective digest
  assert_fail_reason BAD_ARGS
}

# ---- plan-accept and phase-add ------------------------------------------

# block <file> <id> <state> <title> [decisions] [source] — one phase block
# appended to <file>, with a goal and two acceptance lines.
block() {
  printf '\n## %s — %s\n**State:** %s\n**Source:** %s\n**Decisions:** %s\n**Goal:** goal of %s\n**Acceptance:**\n- first check\n- second check\n' \
    "$2" "$4" "$3" "${6:-plan}" "${5:-none}" "$2" >>"$1"
}

# planned — an objective with D1 decided, P1 done, P2 blocked on D2
# (deferred, so still blocked), P3 pending; P is its proposal path, empty.
planned() {
  new_objective alpha
  decision D1 decided 'Per key?'
  decision D2 deferred 'Which store?'
  phase P1 done 'Bucket'
  phase P2 blocked 'Store' D2
  phase P3 pending 'Middleware'
  mkdir -p "$D/plan"
  P="$D/plan/proposed.md"
  : >"$P"
}

# carry <ids...> — copy these phases.md blocks verbatim into the proposal.
carry() {
  local id
  printf '# Phases\n' >"$P"
  for id in "$@"; do
    printf '\n' >>"$P"
    awk -v id="$id" '/^## / { inside = (index($0, "## " id " — ") == 1) } inside' "$D/phases.md" >>"$P"
  done
}

# refused <reason> — the last run failed typed and nothing was installed.
refused() {
  assert_fail_reason "$1"
  cmp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  [ -f "$P" ]
}

@test "plan-accept --check: validates only and frames the pending phases; plan-accept installs and drops the proposal" {
  planned
  carry P1 P2
  block "$P" P3 pending 'Middleware, rewritten' D1
  block "$P" P4 pending 'Docs'
  printf -- '- third check\n' >>"$P"
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  state_is planning
  run orca objective plan-accept "$D" --check
  [ "$status" -eq 0 ]
  [ "$(frame_value accepted)" = no ]
  [ "$(frame_value kept)" = 2 ]
  [ "$(frame_value phases)" = 2 ]
  [ "$(frame_value phase.1.id)" = P3 ]
  [ "$(frame_value phase.1.title.b64 | base64 --decode)" = 'Middleware, rewritten' ]
  [ "$(frame_value phase.1.acceptance)" = 2 ]
  [ "$(frame_value phase.2.id)" = P4 ]
  [ "$(frame_value phase.2.acceptance)" = 3 ]
  cmp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  [ -f "$P" ]
  cp "$P" "$BATS_TEST_TMPDIR/proposal"
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value accepted)" = yes ]
  cmp "$D/phases.md" "$BATS_TEST_TMPDIR/proposal"
  [ ! -e "$P" ]
  state_is blocked
}

@test "plan-accept: a done or blocked phase dropped or changed is PLAN_REWRITES_DONE; pending ones may be dropped" {
  planned
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  carry P1
  block "$P" P4 pending 'Next'
  run orca objective plan-accept "$D" --check
  refused PLAN_REWRITES_DONE
  [[ "$output" == *P2* ]] || return 1
  carry P1 P2
  sed -i.bak 's/^\*\*Goal:\*\* BODY-TEXT-goal-P1$/**Goal:** reworded/' "$P"
  run orca objective plan-accept "$D" --check
  refused PLAN_REWRITES_DONE
  [[ "$output" == *P1* ]] || return 1
  # trailing blank lines are not a change; dropping pending P3 is fine
  carry P1 P2
  printf '\n\n\n' >>"$P"
  block "$P" P4 pending 'Next'
  run orca objective plan-accept "$D" --check
  [ "$status" -eq 0 ]
  [ "$(frame_value kept)" = 2 ]
  [ "$(frame_value phase.1.id)" = P4 ]
}

@test "plan-accept: a bad heading, a repeated id, or a new id off the sequence is PLAN_BAD_ID" {
  planned
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  carry P1 P2
  printf '\n## Notes\nprose\n' >>"$P"
  run orca objective plan-accept "$D" --check
  refused PLAN_BAD_ID
  carry P1 P2
  block "$P" P3 pending 'Middleware'
  block "$P" P3 pending 'Again'
  run orca objective plan-accept "$D" --check
  refused PLAN_BAD_ID
  carry P1 P2
  block "$P" P5 pending 'Skips P4'
  run orca objective plan-accept "$D" --check
  refused PLAN_BAD_ID
  [[ "$output" == *"next id is P4"* ]] || return 1
  carry P1 P2
  block "$P" P4 pending 'Next'
  block "$P" P6 pending 'Skips P5'
  run orca objective plan-accept "$D" --check
  refused PLAN_BAD_ID
}

@test "plan-accept: a phase not pending, without a goal, or without acceptance is PLAN_BAD_PHASE" {
  planned
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  carry P1 P2
  block "$P" P3 done 'Claims done'
  run orca objective plan-accept "$D" --check
  refused PLAN_BAD_PHASE
  carry P1 P2
  printf '\n## P3 — No acceptance\n**State:** pending\n**Goal:** g\n**Acceptance:**\n' >>"$P"
  run orca objective plan-accept "$D" --check
  refused PLAN_BAD_PHASE
  carry P1 P2
  printf '\n## P3 — No goal\n**State:** pending\n**Acceptance:**\n- a\n' >>"$P"
  run orca objective plan-accept "$D" --check
  refused PLAN_BAD_PHASE
}

@test "plan-accept: an undecided or unknown decision is PLAN_UNDECIDED; an open one DECISION_OPEN; an active phase PHASE_ACTIVE; no proposal NO_PLAN" {
  planned
  decision D3 deferred 'Burst size?'
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  carry P1 P2
  block "$P" P3 pending 'Middleware' 'D1, D3'
  run orca objective plan-accept "$D" --check
  refused PLAN_UNDECIDED
  [[ "$output" == *D3* ]] || return 1
  carry P1 P2
  block "$P" P3 pending 'Middleware' D9
  run orca objective plan-accept "$D" --check
  refused PLAN_UNDECIDED
  carry P1 P2
  block "$P" P3 pending 'Middleware' D1
  decision D4 open 'Still open?'
  run orca objective plan-accept "$D"
  refused DECISION_OPEN
  sed -i.bak 's/^\*\*State:\*\* open$/**State:** decided/' "$D/decisions.md"
  sed -i.bak 's/^\*\*State:\*\* pending$/**State:** active/' "$D/phases.md"
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  run orca objective plan-accept "$D"
  refused PHASE_ACTIVE
  rm "$P"
  run orca objective plan-accept "$D"
  assert_fail_reason NO_PLAN
  run orca objective plan-accept "$D" --force
  assert_fail_reason BAD_ARGS
}

# unblockable — P1 done, P2 blocked on D2 (decided since), P3 blocked on
# D3 (deferred), P4 pending, and a report whose Blocked section lists P2
# and P3; P is the proposal path, empty.
unblockable() {
  new_objective alpha
  decision D1 decided 'Per key?'
  decision D2 decided 'Which store?'
  decision D3 deferred 'Burst size?'
  phase P1 done 'Bucket'
  phase P2 blocked 'Store' D2
  phase P3 blocked 'Bursts' D3
  phase P4 pending 'Middleware'
  printf '# Report: alpha\n\n**Deliverable:** `feature/alpha`\n**Deliverable state:** verified\n\n## Phases\n\n## Blocked\n\nP2 — waiting on D2: Which store?\nP3 — waiting on D3: Burst size?\n\n## Follow-ups\n\nNone\n\n## Landing\n\ngit merge --no-ff feature/alpha\n' >"$D/report.md"
  mkdir -p "$D/plan"
  P="$D/plan/proposed.md"
  : >"$P"
}

blocked_section() { # the lines under report.md's ## Blocked, blanks dropped
  awk '/^## / { inside = ($0 == "## Blocked"); next } inside && NF' "$D/report.md"
}

@test "plan-accept: an unblocked phase the plan keeps starts over — its old rounds move aside, base stays, rounds next implements" {
  unblockable
  # P2 ran, its implementer found it infeasible, and it blocked on D2.
  local pd="$D/phases/P2"
  mkdir -p "$pd/responses" "$pd/reviews"
  printf 'abc123\n' >"$pd/base"
  printf '{"checks":{"commands":[],"pass":true,"failure":""},"findings":[],"followups":[],"status":"infeasible","questions":[]}\n' \
    >"$pd/responses/round-0.json"
  printf 'continue\t2\tgo\n' >"$pd/overrides"
  printf 'old notes\n' >"$pd/notes.md"
  printf '# P2 — Store\n' >"$pd/brief.md"
  printf '# Exploration: P2 — Store\n' >"$pd/exploration.md"
  printf '@@ORCA@@\nrc=0\naction=infeasible\nround=0\ngating=0\nminor=0\nout_of_scope=0\n@@ORCA_END@@\n' >"$pd/action"
  run orca rounds next "$pd"
  has_line 'action=infeasible'
  carry P1 P3
  block "$P" P2 pending 'Store, on the decided backend' 'D1, D2'
  # the restarted P2 runs before P4, which never started
  awk '/^## / { inside = (index($0, "## P4 — ") == 1) } inside' "$D/phases.md" | { printf '\n'; cat; } >>"$P"
  # --check moves nothing
  run orca objective plan-accept "$D" --check
  [ "$status" -eq 0 ]
  [ "$(frame_value restarted)" = P2 ]
  [ -f "$pd/responses/round-0.json" ] && [ ! -e "$pd/superseded" ]
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value restarted)" = P2 ]
  [ "$(cat "$pd/base")" = abc123 ]
  local k
  for k in responses reviews overrides notes.md brief.md exploration.md action; do
    [ ! -e "$pd/$k" ] || { echo "$k left behind" >&2; return 1; }
    [ -e "$pd/superseded/1/$k" ] || { echo "$k not moved" >&2; return 1; }
  done
  run orca rounds next "$pd"
  [ "$status" -eq 0 ]
  has_line 'action=implement'
  has_line 'round=0'
  # a second restart takes the next free slot
  mkdir -p "$pd/responses"
  printf '{}' >"$pd/responses/round-0.json"
  sed -i.bak 's/^\*\*State:\*\* pending$/**State:** blocked\n**Blocked on:** D2/' "$D/phases.md"
  awk '/^## P2 — /{f=1} f && /^\*\*State:\*\*/{print "**State:** blocked"; print "**Blocked on:** D2"; f=0; next} {print}' \
    "$D/phases.md.bak" >"$D/phases.md"
  mkdir -p "$D/plan"
  carry P1 P3
  block "$P" P2 pending 'Store, again' 'D1, D2'
  awk '/^## / { inside = (index($0, "## P4 — ") == 1) } inside' "$D/phases.md" | { printf '\n'; cat; } >>"$P"
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  [ -f "$pd/superseded/2/responses/round-0.json" ]
  [ -f "$pd/superseded/1/responses/round-0.json" ]
}

@test "plan-accept: an unblocked phase dropped, and a still-blocked one, keep their rounds" {
  unblockable
  mkdir -p "$D/phases/P2/responses" "$D/phases/P3/responses"
  printf '{}' >"$D/phases/P2/responses/round-0.json"
  printf '{}' >"$D/phases/P3/responses/round-0.json"
  carry P1 P3 P4
  # attempted with no recorded base: nothing proves it left no work
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  run orca objective plan-accept "$D"
  refused PLAN_DROPS_WORK
  # its base recorded, and no branch holds anything past it
  git -C "$R/main" rev-parse HEAD >"$D/phases/P2/base"
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value restarted)" = - ]
  [ -f "$D/phases/P2/responses/round-0.json" ] && [ ! -e "$D/phases/P2/superseded" ]
  [ -f "$D/phases/P3/responses/round-0.json" ] && [ ! -e "$D/phases/P3/superseded" ]
}

@test "plan-accept: a restarted phase must run before every phase not yet started — PLAN_BAD_ORDER, and the commit checks that order protects" {
  new_objective alpha
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  local W="$R/orca-alpha" A
  decision D1 decided 'Per key?'
  phase P1 pending 'Store'
  phase P2 pending 'Middleware'
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  A="$(frame_value base)"
  # the implementer's question is left for later: P1 blocks on it
  decision D2 open 'Which store?'
  run orca objective phase-block "$D" P1 D2
  [ "$status" -eq 0 ]
  sed -i.bak 's/^\*\*State:\*\* open$/**State:** decided/' "$D/decisions.md"
  mkdir -p "$D/plan"
  P="$D/plan/proposed.md"
  printf '# Phases\n' >"$P"
  block "$P" P2 pending 'Middleware' D1
  block "$P" P1 pending 'Store, decided' 'D1, D2'
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  run orca objective plan-accept "$D" --check
  assert_fail_reason PLAN_BAD_ORDER
  [[ "$output" == *'P1 was attempted from a recorded base and must run before P2'* ]] || return 1
  run orca objective plan-accept "$D"
  refused PLAN_BAD_ORDER
  # the restarted phase first: accepted
  printf '# Phases\n' >"$P"
  block "$P" P1 pending 'Store, decided' 'D1, D2'
  block "$P" P2 pending 'Middleware' D1
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  # P1 runs from its kept base A and commits
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  [ "$(frame_value base)" = "$A" ]
  echo store >"$W/store.txt"
  run orca loop snapshot "$W" "$D/phases/P1"
  local t1
  t1="$(frame_value tree)"
  git -C "$W" add -A && git -C "$W" commit -qm 'feat: add the store'
  run orca loop check "$W" "$A" "$t1"
  [ "$(frame_value action)" = accepted ]
  local c1
  c1="$(git -C "$W" rev-parse HEAD)"
  mkdir -p "$D/phases/P1/responses"
  printf '{"checks":{"commands":["t"],"pass":true,"failure":""},"findings":[],"followups":[],"status":"done","questions":[]}\n' >"$D/phases/P1/responses/round-0.json"
  run orca objective phase-done "$D" P1 "$c1"
  [ "$status" -eq 0 ]
  # P2's base is P1's commit: a reset in P2's commit check keeps P1's work
  run orca objective phase-start "$D" P2
  [ "$status" -eq 0 ]
  [ "$(frame_value base)" = "$c1" ]
  echo mw >"$W/mw.txt"
  run orca loop snapshot "$W" "$D/phases/P2"
  local t2
  t2="$(frame_value tree)"
  echo hooked >>"$W/mw.txt"
  git -C "$W" add -A && git -C "$W" commit -qm 'feat: add the middleware'
  run orca loop check "$W" "$c1" "$t2"
  [ "$(frame_value action)" = content_reset ]
  [ "$(git -C "$W" rev-parse HEAD)" = "$c1" ]
  git -C "$W" merge-base --is-ancestor "$c1" HEAD
}

@test "a restarted phase runs first through every entry point: the phase-add shortcut and phase-start are RESTART_PENDING" {
  new_objective alpha
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  local A
  decision D1 decided 'Per key?'
  phase P1 pending 'Store'
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  A="$(frame_value base)"
  decision D2 open 'Which store?'
  run orca objective phase-block "$D" P1 D2
  [ "$status" -eq 0 ]
  sed -i.bak 's/^\*\*State:\*\* open$/**State:** decided/' "$D/decisions.md"
  mkdir -p "$D/plan"
  P="$D/plan/proposed.md"
  printf '# Phases\n' >"$P"
  block "$P" P1 pending 'Store, decided' 'D1, D2'
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  [ "$(cat "$D/phases/P1/base")" = "$A" ]
  # /orca:loop's shortcut: no phase may be added while P1 waits to restart
  block "$BATS_TEST_TMPDIR/p2.md" P2 pending 'Loop fix' none loop
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  run orca objective phase-add "$D" "$BATS_TEST_TMPDIR/p2.md"
  assert_fail_reason RESTART_PENDING
  [[ "$output" == *'P1 restarts from its earlier base'* ]] || return 1
  cmp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  # a phase without a base, however it got into phases.md, does not start first
  block "$D/phases.md" P2 pending 'Loop fix' none loop
  run orca objective phase-start "$D" P2
  assert_fail_reason RESTART_PENDING
  [ ! -e "$D/phases/P2" ]
  grep -qx '\*\*State:\*\* pending' "$D/phases.md"
  # the restarted phase itself starts, from its kept base
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  [ "$(frame_value base)" = "$A" ]
}

@test "plan-accept: a phase blocked on a now-decided decision is rewritten pending under its id; the report's Blocked follows" {
  unblockable
  carry P1 P3 P4
  block "$P" P2 pending 'Store, on the decided backend' 'D1, D2'
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  run orca objective plan-accept "$D" --check
  [ "$status" -eq 0 ]
  [ "$(frame_value kept)" = 2 ]
  [ "$(frame_value unblocked)" = 1 ]
  [ "$(frame_value phases)" = 2 ]
  [ "$(frame_value phase.1.id)" = P4 ]
  [ "$(frame_value phase.2.id)" = P2 ]
  [ "$(frame_value phase.2.title.b64 | base64 --decode)" = 'Store, on the decided backend' ]
  cmp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  cp "$P" "$BATS_TEST_TMPDIR/proposal"
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  cmp "$D/phases.md" "$BATS_TEST_TMPDIR/proposal"
  # P2 is pending with no Blocked on line; P3 is still blocked on D3
  [ "$(awk '/^## P2 — /,/^\*\*Acceptance/' "$D/phases.md" | grep -c 'Blocked on')" -eq 0 ]
  grep -qx '\*\*Blocked on:\*\* D3' "$D/phases.md"
  [ "$(blocked_section)" = 'P3 — waiting on D3: Burst size?' ]
  # the rest of the report is untouched
  grep -qx '\*\*Deliverable state:\*\* verified' "$D/report.md"
  grep -qx 'git merge --no-ff feature/alpha' "$D/report.md"
  state_is blocked
}

@test "plan-accept: the last blocked phase unblocked leaves the report's Blocked None and the phase startable" {
  unblockable
  sed -i.bak 's/^\*\*State:\*\* deferred$/**State:** decided/' "$D/decisions.md"
  carry P1
  block "$P" P2 pending 'Store' D2
  block "$P" P3 pending 'Bursts' D3
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value kept)" = 1 ]
  [ "$(frame_value unblocked)" = 2 ]
  [ "$(blocked_section)" = None ]
  [ "$(grep -c '^\*\*State:\*\* pending$' "$D/phases.md")" -eq 2 ]
  state_is ready
}

@test "plan-accept: a decided-blocked phase copied still blocked, or rewritten keeping Blocked on, is PLAN_BAD_PHASE; it may be dropped" {
  unblockable
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  cp "$D/report.md" "$BATS_TEST_TMPDIR/report.before"
  carry P1 P2 P3
  run orca objective plan-accept "$D"
  refused PLAN_BAD_PHASE
  [[ "$output" == *P2* ]] || return 1
  carry P1 P3
  block "$P" P2 pending 'Store' D2
  printf '**Blocked on:** D2\n' >>"$P"
  run orca objective plan-accept "$D"
  refused PLAN_BAD_PHASE
  [[ "$output" == *'Blocked on'* ]] || return 1
  cmp "$D/report.md" "$BATS_TEST_TMPDIR/report.before"
  # an undecided blocked phase still may not change
  carry P1 P2
  block "$P" P3 pending 'Bursts' D1
  run orca objective plan-accept "$D" --check
  refused PLAN_REWRITES_DONE
  [[ "$output" == *P3* ]] || return 1
  # dropping the decided-blocked phase (and pending P4) is accepted
  carry P1 P3
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value unblocked)" = 1 ]
  [ "$(frame_value phases)" = 0 ]
  [ "$(blocked_section)" = 'P3 — waiting on D3: Burst size?' ]
}

@test "plan-accept: with no report yet, installing writes none" {
  unblockable
  rm "$D/report.md"
  carry P1 P3
  block "$P" P2 pending 'Store' D2
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  [ ! -e "$D/report.md" ]
}

@test "phase-add: appends one loop phase, validated like plan-accept" {
  new_objective alpha
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  local b="$BATS_TEST_TMPDIR/block.md"
  block "$b" P2 pending 'Small fix' D1 loop
  run orca objective phase-add "$D" "$b"
  [ "$status" -eq 0 ]
  [ "$(frame_value phase)" = P2 ]
  [ "$(frame_value acceptance)" = 2 ]
  grep -qx '## P2 — Small fix' "$D/phases.md"
  grep -qx '\*\*Source:\*\* loop' "$D/phases.md"
  state_is ready
}

@test "phase-add: refusals leave phases.md as it was" {
  new_objective alpha
  decision D1 decided 'Per key?'
  decision D2 deferred 'Later?'
  phase P1 done 'Bucket'
  P="$BATS_TEST_TMPDIR/block.md"
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  block "$P" P2 pending 'From the plan' none plan
  run orca objective phase-add "$D" "$P"
  refused PLAN_BAD_PHASE
  : >"$P"; block "$P" P2 pending 'One' none loop; block "$P" P3 pending 'Two' none loop
  run orca objective phase-add "$D" "$P"
  refused PLAN_BAD_PHASE
  : >"$P"; printf 'preamble\n' >"$P"; block "$P" P2 pending 'Text first' none loop
  run orca objective phase-add "$D" "$P"
  refused PLAN_BAD_PHASE
  : >"$P"; block "$P" P2 blocked 'Not pending' none loop
  run orca objective phase-add "$D" "$P"
  refused PLAN_BAD_PHASE
  : >"$P"; block "$P" P2 pending 'Deferred decision' D2 loop
  run orca objective phase-add "$D" "$P"
  refused PLAN_UNDECIDED
  : >"$P"; block "$P" P2 pending 'Fine' none loop
  decision D3 open 'Open?'
  run orca objective phase-add "$D" "$P"
  refused DECISION_OPEN
  sed -i.bak 's/^\*\*State:\*\* open$/**State:** decided/' "$D/decisions.md"
  phase P2 active 'Running'
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  : >"$P"; block "$P" P3 pending 'Fine' none loop
  run orca objective phase-add "$D" "$P"
  refused PHASE_ACTIVE
  run orca objective phase-add "$D" "$BATS_TEST_TMPDIR/no-such-file"
  assert_fail_reason PHASE_ACTIVE
  sed -i.bak 's/^\*\*State:\*\* active$/**State:** done/' "$D/phases.md"
  run orca objective phase-add "$D" "$BATS_TEST_TMPDIR/no-such-file"
  assert_fail_reason NO_FILE
}

@test "phase-add: a final verification's fix phase is Source verify" {
  new_objective alpha
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  local b="$BATS_TEST_TMPDIR/block.md"
  block "$b" P1 pending 'Restore the bucket tests' none verify
  run orca objective phase-add "$D" "$b"
  [ "$status" -eq 0 ]
  [ "$(frame_value phase)" = P2 ]
  grep -qx '\*\*Source:\*\* verify' "$D/phases.md"
  state_is ready
}

# ---- the spec's sections: citations, the brief, the digest ----------------

# design_spec — $D's spec.md with an outcome and three design points, one
# of them holding a fenced block with headings of its own.
design_spec() {
  cat >"$D/spec.md" <<'EOF'
# Spec

## Outcome

Routes answer 429.

## Non-goals

- No UI.

## Constraints

## Design

###   Config   format

One file, `limits.toml`.

```toml
### not a heading
## Design
[limits]
```

#### Keys

`rate`, `burst`.

### Errors

A 429 with a JSON body.

### Storage

In memory.
EOF
}

# proposal_phase <id> <title> [spec] — one pending phase appended to the proposal.
proposal_phase() {
  {
    printf '\n## %s — %s\n**State:** pending\n**Source:** plan\n**Decisions:** D1\n' "$1" "$2"
    [ -z "${3:-}" ] || printf '**Spec:** %s\n' "$3"
    printf '**Goal:** g\n**Acceptance:**\n- a\n'
  } >>"$D/plan/proposed.md"
}

planning_spec() { # an objective with design_spec, D1 decided, an empty proposal
  new_objective "${1:-alpha}"
  design_spec
  decision D1 decided 'Per key?'
  mkdir -p "$D/plan"
  printf '# Phases\n' >"$D/plan/proposed.md"
}

@test "plan-accept --check: a citation that resolves passes; one that does not, or matches two headings, is PLAN_BAD_SPEC" {
  planning_spec
  proposal_phase P1 'One' 'Design › Config format; Design > Errors'
  proposal_phase P2 'Two' '  Design  ›  Storage ;'
  proposal_phase P3 'Three' 'none'
  proposal_phase P4 'Four'
  proposal_phase P5 'Five' 'Non-goals'
  run orca objective plan-accept "$D" --check
  [ "$status" -eq 0 ]
  [ "$(frame_value phases)" = 5 ]
  [ "$(frame_value uncited)" = 0 ]

  # unknown, a `### ` inside a fence, a deeper heading, a bare point title
  local bad
  for bad in 'Design › Nope' 'Design › not a heading' 'Design › Keys' 'Errors' 'Design › Config format › Keys'; do
    printf '# Phases\n' >"$D/plan/proposed.md"
    proposal_phase P1 'One' "Design › Errors; $bad"
    run orca objective plan-accept "$D" --check
    assert_fail_reason PLAN_BAD_SPEC
    [[ "$output" == *"P1 cites spec section '$bad', which spec.md does not have"* ]] || return 1
    run orca objective plan-accept "$D"
    assert_fail_reason PLAN_BAD_SPEC
    [ -f "$D/plan/proposed.md" ] && ! grep -q '^## P1' "$D/phases.md"
  done

  # the same title twice is ambiguous
  printf '\n### Errors\n\nAgain.\n' >>"$D/spec.md"
  printf '# Phases\n' >"$D/plan/proposed.md"
  proposal_phase P1 'One' 'Design › Errors'
  run orca objective plan-accept "$D" --check
  assert_fail_reason PLAN_BAD_SPEC
  [[ "$output" == *"'Design › Errors', which spec.md has 2 times"* ]] || return 1
}

@test "a literal dash on the Spec line is a citation, PLAN_BAD_SPEC in plan-accept, phase-add, and phase-start" {
  planning_spec
  proposal_phase P1 'One' '-'
  run orca objective plan-accept "$D" --check
  assert_fail_reason PLAN_BAD_SPEC
  [[ "$output" == *"P1 cites spec section '-'"* ]] || return 1
  rm "$D/plan/proposed.md"
  local b="$BATS_TEST_TMPDIR/block.md"
  printf '## P1 — Small\n**State:** pending\n**Source:** loop\n**Decisions:** none\n**Spec:** -\n**Goal:** g\n**Acceptance:**\n- a\n' >"$b"
  run orca objective phase-add "$D" "$b"
  assert_fail_reason PLAN_BAD_SPEC
  phase P1 pending 'Dash' '' '-'
  run orca objective phase-start "$D" P1
  assert_fail_reason PLAN_BAD_SPEC
  grep -qx '\*\*State:\*\* pending' "$D/phases.md"
  # an empty value cites nothing
  sed -i.bak 's/^\*\*Spec:\*\* -$/**Spec:**/' "$D/phases.md"
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  grep -qx 'None.' "$D/phases/P1/brief.md"
}

@test "a point whose title starts with \"> \" is cited with either separator" {
  planning_spec
  printf '\n### > threshold\n\nAbove it, refuse.\n\n### › floor\n\nBelow it, pass.\n' >>"$D/spec.md"
  proposal_phase P1 'One' 'Design › > threshold; Design › › floor'
  proposal_phase P2 'Two' 'Design > > threshold; Design > Errors; Design > › floor'
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  run orca objective phase-start "$D" P2
  [ "$status" -eq 0 ]
  grep -qx '### Design › > threshold' "$D/phases/P2/brief.md"
  grep -qx 'Above it, refuse.' "$D/phases/P2/brief.md"
  grep -qx '### Design › › floor' "$D/phases/P2/brief.md"
  grep -qx 'Below it, pass.' "$D/phases/P2/brief.md"
  grep -qx '### Design › Errors' "$D/phases/P2/brief.md"
}

@test "plan-accept --check: a citation list longer than a pipe buffer still counts what it cites" {
  planning_spec
  local long
  long="$(printf 'Design › Gone %.0s; ' $(seq 1 6000))"
  phase P1 done 'Old' '' "Design; $long"
  [ "$(wc -c <"$D/phases.md")" -gt 70000 ]
  cp "$D/phases.md" "$D/plan/proposed.md"
  proposal_phase P2 'New'
  run orca objective plan-accept "$D" --check
  [ "$status" -eq 0 ]
  [ "$(frame_value uncited)" = 0 ]
}

@test "plan-accept: a kept done phase with a stale citation is not checked" {
  planning_spec
  phase P1 done 'Old' '' 'Design › Gone since'
  cp "$D/phases.md" "$D/plan/proposed.md"
  proposal_phase P2 'New' 'Design › Errors'
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value kept)" = 1 ]
  grep -qx '\*\*Spec:\*\* Design › Gone since' "$D/phases.md"
}

@test "plan-accept --check frames the Design points no phase cites" {
  planning_spec
  phase P1 done 'Old' '' 'Design › Storage'
  cp "$D/phases.md" "$D/plan/proposed.md"
  proposal_phase P2 'New' 'Outcome'
  run orca objective plan-accept "$D" --check
  [ "$status" -eq 0 ]
  [ "$(frame_value uncited)" = 2 ]
  [ "$(frame_value uncited.1.b64 | base64 --decode)" = 'Design › Config format' ]
  [ "$(frame_value uncited.2.b64 | base64 --decode)" = 'Design › Errors' ]
  # a phase citing Design whole cites every point; an empty Design has none
  proposal_phase P3 'All of it' 'Design'
  run orca objective plan-accept "$D" --check
  [ "$status" -eq 0 ]
  [ "$(frame_value uncited)" = 0 ]
  printf '# Spec\n\n## Outcome\n\n## Non-goals\n\n## Constraints\n\n## Design\n' >"$D/spec.md"
  cp "$D/phases.md" "$D/plan/proposed.md"
  proposal_phase P2 'One'
  run orca objective plan-accept "$D" --check
  [ "$status" -eq 0 ]
  [ "$(frame_value uncited)" = 0 ]
}

@test "phase-add: PLAN_BAD_SPEC on an unknown section" {
  new_objective alpha
  design_spec
  local b="$BATS_TEST_TMPDIR/block.md"
  printf '## P1 — Small\n**State:** pending\n**Source:** loop\n**Decisions:** none\n**Spec:** Design › Nope\n**Goal:** g\n**Acceptance:**\n- a\n' >"$b"
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  run orca objective phase-add "$D" "$b"
  assert_fail_reason PLAN_BAD_SPEC
  cmp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  sed -i.bak 's/Design › Nope/Design > Errors/' "$b"
  run orca objective phase-add "$D" "$b"
  [ "$status" -eq 0 ]
  grep -qx '\*\*Spec:\*\* Design > Errors' "$D/phases.md"
}

@test "phase-start: the brief carries each cited section's body, a whole-section citation with its sub-headings demoted, None when it cites nothing" {
  new_objective alpha
  design_spec
  decision D1 decided 'Per key?'
  phase P1 pending 'Points' '' 'Design > Errors; Design › Config format'
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  local want
  want="# P1 — Points
**Decisions:** D1
**Spec:** Design > Errors; Design › Config format
**Goal:** BODY-TEXT-goal-P1
**Acceptance:**
- BODY-TEXT-acceptance

**Objective:** \`$D/objective.md\`
**Spec file:** \`$D/spec.md\`

## Spec

### Design › Errors

A 429 with a JSON body.

### Design › Config format

One file, \`limits.toml\`.

\`\`\`toml
### not a heading
## Design
[limits]
\`\`\`

#### Keys

\`rate\`, \`burst\`.

## Decisions

### D1 — Per key?
**State:** decided
**Source:** discussion
**Options:** a · b
**Why:** BODY-TEXT-why-D1"
  if [ "$(cat "$D/phases/P1/brief.md")" != "$want" ]; then
    printf 'expected:\n%s\nactual:\n%s\n' "$want" "$(cat "$D/phases/P1/brief.md")" >&2
    return 1
  fi

  # a whole section: its points one level down, the fence left alone
  new_objective beta
  design_spec
  decision D1 decided 'Per key?'
  phase P1 pending 'Whole' '' 'Design'
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  local brief="$D/phases/P1/brief.md"
  grep -qx '### Design' "$brief"
  grep -qx '####   Config   format' "$brief"
  grep -qx '#### Errors' "$brief"
  grep -qx '#### Storage' "$brief"
  grep -qx '#### Keys' "$brief"
  grep -qx '### not a heading' "$brief"
  grep -qx 'In memory.' "$brief"
  [ "$(grep -c '^### ' "$brief")" = 3 ]   # Design, the fenced line, D1

  # nothing cited
  new_objective gamma
  design_spec
  decision D1 decided 'Per key?'
  phase P1 pending 'Nothing' '' 'none'
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  [ "$(sed -n '/^## Spec$/,/^## Decisions$/p' "$D/phases/P1/brief.md")" = "$(printf '## Spec\n\nNone.\n\n## Decisions')" ]
  ! grep -q 'A 429' "$D/phases/P1/brief.md" || return 1
}

@test "phase-start: a pending phase with a stale citation is PLAN_BAD_SPEC and stays pending; an active one re-renders with the marker line" {
  new_objective alpha
  design_spec
  decision D1 decided 'Per key?'
  phase P1 pending 'Points' '' 'Design › Errors; Design › Renamed'
  run orca objective phase-start "$D" P1
  assert_fail_reason PLAN_BAD_SPEC
  grep -qx '\*\*State:\*\* pending' "$D/phases.md"
  [ ! -e "$D/phases/P1" ] && [ ! -e "$R/orca-alpha" ]

  sed -i.bak 's/Design › Renamed/Design › Storage/' "$D/phases.md"
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  grep -qx 'In memory.' "$D/phases/P1/brief.md"
  # the spec changes under the active phase: it resumes, the brief says so
  sed -i.bak 's/^### Storage$/### Store/' "$D/spec.md"
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  [ "$(frame_value started)" = no ]
  [ "$(sed -n '/^### Design › Storage$/,/^## Decisions$/p' "$D/phases/P1/brief.md")" = "$(printf '### Design › Storage\n\nNot in spec.md — renamed or removed since the plan.\n\n## Decisions')" ]
  grep -qx 'A 429 with a JSON body.' "$D/phases/P1/brief.md"
  ! grep -q 'In memory.' "$D/phases/P1/brief.md" || return 1
}

@test "phase-start: a resumed phase whose cited section changed since its clean review is reviewed again, never committed on the old review" {
  new_objective alpha
  design_spec
  decision D1 decided 'Per key?'
  phase P1 pending 'Points' '' 'Design › Errors'
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  local pd="$D/phases/P1" tree
  run orca rounds tree "$pd"
  tree="$(frame_value tree)"
  mkdir -p "$pd/responses" "$pd/reviews"
  printf '{"checks":{"commands":["t"],"pass":true,"failure":""},"findings":[],"followups":[],"status":"done","questions":[],"tree":"%s"}\n' "$tree" >"$pd/responses/round-0.json"
  run orca rounds next "$pd"
  [ "$(frame_value action)" = review ] && [ "$(frame_value round)" = 1 ]
  printf '{"findings":[]}\n' >"$pd/reviews/round-1.json"
  cp "$pd/responses/round-0.json" "$pd/responses/round-1.json"
  # resumed with the spec as it was: the brief is the same, the review stands
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  run orca rounds next "$pd"
  [ "$(frame_value action)" = commit ] && [ "$(frame_value round)" = 1 ]
  # the cited point changes, the phase is resumed: same code, another contract
  sed -i.bak 's/^A 429 with a JSON body\.$/A 422 with a JSON body./' "$D/spec.md"
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  grep -qx 'A 422 with a JSON body.' "$pd/brief.md"
  run orca rounds next "$pd"
  [ "$(frame_value action)" = review ] && [ "$(frame_value round)" = 2 ]
}

# spec_line_is <line> — the digest in $output has exactly this Spec line.
spec_line_is() {
  [ "$(printf '%s\n' "$output" | grep '^Spec: ')" = "$1" ] || { printf '%s\n' "$output" | grep '^Spec: ' >&2; return 1; }
}

@test "SPEC_CHANGED: a pending phase whose cited section changed since plan-accept does not start, the digest says so, and a new plan-accept clears it" {
  planning_spec
  proposal_phase P1 'Errors' 'Design › Errors'
  proposal_phase P2 'Storage' 'Design › Storage'
  proposal_phase P3 'Nothing cited'
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  [ "$(cut -f1 "$D/spec-cited" | tr '\n' ' ')" = 'P1 P2 P3 ' ]
  run orca objective digest "$D"
  spec_line_is 'Spec: 3 design points'
  # a point no phase cites changes: nothing to replan
  sed -i.bak 's/^One file, `limits.toml`\.$/One file, `rates.toml`./' "$D/spec.md"
  run orca objective digest "$D"
  spec_line_is 'Spec: 3 design points'
  # the body of a cited point changes, its heading kept
  sed -i.bak 's/^A 429 with a JSON body\.$/A 503 with a JSON body./' "$D/spec.md"
  run orca objective digest "$D"
  spec_line_is 'Spec: 3 design points — changed under P1: replan'
  run orca objective phase-start "$D" P1
  assert_fail_reason SPEC_CHANGED
  ! grep -q '^\*\*State:\*\* active' "$D/phases.md" || return 1
  [ ! -e "$D/phases/P1" ]
  [ ! -e "$R/orca-alpha" ]
  # a new point alone leaves the standing phases as they were
  printf '\n### Retries\n\nNone.\n' >>"$D/spec.md"
  run orca objective digest "$D"
  spec_line_is 'Spec: 4 design points — changed under P1: replan'
  # a phase added beside the plan records its own row and keeps the others
  printf '## P1 — Retry\n**State:** pending\n**Source:** loop\n**Decisions:** D1\n**Spec:** Design › Retries\n**Goal:** g\n**Acceptance:**\n- a\n' >"$BATS_TEST_TMPDIR/block"
  run orca objective phase-add "$D" "$BATS_TEST_TMPDIR/block"
  [ "$status" -eq 0 ]
  [ "$(frame_value phase)" = P4 ]
  [ "$(cut -f1 "$D/spec-cited" | tr '\n' ' ')" = 'P1 P2 P3 P4 ' ]
  run orca objective digest "$D"
  spec_line_is 'Spec: 4 design points — changed under P1: replan'
  # the plan accepted again, against the spec as it now reads
  cp "$D/phases.md" "$D/plan/proposed.md"
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  run orca objective digest "$D"
  spec_line_is 'Spec: 4 design points'
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  grep -qx 'A 503 with a JSON body.' "$D/phases/P1/brief.md"
  # the active phase resumes whatever the spec does; the next pending one is held
  sed -i.bak 's/^A 503 with a JSON body\.$/A 503, no body./; s/^In memory\.$/On disk./' "$D/spec.md"
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  [ "$(frame_value started)" = no ]
  run orca objective digest "$D"
  spec_line_is 'Spec: 4 design points — changed under P2: replan'
}

@test "SPEC_CHANGED: a whole-section citation changes when a point is added under it; a phase with no record is not judged" {
  planning_spec
  proposal_phase P1 'All of it' 'Design'
  proposal_phase P2 'Outcome' 'Outcome'
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  printf '\n### Retries\n\nNone.\n' >>"$D/spec.md"
  run orca objective digest "$D"
  spec_line_is 'Spec: 4 design points — changed under P1: replan'
  run orca objective phase-start "$D" P1
  assert_fail_reason SPEC_CHANGED
  # a plan from before the record existed runs as it always did
  rm "$D/spec-cited"
  run orca objective digest "$D"
  spec_line_is 'Spec: 4 design points'
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
}

@test "plan-accept: a proposal older than spec.md, decisions.md, or objective.md is SPEC_CHANGED, with --check too; nothing installed" {
  planning_spec
  proposal_phase P1 'Errors' 'Design › Errors'
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  local f
  for f in spec.md decisions.md objective.md; do
    touch -t 202001010000 "$D/plan/proposed.md" "$D/spec.md" "$D/decisions.md" "$D/objective.md"
    touch -t 202001010005 "$D/$f"
    run orca objective plan-accept "$D" --check
    assert_fail_reason SPEC_CHANGED
    [[ "$output" == *"$f changed since"* ]] || return 1
    run orca objective plan-accept "$D"
    assert_fail_reason SPEC_CHANGED
    cmp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
    [ -f "$D/plan/proposed.md" ]
    [ ! -e "$D/spec-cited" ]
  done
  # a body edit between the check and the acceptance
  touch -t 202001010010 "$D/plan/proposed.md"
  run orca objective plan-accept "$D" --check
  [ "$status" -eq 0 ]
  sed -i.bak 's/^A 429 with a JSON body\.$/A 503 with a JSON body./' "$D/spec.md"
  run orca objective plan-accept "$D"
  assert_fail_reason SPEC_CHANGED
  cmp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  # planned again: a proposal written after the change goes in
  touch "$D/plan/proposed.md"
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  [ "$(cut -f1 "$D/spec-cited")" = P1 ]
}

@test "plan-accept and phase-add: a spec-cited that cannot be written, or a hash that cannot be made, installs nothing" {
  planning_spec
  proposal_phase P1 'Errors' 'Design › Errors'
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  cp "$D/plan/proposed.md" "$BATS_TEST_TMPDIR/proposal"
  mkdir "$D/spec-cited"
  run orca objective plan-accept "$D"
  assert_fail_reason WRITE_ERROR
  cmp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  cmp "$D/plan/proposed.md" "$BATS_TEST_TMPDIR/proposal"
  [ -z "$(find "$D" -maxdepth 1 -name '.obj.*')" ]
  rmdir "$D/spec-cited"
  # git cannot hash
  local real bin="$BATS_TEST_TMPDIR/bin"
  real="$(command -v git)"
  mkdir "$bin"
  printf '#!/bin/bash\ncase " $* " in *" hash-object --stdin "*) exit 1 ;; esac\nexec "%s" "$@"\n' "$real" >"$bin/git"
  chmod +x "$bin/git"
  PATH="$bin:$PATH" run orca objective plan-accept "$D"
  assert_fail_reason GIT_ERROR
  cmp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  cmp "$D/plan/proposed.md" "$BATS_TEST_TMPDIR/proposal"
  [ ! -e "$D/spec-cited" ]
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  # phase-add: the same, and a retry adds the phase once
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  cp "$D/spec-cited" "$BATS_TEST_TMPDIR/cited"
  printf '## P1 — More\n**State:** pending\n**Source:** loop\n**Decisions:** D1\n**Spec:** Design › Storage\n**Goal:** g\n**Acceptance:**\n- a\n' >"$BATS_TEST_TMPDIR/block"
  PATH="$bin:$PATH" run orca objective phase-add "$D" "$BATS_TEST_TMPDIR/block"
  assert_fail_reason GIT_ERROR
  cmp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  mv "$D/spec-cited" "$BATS_TEST_TMPDIR/real-cited"
  ln -s "$BATS_TEST_TMPDIR/real-cited" "$D/spec-cited"
  run orca objective phase-add "$D" "$BATS_TEST_TMPDIR/block"
  assert_fail_reason WRITE_ERROR
  cmp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  cmp "$BATS_TEST_TMPDIR/real-cited" "$BATS_TEST_TMPDIR/cited"
  [ -z "$(find "$D" -maxdepth 1 -name '.obj.*')" ]
  rm "$D/spec-cited"
  mv "$BATS_TEST_TMPDIR/real-cited" "$D/spec-cited"
  run orca objective phase-add "$D" "$BATS_TEST_TMPDIR/block"
  [ "$status" -eq 0 ]
  [ "$(grep -c '^## P2 — More$' "$D/phases.md")" = 1 ]
  [ "$(cut -f1 "$D/spec-cited" | tr '\n' ' ')" = 'P1 P2 ' ]
}

@test "SPEC_CHANGED fails closed: an unreadable record, a missing or malformed row, and a failing hash all hold the phase" {
  planning_spec
  proposal_phase P1 'Errors' 'Design › Errors'
  proposal_phase P2 'Storage' 'Design › Storage'
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  cp "$D/spec-cited" "$BATS_TEST_TMPDIR/cited"
  # P2's row gone, P1's not a hash
  printf 'P1\tnot-a-hash\n' >"$D/spec-cited"
  run orca objective digest "$D"
  spec_line_is 'Spec: 3 design points — changed under P1, P2: replan'
  run orca objective phase-start "$D" P2
  assert_fail_reason SPEC_CHANGED
  # the record is there but is not a file
  rm "$D/spec-cited"
  mkdir "$D/spec-cited"
  run orca objective digest "$D"
  spec_line_is 'Spec: 3 design points — changed under P1, P2: replan'
  run orca objective phase-start "$D" P1
  assert_fail_reason SPEC_CHANGED
  rmdir "$D/spec-cited"
  cp "$BATS_TEST_TMPDIR/cited" "$D/spec-cited"
  # the hash cannot be made
  local real bin="$BATS_TEST_TMPDIR/bin"
  real="$(command -v git)"
  mkdir "$bin"
  printf '#!/bin/bash\ncase " $* " in *" hash-object --stdin "*) exit 1 ;; esac\nexec "%s" "$@"\n' "$real" >"$bin/git"
  chmod +x "$bin/git"
  PATH="$bin:$PATH" run orca objective phase-start "$D" P1
  assert_fail_reason SPEC_CHANGED
  ! grep -q '^\*\*State:\*\* active' "$D/phases.md" || return 1
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
}

@test "verify-done binds the verification to the spec: spec.md edited afterwards makes it stale; one from before the record stands" {
  active_objective
  two_rounds P1
  run orca objective phase-done "$D" P1 main
  [ "$status" -eq 0 ]
  state_is verify
  run orca objective verify-done "$D" pass
  [ "$status" -eq 0 ]
  [ "$(cat "$D/spec-verified")" = "$(git hash-object "$D/spec.md")" ]
  state_is idle
  # the spec changes with no phase added: the verification no longer covers it
  printf '\n### New point\n\nSomething else.\n' >>"$D/spec.md"
  state_is verify
  run orca objective verify-done "$D" pass
  [ "$status" -eq 0 ]
  state_is idle
  # a record that cannot be read is stale too; none at all is a verification from before it
  rm "$D/spec-verified"
  mkdir "$D/spec-verified"
  state_is verify
  rmdir "$D/spec-verified"
  state_is idle
}

@test "digest: the Spec line counts design points, or says none or missing" {
  new_objective alpha
  run orca objective digest "$D"
  has_line 'Spec: no design points'
  design_spec
  run orca objective digest "$D"
  has_line 'Spec: 3 design points'
  printf '# Spec\n\n## Outcome\n\n## Non-goals\n\n## Constraints\n\n## Design\n\n### Only\n' >"$D/spec.md"
  run orca objective digest "$D"
  has_line 'Spec: 1 design point'
  rm "$D/spec.md"
  run orca objective digest "$D"
  [ "$status" -eq 0 ]
  has_line 'Spec: missing'
  [ ! -e "$D/spec.md" ]
}

# ---- phase-start ----------------------------------------------------------

@test "phase-start: pending to active with base and brief; a re-start keeps the base" {
  new_objective alpha
  decision D1 decided 'Per key?'
  decision D2 decided 'Unrelated?'
  phase P1 pending 'Bucket'
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  [ "$(frame_value started)" = yes ]
  [ "$(frame_value base_kept)" = no ]
  [ "$(frame_value arrival)" = branch_resumed ]
  [ "$(frame_value dir)" = "$D/phases/P1" ]
  [ "$(frame_value brief)" = "$D/phases/P1/brief.md" ]
  local base
  base="$(git -C "$R/orca-alpha" rev-parse HEAD)"
  [ "$(frame_value base)" = "$base" ]
  [ "$(cat "$D/phases/P1/base")" = "$base" ]
  # the round engine guards this work tree
  [ "$(cat "$D/phases/P1/worktree")" = "$R/orca-alpha" ]
  grep -qx '\*\*State:\*\* active' "$D/phases.md"
  state_is active
  # the brief: the block without its state lines, then its decisions only
  grep -qx '# P1 — Bucket' "$D/phases/P1/brief.md"
  grep -qx '\*\*Goal:\*\* BODY-TEXT-goal-P1' "$D/phases/P1/brief.md"
  grep -qx -- '- BODY-TEXT-acceptance' "$D/phases/P1/brief.md"
  grep -qx '### D1 — Per key?' "$D/phases/P1/brief.md"
  ! grep -q 'State:\*\* pending\|Source:\*\* plan\|D2 —' "$D/phases/P1/brief.md" || return 1
  # work moves HEAD; the re-start resumes against the same base
  echo work >"$R/orca-alpha/work.txt"
  git -C "$R/orca-alpha" add work.txt
  git -C "$R/orca-alpha" commit -qm work
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  [ "$(frame_value started)" = no ]
  [ "$(frame_value base_kept)" = yes ]
  [ "$(frame_value arrival)" = reused ]
  [ "$(frame_value base)" = "$base" ]
  [ "$(cat "$D/phases/P1/base")" = "$base" ]
  [ "$(grep -c '^\*\*State:\*\*' "$D/phases.md")" = 1 ]
}

# no_exploration — the last frame's exploration key is there and empty.
no_exploration() {
  printf '%s\n' "$output" | grep -qx 'exploration=' || { echo "expected an empty exploration key" >&2; return 1; }
}

@test "phase-start: the planner's matching notes are copied to exploration.md; absent or another title's are not" {
  new_objective alpha
  decision D1 decided 'Per key?'
  phase P1 pending 'Bucket'
  # no notes at all: an empty key, no file
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  no_exploration
  [ ! -e "$D/phases/P1/exploration.md" ]
  # notes written while the phase is active never reach it
  mkdir -p "$D/plan/notes"
  printf '# Exploration: P1 — Bucket\n## Gotchas\n- late\n' >"$D/plan/notes/P1.md"
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  [ "$(frame_value started)" = no ]
  no_exploration
  [ ! -e "$D/phases/P1/exploration.md" ]
}

@test "phase-start: exploration.md is the note whose first line is the phase's heading; a resumed phase keeps its copy" {
  new_objective alpha
  decision D1 decided 'Per key?'
  phase P1 pending 'Bucket'
  phase P2 pending 'Store'
  mkdir -p "$D/plan/notes"
  printf '# Exploration: P1 — Bucket\n**Explored at:** abc\n## Gotchas\n- GOTCHA-one' >"$D/plan/notes/P1.md"
  # a note left by a dropped phase that held the id under another title
  printf '# Exploration: P2 — Something else\n## Gotchas\n- stale\n' >"$D/plan/notes/P2.md"
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  [ "$(frame_value exploration)" = "$D/phases/P1/exploration.md" ]
  cmp "$D/plan/notes/P1.md" "$D/phases/P1/exploration.md"
  # the brief carries none of it
  ! grep -q 'GOTCHA-one\|Exploration' "$D/phases/P1/brief.md" || return 1
  # resumed: the copy stays as it was, whatever the note says now
  printf '# Exploration: P1 — Bucket\n## Gotchas\n- GOTCHA-two\n' >"$D/plan/notes/P1.md"
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  [ "$(frame_value started)" = no ]
  [ "$(frame_value exploration)" = "$D/phases/P1/exploration.md" ]
  grep -q 'GOTCHA-one' "$D/phases/P1/exploration.md"
  ! grep -q 'GOTCHA-two' "$D/phases/P1/exploration.md" || return 1
  # another title: not copied, and a copy an interrupted start left goes
  awk '/^\*\*State:\*\* active$/ { print "**State:** done"; print "**Commit:** 0123456789abcdef0123456789abcdef01234567"; next } { print }' \
    "$D/phases.md" >"$D/phases.tmp"
  mv "$D/phases.tmp" "$D/phases.md"
  mkdir -p "$D/phases/P2"
  printf 'left over\n' >"$D/phases/P2/exploration.md"
  run orca objective phase-start "$D" P2
  [ "$status" -eq 0 ]
  [ "$(frame_value started)" = yes ]
  no_exploration
  [ ! -e "$D/phases/P2/exploration.md" ]
}

@test "phase-start: notes with a near-miss first line, or reached through a symlink, are not copied" {
  new_objective alpha
  decision D1 decided 'Per key?'
  phase P1 pending 'Bucket'
  mkdir -p "$D/plan/notes"
  local first
  for first in '# Exploration: P1 — Bucket list' '# Exploration: P1 - Bucket' '## Exploration: P1 — Bucket' \
    '# Exploration: P1 — Bucket ' '# Exploration: P10 — Bucket' ''; do
    printf '%s\n## Gotchas\n- x\n' "$first" >"$D/plan/notes/P1.md"
    run orca objective phase-start "$D" P1
    [ "$status" -eq 0 ] || return 1
    no_exploration || { echo "copied for: $first" >&2; return 1; }
    [ ! -e "$D/phases/P1/exploration.md" ] || return 1
    awk '/^\*\*State:\*\* active$/ { print "**State:** pending"; next } { print }' "$D/phases.md" >"$D/phases.tmp"
    mv "$D/phases.tmp" "$D/phases.md"
  done
  printf '# Exploration: P1 — Bucket\n- SECRET-elsewhere\n' >"$BATS_TEST_TMPDIR/elsewhere.md"
  rm "$D/plan/notes/P1.md"
  ln -s "$BATS_TEST_TMPDIR/elsewhere.md" "$D/plan/notes/P1.md"
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  no_exploration
  [ ! -e "$D/phases/P1/exploration.md" ]
}

@test "phase-start: a restarted phase's old exploration.md is superseded with its rounds, and the fresh notes are copied" {
  new_objective alpha
  decision D1 decided 'Per key?'
  phase P1 pending 'Store'
  mkdir -p "$D/plan/notes"
  printf '# Exploration: P1 — Store\n- NOTE-old\n' >"$D/plan/notes/P1.md"
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  local pd="$D/phases/P1" base
  base="$(frame_value base)"
  grep -q 'NOTE-old' "$pd/exploration.md"
  decision D2 open 'Which store?'
  run orca objective phase-block "$D" P1 D2
  [ "$status" -eq 0 ]
  # the decision is made and the phase replanned under its id
  awk '/^## D2 — /{f=1} f && /^\*\*State:\*\*/{print "**State:** decided"; f=0; next} {print}' "$D/decisions.md" >"$D/decisions.tmp"
  mv "$D/decisions.tmp" "$D/decisions.md"
  P="$D/plan/proposed.md"
  printf '# Phases\n' >"$P"
  block "$P" P1 pending 'Store, on the decided backend' 'D1, D2'
  printf '# Exploration: P1 — Store, on the decided backend\n- NOTE-new\n' >"$D/plan/notes/P1.md"
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value restarted)" = P1 ]
  [ ! -e "$pd/exploration.md" ]
  grep -q 'NOTE-old' "$pd/superseded/1/exploration.md"
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  [ "$(frame_value started)" = yes ]
  [ "$(frame_value base)" = "$base" ]
  [ "$(frame_value exploration)" = "$pd/exploration.md" ]
  grep -q 'NOTE-new' "$pd/exploration.md"
  grep -q 'NOTE-old' "$pd/superseded/1/exploration.md"
}

@test "phase-start: an exploration.md it cannot write fails WRITE_ERROR and the phase stays pending" {
  new_objective alpha
  decision D1 decided 'Per key?'
  phase P1 pending 'Bucket'
  mkdir -p "$D/plan/notes" "$D/phases/P1"
  printf '# Exploration: P1 — Bucket\n' >"$D/plan/notes/P1.md"
  ln -s "$BATS_TEST_TMPDIR/elsewhere.md" "$D/phases/P1/exploration.md"
  run orca objective phase-start "$D" P1
  assert_fail_reason WRITE_ERROR
  refute_line 'rc=0'
  grep -qx '\*\*State:\*\* pending' "$D/phases.md"
  [ ! -e "$BATS_TEST_TMPDIR/elsewhere.md" ]
}

@test "phase-start: a brief or base it cannot write fails WRITE_ERROR and the phase stays pending" {
  new_objective alpha
  decision D1 decided 'Per key?'
  phase P1 pending 'Bucket'
  mkdir -p "$D/phases/P1"
  ln -s "$BATS_TEST_TMPDIR/elsewhere.md" "$D/phases/P1/brief.md"
  run orca objective phase-start "$D" P1
  assert_fail_reason WRITE_ERROR
  refute_line 'rc=0'
  grep -qx '\*\*State:\*\* pending' "$D/phases.md"
  [ ! -e "$BATS_TEST_TMPDIR/elsewhere.md" ]
  rm "$D/phases/P1/brief.md" "$D/phases/P1/base"
  # a base path that is a dangling link: unreadable, then unwritable
  ln -s "$BATS_TEST_TMPDIR/nowhere" "$D/phases/P1/base"
  run orca objective phase-start "$D" P1
  assert_fail_reason WRITE_ERROR
  refute_line 'rc=0'
  grep -qx '\*\*State:\*\* pending' "$D/phases.md"
  [ ! -e "$D/phases/P1/brief.md" ]
}

@test "write failures stop phase-done, phase-block, phase-add, and plan-accept before they report success" {
  new_objective alpha
  decision D1 decided 'Per key?'
  phase P1 active 'Bucket'
  mkdir -p "$D/phases/P1/responses"
  printf '{"checks":{"commands":["t"],"pass":true,"failure":""},"findings":[],"followups":[],"status":"done","questions":[]}\n' \
    >"$D/phases/P1/responses/round-0.json"
  ln -s "$BATS_TEST_TMPDIR/elsewhere.md" "$D/report.md"
  run orca objective phase-done "$D" P1 "$(git -C "$R/main" rev-parse HEAD)"
  assert_fail_reason WRITE_ERROR
  refute_line 'rc=0'
  grep -qx '\*\*State:\*\* active' "$D/phases.md"
  run orca objective phase-block "$D" P1 D1
  assert_fail_reason WRITE_ERROR
  grep -qx '\*\*State:\*\* active' "$D/phases.md"
  rm "$D/report.md"
}

@test "ids: phase-add gives the next id, and a phase directory keeps its id taken" {
  new_objective alpha
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  block "$BATS_TEST_TMPDIR/p.md" P9 pending 'Fresh' none loop
  run orca objective phase-add "$D" "$BATS_TEST_TMPDIR/p.md"
  [ "$status" -eq 0 ]
  [ "$(frame_value phase)" = P2 ]
  grep -qx '## P2 — Fresh' "$D/phases.md"
  ! grep -q '^## P9' "$D/phases.md" || return 1
  # a phase directory left behind counts
  mkdir -p "$D/phases/P7" "$D/plan"
  P="$D/plan/proposed.md"
  cp "$D/phases.md" "$P"
  block "$P" P3 pending 'Behind a directory' none
  run orca objective plan-accept "$D" --check
  assert_fail_reason PLAN_BAD_ID
  [[ "$output" == *'the next id is P8'* ]] || return 1
}

@test "plan-accept: dropping an attempted phase whose work may remain is PLAN_DROPS_WORK; reverted, it passes" {
  new_objective alpha
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  local W="$R/orca-alpha" base
  decision D1 decided 'Per key?'
  decision D2 decided 'Drop the store?'
  phase P1 blocked 'Store' D2
  mkdir -p "$D/phases/P1"
  base="$(git -C "$W" rev-parse HEAD)"
  printf '%s\n' "$base" >"$D/phases/P1/base"
  mkdir -p "$D/plan"
  P="$D/plan/proposed.md"
  printf '# Phases\n' >"$P"
  block "$P" P2 pending 'Something else' D1
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  # left uncommitted in the worktree
  echo half >"$W/store.txt"
  run orca objective plan-accept "$D"
  refused PLAN_DROPS_WORK
  [[ "$output" == *'uncommitted changes'* ]] || return 1
  # salvaged into a commit past its base (an archive and undo)
  git -C "$W" add -A && git -C "$W" commit -qm 'wip: alpha — set aside, partial work'
  run orca objective plan-accept "$D"
  refused PLAN_DROPS_WORK
  [[ "$output" == *'moved past its base'* ]] || return 1
  # --check refuses the same way
  run orca objective plan-accept "$D" --check
  assert_fail_reason PLAN_DROPS_WORK
  # reverted: the branch back at its base, the tree clean
  git -C "$W" reset -q --hard "$base"
  run orca objective plan-accept "$D"
  [ "$status" -eq 0 ]
  ! grep -q '^## P1' "$D/phases.md"
}

@test "phase-start: a pending phase behind a blocked one, or with a decision open, does not start; an active one resumes" {
  new_objective alpha
  decision D1 decided 'Per key?'
  decision D2 deferred 'Which store?'
  phase P1 blocked 'Store' D2
  phase P2 pending 'Middleware'
  run orca objective phase-start "$D" P2
  assert_fail_reason PHASE_BLOCKED
  [[ "$output" == *'P1 on D2'* ]] || return 1
  grep -qx '\*\*State:\*\* pending' "$D/phases.md"
  [ ! -e "$D/phases/P2" ] && [ ! -e "$R/orca-alpha" ]
  # /orca:loop's shortcut is refused the same way
  block "$BATS_TEST_TMPDIR/p3.md" P3 pending 'Loop fix' none loop
  run orca objective phase-add "$D" "$BATS_TEST_TMPDIR/p3.md"
  assert_fail_reason PHASE_BLOCKED
  ! grep -q '^## P3' "$D/phases.md"
  # even once the decision is decided: the plan is redone first
  sed -i.bak 's/^\*\*State:\*\* deferred$/**State:** decided/' "$D/decisions.md"
  run orca objective phase-start "$D" P2
  assert_fail_reason PHASE_BLOCKED
  # an open decision stops a new phase too
  sed -i.bak 's/^\*\*State:\*\* blocked$/**State:** done/' "$D/phases.md"
  decision D3 open 'Bursts?'
  run orca objective phase-start "$D" P2
  assert_fail_reason DECISION_OPEN
  # but an active phase resumes
  sed -i.bak '/^## P2 — /,/^\*\*Acceptance/ s/^\*\*State:\*\* pending$/**State:** active/' "$D/phases.md"
  run orca objective phase-start "$D" P2
  [ "$status" -eq 0 ]
  [ "$(frame_value started)" = no ]
}

@test "phase-start: a done or blocked phase, another active one, or an unknown id is refused, nothing written" {
  new_objective alpha
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  phase P2 blocked 'Store' D1
  phase P3 active 'Middleware'
  phase P4 pending 'Docs'
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  run orca objective phase-start "$D" P1
  assert_fail_reason PHASE_STATE
  run orca objective phase-start "$D" P2
  assert_fail_reason PHASE_STATE
  run orca objective phase-start "$D" P4
  assert_fail_reason PHASE_ACTIVE
  run orca objective phase-start "$D" P9
  assert_fail_reason NO_PHASE
  run orca objective phase-start "$D" 4
  assert_fail_reason BAD_ARGS
  cmp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  [ ! -e "$D/phases" ]
  [ ! -e "$R/orca-alpha" ]
}

# ---- phase-done and phase-block -------------------------------------------

# review <P> <N> <findings-json-array> / response <P> <N> <pass> <commands>
# <findings> <followups> — one round file in $D/phases/<P>.
review() {
  mkdir -p "$D/phases/$1/reviews"
  printf '{"findings":%s}\n' "$3" >"$D/phases/$1/reviews/round-$2.json"
}
response() {
  mkdir -p "$D/phases/$1/responses"
  printf '{"status":"done","questions":[],"checks":{"commands":%s,"pass":%s,"failure":"%s"},"findings":%s,"followups":%s}\n' \
    "$4" "$3" "$([ "$3" = true ] || printf red)" "$5" "$6" >"$D/phases/$1/responses/round-$2.json"
}
finding() { # <severity> <file> <title> [fix_location]
  printf '{"severity":"%s","file":"%s","line":1,"title":"%s","body":"BODY-TEXT","fix_location":"%s"}' \
    "$1" "$2" "$3" "${4:-local code}"
}
disposition() { # <title> <file> <outcome> <reason>
  printf '{"title":"%s","file":"%s","outcome":"%s","reason":"%s"}' "$1" "$2" "$3" "$4"
}

# two_rounds <P> — a phase reviewed twice: round 1 a High (fixed), a
# Medium (declined), a Low (settled by a ruling), an out-of-scope High;
# round 2 a Low fixed after it and the out-of-scope High again; one gap.
two_rounds() {
  response "$1" 0 true '["make test"]' '[]' '[]'
  review "$1" 1 "[$(finding High a.c 'Crash on empty'),$(finding Medium b.c 'Slow path'),$(finding Low c.c 'Naming'),$(finding High old.c 'Old bug' 'another work item')]"
  response "$1" 1 true '["make test"]' \
    "[$(disposition 'Crash on empty' a.c fixed guarded),$(disposition 'Slow path' b.c declined 'not hot'),$(disposition Naming c.c disputed 'fine as is'),$(disposition 'Old bug' old.c out_of_scope pre-existing)]" \
    '[{"title":"CRLF input","file":null,"why":"the brief names LF only"}]'
  printf -- '- Naming\t· c.c\t— declined: the user keeps the name\n' >"$D/phases/$1/declines.md"
  review "$1" 2 "[$(finding Low d.c Typo),$(finding High old.c 'Old bug' 'another work item')]"
  response "$1" 2 true '["make test","make lint"]' \
    "[$(disposition Typo d.c fixed fixed),$(disposition 'Old bug' old.c out_of_scope pre-existing)]" \
    '[{"title":"CRLF input","file":null,"why":"the brief names LF only"}]'
}

# clean_round <P> [pass] — one clean review, checks as given.
clean_round() {
  response "$1" 0 "${2:-true}" '["make test"]' '[]' '[]'
  review "$1" 1 '[]'
}

active_objective() { # an objective with D1 decided and P1 active; reviewer pinned
  new_objective alpha
  printf 'reviewer=claude\n' >"$R/.orca/config"
  decision D1 decided 'Per key?'
  phase P1 active 'Token bucket'
  SHA="$(git -C "$R" rev-parse main)"
}

@test "phase-done: renders the entry, follow-ups, and the report skeleton from the phase files" {
  active_objective
  two_rounds P1
  run orca objective phase-done "$D" P1 main
  [ "$status" -eq 0 ]
  [ "$(frame_value commit)" = "$SHA" ]
  [ "$(frame_value headline.b64 | base64 --decode)" = "P1 — Token bucket — ${SHA:0:7}" ]
  [ "$(frame_value followups_added)" = 3 ]
  [ "$(frame_value deliverable_state)" = verified ]
  grep -qx "\*\*Commit:\*\* $SHA" "$D/phases.md"
  grep -qx '\*\*State:\*\* done' "$D/phases.md"
  local want
  want="# Report: alpha

**Deliverable:** \`feature/alpha\`
**Deliverable state:** verified

## Phases

### P1 — Token bucket — ${SHA:0:7}
- Decisions: D1
- Review: claude, 2 rounds, Critical/High fixed 1
- Fixed after the last review: Typo
- Declined: Naming — the user keeps the name
- Follow-ups: F1, F2, F3
- Checks: pass — make test, make lint

## Blocked

None

## Follow-ups

- F1 · P1 · out of scope · Old bug — old.c
- F2 · P1 · left unfixed (Medium) · Slow path — not hot
- F3 · P1 · gap · CRLF input — the brief names LF only

## Landing

git merge --no-ff feature/alpha"
  if [ "$(cat "$D/report.md")" != "$want" ]; then
    printf 'expected:\n%s\nactual:\n%s\n' "$want" "$(cat "$D/report.md")" >&2
    return 1
  fi
  ! grep -q BODY-TEXT "$D/report.md" || return 1
  state_is verify
  [ "$(list_line | cut -f8)" = followups:3 ]
}

@test "phase-done: the Review line names the reviewers recorded for the rounds, the config only when none is" {
  active_objective
  two_rounds P1
  printf 'reviewer\t1\tcodex\nreviewer\t2\tcodex\n' >"$D/phases/P1/reviewers"
  run orca objective phase-done "$D" P1 main
  [ "$status" -eq 0 ]
  grep -qx -- '- Review: codex, 2 rounds, Critical/High fixed 1' "$D/report.md"
  phase P2 active 'Middleware'
  two_rounds P2
  printf 'reviewer\t1\tcodex\nreviewer\t2\tclaude\n' >"$D/phases/P2/reviewers"
  run orca objective phase-done "$D" P2 main
  [ "$status" -eq 0 ]
  grep -qx -- '- Review: codex ×1, claude ×1, 2 rounds, Critical/High fixed 1' "$D/report.md"
}

@test "phase-done: a follow-up repeated by a later phase keeps its id; ids are never reused" {
  active_objective
  two_rounds P1
  run orca objective phase-done "$D" P1 main
  [ "$status" -eq 0 ]
  # the user prunes F3 from the report by hand; F3 is still never given again
  sed -i.bak '/^- F3 /d' "$D/report.md"
  phase P2 active 'Middleware'
  response P2 0 true '["make test"]' '[]' '[]'
  review P2 1 "[$(finding High old.c 'Old bug' 'another work item'),$(finding Medium x.c 'New thing' 'another work item')]"
  response P2 1 true '["make test"]' \
    "[$(disposition 'Old bug' old.c out_of_scope again),$(disposition 'New thing' x.c out_of_scope new)]" \
    '[{"title":"CRLF input","file":"io.c","why":"a different file"}]'
  run orca objective phase-done "$D" P2 main
  [ "$status" -eq 0 ]
  [ "$(frame_value followups_added)" = 2 ]
  grep -qx -- '- Follow-ups: F1, F4, F5' "$D/report.md"
  [ "$(grep -c '^- F1 ' "$D/report.md")" = 1 ]
  grep -qx -- '- F4 · P2 · out of scope · New thing — x.c' "$D/report.md"
  grep -qx -- '- F5 · P2 · gap · CRLF input — a different file' "$D/report.md"
  ! grep -q '^- F3 ' "$D/report.md" || return 1
  [ "$(cut -f1 "$D/followups" | tr '\n' ' ')" = 'F1 F2 F3 F4 F5 ' ]
  # entries stay in order under ## Phases
  [ "$(grep '^### ' "$D/report.md" | cut -c5-6 | tr '\n' ' ')" = 'P1 P2 ' ]
}

@test "phase-done: the deliverable state only goes down" {
  active_objective
  clean_round P1 false
  run orca objective phase-done "$D" P1 main
  [ "$status" -eq 0 ]
  [ "$(frame_value deliverable_state)" = unverified ]
  grep -qx -- '- Checks: fail — make test' "$D/report.md"
  local downgraded="**Deliverable state:** unverified — P1 (${SHA:0:7}) committed with checks failing"
  grep -qxF "$downgraded" "$D/report.md"
  # a later clean phase never upgrades it, nor rewrites the reason
  phase P2 active 'Middleware'
  clean_round P2
  run orca objective phase-done "$D" P2 main
  [ "$status" -eq 0 ]
  [ "$(frame_value deliverable_state)" = unverified ]
  grep -qxF "$downgraded" "$D/report.md"
  [ "$(grep -c '^\*\*Deliverable state:\*\*' "$D/report.md")" = 1 ]
}

@test "phase-done: gating findings left in the last review, or no review at all, downgrade" {
  active_objective
  response P1 0 true '["make test"]' '[]' '[]'
  review P1 1 "[$(finding Critical a.c 'Data loss')]"
  run orca objective phase-done "$D" P1 main
  [ "$status" -eq 0 ]
  [ "$(frame_value deliverable_state)" = unverified ]
  grep -q '^\*\*Deliverable state:\*\* unverified — P1 .* committed with Critical/High findings unresolved$' "$D/report.md"
  new_objective beta
  printf 'reviewer=claude\n' >"$R/.orca/config"
  phase P1 active 'Unreviewed'
  response P1 0 true '[]' '[]' '[]'
  run orca objective phase-done "$D" P1 main
  [ "$status" -eq 0 ]
  grep -q '^\*\*Deliverable state:\*\* unverified — P1 .* committed unreviewed$' "$D/report.md"
  grep -qx -- '- Review: claude, 0 rounds, Critical/High fixed 0' "$D/report.md"
  grep -qx -- '- Checks: pass' "$D/report.md"
  grep -qx -- '- Decisions: D1' "$D/report.md"
}

@test "phase-done: a phase not active, a bad sha, missing or malformed rounds fail typed with nothing written" {
  active_objective
  phase P2 pending 'Later'
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  run orca objective phase-done "$D" P2 main
  assert_fail_reason PHASE_STATE
  run orca objective phase-done "$D" P1 no-such-ref
  assert_fail_reason BAD_REF
  run orca objective phase-done "$D" P1 main
  assert_fail_reason BAD_ROUNDS
  clean_round P1
  printf '{"findings":[' >"$D/phases/P1/reviews/round-1.json"
  run orca objective phase-done "$D" P1 main
  assert_fail_reason BAD_JSON
  review P1 1 '[]'
  printf '{"findings":[]}' >"$D/phases/P1/responses/round-0.json"
  run orca objective phase-done "$D" P1 main
  assert_fail_reason BAD_JSON
  cmp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  [ ! -e "$D/report.md" ]
  [ ! -e "$D/followups" ]
}

@test "phase-done: a sha equal to the phase's base, or off its line, is BAD_COMMIT with nothing written" {
  active_objective
  clean_round P1
  local base child other
  base="$(git -C "$R" rev-parse main)"
  printf '%s\n' "$base" >"$D/phases/P1/base"
  cp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  run orca objective phase-done "$D" P1 "$base"
  assert_fail_reason BAD_COMMIT
  [[ "$output" == *"is P1's base"* ]] || return 1
  child="$(git -C "$R" commit-tree "$base^{tree}" -p "$base" -m child)"
  other="$(git -C "$R" commit-tree "$base^{tree}" -m unrelated)"
  run orca objective phase-done "$D" P1 "$other"
  assert_fail_reason BAD_COMMIT
  cmp "$D/phases.md" "$BATS_TEST_TMPDIR/phases.before"
  [ ! -e "$D/report.md" ]
  run orca objective phase-done "$D" P1 "$child"
  [ "$status" -eq 0 ]
  [ "$(frame_value commit)" = "$child" ]
}

@test "phase-block: active to blocked on a decision, the report's Blocked section says so" {
  active_objective
  phase P2 pending 'Middleware'
  phase P3 pending 'Docs'
  decision D2 open 'Which store?' 'P1 (implementer question)'
  run orca objective phase-block "$D" P1 D2
  [ "$status" -eq 0 ]
  [ "$(frame_value blocked_on)" = D2 ]
  [ "$(frame_value waiting)" = 2 ]
  grep -qx '\*\*State:\*\* blocked' "$D/phases.md"
  grep -qx '\*\*Blocked on:\*\* D2' "$D/phases.md"
  [ "$(sed -n '/^## Blocked$/,/^## /p' "$D/report.md" | sed -n 3p)" = 'P1 — waiting on D2: Which store?' ]
  grep -qx '\*\*Deliverable state:\*\* verified' "$D/report.md"
  state_is blocked
  [ "$(list_line | cut -f6-7)" = $'pending:2\tblocked:1' ]
  run orca objective phase-block "$D" P1 D2
  assert_fail_reason PHASE_STATE
  phase P4 active 'Another'
  run orca objective phase-block "$D" P4 D9
  assert_fail_reason NO_DECISION
  run orca objective phase-block "$D" P4 decision
  assert_fail_reason BAD_ARGS
}

# ---- verify-done ----------------------------------------------------------

@test "verify-done: a pass after the last phase ends the verify state until a phase is added" {
  new_objective alpha
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  printf '# Report: alpha\n\n**Deliverable:** `feature/alpha`\n**Deliverable state:** verified\n\n## Phases\n\n### P1 — Bucket — 0123456\n- Checks: pass\n\n## Blocked\n\nNone\n\n## Follow-ups\n\nNone\n\n## Landing\n\ngit merge --no-ff feature/alpha\n' >"$D/report.md"
  state_is verify
  local tip
  tip="$(git -C "$R" rev-parse feature/alpha)"
  run orca objective verify-done "$D" pass
  [ "$status" -eq 0 ]
  [ "$(frame_value result)" = pass ]
  [ "$(frame_value phase)" = P1 ]
  [ "$(frame_value tip)" = "$tip" ]
  [ "$(frame_value deliverable_state)" = verified ]
  # the line sits right after the deliverable state; nothing else moves
  [ "$(sed -n 4,5p "$D/report.md")" = "**Deliverable state:** verified
**Final verification:** pass after P1 (${tip:0:7})" ]
  grep -qx '### P1 — Bucket — 0123456' "$D/report.md"
  state_is idle
  run orca objective digest "$D"
  [[ "$output" == *"Final verification: pass after P1 (${tip:0:7})"* ]] || return 1
  # a phase added after it makes the record stale
  phase P2 done 'Fix'
  state_is verify
  run orca objective verify-done "$D" pass
  [ "$status" -eq 0 ]
  [ "$(grep -c '^\*\*Final verification:\*\*' "$D/report.md")" = 1 ]
  grep -qx "\*\*Final verification:\*\* pass after P2 (${tip:0:7})" "$D/report.md"
  state_is idle
}

@test "verify-done: a fail names why, turns the deliverable unverified, and ends the verify state" {
  new_objective alpha
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  local tip
  tip="$(git -C "$R" rev-parse feature/alpha)"
  run orca objective verify-done "$D" fail
  assert_fail_reason BAD_ARGS
  [ ! -e "$D/report.md" ]
  run orca objective verify-done "$D" pass 'no reason wanted'
  assert_fail_reason BAD_ARGS
  run orca objective verify-done "$D" maybe
  assert_fail_reason BAD_ARGS
  run orca objective verify-done "$D" fail 'make test: 2 failing in bucket_test'
  [ "$status" -eq 0 ]
  [ "$(frame_value deliverable_state)" = unverified ]
  grep -qx "\*\*Deliverable state:\*\* unverified — final verification failed after P1 (${tip:0:7}): make test: 2 failing in bucket_test" "$D/report.md"
  grep -qx "\*\*Final verification:\*\* fail after P1 (${tip:0:7}) — make test: 2 failing in bucket_test" "$D/report.md"
  state_is idle
  printf 'final\tverify-fail\t%s\n' "$tip" | cmp - "$D/taints"
  # a later pass re-checks exactly what failed, so it restores the state
  run orca objective verify-done "$D" pass
  [ "$status" -eq 0 ]
  [ "$(frame_value deliverable_state)" = verified ]
  [ "$(frame_value restored)" = yes ]
  [ "$(sed -n 4,6p "$D/report.md")" = "**Deliverable state:** verified
(was unverified — final verification failed after P1 (${tip:0:7}): make test: 2 failing in bucket_test; restored by final verification after P1 (${tip:0:7}))
**Final verification:** pass after P1 (${tip:0:7})" ]
}

@test "verify-done: refused before every phase is done, with no phase, and on an archived objective" {
  new_objective alpha
  run orca objective verify-done "$D" pass
  assert_fail_reason NO_PHASE
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  phase P2 pending 'Middleware'
  run orca objective verify-done "$D" pass
  assert_fail_reason PHASE_STATE
  [ ! -e "$D/report.md" ]
  sed -i.bak 's/^\*\*State:\*\* pending$/**State:** done/' "$D/phases.md"
  printf 'state=abandoned\n' >"$D/archived"
  run orca objective verify-done "$D" pass
  assert_fail_reason ARCHIVED
}

# ---- the baseline and the taints ledger -----------------------------------

@test "baseline add: ids from B1, never reused, control bytes as spaces; the digest counts them" {
  new_objective alpha
  run orca objective digest "$D"
  [[ "$output" == *$'\nBaseline: none\n'* ]] || return 1
  run orca objective baseline "$D" add $'make lint: gocognit on registerRoutes\t(main.go)' $'red at\nbase'
  [ "$status" -eq 0 ]
  [ "$(frame_value id)" = B1 ]
  [ "$(frame_value wrote)" = baseline ]
  printf 'B1\tmake lint: gocognit on registerRoutes (main.go)\tred at base\n' | cmp - "$D/baseline"
  # a hand-pruned entry's id is still past: the highest id counts
  printf 'B3\tmake test: clock\tred at base\n' >"$D/baseline"
  run orca objective baseline "$D" add 'make vet: shadow' 'predates the objective'
  [ "$status" -eq 0 ]
  [ "$(frame_value id)" = B4 ]
  [ "$(cut -f1 "$D/baseline" | tr '\n' ' ')" = 'B3 B4 ' ]
  run orca objective digest "$D"
  [[ "$output" == *$'\nBaseline: 2 known red at base — B3, B4\n'* ]] || return 1
}

@test "baseline add: bad arguments, a bad dir, and an archived objective fail typed, nothing written" {
  new_objective alpha
  run orca objective baseline "$D" add '' 'reason'
  assert_fail_reason BAD_ARGS
  run orca objective baseline "$D" add 'desc' $'\t'
  assert_fail_reason BAD_ARGS
  run orca objective baseline "$D" remove 'desc' 'reason'
  assert_fail_reason BAD_ARGS
  run orca objective baseline "$D" add 'desc'
  assert_fail_reason BAD_ARGS
  run orca objective baseline "$BATS_TEST_TMPDIR" add 'desc' 'reason'
  assert_fail_reason BAD_DIR
  run orca objective baseline "$R/.orca/objectives/nope" add 'desc' 'reason'
  assert_fail_reason BAD_DIR
  printf 'state=abandoned\n' >"$D/archived"
  run orca objective baseline "$D" add 'desc' 'reason'
  assert_fail_reason ARCHIVED
  [ ! -e "$D/baseline" ]
}

@test "phase-done: a red that is only a baseline entry's is a pass, named on the Checks line" {
  active_objective
  run orca objective baseline "$D" add 'make lint: gocognit on main.go' 'red at base'
  [ "$status" -eq 0 ]
  mkdir -p "$D/phases/P1/reviews" "$D/phases/P1/responses"
  printf '{"status":"done","questions":[],"checks":{"commands":["make test","make lint"],"pass":true,"failure":"","baseline":["B1"]},"findings":[],"followups":[]}\n' \
    >"$D/phases/P1/responses/round-0.json"
  review P1 1 '[]'
  run orca objective phase-done "$D" P1 main
  [ "$status" -eq 0 ]
  [ "$(frame_value deliverable_state)" = verified ]
  grep -qx -- '- Checks: pass (known red at base: B1) — make test, make lint' "$D/report.md"
  grep -qx '\*\*Deliverable state:\*\* verified' "$D/report.md"
  [ ! -e "$D/taints" ]
}

@test "taints: phase-done, a failed verification, and archive's set-aside each append one line, whatever the state" {
  active_objective
  clean_round P1 false
  run orca objective phase-done "$D" P1 main
  [ "$status" -eq 0 ]
  phase P2 active 'Middleware'
  response P2 0 true '["make test"]' '[]' '[]'
  review P2 1 "[$(finding Critical a.c 'Data loss')]"
  run orca objective phase-done "$D" P2 main
  [ "$status" -eq 0 ]
  phase P3 active 'Docs'
  response P3 0 true '[]' '[]' '[]'
  run orca objective phase-done "$D" P3 main
  [ "$status" -eq 0 ]
  local tip
  tip="$(git -C "$R" rev-parse feature/alpha)"
  run orca objective verify-done "$D" fail 'make test red'
  [ "$status" -eq 0 ]
  [ "$(cat "$D/taints")" = "P1	checks	$SHA
P2	unfixed	$SHA
P3	unreviewed	$SHA
final	verify-fail	$tip" ]
  # the state line still names the first downgrade only
  grep -qxF "**Deliverable state:** unverified — P1 (${SHA:0:7}) committed with checks failing" "$D/report.md"
}

@test "taints: archive's set-aside outside any phase is recorded with the tip it salvaged onto" {
  opened alpha
  printf 'wip\n' >"$W/loose.txt"
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  cut -f1-2 "$D/taints" | grep -qx $'archive\tarchive'
  [ "$(wc -l <"$D/taints" | tr -d ' ')" = 1 ]
}

@test "decision-add: the next id, a blank line before, from a file or stdin" {
  new_objective alpha
  decision D1 decided 'Per key?'
  decision D3 open 'Burst size?'
  printf '## — Which store?\n**State:** decided\n**Source:** P1 round 2 (stall)\n**Options:** a · b\n**Decision:** a\n**Why:** simpler\n' >"$BATS_TEST_TMPDIR/entry.md"
  run orca objective decision-add "$D" "$BATS_TEST_TMPDIR/entry.md"
  [ "$status" -eq 0 ]
  [ "$(frame_value id)" = D4 ]
  [ "$(frame_value wrote)" = decisions.md ]
  [ "$(tail -n 7 "$D/decisions.md")" = "
## D4 — Which store?
**State:** decided
**Source:** P1 round 2 (stall)
**Options:** a · b
**Decision:** a
**Why:** simpler" ]
  run bash -c 'printf "\n\n## — Later?\n**State:** open\n**Source:** discussion\n\n" | bash "$1/orca.sh" objective decision-add "$2" -' _ "$SCRIPTS" "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value id)" = D5 ]
  [ "$(tail -n 4 "$D/decisions.md")" = "
## D5 — Later?
**State:** open
**Source:** discussion" ]
  run orca objective digest "$D"
  [[ "$output" == *"D5  open  Later?"* ]] || return 1
}

@test "decision-add: an empty decisions file starts at D1" {
  new_objective alpha
  : >"$D/decisions.md"
  run bash -c 'printf "## — First?\n**State:** deferred\n**Why:** later\n" | bash "$1/orca.sh" objective decision-add "$2" -' _ "$SCRIPTS" "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value id)" = D1 ]
  [ "$(cat "$D/decisions.md")" = "## D1 — First?
**State:** deferred
**Why:** later" ]
}

@test "decision-add: a missing or bad state, an id given, two entries, or a missing file fail typed, nothing written" {
  new_objective alpha
  cp "$D/decisions.md" "$BATS_TEST_TMPDIR/before"
  local entry
  for entry in \
    '## — Q?\n**Source:** discussion\n' \
    '## — Q?\n**State:** maybe\n' \
    '## D7 — Q?\n**State:** open\n' \
    'Q?\n**State:** open\n' \
    '## — Q?\n**State:** open\n## — R?\n**State:** open\n'; do
    printf "$entry" >"$BATS_TEST_TMPDIR/entry.md"
    run orca objective decision-add "$D" "$BATS_TEST_TMPDIR/entry.md"
    assert_fail_reason BAD_ENTRY
  done
  run orca objective decision-add "$D" "$BATS_TEST_TMPDIR/nope.md"
  assert_fail_reason NO_FILE
  run orca objective decision-add "$D"
  assert_fail_reason BAD_ARGS
  cmp "$D/decisions.md" "$BATS_TEST_TMPDIR/before"
}

# restore_case <taint-kind...> — a done objective whose report is
# unverified and whose taints ledger holds one line per kind given.
restore_case() {
  new_objective "r$RANDOM"
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  printf '# Report: x\n\n**Deliverable:** `feature/x`\n**Deliverable state:** unverified — P1 (0123456) committed with checks failing\n\n## Phases\n\n## Blocked\n\nNone\n' >"$D/report.md"
  local kind
  for kind in "$@"; do printf 'P1\t%s\t0123456\n' "$kind" >>"$D/taints"; done
}

@test "verify-done pass: restores after checks and verify-fail taints, never after unfixed, unreviewed, archive, or for a legacy objective" {
  restore_case checks verify-fail checks
  run orca objective verify-done "$D" pass
  [ "$status" -eq 0 ]
  [ "$(frame_value deliverable_state)" = verified ]
  [ "$(frame_value restored)" = yes ]
  grep -qx '\*\*Deliverable state:\*\* verified' "$D/report.md"
  grep -q '^(was unverified — P1 (0123456) committed with checks failing; restored by final verification after P1 ([0-9a-f]\{7\}))$' "$D/report.md"
  # a second pass keeps one history line
  run orca objective verify-done "$D" pass
  [ "$status" -eq 0 ]
  [ "$(frame_value restored)" = no ]
  [ "$(grep -c '^(was unverified' "$D/report.md")" = 1 ]
  local kind
  for kind in unfixed unreviewed archive legacy bogus; do
    restore_case checks "$kind"
    run orca objective verify-done "$D" pass
    [ "$status" -eq 0 ]
    [ "$(frame_value deliverable_state)" = unverified ] || { echo "restored after $kind" >&2; return 1; }
    [ "$(frame_value restored)" = no ]
    grep -q '^\*\*Deliverable state:\*\* unverified — P1' "$D/report.md"
    ! grep -q '^(was unverified' "$D/report.md" || return 1
  done
  # an objective from before the ledger: unverified with no taints file
  restore_case
  run orca objective verify-done "$D" pass
  [ "$status" -eq 0 ]
  [ "$(frame_value deliverable_state)" = unverified ]
  # ... whose first taint since is preceded by a permanent legacy line
  restore_case
  run orca objective verify-done "$D" fail 'still red'
  [ "$status" -eq 0 ]
  [ "$(cut -f2 "$D/taints" | tr '\n' ' ')" = 'legacy verify-fail ' ]
  run orca objective verify-done "$D" pass
  [ "$status" -eq 0 ]
  [ "$(frame_value deliverable_state)" = unverified ]
}

@test "phase subcommands refuse an archived objective" {
  active_objective
  printf 'state=abandoned\n' >"$D/archived"
  run orca objective phase-done "$D" P1 main
  assert_fail_reason ARCHIVED
  run orca objective phase-start "$D" P1
  assert_fail_reason ARCHIVED
  run orca objective phase-block "$D" P1 D1
  assert_fail_reason ARCHIVED
  run orca objective plan-accept "$D" --check
  assert_fail_reason ARCHIVED
  run orca objective phase-add "$D" "$D/phases.md"
  assert_fail_reason ARCHIVED
}

# ---- spikes -----------------------------------------------------------

# spike <minutes> <question> — spike-start with the question on stdin;
# sets S (the id), SW (the scratch worktree), SF (the spike file), SD
# (the draft path).
spike() {
  run bash -c "printf '%s\n' \"\$2\" | bash '$SCRIPTS/orca.sh' objective spike-start '$D' \"\$1\" -" _ "$1" "$2"
  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&2; return 1; }
  S="$(frame_value id)" SW="$(frame_value worktree)" SF="$(frame_value spike)" SD="$(frame_value draft)"
}

# findings <verdict> <answer> — the agent's draft for spike $S.
findings() {
  printf '**Verdict:** %s\n**Answer:** %s\n\n## Tried\n\n- ran it\n\n## Learned\n\n- it works\n\n## Limits\n\n- only on macOS\n\n\n' "$1" "$2" >"$SD"
}

@test "spike-start: ids from S1, never reused; a detached scratch worktree at the branch tip; the file's header and question" {
  new_objective alpha
  local tip
  tip="$(git -C "$R/main" rev-parse feature/alpha)"
  spike 20 $'\n\nDoes the cache survive a restart?\nA yes is: the second run reads it.\n\n'
  [ "$S" = S1 ]
  [ "$SW" = "$R/.orca/spikes/${D##*/}-S1" ]
  [ "$SF" = "$D/spikes/S1.md" ]
  [ "$SD" = "$D/spikes/S1.draft.md" ]
  [ "$(frame_value commit)" = "$tip" ]
  [ "$(frame_value minutes)" = 20 ]
  [ "$(git -C "$SW" rev-parse HEAD)" = "$tip" ]
  ! git -C "$SW" symbolic-ref -q HEAD || return 1
  [ ! -e "$SD" ]
  [ ! -e "$R/orca-alpha" ]
  local started
  started="$(sed -n 's/^\*\*Started:\*\* //p' "$SF")"
  [[ "$started" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || return 1
  printf '# S1 — Does the cache survive a restart?\n**State:** running\n**Commit:** `%s`\n**Timebox:** 20m\n**Started:** %s\n\n## Question\n\nDoes the cache survive a restart?\nA yes is: the second run reads it.\n' \
    "$tip" "$started" | cmp - "$SF"
  # the next id is past every trace of an earlier one: file, draft, worktree
  spike 5 'Second?'
  [ "$S" = S2 ]
  findings yes 'it does'
  run orca objective spike-end "$D" S2
  [ "$status" -eq 0 ]
  spike 5 'Third?'
  [ "$S" = S3 ]
  rm "$D/spikes/S3.md"
  spike 5 'Fourth, though S3 left only its worktree?'
  [ "$S" = S4 ]
  git -C "$R/main" worktree remove --force "$R/.orca/spikes/${D##*/}-S3"
  git -C "$R/main" worktree remove --force "$SW"
  rm "$D/spikes/S4.md" && : >"$D/spikes/S7.draft.md"
  spike 5 'After a stray draft?'
  [ "$S" = S8 ]
  # a long first line is cut for the heading, kept whole in the question
  spike 5 "$(printf 'x%.0s' $(seq 1 150))"
  [ "$(sed -n '1s/^# S[0-9]* — //p' "$SF" | LC_ALL=C wc -c)" -le 101 ]
  grep -qx "$(printf 'x%.0s' $(seq 1 150))" "$SF"
}

@test "spike-start: at the base commit when the branch is gone; it sees the phases done, not uncommitted work; runs with a decision open and a phase active" {
  opened alpha
  decision D1 open 'Undecided?'
  phase P1 active 'Middleware'
  commit_in "$W" done.txt
  echo dirt >"$W/uncommitted.txt"
  spike 15 'Is it there?'
  [ -f "$SW/done.txt" ]
  [ ! -e "$SW/uncommitted.txt" ]
  [ "$(git -C "$SW" rev-parse HEAD)" = "$(git -C "$W" rev-parse HEAD)" ]
  # another session owns the objective: still no gate
  CLAUDE_CODE_SESSION_ID=sess-other spike 15 'From elsewhere?'
  [ "$S" = S2 ]

  new_objective beta
  git -C "$R/main" branch -D feature/beta >/dev/null
  spike 15 'No branch?'
  [ "$(frame_value commit)" = "$(git -C "$R/main" rev-parse main)" ]
  [ "$(git -C "$SW" rev-parse HEAD)" = "$(git -C "$R/main" rev-parse main)" ]
}

@test "spike-start: bad minutes, an empty question, a missing file, a bad or archived objective fail typed and leave nothing" {
  new_objective alpha
  local m
  for m in 0 121 1.5 abc '' -3 007; do
    run bash -c "echo q | bash '$SCRIPTS/orca.sh' objective spike-start '$D' '$m' -"
    assert_fail_reason BAD_ARGS
  done
  run bash -c "printf '\n  \n\n' | bash '$SCRIPTS/orca.sh' objective spike-start '$D' 10 -"
  assert_fail_reason BAD_ARGS
  run orca objective spike-start "$D" 10 "$BATS_TEST_TMPDIR/nope"
  assert_fail_reason NO_FILE
  run orca objective spike-start "$D" 10
  assert_fail_reason BAD_ARGS
  run orca objective spike-start "$R/.orca" 10 -
  assert_fail_reason BAD_DIR
  [ ! -e "$D/spikes" ]
  [ ! -e "$R/.orca/spikes" ]
  # from a file
  printf 'From a file?\n' >"$BATS_TEST_TMPDIR/q"
  run orca objective spike-start "$D" 120 "$BATS_TEST_TMPDIR/q"
  [ "$status" -eq 0 ]
  grep -qx 'From a file?' "$D/spikes/S1.md"
  grep -qx '\*\*Timebox:\*\* 120m' "$D/spikes/S1.md"
  # a symlinked spikes directory is refused
  new_objective beta
  ln -s "$BATS_TEST_TMPDIR" "$D/spikes"
  run bash -c "echo q | bash '$SCRIPTS/orca.sh' objective spike-start '$D' 10 -"
  assert_fail_reason WRITE_ERROR
  rm "$D/spikes"
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  run bash -c "echo q | bash '$SCRIPTS/orca.sh' objective spike-start '$D' 10 -"
  assert_fail_reason ARCHIVED
  [ ! -e "$D/spikes" ]
  [ -z "$(ls "$R/.orca/spikes" | grep beta || true)" ]
}

@test "spike-end: folds the draft in, removes the draft and the worktree — a dirty one too; a second end is ended=no" {
  new_objective alpha
  spike 20 'Does it work?'
  echo scratch >"$SW/try.sh"
  echo edit >>"$SW/seed.txt"
  findings partial 'on macOS only'
  run orca objective spike-end "$D" S1
  [ "$status" -eq 0 ]
  [ "$(frame_value ended)" = yes ]
  [ "$(frame_value state)" = 'done' ]
  [ "$(frame_value verdict)" = partial ]
  [ "$(frame_value removed)" = yes ]
  [ "$(frame_value spike)" = "$SF" ]
  [ ! -e "$SW" ]
  [ ! -e "$SD" ]
  ! git -C "$R/main" worktree list | grep -q '/.orca/spikes/' || return 1
  local started ended commit
  started="$(sed -n 's/^\*\*Started:\*\* //p' "$SF")" ended="$(sed -n 's/^\*\*Ended:\*\* //p' "$SF")"
  commit="$(git -C "$R/main" rev-parse feature/alpha)"
  [[ "$ended" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$ ]] || return 1
  printf '# S1 — Does it work?\n**State:** done\n**Commit:** `%s`\n**Timebox:** 20m\n**Started:** %s\n**Ended:** %s\n**Verdict:** partial\n**Answer:** on macOS only\n\n## Question\n\nDoes it work?\n\n## Tried\n\n- ran it\n\n## Learned\n\n- it works\n\n## Limits\n\n- only on macOS\n' \
    "$commit" "$started" "$ended" | cmp - "$SF"
  cp "$SF" "$BATS_TEST_TMPDIR/s1"
  run orca objective spike-end "$D" S1
  [ "$status" -eq 0 ]
  [ "$(frame_value ended)" = no ]
  [ "$(frame_value state)" = 'done' ]
  [ "$(frame_value verdict)" = partial ]
  [ "$(frame_value removed)" = absent ]
  cmp "$SF" "$BATS_TEST_TMPDIR/s1"
  # a worktree that came back under an ended spike is swept, the file left alone
  git -C "$R/main" worktree add --detach "$SW" main >/dev/null 2>&1
  run orca objective spike-end "$D" S1 --abandon
  [ "$(frame_value ended)" = no ]
  [ "$(frame_value removed)" = yes ]
  [ ! -e "$SW" ]
  cmp "$SF" "$BATS_TEST_TMPDIR/s1"
}

@test "spike-end: NO_SPIKE, NO_FINDINGS, and BAD_FINDINGS change nothing" {
  new_objective alpha
  run orca objective spike-end "$D" S1
  assert_fail_reason NO_SPIKE
  run orca objective spike-end "$D" one
  assert_fail_reason BAD_ARGS
  spike 20 'Does it work?'
  run orca objective spike-end "$D" S1 --force
  assert_fail_reason BAD_ARGS
  cp "$SF" "$BATS_TEST_TMPDIR/s1"
  run orca objective spike-end "$D" S1
  assert_fail_reason NO_FINDINGS
  local bad
  for bad in $'**Verdict:** maybe\n**Answer:** x\n' $'**Answer:** x\n\n## Tried\n' $'**Verdict:** yes\n**Answer:**\n' \
    $'**Verdict:** yes\n\n## Learned\n' $'**Verdict:** yes, mostly\n**Answer:** x\n'; do
    printf '%s' "$bad" >"$SD"
    run orca objective spike-end "$D" S1
    assert_fail_reason BAD_FINDINGS
    [ "$(cat "$SD"; echo x)" = "${bad}x" ]
  done
  cmp "$SF" "$BATS_TEST_TMPDIR/s1"
  [ -d "$SW" ]
  git -C "$SW" rev-parse HEAD >/dev/null
}

@test "spike-end --abandon: with a draft it keeps what was found, without one it closes bare; it runs on an archived objective" {
  new_objective alpha
  spike 20 'First?'
  printf 'no verdict yet\n\n## Tried\n\n- half of it\n' >"$SD"
  run orca objective spike-end "$D" S1 --abandon
  [ "$status" -eq 0 ]
  [ "$(frame_value state)" = abandoned ]
  [ "$(frame_value verdict)" = - ]
  [ "$(frame_value removed)" = yes ]
  [ ! -e "$SD" ]
  [ ! -e "$SW" ]
  grep -qx '\*\*State:\*\* abandoned' "$SF"
  grep -q '^\*\*Ended:\*\* ' "$SF"
  ! grep -q 'Verdict\|Answer\|no verdict yet' "$SF" || return 1
  [ "$(sed -n '/^## Question$/,$p' "$SF")" = "$(printf '## Question\n\nFirst?\n\n## Tried\n\n- half of it')" ]

  spike 20 'Second?'
  run orca objective spike-end "$D" S2 --abandon
  [ "$status" -eq 0 ]
  [ "$(frame_value state)" = abandoned ]
  [ "$(tail -1 "$SF")" = 'Second?' ]
  [ ! -e "$SW" ]

  # ended after the archive took the objective: it only cleans
  spike 20 'Third?'
  local sf="$SF" sw="$SW"
  printf 'state=abandoned\n' >"$D/archived"
  findings no 'it does not'
  run orca objective spike-end "$D" S3
  [ "$status" -eq 0 ]
  [ "$(frame_value state)" = 'done' ]
  [ "$(frame_value verdict)" = no ]
  [ ! -e "$sw" ]
  grep -qx '\*\*Verdict:\*\* no' "$sf"
}

@test "digest: the Spikes line counts them and names the running ones" {
  new_objective alpha
  run orca objective digest "$D"
  has_line 'Spikes: none'
  spike 5 'One?'
  spike 5 'Two?'
  spike 5 'Three?'
  run orca objective digest "$D"
  has_line 'Spikes: 3 (running: S1, S2, S3)'
  SD="$D/spikes/S1.draft.md" findings yes ok
  run orca objective spike-end "$D" S1
  run orca objective spike-end "$D" S2 --abandon
  run orca objective digest "$D"
  [ "$status" -eq 0 ]
  has_line 'Spikes: 3 (running: S3)'
  run orca objective spike-end "$D" S3 --abandon
  run orca objective digest "$D"
  has_line 'Spikes: 3'
  [ "$(printf '%s\n' "$output" | grep -n '^Spikes: ' | cut -d: -f1)" = "$(($(printf '%s\n' "$output" | grep -n '^Baseline: ' | cut -d: -f1) + 1))" ]
}

@test "archive --abandon sweeps a running spike: its file is abandoned, every scratch worktree of the objective goes, no other" {
  opened alpha
  spike 20 'Running at the archive?'
  local sf="$SF" sw="$SW"
  printf '**Verdict:** yes\n**Answer:** so far\n\n## Tried\n\n- one thing\n' >"$SD"
  spike 20 'Ended before it?'
  findings yes done
  run orca objective spike-end "$D" S2
  cp "$D/spikes/S2.md" "$BATS_TEST_TMPDIR/s2"
  # a worktree with no spike file left
  git -C "$R/main" worktree add --detach "$R/.orca/spikes/${D##*/}-S9" main >/dev/null 2>&1
  # another objective's spike is not this archive's
  local d1="$D"
  new_objective beta
  spike 20 'Mine stays?'
  local other="$SW"
  D="$d1"
  cd "$R/main"
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  [ "$(frame_value state)" = abandoned ]
  [ ! -e "$sw" ]
  [ ! -e "$R/.orca/spikes/${D##*/}-S9" ]
  [ -d "$other" ]
  grep -qx '\*\*State:\*\* abandoned' "$sf"
  grep -q '^\*\*Ended:\*\* ' "$sf"
  grep -qx -- '- one thing' "$sf"
  [ ! -e "$D/spikes/S1.draft.md" ]
  cmp "$D/spikes/S2.md" "$BATS_TEST_TMPDIR/s2"
  [ "$(git -C "$R/main" worktree list | grep -c '/.orca/spikes/')" = 1 ]
}

@test "spike-start: the heading's title is at most 100 bytes, cut on a character boundary; a relative question file is the caller's" {
  opened alpha
  spike 5 "$(printf 'x%.0s' $(seq 1 150))"
  local title
  title="$(sed -n '1s/^# S1 — //p' "$SF")"
  [ "$(printf '%s' "$title" | LC_ALL=C wc -c)" -le 100 ]
  [ "$title" = "$(printf 'x%.0s' $(seq 1 97))…" ]
  spike 5 "$(printf 'é%.0s' $(seq 1 80))"
  title="$(sed -n '1s/^# S2 — //p' "$SF")"
  [ "$(printf '%s' "$title" | LC_ALL=C wc -c)" -le 100 ]
  [ "$title" = "$(printf 'é%.0s' $(seq 1 48))…" ]
  # a relative path is read from the caller's directory, not the repository root
  mkdir "$W/sub"
  printf 'From the worktree?\n' >"$W/sub/question.md"
  printf 'From the root?\n' >"$R/question.md"
  cd "$W/sub"
  run orca objective spike-start "$D" 10 question.md
  [ "$status" -eq 0 ]
  grep -qx 'From the worktree?' "$D/spikes/S3.md"
}

@test "spike-start: no id past S999999; a failed worktree add leaves no checkout, no registration, and no id taken" {
  new_objective alpha
  mkdir "$D/spikes"
  : >"$D/spikes/S999999.draft.md"
  run bash -c "echo q | bash '$SCRIPTS/orca.sh' objective spike-start '$D' 10 -"
  assert_fail_reason WRITE_ERROR
  [ ! -e "$R/.orca/spikes/${D##*/}-S1000000" ]
  [ ! -e "$D/spikes/S1000000.md" ]
  rm "$D/spikes/S999999.draft.md"
  # a post-checkout hook that fails after the checkout was made
  local hooks
  hooks="$(git -C "$R/main" rev-parse --path-format=absolute --git-common-dir)/hooks"
  mkdir -p "$hooks"
  printf '#!/bin/sh\nexit 1\n' >"$hooks/post-checkout"
  chmod +x "$hooks/post-checkout"
  run bash -c "echo q | bash '$SCRIPTS/orca.sh' objective spike-start '$D' 10 -"
  if [ "$status" -ne 0 ]; then
    assert_fail_reason WORKTREE_FAILED
    [ ! -e "$R/.orca/spikes/${D##*/}-S1" ]
    [ ! -e "$D/spikes/S1.md" ]
  fi
  rm "$hooks/post-checkout"
  [ "$(git -C "$R/main" worktree list | grep -c '/.orca/spikes/')" = "$([ "$status" -ne 0 ] && echo 0 || echo 1)" ]
  [ "$status" -ne 0 ] || skip "this git does not fail worktree add on a failing post-checkout hook"
  spike 5 'After the failure?'
  [ "$S" = S1 ]
}

@test "spike-end: the first Verdict and Answer lines are the ones judged — an empty first value is BAD_FINDINGS and changes nothing" {
  new_objective alpha
  spike 20 'Does it work?'
  cp "$SF" "$BATS_TEST_TMPDIR/s1"
  local bad
  for bad in $'**Verdict:** yes\n**Answer:**\n**Answer:** late\n' $'**Verdict:**\n**Verdict:** yes\n**Answer:** x\n' \
    $'**Verdict:** yes\n**Answer:** \t \n' $'**Verdict:** yes\n**Answer:**\t\n\n## Tried\n**Answer:** below\n'; do
    printf '%s' "$bad" >"$SD"
    run orca objective spike-end "$D" S1
    assert_fail_reason BAD_FINDINGS
    [ "$(cat "$SD"; echo x)" = "${bad}x" ]
    cmp "$SF" "$BATS_TEST_TMPDIR/s1"
    [ -d "$SW" ]
  done
  # the answer's markdown is kept as written
  printf '**Verdict:**\tno \r\n**Answer:**  `flock` is **not** there  \n\n## Tried\n\n- it\n' >"$SD"
  run orca objective spike-end "$D" S1
  [ "$status" -eq 0 ]
  [ "$(frame_value verdict)" = no ]
  grep -qx '\*\*Answer:\*\* `flock` is \*\*not\*\* there' "$SF"
}

@test "spike-end: a repeated end reads the verdict from the header only — never from the question or the findings" {
  new_objective alpha
  spike 20 $'Which is right?\n**Verdict:** yes\n**State:** done'
  run orca objective spike-end "$D" S1 --abandon
  [ "$status" -eq 0 ]
  [ "$(frame_value verdict)" = - ]
  run orca objective spike-end "$D" S1
  [ "$status" -eq 0 ]
  [ "$(frame_value ended)" = no ]
  [ "$(frame_value state)" = abandoned ]
  [ "$(frame_value verdict)" = - ]
  spike 20 $'And a done one?\n**Verdict:** yes'
  findings no 'it is not'
  run orca objective spike-end "$D" S2
  [ "$(frame_value verdict)" = no ]
  run orca objective spike-end "$D" S2
  [ "$(frame_value ended)" = no ]
  [ "$(frame_value verdict)" = no ]
}

@test "spike-end: a spike file that cannot be rewritten fails WRITE_ERROR with the file, the draft, and the worktree as they were" {
  new_objective alpha
  spike 20 'Does it work?'
  findings yes 'it does'
  cp "$SF" "$BATS_TEST_TMPDIR/s1"
  cp "$SD" "$BATS_TEST_TMPDIR/d1"
  chmod 555 "$D/spikes"
  run orca objective spike-end "$D" S1
  chmod 755 "$D/spikes"
  assert_fail_reason WRITE_ERROR
  cmp "$SF" "$BATS_TEST_TMPDIR/s1"
  cmp "$SD" "$BATS_TEST_TMPDIR/d1"
  [ -d "$SW" ]
  [ -z "$(find "$D/spikes" -name '.obj.*')" ]
  # a symlinked spikes directory is not read through
  mv "$D/spikes" "$BATS_TEST_TMPDIR/moved"
  ln -s "$BATS_TEST_TMPDIR/moved" "$D/spikes"
  run orca objective spike-end "$D" S1
  assert_fail_reason NO_SPIKE
  cmp "$BATS_TEST_TMPDIR/moved/S1.md" "$BATS_TEST_TMPDIR/s1"
  [ -d "$SW" ]
}

@test "spike-end: of several at once exactly one ends the spike; one that cannot take the claim lock is CLAIM_BUSY" {
  new_objective alpha
  spike 20 'Raced?'
  findings yes 'once'
  local i
  for i in 1 2 3 4 5; do
    bash "$SCRIPTS/orca.sh" objective spike-end "$D" S1 >"$BATS_TEST_TMPDIR/end.$i" 2>&1 &
  done
  wait
  [ "$(cat "$BATS_TEST_TMPDIR"/end.* | grep -c 'ended=yes')" = 1 ]
  [ "$(cat "$BATS_TEST_TMPDIR"/end.* | grep -c 'ended=no')" = 4 ]
  [ "$(grep -c '^\*\*Ended:\*\* ' "$SF")" = 1 ]
  [ "$(grep -c '^## Tried$' "$SF")" = 1 ]
  # held by another verb (an archive, say): the end waits, then refuses
  spike 20 'Behind a lock?'
  cp "$SF" "$BATS_TEST_TMPDIR/s2"
  local blob
  blob="$(printf 'host\t%s\n' "$$" | git -C "$R/main" hash-object -w --stdin)"
  git -C "$R/main" update-ref "refs/orca/claim/${D##*/}" "$blob"
  ORCA_OBJ_LOCK_TRIES=2 run orca objective spike-end "$D" S2 --abandon
  assert_fail_reason CLAIM_BUSY
  cmp "$SF" "$BATS_TEST_TMPDIR/s2"
  [ -d "$SW" ]
}

@test "spike cleanup never follows a redirected .orca/spikes: spike-end and archive leave what is outside the repository alone" {
  opened alpha
  spike 20 'Redirected?'
  mv "$R/.orca/spikes" "$BATS_TEST_TMPDIR/outside"
  ln -s "$BATS_TEST_TMPDIR/outside" "$R/.orca/spikes"
  echo keep >"$BATS_TEST_TMPDIR/outside/${D##*/}-S1/sentinel"
  run orca objective spike-end "$D" S1 --abandon
  [ "$status" -eq 0 ]
  [ "$(frame_value ended)" = yes ]
  [ "$(frame_value removed)" = no ]
  has_line "REMOVE_FAILED:	$R/.orca/spikes/${D##*/}-S1"
  [ "$(cat "$BATS_TEST_TMPDIR/outside/${D##*/}-S1/sentinel")" = keep ]
  cd "$R/main"
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/outside/${D##*/}-S1/sentinel")" = keep ]
  # a plain directory that is no worktree is not deleted by hand either
  new_objective beta
  mkdir -p "$BATS_TEST_TMPDIR/outside/${D##*/}-S1"
  echo keep >"$BATS_TEST_TMPDIR/outside/${D##*/}-S1/file"
  rm "$R/.orca/spikes"
  mv "$BATS_TEST_TMPDIR/outside" "$R/.orca/spikes"
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  [ "$(cat "$R/.orca/spikes/${D##*/}-S1/file")" = keep ]
}

@test "archive's sweep never reads or writes through a symlinked spikes directory or a symlinked draft" {
  new_objective beta
  spike 20 'The other objective?'
  local other="$D" osf="$SF"
  cp "$osf" "$BATS_TEST_TMPDIR/other"
  opened alpha
  ln -s "$other/spikes" "$D/spikes"
  cd "$R/main"
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  cmp "$osf" "$BATS_TEST_TMPDIR/other"
  [ -d "$R/.orca/spikes/${other##*/}-S1" ]

  opened gamma
  spike 20 'A linked draft?'
  printf '## Secret\n\n- not the spike'"'"'s\n' >"$BATS_TEST_TMPDIR/elsewhere.md"
  ln -s "$BATS_TEST_TMPDIR/elsewhere.md" "$SD"
  cd "$R/main"
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  grep -qx '\*\*State:\*\* abandoned' "$SF"
  ! grep -q 'Secret' "$SF" || return 1
  [ -f "$BATS_TEST_TMPDIR/elsewhere.md" ]
  [ ! -e "$SW" ]
}

@test "archive of a landed objective, and one resumed after an interruption, sweep the spikes too" {
  opened alpha
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  commit_in "$W" work.txt
  spike 20 'Still running when it landed?'
  local sf="$SF" sw="$SW"
  git -C "$R/main" merge -q --no-ff -m 'land alpha' feature/alpha
  cd "$R/main"
  run orca objective archive "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value state)" = landed ]
  [ ! -e "$sw" ]
  grep -qx '\*\*State:\*\* abandoned' "$sf"

  opened beta
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  commit_in "$W" done.txt
  spike 20 'Running at the interruption?'
  sf="$SF" sw="$SW"
  local tip
  tip="$(git -C "$W" rev-parse HEAD)"
  # as an archive that wrote its decision and stopped
  git -C "$R/main" update-ref refs/orca/archive/beta "$tip"
  printf 'state=abandoned\ndate=d\ntip=%s\nnote=\n' "$tip" >"$D/archiving"
  run orca objective archive "$D"
  [ "$status" -eq 0 ]
  [ ! -e "$sw" ]
  grep -qx '\*\*State:\*\* abandoned' "$sf"
  ! git -C "$R/main" worktree list | grep -q '/.orca/spikes/' || return 1
}

@test "spike-start: a spikes directory that cannot be listed, or an id's path already taken, is WRITE_ERROR — an ended spike's findings are never overwritten" {
  new_objective alpha
  spike 5 'First?'
  findings yes 'kept'
  run orca objective spike-end "$D" S1
  [ "$status" -eq 0 ]
  cp "$SF" "$BATS_TEST_TMPDIR/s1"
  chmod 300 "$D/spikes"
  run bash -c "echo q | bash '$SCRIPTS/orca.sh' objective spike-start '$D' 10 -"
  chmod 755 "$D/spikes"
  assert_fail_reason WRITE_ERROR
  cmp "$SF" "$BATS_TEST_TMPDIR/s1"
  [ -z "$(ls "$R/.orca/spikes")" ]
  chmod 300 "$R/.orca/spikes"
  run bash -c "echo q | bash '$SCRIPTS/orca.sh' objective spike-start '$D' 10 -"
  chmod 755 "$R/.orca/spikes"
  assert_fail_reason WRITE_ERROR
  [ ! -e "$D/spikes/S2.md" ]
}

@test "spike-start: a long lock-shaped failure of worktree add is retried once" {
  new_objective alpha
  local real bin="$BATS_TEST_TMPDIR/bin"
  real="$(command -v git)"
  mkdir "$bin"
  cat >"$bin/git" <<EOF
#!/bin/bash
case " \$* " in
  *" worktree add "*)
    if [ ! -e "$BATS_TEST_TMPDIR/failed-once" ]; then
      : >"$BATS_TEST_TMPDIR/failed-once"
      echo "fatal: Unable to create '/x/index.lock': File exists. Another git process seems to be running"
      head -c 200000 /dev/zero | tr '\0' 'x'
      exit 128
    fi ;;
esac
exec "$real" "\$@"
EOF
  chmod +x "$bin/git"
  PATH="$bin:$PATH" spike 5 'Retried?'
  [ -e "$BATS_TEST_TMPDIR/failed-once" ]
  [ "$S" = S1 ]
  [ -d "$SW" ]
  [ -f "$SF" ]
}

@test "spike-end: a draft left beside an ended spike — an interrupted close, or one written after the archive — is removed, the file untouched" {
  opened alpha
  spike 20 'Closed, then interrupted?'
  findings yes 'it does'
  cp "$SD" "$BATS_TEST_TMPDIR/d1"
  run orca objective spike-end "$D" S1
  [ "$status" -eq 0 ]
  cp "$SF" "$BATS_TEST_TMPDIR/s1"
  cp "$BATS_TEST_TMPDIR/d1" "$SD"
  run orca objective spike-end "$D" S1
  [ "$status" -eq 0 ]
  [ "$(frame_value ended)" = no ]
  [ ! -e "$SD" ]
  cmp "$SF" "$BATS_TEST_TMPDIR/s1"
  # the archive abandons a running spike; its agent's draft arrives late
  spike 20 'Late?'
  cd "$R/main"
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  cp "$SF" "$BATS_TEST_TMPDIR/s2"
  findings yes 'too late'
  run orca objective spike-end "$D" S2
  [ "$status" -eq 0 ]
  [ "$(frame_value ended)" = no ]
  [ "$(frame_value state)" = abandoned ]
  [ "$(frame_value verdict)" = - ]
  [ ! -e "$SD" ]
  cmp "$SF" "$BATS_TEST_TMPDIR/s2"
}

@test "triage status lists no line for a spike's scratch worktree" {
  new_objective alpha
  spike 20 'Seen by triage?'
  run orca triage status "$R"
  [ "$status" -eq 0 ]
  [[ "$output" != *"/.orca/spikes/"* ]] || return 1
  [[ "$output" != *"${D##*/}-S1"* ]] || return 1
}

# ---- archive and unarchive --------------------------------------------

# opened <slug> — `objective new`, then `open`: the worktree and branch exist.
opened() {
  new_objective "$1"
  run orca objective open "$D"
  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&2; return 1; }
  W="$R/orca-$1"
}

commit_in() { # <worktree> <file> — one commit adding <file>
  echo "$2" >"$1/$2"
  git -C "$1" add "$2"
  git -C "$1" commit -qm "add $2"
}

@test "untracked files count as uncommitted work even with status.showUntrackedFiles=no: digest, archive, and a phase drop" {
  opened alpha
  git -C "$R/main" config status.showUntrackedFiles no
  # landed: one commit on the branch, merged into the trunk
  commit_in "$W" done.txt
  git -C "$R/main" merge -q --no-ff -m 'land alpha' feature/alpha
  echo new >"$W/only-untracked.txt"
  [ -z "$(git -C "$W" status --porcelain)" ]
  run orca objective digest "$D"
  printf '%s\n' "$output" | grep -qx "Worktree: $W (dirty)"
  # not landed while the untracked file is there
  run orca objective archive "$D"
  assert_fail_reason NOT_LANDED
  [[ "$output" == *'uncommitted changes'* ]] || return 1
  [ -f "$W/only-untracked.txt" ] && [ ! -e "$D/archived" ]
  # nor droppable from a plan while an attempted phase's file remains
  decision D1 decided 'Per key?'
  decision D2 decided 'Drop the store?'
  phase P1 blocked 'Store' D2
  mkdir -p "$D/phases/P1"
  git -C "$W" rev-parse HEAD >"$D/phases/P1/base"
  mkdir -p "$D/plan"
  printf '# Phases\n' >"$D/plan/proposed.md"
  block "$D/plan/proposed.md" P2 pending 'Other' D1
  run orca objective plan-accept "$D" --check
  assert_fail_reason PLAN_DROPS_WORK
}

@test "archive: a landed objective loses its worktree and branch, keeps its directory and tip; a re-run is a no-op" {
  opened alpha
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  commit_in "$W" work.txt
  git -C "$R/main" merge -q --no-ff -m 'land alpha' feature/alpha
  state_is landed
  local tip
  tip="$(git -C "$W" rev-parse HEAD)"
  run orca objective archive "$D" --note 'shipped in 2.0'
  [ "$status" -eq 0 ]
  [ "$(frame_value state)" = landed ]
  [ "$(frame_value tip)" = "$tip" ]
  [ "$(frame_value ref)" = refs/orca/archive/alpha ]
  [ "$(frame_value salvaged)" = clean ]
  [ "$(frame_value worktree)" = removed ]
  [ "$(frame_value branch)" = removed ]
  [ "$(frame_value already)" = no ]
  [ ! -e "$W" ]
  ! git -C "$R/main" rev-parse -q --verify refs/heads/feature/alpha
  [ "$(git -C "$R/main" rev-parse refs/orca/archive/alpha)" = "$tip" ]
  [ ! -e "$D/owner" ]
  [ -f "$D/objective.md" ] && [ -f "$D/phases.md" ]
  grep -qx 'state=landed' "$D/archived"
  grep -qx "tip=$tip" "$D/archived"
  grep -qx 'note=shipped in 2.0' "$D/archived"
  grep -qE '^date=[0-9]{4}-[0-9]{2}-[0-9]{2}T' "$D/archived"
  state_is archived
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  [ "$(frame_value already)" = yes ]
  [ "$(frame_value state)" = archived ]
  grep -qx 'state=landed' "$D/archived"
}

@test "landed: a branch merged only into the trunk's remote-tracking upstream counts as landed" {
  opened alpha
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  printf '# Report: alpha\n\n**Deliverable state:** verified\n**Final verification:** pass after P1 (0123456)\n' >"$D/report.md"
  commit_in "$W" feature.txt
  state_is idle
  git --git-dir="$R/.bare" remote add origin "$BATS_TEST_TMPDIR/nowhere.git"
  git --git-dir="$R/.bare" config branch.main.remote origin
  git --git-dir="$R/.bare" config branch.main.merge refs/heads/main
  git --git-dir="$R/.bare" update-ref refs/remotes/origin/main feature/alpha
  state_is landed
  run orca objective archive "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value state)" = landed ]
}

@test "archive: an unlanded objective needs --abandon; abandoning salvages the dirty tree and the tip survives gc" {
  opened alpha
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  phase P2 active 'Middleware'
  commit_in "$W" done.txt
  echo half >"$W/half.txt"
  echo edit >>"$W/done.txt"
  run orca objective archive "$D"
  assert_fail_reason NOT_LANDED
  [[ "$output" == *'uncommitted changes'* ]] || return 1
  [ -d "$W" ] && [ -f "$D/owner" ] && [ ! -e "$D/archived" ]
  [ -f "$W/half.txt" ]
  run orca objective archive "$D" --abandon --note $'not needed\tafter all'
  [ "$status" -eq 0 ]
  [ "$(frame_value state)" = abandoned ]
  [ "$(frame_value salvaged)" = committed ]
  local tip
  tip="$(frame_value tip)"
  [ "$(git -C "$R/main" log -1 --format=%s "$tip")" = 'wip: alpha — set aside, partial work' ]
  [ "$(git -C "$R/main" show "$tip:half.txt")" = half ]
  [ "$(git -C "$R/main" show "$tip:done.txt" | tail -1)" = edit ]
  [ ! -e "$W" ]
  ! git -C "$R/main" rev-parse -q --verify refs/heads/feature/alpha
  [ ! -e "$D/owner" ]
  grep -qx 'state=abandoned' "$D/archived"
  grep -qx 'note=not needed after all' "$D/archived"
  state_is abandoned
  # nothing but the hidden ref holds the work now
  git -C "$R/main" reflog expire --expire=now --all
  git -C "$R/main" gc -q --prune=now
  git -C "$R/main" cat-file -e "$tip^{commit}"
  [ "$(git -C "$R/main" rev-parse refs/orca/archive/alpha)" = "$tip" ]
  ! git -C "$R/main" branch --list | grep -q alpha
  run orca objective open "$D"
  assert_fail_reason ARCHIVED
}

@test "archive and unarchive: an active phase's salvaged work stays in its diff against the recorded base" {
  opened alpha
  decision D1 decided 'Per key?'
  phase P1 pending 'Bucket'
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  local base
  base="$(frame_value base)"
  echo built >"$W/feature.txt"
  echo edit >>"$W/README" 2>/dev/null || echo edit >"$W/README"
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  [ "$(frame_value salvaged)" = committed ]
  run orca objective unarchive "$D"
  [ "$status" -eq 0 ]
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  [ "$(frame_value started)" = no ]
  [ "$(frame_value base_kept)" = yes ]
  [ "$(frame_value base)" = "$base" ]
  # The wip commit hides the work from a diff against HEAD, never from
  # one against the phase's base — the subject the reviewers read.
  [ -z "$(git -C "$W" diff HEAD)" ]
  [ "$(git -C "$W" log -1 --format=%s)" = 'wip: alpha — set aside, partial work' ]
  git -C "$W" diff "$base" --name-only | grep -qx feature.txt
  git -C "$W" diff "$base" --name-only | grep -qx README
}

@test "archive: work salvaged outside any phase turns a verified report unverified, and the restore keeps it so" {
  opened alpha
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  commit_in "$W" done.txt
  printf '# Report: alpha\n\n**Deliverable:** `feature/alpha`\n**Deliverable state:** verified\n\n## Phases\n\n### P1 — Bucket — 0123456\n- Checks: pass\n\n## Blocked\n\nNone\n\n## Follow-ups\n\nNone\n\n## Landing\n\ngit merge --no-ff feature/alpha\n' >"$D/report.md"
  # edits after the last phase, never checked or reviewed
  echo unreviewed >"$W/extra.txt"
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  [ "$(frame_value salvaged)" = committed ]
  grep -qx '\*\*Deliverable state:\*\* unverified — uncommitted work set aside by archive outside any phase, never checked or reviewed' "$D/report.md"
  grep -qx '### P1 — Bucket — 0123456' "$D/report.md"
  run orca objective unarchive "$D"
  [ "$status" -eq 0 ]
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(cat "$W/extra.txt")" = unreviewed ]
  # what /orca:pr gates on still says unverified
  grep -q '^\*\*Deliverable state:\*\* unverified' "$D/report.md"
  grep -qF '**`**Deliverable state:**` is not `verified`** → refuse' "$ORCA_ROOT/skills/pr/SKILL.md"
}

@test "archive: work salvaged under an unfinished phase with a base leaves the report alone; a never-phased one gets an unverified report" {
  opened alpha
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  phase P2 pending 'Middleware'
  printf '# Report: alpha\n\n**Deliverable:** `feature/alpha`\n**Deliverable state:** verified\n\n## Phases\n\n## Blocked\n\nNone\n\n## Follow-ups\n\nNone\n\n## Landing\n\ngit merge --no-ff feature/alpha\n' >"$D/report.md"
  run orca objective phase-start "$D" P2
  [ "$status" -eq 0 ]
  echo half >"$W/half.txt"
  cp "$D/report.md" "$BATS_TEST_TMPDIR/report.before"
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  [ "$(frame_value salvaged)" = committed ]
  cmp "$D/report.md" "$BATS_TEST_TMPDIR/report.before"
  # a never-phased objective with salvaged work gets a report saying so
  new_objective beta
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  echo early >"$R/orca-beta/early.txt"
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  grep -q '^\*\*Deliverable state:\*\* unverified — uncommitted work set aside by archive' "$D/report.md"
}

@test "review discover names an objective's branch from objective.md after archive and undo, with no report; the address gate then holds" {
  opened alpha
  decision D1 decided 'Per key?'
  phase P1 pending 'Bucket'
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  echo half >"$W/half.txt"
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  [ ! -e "$D/report.md" ]
  run orca objective unarchive "$D"
  [ "$status" -eq 0 ]
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ ! -e "$D/report.md" ]
  # a run's stale report naming the same branch never speaks for it
  mkdir -p "$R/.orca/20250101-1200-feat-alpha"
  printf '# Report: x\n\n**Deliverable:** `feature/alpha`\n**Deliverable state:** verified\n' >"$R/.orca/20250101-1200-feat-alpha/report.md"
  cd "$R/main"
  run orca review discover
  [ "$status" -eq 0 ]
  has_line $'DELIVERABLE:\tfeature/alpha\t'"$W"$'\tok'
  has_line $'OBJECTIVE_DIR:\t'"$D"
  refute_line 'REPORT:'
  [ "$(printf '%s\n' "$output" | grep -A1 '^DELIVERABLE:' | sed -n 2p | cut -f1)" = OBJECTIVE_DIR: ]
  # the gate the address flow runs on that line
  run orca objective idle "$D"
  assert_fail_reason PHASE_ACTIVE
  CLAUDE_CODE_SESSION_ID=sess-other run orca objective idle "$D"
  assert_fail_reason NOT_OWNER
  # archived, the objective no longer names the branch
  cd "$R"
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  git -C "$R/main" branch feature/alpha main
  cd "$R/main"
  run orca review discover
  refute_line $'OBJECTIVE_DIR:\t'"$D"
}

@test "archive interrupted after the branch is gone: open refuses, a re-run finishes from the marker, undo restores the tip" {
  opened alpha
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  commit_in "$W" done.txt
  local tip
  tip="$(git -C "$W" rev-parse HEAD)"
  # the final marker cannot be written: the archive stops after removing
  # the worktree and deleting the branch
  ln -s "$BATS_TEST_TMPDIR/nowhere" "$D/archived"
  run orca objective archive "$D" --abandon --note 'not now'
  assert_fail_reason WRITE_ERROR
  [ ! -e "$W" ]
  ! git -C "$R/main" rev-parse -q --verify refs/heads/feature/alpha
  [ "$(git -C "$R/main" rev-parse refs/orca/archive/alpha)" = "$tip" ]
  grep -qx 'state=abandoned' "$D/archiving"
  grep -qx "tip=$tip" "$D/archiving"
  rm "$D/archived"
  # nothing reopens it at the old base meanwhile
  run orca objective open "$D"
  assert_fail_reason ARCHIVED
  [[ "$output" == *'did not finish'* ]] || return 1
  ! git -C "$R/main" rev-parse -q --verify refs/heads/feature/alpha
  run orca objective phase-start "$D" P1
  assert_fail_reason ARCHIVED
  state_is abandoned
  run orca objective list "$R"
  refute_line $'OBJECTIVE:\t'"$D"
  # a re-run finishes from the marker, without judging landed again
  run orca objective archive "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value state)" = abandoned ]
  [ "$(frame_value tip)" = "$tip" ]
  [ "$(frame_value salvaged)" = resumed ]
  [ -f "$D/archived" ] && [ ! -e "$D/archiving" ]
  grep -qx 'note=not now' "$D/archived"
  run orca objective unarchive "$D"
  [ "$status" -eq 0 ]
  [ "$(git -C "$R/main" rev-parse refs/heads/feature/alpha)" = "$tip" ]
}

@test "archive interrupted before the worktree went: the re-run salvages new edits and keeps the new tip; undo works straight from the marker" {
  opened alpha
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  commit_in "$W" done.txt
  local tip
  tip="$(git -C "$W" rev-parse HEAD)"
  # as an archive that wrote its decision and stopped
  git -C "$R/main" update-ref refs/orca/archive/alpha "$tip"
  printf 'state=abandoned\ndate=d\ntip=%s\nnote=\n' "$tip" >"$D/archiving"
  echo after >"$W/after.txt"
  run orca objective archive "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value salvaged)" = committed ]
  local newtip
  newtip="$(frame_value tip)"
  [ "$newtip" != "$tip" ]
  [ "$(git -C "$R/main" rev-parse refs/orca/archive/alpha)" = "$newtip" ]
  [ "$(git -C "$R/main" show "$newtip:after.txt")" = after ]
  grep -qx "tip=$newtip" "$D/archived"
  # an interrupted archive can be undone directly too
  run orca objective unarchive "$D"
  [ "$status" -eq 0 ]
  opened beta
  commit_in "$W" b.txt
  git -C "$R/main" update-ref refs/orca/archive/beta "$(git -C "$W" rev-parse HEAD)"
  printf 'state=abandoned\ndate=d\ntip=%s\nnote=\n' "$(git -C "$W" rev-parse HEAD)" >"$D/archiving"
  run orca objective unarchive "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value restored)" = yes ]
  [ "$(frame_value branch)" = exists ]
  [ ! -e "$D/archiving" ]
  run orca objective open "$D"
  [ "$status" -eq 0 ]
}

@test "unarchive: the branch comes back at the kept tip, the marker and ref go, and open resumes on it" {
  opened alpha
  decision D1 decided 'Per key?'
  phase P1 pending 'Bucket'
  commit_in "$W" done.txt
  echo half >"$W/half.txt"
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  local tip
  tip="$(frame_value tip)"
  run orca objective unarchive "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value restored)" = yes ]
  [ "$(frame_value branch)" = restored ]
  [ "$(frame_value tip)" = "$tip" ]
  [ "$(git -C "$R/main" rev-parse refs/heads/feature/alpha)" = "$tip" ]
  [ ! -e "$D/archived" ]
  ! git -C "$R/main" rev-parse -q --verify refs/orca/archive/alpha
  state_is ready
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value arrival)" = branch_resumed ]
  [ "$(cat "$W/half.txt")" = half ]
  # a second undo has nothing to do
  run orca objective unarchive "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value restored)" = no ]
}

@test "unarchive: a branch recreated at another commit is BRANCH_EXISTS; at the kept tip it is kept; no tip restores the marker alone" {
  opened alpha
  commit_in "$W" done.txt
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  local tip
  tip="$(frame_value tip)"
  git -C "$R/main" branch feature/alpha main
  run orca objective unarchive "$D"
  assert_fail_reason BRANCH_EXISTS
  [ -f "$D/archived" ]
  git -C "$R/main" branch -f feature/alpha "$tip"
  run orca objective unarchive "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value branch)" = exists ]
  [ ! -e "$D/archived" ]
  # no branch (deleted by hand) and no worktree — abandoned with tip -, restored as such
  new_objective beta
  git -C "$R/main" branch -D feature/beta >/dev/null
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  [ "$(frame_value tip)" = - ]
  [ "$(frame_value ref)" = - ]
  [ "$(frame_value salvaged)" = no-worktree ]
  [ "$(frame_value worktree)" = absent ]
  [ "$(frame_value branch)" = absent ]
  grep -qx 'tip=-' "$D/archived"
  run orca objective unarchive "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value branch)" = none ]
  [ ! -e "$D/archived" ]
  # a lost tip with no ref is refused, nothing restored
  run orca objective archive "$D" --abandon
  sed -i.bak 's/^tip=-$/tip=0123456789abcdef0123456789abcdef01234567/' "$D/archived"
  run orca objective unarchive "$D"
  assert_fail_reason NO_ARCHIVE
  [ -f "$D/archived" ]
}

@test "archive: a claim this session's own process holds under another session id passes" {
  opened alpha
  decision D1 decided 'Per key?'
  phase P1 done 'Bucket'
  commit_in "$W" work.txt
  git -C "$R/main" merge -q --no-ff -m 'land alpha' feature/alpha
  state_is landed
  SPID="$(live_proc)"
  write_owner "$D" sess-cleared "$SPID" "$(ps -o lstart= -p "$SPID")"
  run orca objective archive "$D"
  assert_fail_reason OWNED_ELSEWHERE
  ORCA_SESSION_PID="$SPID" run orca objective archive "$D"
  [ "$status" -eq 0 ]
  [ "$(frame_value state)" = landed ]
  [ ! -e "$D/owner" ]
}

@test "archive: refused while another live session owns it, inside the worktree, or on bad arguments; a stale owner passes" {
  opened alpha
  SPID="$( (sleep 60 >/dev/null 2>&1 & echo $!) )"
  write_owner "$D" sess-other "$SPID" "$(ps -o lstart= -p "$SPID")"
  run orca objective archive "$D" --abandon
  assert_fail_reason OWNED_ELSEWHERE
  [ -d "$W" ] && [ ! -e "$D/archived" ]
  printf 'session=sess-other\nhost=elsewhere.invalid\npid=1234\npidstart=x\ntaken=t\n' >"$D/owner"
  run orca objective archive "$D" --abandon
  assert_fail_reason OWNED_ELSEWHERE
  run orca objective archive "$D" --abandon --note
  assert_fail_reason BAD_ARGS
  run orca objective archive "$D" --force
  assert_fail_reason BAD_ARGS
  write_owner "$D" sess-other "$$" "not the real lstart"
  ( cd "$W" && bash "$SCRIPTS/orca.sh" objective archive "$D" --abandon ) >"$BATS_TEST_TMPDIR/out" || true
  grep -q $'^FAIL:\tWORKTREE_IN_USE' "$BATS_TEST_TMPDIR/out"
  [ -d "$W" ] && [ ! -e "$D/archived" ]
  git -C "$W" checkout -q --detach
  run orca objective archive "$D" --abandon
  assert_fail_reason WORKTREE_IN_USE
  git -C "$W" checkout -q feature/alpha
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  [ "$(frame_value state)" = abandoned ]
}

# ---- a session in the default worktree ---------------------------------

@test "from a shell in main/: new, open, list, and archive act on the repository, and archive removes the orca-* worktree" {
  mkdir -p "$R/main/packages/x"
  cd "$R/main/packages/x"
  run orca objective new "$PWD" gamma main
  [ "$status" -eq 0 ]
  D="$(frame_value dir)"
  [ "$D" = "$(ls -d "$R"/.orca/objectives/*-gamma)" ]
  [ "$(frame_value worktree)" = "$R/orca-gamma" ]
  run orca objective open "$D"
  [ "$status" -eq 0 ]
  W="$(frame_value worktree)"
  [ "$W" = "$R/orca-gamma" ] && [ -d "$W" ]
  # nothing was created in, or checked out over, the user's worktree
  [ "$(git -C "$R/main" rev-parse --abbrev-ref HEAD)" = main ]
  [ -z "$(git -C "$R/main" status --porcelain)" ]
  run orca objective list . --all
  [ "$status" -eq 0 ]
  has_line $'OBJECTIVE:\t'"$D"$'\tgamma'
  run orca objective current .
  [ "$status" -eq 0 ]
  # main/ is never "this shell stands inside the worktree": the archive goes through
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  [ "$(frame_value state)" = abandoned ]
  [ "$(frame_value worktree)" = removed ]
  [ ! -e "$W" ]
  [ -d "$R/main/packages/x" ]
}

# ---- a session standing in the objective's worktree -----------------------

@test "from a shell in the objective's worktree, top and subdirectory: current, list, digest, open, idle, and phase-start answer for the repository" {
  opened alpha
  decision D1 decided 'Per key?'
  phase P1 pending 'Bucket'
  mkdir -p "$W/src/deep"
  for here in "$W" "$W/src/deep"; do
    cd "$here"
    run orca objective current "$PWD"
    [ "$status" -eq 0 ]
    [ "$(frame_value dir)" = "$D" ]
    run orca objective list "$PWD"
    [ "$status" -eq 0 ]
    has_line $'OBJECTIVE:\t'"$D"$'\talpha'
    run orca objective digest "$D"
    [ "$status" -eq 0 ]
    run orca objective open "$D"
    [ "$status" -eq 0 ]
    [ "$(frame_value claim)" = kept ]
    [ "$(frame_value worktree)" = "$W" ]
    run orca objective idle "$D"
    [ "$status" -eq 0 ]
  done
  run orca objective phase-start "$D" P1
  [ "$status" -eq 0 ]
  [ "$(frame_value started)" = yes ]
  [ "$(cat "$D/phases/P1/worktree")" = "$W" ]
}

@test "archive: refused from a shell inside the objective's worktree or a subdirectory of it, done from main/" {
  opened alpha
  mkdir -p "$W/src"
  cd "$W"
  run orca objective archive "$D" --abandon
  assert_fail_reason WORKTREE_IN_USE
  cd "$W/src"
  run orca objective archive "$D" --abandon
  assert_fail_reason WORKTREE_IN_USE
  [ -d "$W" ] && [ ! -e "$D/archived" ]
  cd "$R/main"
  run orca objective archive "$D" --abandon
  [ "$status" -eq 0 ]
  [ "$(frame_value state)" = abandoned ]
  [ ! -e "$W" ]
}
