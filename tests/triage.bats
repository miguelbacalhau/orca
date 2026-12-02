#!/usr/bin/env bats
# orca.sh triage — discovery line types and the status join's slug ambiguity.

load helpers

triage() { bash "$SCRIPTS/orca.sh" triage "$@"; }

@test "discover with no .orca is silent success" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  run triage discover
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "spec without a run record is unlaunched" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-1200-feat-alpha
  echo '# spec' >.orca/20250101-1200-feat-alpha/spec.md
  run triage discover
  [ "$status" -eq 0 ]
  has_line $'RUN:\t'"$PWD/.orca/20250101-1200-feat-alpha"$'\tunlaunched'
}

@test "interrupted run reports the LAST record's id and args" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-1200-feat-alpha
  cat >.orca/20250101-1200-feat-alpha/spec.md <<'EOF'
# spec

**Workflow run:** wf_old123
**Workflow args:** {"slug":"alpha","old":true}

**Workflow run:** wf_new456
**Workflow args:** {"slug":"alpha","new":true}
EOF
  run triage discover
  [ "$status" -eq 0 ]
  has_line $'RUN:\t'"$PWD/.orca/20250101-1200-feat-alpha"$'\tinterrupted'
  has_line $'RUNID:\twf_new456'
  has_line $'ARGS:\t{"slug":"alpha","new":true}'
  refute_line $'RUNID:\twf_old123'
}

@test "a record cut short reports absent, never an older launch's args" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-1200-feat-alpha
  cat >.orca/20250101-1200-feat-alpha/spec.md <<'EOF'
# spec

**Workflow run:** wf_old123
**Workflow args:** {"slug":"alpha","old":true}

**Workflow run:** wf_new456
EOF
  run triage discover
  [ "$status" -eq 0 ]
  has_line $'RUNID:\twf_new456'
  has_line $'ARGS:\tabsent'
}

@test "a run dir with only brief.md is discovered as unlaunched" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-1200-feat-alpha .orca/feat-briefs
  echo '# brief' >.orca/20250101-1200-feat-alpha/brief.md
  # a queued brief that happens to be named brief.md is NOT a run dir
  echo '# queued' >.orca/feat-briefs/brief.md
  run triage discover
  [ "$status" -eq 0 ]
  has_line $'RUN:\t'"$PWD/.orca/20250101-1200-feat-alpha"$'\tunlaunched'
  refute_line $'RUN:\t'"$PWD/.orca/feat-briefs"
  has_line $'BRIEF:\t'"$PWD/.orca/feat-briefs/brief.md"
}

@test "finished runs are DONE, routed by the report's Blocked section" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-a .orca/20250102-feat-b .orca/20250103-feat-c
  echo '# spec' >.orca/20250101-feat-a/spec.md
  echo '# spec' >.orca/20250102-feat-b/spec.md
  echo '# spec' >.orca/20250103-feat-c/spec.md
  printf '# report\n\n## Blocked\n\nNone\n' >.orca/20250101-feat-a/report.md
  printf '# report\n\n## Blocked\n\n- W3: died\n' >.orca/20250102-feat-b/report.md
  printf '# report\n\nno blocked section\n' >.orca/20250103-feat-c/report.md
  run triage discover
  [ "$status" -eq 0 ]
  has_line $'DONE:\t'"$PWD/.orca/20250101-feat-a"$'\tclean'
  has_line $'DONE:\t'"$PWD/.orca/20250102-feat-b"$'\tleftovers'
  has_line $'DONE:\t'"$PWD/.orca/20250103-feat-c"$'\tunknown'
}

@test "the Blocked verdict is the first sentence, not the whole section" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  # Each fixture is <dir>|<Blocked body>|<expected tag>. The clean forms are
  # verbatim shapes real reports produce; the leftovers forms are the ones a
  # first-sentence rule must NOT wave through.
  local cases=(
    'a|None|clean'
    'b|None.|clean'
    'c|- None.|clean'
    'd|None. Every work item merged.|clean'
    'e|- None. Every work item is merged or deliberately parked.|clean'
    'f|- **None.**|clean'
    'g|None of the W3 work landed|leftovers'
    'h|- W3: died waiting on a decision|leftovers'
    'i|**W4 — blocked at reconciliation, four objections.**|leftovers'
    'j|- Nothing. Well, almost nothing.|leftovers'
  )
  local c dir body want
  for c in "${cases[@]}"; do
    dir="20250101-feat-${c%%|*}"
    body="${c#*|}"
    want="${body##*|}"
    body="${body%|*}"
    mkdir -p ".orca/$dir"
    echo '# spec' >".orca/$dir/spec.md"
    printf '# report\n\n## Blocked\n\n%s\n\n## Follow-ups\n\nNone\n' "$body" \
      >".orca/$dir/report.md"
    run triage discover
    [ "$status" -eq 0 ]
    has_line $'DONE:\t'"$PWD/.orca/$dir"$'\t'"$want"
    rm -r ".orca/$dir"
  done
}

@test "a first sentence of None over real list items stays leftovers" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-a
  echo '# spec' >.orca/20250101-feat-a/spec.md
  # Self-contradictory and not a shape the template produces — but the safe
  # read is the one that keeps pestering, never the one that retires work.
  printf '# report\n\n## Blocked\n\nNone.\n\n- W3: actually blocked\n' \
    >.orca/20250101-feat-a/report.md
  run triage discover
  [ "$status" -eq 0 ]
  has_line $'DONE:\t'"$PWD/.orca/20250101-feat-a"$'\tleftovers'
}

@test "an empty Blocked section is clean; a missing one stays unknown" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-a .orca/20250102-feat-b
  echo '# spec' >.orca/20250101-feat-a/spec.md
  echo '# spec' >.orca/20250102-feat-b/spec.md
  printf '# report\n\n## Blocked\n\n\n## Integration verification\n\n- ok\n' \
    >.orca/20250101-feat-a/report.md
  printf '# report\n\nno blocked section at all\n' >.orca/20250102-feat-b/report.md
  run triage discover
  [ "$status" -eq 0 ]
  has_line $'DONE:\t'"$PWD/.orca/20250101-feat-a"$'\tclean'
  has_line $'DONE:\t'"$PWD/.orca/20250102-feat-b"$'\tunknown'
}

@test "the same rule governs the Follow-ups routing" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-a .orca/20250102-feat-b
  echo '# spec' >.orca/20250101-feat-a/spec.md
  echo '# spec' >.orca/20250102-feat-b/spec.md
  # "None." plus a reassuring clause must not manufacture a followup action
  printf '# report\n\n## Blocked\n\nNone.\n\n## Follow-ups\n\n- None. Nothing deferred.\n' \
    >.orca/20250101-feat-a/report.md
  printf '# report\n\n## Blocked\n\nNone.\n\n## Follow-ups\n\n- tune the cache\n' \
    >.orca/20250102-feat-b/report.md
  run triage snapshot
  [ "$status" -eq 0 ]
  refute_line $'\tfollowup\tfollowup\t'"$PWD/.orca/20250101-feat-a"$'\t'
  has_line $'ACTION:\t1\tfollowup\tfollowup\t'"$PWD/.orca/20250102-feat-b"$'\t'
}

@test "briefs surface from feat-briefs top level only" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/feat-briefs/drafts
  echo brief >.orca/feat-briefs/one.md
  echo draft >.orca/feat-briefs/drafts/two.md
  run triage discover
  [ "$status" -eq 0 ]
  has_line $'BRIEF:\t'"$PWD/.orca/feat-briefs/one.md"
  refute_line $'BRIEF:\t'"$PWD/.orca/feat-briefs/drafts/two.md"
}

@test "status joins branches to run dirs without cross-slug bleed" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  git branch feature/alpha
  git branch feature/alpha-W1
  mkdir -p .orca/20250101-feat-alpha .orca/20250201-alpha
  run triage status
  [ "$status" -eq 0 ]
  has_line $'TRUNK:\tmain'
  # the verb-marked run dir wins over a bare-suffix dir with the same slug
  has_line $'BRANCH:\tfeature/alpha\tmerged\tahead:0\t'"$PWD/.orca/20250101-feat-alpha"
  has_line $'ITEMBR:\tfeature/alpha-W1\tmerged\t'"$PWD/.orca/20250101-feat-alpha"
}

@test "status: a bare-suffix run dir joins only when no verb-marked dir exists" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  git branch feature/alpha
  mkdir -p .orca/20250101-alpha
  run triage status
  has_line $'BRANCH:\tfeature/alpha\tmerged\tahead:0\t'"$PWD/.orca/20250101-alpha"
  # a verb-marked dir carrying a longer slug that merely ends in -alpha
  # must not be claimed by the fallback
  rm -r .orca/20250101-alpha
  mkdir -p .orca/20250101-feat-x-alpha
  run triage status
  has_line $'BRANCH:\tfeature/alpha\tmerged\tahead:0\torphan'
}

@test "status: slug alpha never claims slug x-alpha's run dir" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  git branch feature/alpha
  mkdir -p .orca/20250101-1200-feat-x-alpha
  run triage status
  [ "$status" -eq 0 ]
  has_line $'BRANCH:\tfeature/alpha\tmerged\tahead:0\torphan'
}

@test "a run record with an empty runId reports absent" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-1200-feat-alpha
  printf '# spec\n\n**Workflow run:**\n' >.orca/20250101-1200-feat-alpha/spec.md
  run triage discover
  [ "$status" -eq 0 ]
  has_line $'RUNID:\tabsent'
}

@test "status reports unmerged branches with ahead counts" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  git checkout -qb feature/beta
  echo work >beta.txt
  git add beta.txt && git commit -qm work
  echo more >>beta.txt
  git add beta.txt && git commit -qm more
  git checkout -q main
  run triage status
  [ "$status" -eq 0 ]
  has_line $'BRANCH:\tfeature/beta\tunmerged\tahead:2\torphan'
}

# ---- lease: claim/release and the LEASE: reader ----

# write_owner <run-dir> <machine> <pid> <pidstart> — a hand-built lock whose
# liveness the test controls; only the claim verb may write REAL owners.
# host= is this host's, for display only; machine= decides sameness.
write_owner() {
  mkdir -p "$1/.lock"
  {
    printf 'runid=\n'
    printf 'host=%s\n' "$(hostname)"
    printf 'machine=%s\n' "$2"
    printf 'pid=%s\n' "$3"
    printf 'pidstart=%s\n' "$4"
    printf 'note=test fixture\n'
    printf 'taken=2026-01-01T00:00:00+0000\n'
  } >"$1/.lock/owner"
}

@test "claim takes the lease with machine-readable owner fields; a second claim refuses; release frees it" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-1200-feat-alpha
  run triage claim --runid wf_abc .orca/20250101-1200-feat-alpha 'orca test; slug=alpha'
  [ "$status" -eq 0 ]
  has_line $'CLAIMED:\t.orca/20250101-1200-feat-alpha\tpid:'
  local owner=.orca/20250101-1200-feat-alpha/.lock/owner
  grep -q '^runid=wf_abc$' "$owner"
  grep -q "^host=$(hostname)$" "$owner"
  grep -q '^machine=test-machine$' "$owner"
  grep -qE '^pid=[0-9]+$' "$owner"
  grep -q '^pidstart=' "$owner"
  grep -q '^note=orca test; slug=alpha$' "$owner"
  grep -q '^taken=' "$owner"
  # the recorded pid is a walked non-shell ancestor, alive by construction
  local pid
  pid="$(sed -n 's/^pid=//p' "$owner")"
  kill -0 "$pid"
  case "$(ps -o comm= -p "$pid")" in
    sh | bash | zsh | dash | */sh | */bash | */zsh | */dash) false ;;
  esac
  run triage claim .orca/20250101-1200-feat-alpha 'second writer'
  assert_fail_reason LEASE_HELD
  run triage release .orca/20250101-1200-feat-alpha
  [ "$status" -eq 0 ]
  has_line $'RELEASED:\t'
  [ ! -e .orca/20250101-1200-feat-alpha/.lock ]
  run triage claim .orca/20250101-1200-feat-alpha 'after release'
  [ "$status" -eq 0 ]
}

@test "claim refuses a missing run dir typed" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  run triage claim .orca/does-not-exist 'note'
  assert_fail_reason NO_RUN_DIR
}

@test "discover reads the lease: none, live, stale, unknown" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-none .orca/20250102-feat-live .orca/20250103-feat-stale .orca/20250104-feat-other
  echo '# spec' >.orca/20250101-feat-none/spec.md
  echo '# spec' >.orca/20250102-feat-live/spec.md
  echo '# spec' >.orca/20250103-feat-stale/spec.md
  echo '# spec' >.orca/20250104-feat-other/spec.md
  # live: a real process whose start time matches verbatim
  sleep 60 &
  local spid=$!
  write_owner .orca/20250102-feat-live "$ORCA_MACHINE_ID" "$spid" "$(ps -o lstart= -p "$spid")"
  # stale: a live pid whose recorded start time does not match (pid reuse shape)
  write_owner .orca/20250103-feat-stale "$ORCA_MACHINE_ID" "$$" "not the real lstart"
  # unknown: another machine
  write_owner .orca/20250104-feat-other "elsewhere-machine" "$$" "whatever"
  run triage discover
  kill "$spid" 2>/dev/null || true
  [ "$status" -eq 0 ]
  has_line $'LEASE:\tnone'
  has_line $'LEASE:\tlive\tpid:'"$spid"$'\tsince:2026-01-01T00:00:00+0000'
  has_line $'LEASE:\tstale\tpid:'"$$"
  has_line $'LEASE:\tunknown\tpid:'"$$"
}

@test "the machine id, not the hostname, decides sameness: a renamed host still reads live or stale" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-live/.lock .orca/20250102-feat-stale/.lock
  echo '# spec' >.orca/20250101-feat-live/spec.md
  echo '# spec' >.orca/20250102-feat-stale/spec.md
  # this machine's id under a hostname from another network
  sleep 60 &
  local spid=$!
  printf 'runid=\nhost=elsewhere.invalid\nmachine=%s\npid=%s\npidstart=%s\ntaken=t\n' \
    "$ORCA_MACHINE_ID" "$spid" "$(ps -o lstart= -p "$spid")" >.orca/20250101-feat-live/.lock/owner
  printf 'runid=\nhost=elsewhere.invalid\nmachine=%s\npid=%s\npidstart=%s\ntaken=t\n' \
    "$ORCA_MACHINE_ID" "$spid" "not the real lstart" >.orca/20250102-feat-stale/.lock/owner
  run triage discover
  kill "$spid" 2>/dev/null || true
  [ "$status" -eq 0 ]
  has_line $'LEASE:\tlive\tpid:'"$spid"
  has_line $'LEASE:\tstale\tpid:'"$spid"
  ! has_line $'LEASE:\tunknown'
}

@test "a legacy owner without machine= is judged by host=: this host live, another unknown" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-mine/.lock .orca/20250102-feat-other/.lock
  echo '# spec' >.orca/20250101-feat-mine/spec.md
  echo '# spec' >.orca/20250102-feat-other/spec.md
  sleep 60 &
  local spid=$!
  printf 'runid=\nhost=%s\npid=%s\npidstart=%s\ntaken=t\n' \
    "$(hostname)" "$spid" "$(ps -o lstart= -p "$spid")" >.orca/20250101-feat-mine/.lock/owner
  printf 'runid=\nhost=elsewhere.invalid\npid=%s\npidstart=x\ntaken=t\n' \
    "$$" >.orca/20250102-feat-other/.lock/owner
  run triage discover
  kill "$spid" 2>/dev/null || true
  [ "$status" -eq 0 ]
  has_line $'LEASE:\tlive\tpid:'"$spid"
  has_line $'LEASE:\tunknown\tpid:'"$$"
}

@test "lease_machine honors ORCA_MACHINE_ID; unset, it prints one stable non-empty id" {
  run bash -c 'source "$1"; lease_machine' _ "$SCRIPTS/lib.sh"
  [ "$status" -eq 0 ]
  [ "$output" = test-machine ]
  local a b
  a="$(env -u ORCA_MACHINE_ID bash -c 'source "$1"; lease_machine' _ "$SCRIPTS/lib.sh")"
  b="$(env -u ORCA_MACHINE_ID bash -c 'source "$1"; lease_machine' _ "$SCRIPTS/lib.sh")"
  [ -n "$a" ]
  [ "$a" = "$b" ]
  [ "$a" != test-machine ]
}

@test "a dead pid reads stale; a pre-verb prose owner reads unknown" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-dead .orca/20250102-feat-prose
  echo '# spec' >.orca/20250101-feat-dead/spec.md
  echo '# spec' >.orca/20250102-feat-prose/spec.md
  sleep 0.01 &
  local dpid=$!
  wait "$dpid"
  write_owner .orca/20250101-feat-dead "$ORCA_MACHINE_ID" "$dpid" "long gone"
  mkdir -p .orca/20250102-feat-prose/.lock
  printf 'orca work loop; slug=prose\n2026-01-01\n' >.orca/20250102-feat-prose/.lock/owner
  run triage discover
  [ "$status" -eq 0 ]
  has_line $'LEASE:\tstale\tpid:'"$dpid"
  has_line $'LEASE:\tunknown\tpid:-'
}

@test "a DONE run carrying a stranded lock gets its LEASE line" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-a
  echo '# spec' >.orca/20250101-feat-a/spec.md
  printf '# report\n\n## Blocked\n\nNone\n' >.orca/20250101-feat-a/report.md
  sleep 0.01 &
  local dpid=$!
  wait "$dpid"
  write_owner .orca/20250101-feat-a "$ORCA_MACHINE_ID" "$dpid" "gone"
  run triage discover
  [ "$status" -eq 0 ]
  has_line $'DONE:\t'"$PWD/.orca/20250101-feat-a"$'\tclean'
  has_line $'LEASE:\tstale\tpid:'"$dpid"
}

@test "steal: takes a stale lease atomically, refuses a live one" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-alpha
  sleep 0.01 &
  local dpid=$!
  wait "$dpid"
  write_owner .orca/20250101-feat-alpha "$ORCA_MACHINE_ID" "$dpid" "gone"
  run triage claim --steal --runid wf_new .orca/20250101-feat-alpha 'resume claim'
  [ "$status" -eq 0 ]
  has_line $'CLAIMED:\t'
  grep -q '^runid=wf_new$' .orca/20250101-feat-alpha/.lock/owner
  # the renamed remnant survives until release removes it
  ls .orca/20250101-feat-alpha/.lock.stale.* >/dev/null
  # the fresh lease reads live, so a second (losing) contender's steal refuses
  run triage claim --steal .orca/20250101-feat-alpha 'second contender'
  assert_fail_reason NOT_STALE
  run triage release .orca/20250101-feat-alpha
  [ "$status" -eq 0 ]
  [ ! -e .orca/20250101-feat-alpha/.lock ]
  run bash -c 'ls .orca/20250101-feat-alpha/.lock.stale.* 2>/dev/null'
  [ -z "$output" ]
}

# ---- report enrichment: BLOCKED:/FOLLOWUP: ----

@test "the report bodies are opt-in: absent by default, emitted under --reports" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-a
  echo '# spec' >.orca/20250101-feat-a/spec.md
  printf '# report\n\n## Blocked\n\n- W3: died\n\n## Follow-ups\n\n- polish\n' \
    >.orca/20250101-feat-a/report.md
  # the routing tag is always on the wire; only the bodies are gated
  run triage discover
  [ "$status" -eq 0 ]
  has_line $'DONE:\t'"$PWD/.orca/20250101-feat-a"$'\tleftovers'
  refute_line $'BLOCKED:\t'
  refute_line $'FOLLOWUP:\t'
  run triage snapshot
  [ "$status" -eq 0 ]
  refute_line $'BLOCKED:\t'
  # the action still routes without the bodies
  has_line $'ACTION:\t1\tfinish-unmet\tretry\t'"$PWD/.orca/20250101-feat-a"$'\t'
  run triage discover --reports
  [ "$status" -eq 0 ]
  has_line $'BLOCKED:\t'"$PWD/.orca/20250101-feat-a"$'\t'
  run triage snapshot --reports
  [ "$status" -eq 0 ]
  has_line $'BLOCKED:\t'"$PWD/.orca/20250101-feat-a"$'\t'
}

@test "DONE runs carry base64 Blocked and Follow-ups sections; missing sections emit no line" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-a .orca/20250102-feat-b
  echo '# spec' >.orca/20250101-feat-a/spec.md
  echo '# spec' >.orca/20250102-feat-b/spec.md
  printf '# report\n\n## Blocked\n\n- W3: died waiting on a decision\n\n## Follow-ups\n\n- polish the docs\n' \
    >.orca/20250101-feat-a/report.md
  printf '# report\n\nno sections at all\n' >.orca/20250102-feat-b/report.md
  run triage discover --reports
  [ "$status" -eq 0 ]
  has_line $'BLOCKED:\t'"$PWD/.orca/20250101-feat-a"$'\t'
  has_line $'FOLLOWUP:\t'"$PWD/.orca/20250101-feat-a"$'\t'
  refute_line $'BLOCKED:\t'"$PWD/.orca/20250102-feat-b"
  refute_line $'FOLLOWUP:\t'"$PWD/.orca/20250102-feat-b"
  # the payload decodes to the section body, verbatim — never paraphrased
  local payload
  payload="$(printf '%s\n' "$output" | grep '^BLOCKED:' | cut -f3 | base64 --decode)"
  [[ "$payload" == *"W3: died waiting on a decision"* ]]
  payload="$(printf '%s\n' "$output" | grep '^FOLLOWUP:' | cut -f3 | base64 --decode)"
  [[ "$payload" == *"polish the docs"* ]]
}

# ---- snapshot: combined facts, fragment match, action list ----

@test "snapshot combines discover and status and ranks the actions" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-alpha .orca/20250102-feat-beta .orca/feat-briefs
  cat >.orca/20250101-feat-alpha/spec.md <<'EOF'
# spec

**Workflow run:** wf_abc
**Workflow args:** {"slug":"alpha"}
EOF
  echo '# spec' >.orca/20250102-feat-beta/spec.md
  echo brief >.orca/feat-briefs/idea.md
  run triage snapshot
  [ "$status" -eq 0 ]
  # both fact domains in one call
  has_line $'RUN:\t'"$PWD/.orca/20250101-feat-alpha"$'\tinterrupted'
  has_line $'TRUNK:\tmain'
  # ranked: interrupted -> queued -> recovery
  has_line $'ACTION:\t1\tresume-run\trun\t'"$PWD/.orca/20250101-feat-alpha"$'\t'
  has_line $'ACTION:\t2\trun-brief\trun\t'"$PWD/.orca/feat-briefs/idea.md"$'\t'
  has_line $'ACTION:\t3\trequeue-brief\t-\t'"$PWD/.orca/20250102-feat-beta"$'\t'
}

@test "snapshot: a live lease suppresses the resume action" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-alpha
  cat >.orca/20250101-feat-alpha/spec.md <<'EOF'
# spec

**Workflow run:** wf_abc
**Workflow args:** {"slug":"alpha"}
EOF
  sleep 60 &
  local spid=$!
  write_owner .orca/20250101-feat-alpha "$ORCA_MACHINE_ID" "$spid" "$(ps -o lstart= -p "$spid")"
  run triage snapshot
  kill "$spid" 2>/dev/null || true
  [ "$status" -eq 0 ]
  has_line $'RUN:\t'"$PWD/.orca/20250101-feat-alpha"$'\tinterrupted'
  has_line $'LEASE:\tlive\tpid:'"$spid"
  refute_line $'ACTION:\t1\tresume-run'
}

@test "snapshot: a consumed-brief run dir is a run-brief candidate, not a requeue" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-alpha
  echo '# brief' >.orca/20250101-feat-alpha/brief.md
  run triage snapshot
  [ "$status" -eq 0 ]
  has_line $'ACTION:\t1\trun-brief\trun\t'"$PWD/.orca/20250101-feat-alpha"$'\t'
  refute_line $'ACTION:\t1\trequeue-brief'
}

@test "snapshot routes finished runs: finish-unmet, review-deliverable, followup" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-stuck .orca/20250102-feat-beta .orca/20250103-feat-landed
  echo '# spec' >.orca/20250101-feat-stuck/spec.md
  echo '# spec' >.orca/20250102-feat-beta/spec.md
  echo '# spec' >.orca/20250103-feat-landed/spec.md
  printf '# report\n\n## Blocked\n\n- W2: needs a decision\n' >.orca/20250101-feat-stuck/report.md
  printf '# report\n\n## Blocked\n\nNone\n\n## Follow-ups\n\n- more polish\n' >.orca/20250102-feat-beta/report.md
  printf '# report\n\n## Blocked\n\nNone\n\n## Follow-ups\n\n- tune the cache\n' >.orca/20250103-feat-landed/report.md
  # beta's deliverable branch is unmerged -> review, not followup
  git checkout -qb feature/beta
  echo work >beta.txt
  git add beta.txt && git commit -qm work
  git checkout -q main
  run triage snapshot
  [ "$status" -eq 0 ]
  has_line $'ACTION:\t1\tfinish-unmet\tretry\t'"$PWD/.orca/20250101-feat-stuck"$'\t'
  has_line $'ACTION:\t2\treview-deliverable\treview\tfeature/beta\t'
  has_line $'ACTION:\t3\tfollowup\tfollowup\t'"$PWD/.orca/20250103-feat-landed"$'\t'
  refute_line $'ACTION:\t3\tfollowup\tfollowup\t'"$PWD/.orca/20250102-feat-beta"
}

@test "snapshot housekeeping: prune merged branches and their worktrees, inspect orphans" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-alpha
  git branch feature/alpha
  git branch feature/alpha-W1
  git worktree add orca-alpha feature/alpha >/dev/null 2>&1
  git checkout -qb feature/gamma
  echo work >g.txt
  git add g.txt && git commit -qm work
  git checkout -q main
  run triage snapshot
  [ "$status" -eq 0 ]
  has_line $'ACTION:\t1\tprune-branch\t-\tfeature/alpha\t'
  has_line $'ACTION:\t2\tprune-branch\t-\tfeature/alpha-W1\t'
  has_line $'ACTION:\t3\tinspect-orphan\t-\tfeature/gamma\t'
  has_line $'ACTION:\t4\tprune-worktree\t-\t'"$PWD/orca-alpha"$'\t'
}

# ---- archive: retiring finished, landed runs ----

# make_finished <dir> <blocked-body> — a finished run fixture.
make_finished() {
  mkdir -p ".orca/$1"
  echo '# spec' >".orca/$1/spec.md"
  printf '# report\n\n## Blocked\n\n%s\n\n## Follow-ups\n\n- something deferred\n' \
    "$2" >".orca/$1/report.md"
}

@test "archive --scan: landed and clean is archivable; unlanded, unclean, and leased are kept" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_finished 20250101-feat-landed None
  make_finished 20250102-feat-unlanded None
  make_finished 20250103-feat-stuck '- W2: needs a decision'
  make_finished 20250104-feat-owned None
  make_finished 20250105-feat-pruned None
  # landed: branch merged into the trunk. pruned: no branch at all.
  git branch feature/landed
  git branch feature/landed-W1
  git checkout -qb feature/unlanded
  echo work >w.txt
  git add w.txt && git commit -qm work
  git checkout -q main
  # owned: a live lease blocks retirement even though it is clean
  git branch feature/owned
  sleep 60 &
  local spid=$!
  write_owner .orca/20250104-feat-owned "$ORCA_MACHINE_ID" "$spid" "$(ps -o lstart= -p "$spid")"
  run triage archive --scan
  kill "$spid" 2>/dev/null || true
  [ "$status" -eq 0 ]
  has_line $'ARCHIVABLE:\t'"$PWD/.orca/20250101-feat-landed"$'\t'
  has_line $'ARCHIVABLE:\t'"$PWD/.orca/20250105-feat-pruned"$'\t'
  has_line $'KEPT:\t'"$PWD/.orca/20250102-feat-unlanded"$'\tNOT_LANDED\t'
  has_line $'KEPT:\t'"$PWD/.orca/20250103-feat-stuck"$'\tNOT_CLEAN\t'
  has_line $'KEPT:\t'"$PWD/.orca/20250104-feat-owned"$'\tLEASE_LIVE\t'
  # the unlanded detail names the branch, so the refusal is actionable
  printf '%s\n' "$output" | grep '^KEPT:' | grep -q 'feature/unlanded(unmerged)'
}

@test "archive --scan: a branch merged only into the trunk's remote-tracking upstream counts as landed" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_finished 20250101-feat-remote None
  git checkout -qb feature/remote
  echo work >w.txt
  git add w.txt && git commit -qm work
  git checkout -q main
  run triage archive --scan
  has_line $'KEPT:\t'"$PWD/.orca/20250101-feat-remote"$'\tNOT_LANDED\t'
  git remote add origin "$BATS_TEST_TMPDIR/nowhere.git"
  git config branch.main.remote origin
  git config branch.main.merge refs/heads/main
  git update-ref refs/remotes/origin/main feature/remote
  run triage archive --scan
  [ "$status" -eq 0 ]
  has_line $'ARCHIVABLE:\t'"$PWD/.orca/20250101-feat-remote"$'\t'
  run triage status
  printf '%s\n' "$output" | grep -q $'^BRANCH:\tfeature/remote\tmerged\t'
}

@test "archive --scan --fetch refreshes the trunk's upstream first, and fails open" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_finished 20250101-feat-remote None
  # no upstream: said so, and the scan goes on
  run triage archive --scan --fetch
  [ "$status" -eq 0 ]
  has_line $'FETCH:\tnone\tthe trunk has no upstream remote-tracking branch'
  git clone -q --bare . "$BATS_TEST_TMPDIR/up.git"
  git remote add origin "$BATS_TEST_TMPDIR/up.git"
  git fetch -q origin
  git config branch.main.remote origin
  git config branch.main.merge refs/heads/main
  git checkout -qb feature/remote
  echo work >w.txt
  git add w.txt && git commit -qm work
  git checkout -q main
  # the branch lands on the remote's main, which this clone has not fetched
  git push -q "$BATS_TEST_TMPDIR/up.git" feature/remote:main
  run triage archive --scan
  has_line $'KEPT:\t'"$PWD/.orca/20250101-feat-remote"$'\tNOT_LANDED\t'
  run triage archive --scan --fetch
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'FETCH:\tok\torigin/main' ]
  has_line $'ARCHIVABLE:\t'"$PWD/.orca/20250101-feat-remote"$'\t'
  # the fetch wrote no branch
  [ -z "$(git for-each-ref refs/heads/ --format='%(refname)' | grep -v '^refs/heads/\(main\|feature/remote\)$')" ]
  # an unreachable remote fails open
  git remote set-url origin "$BATS_TEST_TMPDIR/gone.git"
  run triage archive --scan --fetch
  [ "$status" -eq 0 ]
  printf '%s\n' "${lines[0]}" | grep -q $'^FETCH:\tfailed\t'
  has_line $'ARCHIVABLE:\t'"$PWD/.orca/20250101-feat-remote"$'\t'
  run triage archive --fetch
  [ "$status" -ne 0 ]
}

@test "archive removes the run's worktrees and branches, recording each tip" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_finished 20250101-feat-alpha None
  git branch feature/alpha
  git branch feature/alpha-W1
  git worktree add orca-alpha feature/alpha >/dev/null 2>&1
  git worktree add orca-alpha-W1 feature/alpha-W1 >/dev/null 2>&1
  # an ignored file is regenerable, never "in use"
  echo '.env' >orca-alpha/.gitignore
  git -C orca-alpha add .gitignore && git -C orca-alpha commit -qm ignore
  git merge -q feature/alpha
  echo secret >orca-alpha/.env
  # someone else's branch and worktree are never the run's footprint
  git branch unrelated
  local tip
  tip="$(git rev-parse feature/alpha)"
  run triage archive --scan
  [ "$status" -eq 0 ]
  has_line $'ARCHIVABLE:\t'"$PWD/.orca/20250101-feat-alpha"$'\t'
  printf '%s\n' "$output" | grep '^ARCHIVABLE:' | grep -q 'removes 2 worktree(s) and 2 branch(es)'
  has_line $'PRUNE:\t'"$PWD/.orca/20250101-feat-alpha"$'\tworktree\t'"$PWD/orca-alpha"
  has_line $'PRUNE:\t'"$PWD/.orca/20250101-feat-alpha"$'\tworktree\t'"$PWD/orca-alpha-W1"
  has_line $'PRUNE:\t'"$PWD/.orca/20250101-feat-alpha"$'\tbranch\tfeature/alpha-W1'
  has_line $'PRUNE:\t'"$PWD/.orca/20250101-feat-alpha"$'\tbranch\tfeature/alpha'
  # the scan is read-only
  [ -d orca-alpha ]
  git show-ref --verify --quiet refs/heads/feature/alpha
  run triage archive .orca/20250101-feat-alpha
  [ "$status" -eq 0 ]
  has_line $'PRUNED:\tworktree\t'"$PWD/orca-alpha"
  has_line $'PRUNED:\tbranch\tfeature/alpha\t'"$tip"
  has_line $'ARCHIVED:\t.orca/20250101-feat-alpha'
  # worktrees go before branches: git refuses a checked-out branch
  local first_branch last_wt
  first_branch="$(printf '%s\n' "$output" | grep -n $'^PRUNED:\tbranch' | head -1 | cut -d: -f1)"
  last_wt="$(printf '%s\n' "$output" | grep -n $'^PRUNED:\tworktree' | tail -1 | cut -d: -f1)"
  [ "$last_wt" -lt "$first_branch" ]
  [ ! -d orca-alpha ] && [ ! -d orca-alpha-W1 ]
  run git branch --list 'feature/*'
  [ -z "$output" ]
  git show-ref --verify --quiet refs/heads/unrelated
  grep -qx "branch=feature/alpha $tip" .orca/20250101-feat-alpha/archived
  grep -qx "worktree=$PWD/orca-alpha" .orca/20250101-feat-alpha/archived
  # the run directory itself is untouched
  [ -f .orca/20250101-feat-alpha/report.md ] && [ -f .orca/20250101-feat-alpha/spec.md ]
  run triage status
  refute_line $'BRANCH:\t'
  refute_line $'WORKTREE:\t'
}

@test "archive: a run with no footprint left archives with nothing to remove" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_finished 20250101-feat-alpha None
  run triage archive --scan
  printf '%s\n' "$output" | grep '^ARCHIVABLE:' | grep -q 'no git footprint left'
  refute_line $'PRUNE:\t'
  run triage archive .orca/20250101-feat-alpha
  [ "$status" -eq 0 ]
  refute_line $'PRUNED:\t'
  has_line $'ARCHIVED:\t.orca/20250101-feat-alpha'
}

@test "archive: a worktree already gone from disk is pruned from git's records" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_finished 20250101-feat-alpha None
  git branch feature/alpha
  git worktree add orca-alpha feature/alpha >/dev/null 2>&1
  rm -rf orca-alpha
  run triage archive .orca/20250101-feat-alpha
  [ "$status" -eq 0 ]
  has_line $'PRUNED:\tworktree\t'"$PWD/orca-alpha"
  has_line $'PRUNED:\tbranch\tfeature/alpha\t'
  run git worktree list --porcelain
  [[ "$output" != *orca-alpha* ]]
}

@test "archive: an untracked file keeps the run even with status.showUntrackedFiles=no" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_finished 20250101-feat-alpha None
  git branch feature/alpha
  git worktree add orca-alpha feature/alpha >/dev/null 2>&1
  git config status.showUntrackedFiles no
  echo new >orca-alpha/untracked.txt
  [ -z "$(git -C orca-alpha status --porcelain)" ]
  run triage archive --scan
  has_line $'KEPT:\t'"$PWD/.orca/20250101-feat-alpha"$'\tWORKTREE_IN_USE\torca-alpha(uncommitted changes)'
}

@test "archive: uncommitted work in a run worktree keeps the whole run" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_finished 20250101-feat-alpha None
  git branch feature/alpha
  git branch feature/alpha-W1
  git worktree add orca-alpha feature/alpha >/dev/null 2>&1
  echo hand-edit >orca-alpha/notes.txt
  run triage archive --scan
  has_line $'KEPT:\t'"$PWD/.orca/20250101-feat-alpha"$'\tWORKTREE_IN_USE\torca-alpha(uncommitted changes)'
  refute_line $'PRUNE:\t'
  run triage archive .orca/20250101-feat-alpha
  assert_fail_reason WORKTREE_IN_USE
  # all-or-nothing: the gate refused before anything was removed
  [ -f orca-alpha/notes.txt ]
  git show-ref --verify --quiet refs/heads/feature/alpha-W1
  [ ! -f .orca/20250101-feat-alpha/archived ]
}

@test "archive: a locked worktree or this shell standing in one keeps the run" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_finished 20250101-feat-alpha None
  make_finished 20250102-feat-beta None
  git branch feature/alpha
  git branch feature/beta
  git worktree add orca-alpha feature/alpha >/dev/null 2>&1
  git worktree add orca-beta feature/beta >/dev/null 2>&1
  git worktree lock orca-alpha
  cd orca-beta
  run triage archive --scan
  [ "$status" -eq 0 ]
  has_line $'KEPT:\t'"$BATS_TEST_TMPDIR/r/.orca/20250101-feat-alpha"$'\tWORKTREE_IN_USE\torca-alpha(locked)'
  has_line $'KEPT:\t'"$BATS_TEST_TMPDIR/r/.orca/20250102-feat-beta"$'\tWORKTREE_IN_USE\torca-beta(current directory)'
}

@test "archive: a run branch checked out outside the run keeps it" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_finished 20250101-feat-alpha None
  git branch feature/alpha
  git branch feature/alpha-W1
  git worktree add "$BATS_TEST_TMPDIR/elsewhere" feature/alpha-W1 >/dev/null 2>&1
  run triage archive --scan
  has_line $'KEPT:\t'"$PWD/.orca/20250101-feat-alpha"$'\tWORKTREE_IN_USE\tfeature/alpha-W1(checked out at '"$BATS_TEST_TMPDIR/elsewhere"')'
}

@test "archive: a detached run worktree with unlanded commits is NOT_LANDED" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_finished 20250101-feat-alpha None
  git branch feature/alpha
  git worktree add --detach orca-alpha feature/alpha >/dev/null 2>&1
  echo wip >orca-alpha/wip.txt
  git -C orca-alpha add wip.txt && git -C orca-alpha commit -qm wip
  run triage archive .orca/20250101-feat-alpha
  assert_fail_reason NOT_LANDED
  printf '%s\n' "$output" | grep -q 'orca-alpha(detached, unmerged)'
  [ -d orca-alpha ]
}

@test "archive: the bare layout's worktrees and branches are removed too" {
  make_bare_layout "$BATS_TEST_TMPDIR/b"
  cd "$BATS_TEST_TMPDIR/b"
  make_finished 20250101-feat-alpha None
  git --git-dir=.bare branch feature/alpha main
  git --git-dir=.bare worktree add "$PWD/orca-alpha" feature/alpha >/dev/null 2>&1
  cd main
  run triage archive "$BATS_TEST_TMPDIR/b/.orca/20250101-feat-alpha"
  [ "$status" -eq 0 ]
  has_line $'PRUNED:\tworktree\t'"$BATS_TEST_TMPDIR/b/orca-alpha"
  has_line $'PRUNED:\tbranch\tfeature/alpha\t'
  [ ! -d "$BATS_TEST_TMPDIR/b/orca-alpha" ]
  # the main worktree is never footprint
  [ -d "$BATS_TEST_TMPDIR/b/main" ]
}

@test "archive: an unmerged ITEM branch alone blocks retirement" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_finished 20250101-feat-alpha None
  git branch feature/alpha
  git checkout -qb feature/alpha-W2
  echo work >w.txt
  git add w.txt && git commit -qm work
  git checkout -q main
  run triage archive .orca/20250101-feat-alpha
  assert_fail_reason NOT_LANDED
  [ ! -f .orca/20250101-feat-alpha/archived ]
}

@test "archive: an archived run leaves the routing surface but stays followup-pickable" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_finished 20250101-feat-alpha None
  git branch feature/alpha
  run triage archive .orca/20250101-feat-alpha
  [ "$status" -eq 0 ]
  has_line $'ARCHIVED:\t.orca/20250101-feat-alpha'
  # one bare line: no DONE:, no enrichment, no action, no lease
  run triage snapshot --reports
  [ "$status" -eq 0 ]
  has_line $'ARCHIVED:\t'"$PWD/.orca/20250101-feat-alpha"
  refute_line $'DONE:\t'"$PWD/.orca/20250101-feat-alpha"
  refute_line $'FOLLOWUP:\t'"$PWD/.orca/20250101-feat-alpha"
  refute_line $'ACTION:\t1\tfollowup'
  # still addressable by fragment — retirement is not disappearance
  run triage snapshot --run alpha
  [ "$status" -eq 0 ]
  has_line $'MATCH:\t'"$PWD/.orca/20250101-feat-alpha"
  # the landed branch went with the archive: nothing left for status to prune
  refute_line $'ACTION:\t'
  run git branch --list 'feature/*'
  [ -z "$output" ]
}

@test "archive is idempotent and reversible; unarchive restores the routing" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_finished 20250101-feat-alpha None
  run triage archive .orca/20250101-feat-alpha
  [ "$status" -eq 0 ]
  run triage archive .orca/20250101-feat-alpha
  [ "$status" -eq 0 ]
  has_line $'ARCHIVED:\t.orca/20250101-feat-alpha'
  run triage archive --scan
  has_line $'ARCHIVED:\t'"$PWD/.orca/20250101-feat-alpha"
  refute_line $'ARCHIVABLE:\t'
  run triage unarchive .orca/20250101-feat-alpha
  [ "$status" -eq 0 ]
  has_line $'UNARCHIVED:\t.orca/20250101-feat-alpha'
  run triage unarchive .orca/20250101-feat-alpha
  [ "$status" -eq 0 ]
  run triage discover
  has_line $'DONE:\t'"$PWD/.orca/20250101-feat-alpha"$'\tclean'
}

@test "unarchive recreates the removed branches at their recorded tips" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_finished 20250101-feat-alpha None
  git checkout -qb feature/alpha
  echo work >w.txt
  git add w.txt && git commit -qm work
  git checkout -q main
  git merge -q --no-ff -m merge feature/alpha
  git branch feature/alpha-W1 feature/alpha
  local tip
  tip="$(git rev-parse feature/alpha)"
  run triage archive .orca/20250101-feat-alpha
  [ "$status" -eq 0 ]
  # a same-named branch that reappeared meanwhile is never clobbered
  git branch feature/alpha-W1 main
  run triage unarchive .orca/20250101-feat-alpha
  [ "$status" -eq 0 ]
  has_line $'RESTORED:\tbranch\tfeature/alpha\t'"$tip"
  has_line $'NOT_RESTORED:\tbranch\tfeature/alpha-W1\texists'
  has_line $'UNARCHIVED:\t.orca/20250101-feat-alpha'
  [ "$(git rev-parse feature/alpha)" = "$tip" ]
  [ "$(git rev-parse feature/alpha-W1)" = "$(git rev-parse main)" ]
  [ ! -f .orca/20250101-feat-alpha/archived ]
  run triage discover
  has_line $'DONE:\t'"$PWD/.orca/20250101-feat-alpha"$'\tclean'
}

@test "archive refuses typed: missing dir, unfinished run, detached trunk" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  run triage archive .orca/does-not-exist
  assert_fail_reason NO_RUN_DIR
  mkdir -p .orca/20250101-feat-running
  echo '# spec' >.orca/20250101-feat-running/spec.md
  run triage archive .orca/20250101-feat-running
  assert_fail_reason NO_REPORT
  # an unfinished run is never a scan candidate either
  run triage archive --scan
  [ "$status" -eq 0 ]
  refute_line $'ARCHIVABLE:\t'
  refute_line $'KEPT:\t'
  make_finished 20250102-feat-alpha None
  git checkout -q --detach
  run triage archive .orca/20250102-feat-alpha
  assert_fail_reason NO_TRUNK
}

@test "a stray archived marker never hides a resumable run" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-alpha
  echo '# spec' >.orca/20250101-feat-alpha/spec.md
  printf 'archived=whenever\n' >.orca/20250101-feat-alpha/archived
  run triage discover
  [ "$status" -eq 0 ]
  has_line $'RUN:\t'"$PWD/.orca/20250101-feat-alpha"$'\tunlaunched'
  refute_line $'ARCHIVED:\t'
}

@test "snapshot --run: fragment match in bash, loud miss with candidates" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  mkdir -p .orca/20250101-feat-alpha .orca/20250102-feat-beta
  echo '# spec' >.orca/20250101-feat-alpha/spec.md
  echo '# spec' >.orca/20250102-feat-beta/spec.md
  printf '# report\n\n## Blocked\n\nNone\n' >.orca/20250102-feat-beta/report.md
  run triage snapshot --run alpha
  [ "$status" -eq 0 ]
  has_line $'MATCH:\t'"$PWD/.orca/20250101-feat-alpha"
  refute_line $'MISS:\t'
  run triage snapshot --run zulu
  [ "$status" -eq 0 ]
  has_line $'MISS:\tzulu'
  has_line $'CANDIDATE:\t'"$PWD/.orca/20250101-feat-alpha"
  has_line $'CANDIDATE:\t'"$PWD/.orca/20250102-feat-beta"
}

# ---- objectives: their footprint is joined, never housekeeping ----

# make_objective <slug> — an objective directory carrying <slug>, with
# its branch and worktree; prints the directory.
make_objective() {
  local d="$PWD/.orca/objectives/20261103-120000-$1"
  mkdir -p "$d"
  printf '# %s\n' "$1" >"$d/objective.md"
  git branch "feature/$1"
  git worktree add "orca-$1" "feature/$1" >/dev/null 2>&1
  printf '%s' "$d"
}

@test "status joins an objective's branch and worktree to its directory" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  local d
  d="$(make_objective alpha)"
  # a run dir with the same slug does not take the objective's footprint
  mkdir -p .orca/20250101-feat-alpha
  run triage status
  [ "$status" -eq 0 ]
  has_line $'BRANCH:\tfeature/alpha\tmerged\tahead:0\t'"$d"
  has_line $'WORKTREE:\t'"$PWD/orca-alpha"$'\tfeature/alpha\t'"$d"
  # an archived objective joins nothing: the run dir takes the slug again
  printf 'state=abandoned\n' >"$d/archived"
  run triage status
  has_line $'BRANCH:\tfeature/alpha\tmerged\tahead:0\t'"$PWD/.orca/20250101-feat-alpha"
}

@test "status: slug alpha never claims slug x-alpha's objective; a dir without objective.md is not one" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_objective x-alpha >/dev/null
  git branch feature/alpha
  mkdir -p .orca/objectives/20261103-130000-beta
  git branch feature/beta
  run triage status
  [ "$status" -eq 0 ]
  has_line $'BRANCH:\tfeature/alpha\tmerged\tahead:0\torphan'
  has_line $'BRANCH:\tfeature/beta\tmerged\tahead:0\torphan'
}

@test "snapshot: an objective's branch and worktree get no housekeeping action, and objectives are not runs" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  make_objective alpha >/dev/null
  git -C orca-alpha commit -q --allow-empty -m 'phase work'
  make_objective beta >/dev/null
  run triage snapshot
  [ "$status" -eq 0 ]
  refute_line 'ACTION:'
  refute_line 'RUN:'
  refute_line 'DONE:'
  # the same footprint with the objective gone is housekeeping again
  rm -r .orca/objectives
  run triage snapshot
  has_line $'ACTION:\t1\tinspect-orphan\t-\tfeature/alpha\t'
  has_line $'ACTION:\t2\tprune-branch\t-\tfeature/beta\t'
}

# What /orca:archive's abandon confirmation reads: the snapshot's BRANCH
# line joined to the objective's directory, with its ahead count.
@test "snapshot: an unlanded objective's branch carries its ahead count, joined to its directory" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  local d
  d="$(make_objective alpha)"
  git -C orca-alpha commit -q --allow-empty -m 'phase one'
  git -C orca-alpha commit -q --allow-empty -m 'phase two'
  run triage snapshot
  [ "$status" -eq 0 ]
  has_line $'BRANCH:\tfeature/alpha\tunmerged\tahead:2\t'"$d"
}

@test "archive and unarchive refuse an objective directory; the scan never lists one" {
  make_repo "$BATS_TEST_TMPDIR/r"
  cd "$BATS_TEST_TMPDIR/r"
  local d
  d="$(make_objective alpha)"
  printf '# report\n\n## Blocked\n\nNone\n' >"$d/report.md"
  git worktree remove orca-alpha
  run triage archive "$d"
  assert_fail_reason BAD_ARGS
  [[ "$output" == *'objective archive'* ]] || return 1
  [ ! -e "$d/archived" ]
  git rev-parse -q --verify refs/heads/feature/alpha
  printf 'state=abandoned\ntip=-\n' >"$d/archived"
  run triage unarchive "$d"
  assert_fail_reason BAD_ARGS
  grep -qx 'state=abandoned' "$d/archived"
  run triage archive --scan
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "snapshot from the default worktree and a subdirectory of it reads the repository root's .orca" {
  r="$BATS_TEST_TMPDIR/r"
  make_bare_layout "$r"
  mkdir -p "$r/.orca/20250101-120000-feat-alpha" "$r/.orca/feat-briefs" "$r/main/src/lib"
  echo '# spec' >"$r/.orca/20250101-120000-feat-alpha/spec.md"
  echo brief >"$r/.orca/feat-briefs/idea.md"
  git -C "$r/main" worktree add -q "$r/orca-alpha" -b feature/alpha
  cd "$r"
  run triage snapshot
  [ "$status" -eq 0 ]
  from_root="$output"
  for from in main main/src/lib; do
    cd "$r/$from"
    run triage snapshot
    [ "$status" -eq 0 ]
    [ "$output" = "$from_root" ]
  done
  has_line $'RUN:\t'"$r/.orca/20250101-120000-feat-alpha"$'\tunlaunched'
  has_line $'BRIEF:\t'"$r/.orca/feat-briefs/idea.md"
  # nothing was written under the user's worktree
  [ ! -e "$r/main/.orca" ]
}
