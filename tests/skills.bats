#!/usr/bin/env bats
# The skills' frontmatter: which of them the session may invoke itself,
# and what a callable one promises in its description and its body.

load helpers

CALLABLE="archive council interview loop new open spike status"

# frontmatter <skill> — the skill file's frontmatter, without its fences.
frontmatter() {
  LC_ALL=C awk 'NR == 1 && $0 == "---" { inside = 1; next } inside && $0 == "---" { exit } inside { print }' \
    "$ORCA_ROOT/skills/$1/SKILL.md"
}

# description <skill> — the value of the frontmatter's description line.
description() {
  frontmatter "$1" | sed -n 's/^description: //p'
}

@test "every skill says whether the session may invoke it: eight may, the other nine may not" {
  local dir name want n=0
  for dir in "$ORCA_ROOT"/skills/*/; do
    name="$(basename "$dir")"
    [ -f "$dir/SKILL.md" ] || { echo "$name has no SKILL.md" >&2; return 1; }
    n=$((n + 1))
    [ "$(frontmatter "$name" | grep -c '^disable-model-invocation:')" = 1 ] \
      || { echo "$name: not exactly one disable-model-invocation line" >&2; return 1; }
    want=true
    case " $CALLABLE " in *" $name "*) want=false ;; esac
    [ "$(frontmatter "$name" | sed -n 's/^disable-model-invocation: *//p')" = "$want" ] \
      || { echo "$name: disable-model-invocation is not $want" >&2; return 1; }
    [ "$(frontmatter "$name" | grep -c '^user-invocable: true$')" = 1 ] \
      || { echo "$name: not user-invocable" >&2; return 1; }
  done
  [ "$n" = 17 ]
}

@test "a callable skill's description is a trigger: it starts 'Use when ' and has at most 60 words" {
  local name desc words
  for name in $CALLABLE; do
    [ "$(frontmatter "$name" | grep -c '^description: ')" = 1 ]
    desc="$(description "$name")"
    [[ "$desc" == "Use when "* ]] || { echo "$name: description does not start 'Use when '" >&2; return 1; }
    words="$(printf '%s\n' "$desc" | wc -w | tr -d ' ')"
    [ "$words" -le 60 ] || { echo "$name: description has $words words" >&2; return 1; }
  done
}

@test "the callable skills keep their guards: new confirms before creating, the objective's skills gate on objective current" {
  grep -qF 'Start an objective <slug> for: <idea>?' "$ORCA_ROOT/skills/new/SKILL.md"
  local name
  for name in loop spike interview; do
    grep -qF 'scripts/orca.sh objective current "$PWD"' "$ORCA_ROOT/skills/$name/SKILL.md" \
      || { echo "$name: no objective current gate" >&2; return 1; }
  done
  # each of the six opened to the session says when the session may invoke it
  for name in status council open loop new archive; do
    grep -q '^\*\*When the session invokes this\.\*\*' "$ORCA_ROOT/skills/$name/SKILL.md" \
      || { echo "$name: no invocation guard" >&2; return 1; }
  done
}

@test "no callable skill carries an instruction its guard contradicts" {
  # new: creation is not unconditionally first, and the confirmation names the suffix
  ! grep -qF 'The objective exists before anything is asked' "$ORCA_ROOT/skills/new/SKILL.md" || return 1
  grep -qF 'nothing is created before the user'"'"'s yes' "$ORCA_ROOT/skills/new/SKILL.md"
  grep -q 'Start an objective <slug> for: <idea>?.*-<h4>. suffix' "$ORCA_ROOT/skills/new/SKILL.md"
  # council: shown and convened in the same turn, never held for an approval
  ! grep -qi 'stop and wait\|only on their approval\|approved brief' "$ORCA_ROOT/skills/council/SKILL.md" || return 1
  ! grep -qi 'approve before the council convenes\|convenes only once you approve\|approved brief' \
    "$ORCA_ROOT/README.md" "$ORCA_ROOT/docs/commands.md" || return 1
  grep -qF 'convene in the same turn' "$ORCA_ROOT/skills/council/SKILL.md"
  # open: a session-invoked open asks before anything runs, and does not reopen its own objective
  grep -qF '**Nothing runs without a yes.**' "$ORCA_ROOT/skills/open/SKILL.md"
  grep -qF '**When the session invoked this skill**, every route below that would start the phase loop' "$ORCA_ROOT/skills/open/SKILL.md"
  grep -qF 'skip Step 2: nothing is spawned again' "$ORCA_ROOT/skills/open/SKILL.md"
  # new: the proposed slug leaves room for the suffix the confirmation covers
  grep -qF 'at most 55 characters' "$ORCA_ROOT/skills/new/SKILL.md"
}
