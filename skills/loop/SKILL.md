---
description: Use when the user asks for a small, clearly stated change inside the orca objective this session has open. Adds it as one phase and runs it now: implemented, independently reviewed, committed. Refuses outside an owned objective, while a phase is active or blocked, or while a decision is open.
args: <optional instructions>
user-invocable: true
disable-model-invocation: false
---

# Orca: loop

A small change inside an objective still deserves an independent review. This skill is the shortest path that keeps one: it writes the change as one phase of this session's objective and runs it through the objective's phase loop — an implementer builds it in the objective's worktree, a fresh reviewer attacks it each round, and the round engine decides what happens next until a round comes back with no Critical/High and the commit stands.

You — this session — write the phase entry and sequence the loop; you never edit code. Shell calls go through `bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh` with your own Bash tool — the work loop's verb hook plays no part, so the loop needs no bypass mode.

**What it does.** No planner, no plan review, no confirmation: the instructions become a short phase entry written from the conversation, and work that cannot be stated in a few lines without asking goes to the objective's discussion instead. The phase runs through the objective's phase loop in its worktree — one `orca:objective-implement` agent implements, fixes every round, and commits; each round's review runs in a fresh reviewer agent (Codex by default, Claude as fallback); the round engine decides every next step until a round reports no Critical/High finding. Once every phase of the objective is done, a final verification of the whole branch follows, and a regression it finds becomes one more phase; while other phases are still pending it waits for them. Disputed Critical/High findings, stalls, and the implementer's questions go to the user and are recorded as decisions. The commit is attribution-checked, and the phase's entry and follow-ups land in the objective's report.

**When the session invokes this.** Only for a change the user asked for in this conversation — never for one the session thought of, and never to carry out a plan's phases (the phase loop runs those). Step 1's gate applies as always. Before adding the phase, name it in one line — its title and what it will change — so the user sees what is about to run; that line is not a question, and the phase is added in the same turn.

## Step 1: Gate

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective current "$PWD"
```

One frame: `dir`, the objective this session owns, or `none`.

- `none` → refuse in one line: `/orca:loop` works inside an objective — `/orca:new <idea>` or `/orca:open`. Stop. (`NO_SESSION_ID` reads the same way: this session cannot own one.)
- Otherwise, read this objective's line from `bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective list "$PWD"` (the one whose dir is `<dir>`):
  - state `active` → a phase is mid-loop: refuse — finish it first; `/orca:open` continues it. Stop.
  - `open:` above 0 → a decision is open: refuse — settle it first, in the objective's discussion (`/orca:open`). Stop.
  - `blocked:` above 0 → a phase waits on a decision, and no phase runs until it is settled and the plan redone: refuse — `/orca:open` takes it to the discussion. Stop.

Hold `<dir>`. The worktree, the reviewer, and the open's `session` value come from this session's open (the `orca:objective-open` result); `${CLAUDE_PLUGIN_ROOT}/skills/new/loop.md` says what to do when you no longer hold them, and checks where the session stands before the phase starts.

## Step 2: The phase

Write the phase entry from the conversation and `<args>` into a scratch file outside the objective (`mktemp "${TMPDIR:-/tmp}/orca-phase.XXXXXX"`). Head it `## P1`: `phase-add` gives it the next free id and names that id in its frame.

```markdown
## P1 — <title, one line>
**State:** pending
**Source:** loop
**Decisions:** <the decided D-ids it touches, usually none>
**Spec:** <the spec sections it realizes, usually none>
**Goal:** <one paragraph: what the change is for, and where it belongs>
**Acceptance:**
- <one to three lines, each a behavior the change must have, checkable from the worktree>
```

It is the reviewer's yardstick and the implementer's test contract, so it says what the user asked for, not how to build it. `**Spec:**` is usually `none`; a change that realizes a point the spec already has cites it. A change that brings a design point of its own — a new flag, a new file format — adds it to `<dir>/spec.md` as one new `### <title>` under `## Design` (append it; never read or rewrite the rest), and cites it: `**Spec:** Design › <title>`. **A change that would alter an existing Design point, or contradict a decided entry, is not loop work**: that is an overturn, which needs its own decision — say so, and offer the objective's discussion, where it becomes a new entry naming the one it overturns, with the spec updated there. Stop either way. It is not confirmed with the user — writing it is your judgment, and the user sees it in the closing summary. **When you cannot write it without asking** — the intent is unclear, the acceptance lines would be guesses, the change has many parts or open design questions — this is not loop work: say so, and offer to take it into the objective's discussion (`${CLAUDE_PLUGIN_ROOT}/skills/new/discussion.md`), which plans it properly. Stop either way.

Then add it:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective phase-add <dir> <block-file>
```

One frame: `phase` (the id it was given — the one the loop runs), `acceptance`. A typed `FAIL:` installs nothing:

- `PHASE_ACTIVE` / `DECISION_OPEN` / `PHASE_BLOCKED` → the objective changed since the gate: refuse as Step 1 does.
- `RESTART_PENDING` → a phase restarted after a block waits to run from its earlier base, and nothing may commit before it: refuse — `/orca:open` runs it first.
- `PLAN_BAD_ID` / `PLAN_BAD_PHASE` → the block broke the format (one `## P<n> — <title>` block, pending, `**Source:** loop`, a Goal, an acceptance line): fix it, and add once more.
- `PLAN_UNDECIDED` → it cites a decision that is not decided: drop the reference, or settle the decision first in the discussion.
- `PLAN_BAD_SPEC` → its `**Spec:**` line cites a section that does not resolve; the detail says which way. *`spec.md` does not have it*: correct the heading path to the spec's own `## ` and `### ` titles (those outside fenced code blocks), and add once more. *`spec.md` has it `<n>` times*: two sections share a title, which only the discussion can settle — refuse, and offer it. Drop a citation only when it was a mistake; a phase that brings its own Design point (above) never goes in without citing it.
- Anything else (`ARCHIVED`, `BAD_DIR`, `NO_FILE`, …) → relay the detail and stop.

A second failure of the same kind goes to the user.

**Whenever the phase is not added** — a refusal, a failure that stops, a second failure — and Step 2 appended a Design point for it, remove that point from `<dir>/spec.md` again before stopping: the spec states only what the objective's phases carry.

## Step 3: Run it

Read `${CLAUDE_PLUGIN_ROOT}/skills/new/loop.md` and follow it **for this one phase** — the `phase` the frame named — with `<dir>` and the held worktree and reviewer. Then, when every phase of the objective is done again (no other phase is still pending), follow its final verification (Step 8), as that file says: the branch has moved. With phases still pending there is no verification yet — it runs once they are done. A fix phase the verification adds runs in this pass too. Its report entry and follow-ups are ordinary phase output, and its close is this skill's close; add the phase entry the loop worked to.

## Guidelines

- `/orca:loop` never runs outside this session's objective: no target checkout, no worktree or branch of its own, no run's integration worktree. A small fix on a run's deliverable is done by hand in the session, or through `/orca:review`'s address flow.
- You never edit code. This skill writes the scratch block file, which `phase-add` installs, and — only when the change brings a design point of its own (Step 2) — that one new point under `<dir>/spec.md`'s `## Design`, removed again when the phase is not added; it never changes an existing point. The loop's rulings write `decisions.md`, and `spec.md` as that file's Rulings say.
- A change that outgrows its phase mid-loop — the implementer keeps asking design questions, findings keep landing outside the goal — is discussion work. Say so, and let the user decide whether to stop: the phase stays where the files say, and `/orca:open` continues it.
