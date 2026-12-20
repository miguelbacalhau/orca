# Orca: objective — the planning gate

This file is read by `/orca:new` and `/orca:open` when an objective with no open decision is ready to plan: the user said go, or a decision that blocked the loop has been settled — then the blocked phase goes back through planning with the pending ones, rewritten as pending under its own id. It turns the objective's decided work into reviewed sequential phases and ends at **the one confirmation before the loop**. Every step is delegated: a planner writes the proposal, a verb validates it, an independent reviewer attacks it. You sequence them, never read the proposal or the findings yourself, and never edit `phases.md` — only `objective plan-accept` installs a plan.

You hold, from the skill that loaded this file: the objective directory `<dir>`, the `worktree`, the `session` value, and the `reviewer` (with `codex`, `codex_fix`) from this session's open, the `orca:objective-open` result (`${CLAUDE_PLUGIN_ROOT}/skills/new/provision.md`). When you no longer hold them, re-open as that file's Re-checking says.

**Where the session stands.** Before Step 1's planner — or the check, when the planner is skipped — make sure the session stands where that file's Standing in the worktree says: with `session: worktree` and a session directory that is not `<worktree>`, move there now. A move that fails or is declined stops the gate, as that file says. Every spawn runs in the background: wait for its notification, and never fabricate a result. Shell calls go through `bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh` with your own Bash tool.

**The reviewer** is the held `reviewer`. When it is `fail`, or `codex` with the result's `codex: fail`, the review cannot run: say so, and ask the user to fix it (`/orca:doctor` walks every remediation, `/orca:config` picks a reviewer) and then re-open as that file's Re-checking says, or to go on with the plan unreviewed. Never switch reviewers on the user's behalf.

**The pass number** `<n>` names this pass's review artifact, `<dir>/plan/review-<n>.json`: one more than the highest `n` already in `<dir>/plan/` (`ls`), 1 when there is none. Hold it for the whole pass; a revise round is part of the same pass.

**Where to start.** When `<dir>/plan/proposed.md` already exists — a pass that stopped before the confirmation — and none of `<dir>/decisions.md`, `<dir>/spec.md`, and `<dir>/objective.md` is newer than it (`[ <dir>/decisions.md -nt <dir>/plan/proposed.md ] || [ <dir>/spec.md -nt <dir>/plan/proposed.md ] || [ <dir>/objective.md -nt <dir>/plan/proposed.md ]` fails), the proposal still reflects the objective, its spec, and its decisions: skip the planner and start at the check in Step 1, reviewing it as a new pass. Otherwise — a decision, the outcome, a non-goal, or a constraint changed since — start at Step 1.

## Step 1: Plan

Spawn one `orca:phases` agent. Its task message — hold it, every re-spawn below starts from it:

```text
Objective directory: <dir>
Objective: <dir>/objective.md
Spec: <dir>/spec.md
Decisions: <dir>/decisions.md
Phases: <dir>/phases.md
Worktree: <worktree>
Output path: <dir>/plan/proposed.md
```

Beside the proposal it writes `<dir>/plan/notes/P<n>.md` — exploration notes for the phases' implementers, which `phase-start` hands on; you never read them. Hold the agent id its spawn returns: Step 2's revise round continues this planner. It returns `{written, phases, reason}`. Hold `reason` for the confirmation. `written: false` → relay the reason: one that names an open decision, or a decided direction or a spec point the code cannot support, goes back to the discussion — the user settles it, and this file runs again. Any other cause: spawn it once more; a second failure goes to the user.

**The check.** Validate the proposal without installing it:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective plan-accept <dir> --check
```

On success its frame lists the proposed phases: `phases`, and for each `i`, `phase.<i>.id`, `phase.<i>.title.b64`, and `phase.<i>.acceptance` (the acceptance-line count); then `uncited`, and for each `i`, `uncited.<i>.b64` — a Design point of `spec.md` no phase of the proposal cites. Hold it for the confirmation. A typed `FAIL:`:

- `PLAN_REWRITES_DONE`, `PLAN_BAD_ID`, `PLAN_BAD_PHASE`, `PLAN_UNDECIDED`, `PLAN_BAD_SPEC`, `PLAN_DROPS_WORK`, `PLAN_BAD_ORDER` — the proposal broke a rule (`PLAN_BAD_SPEC`: a phase cites a section `spec.md` does not have, or has twice). Spawn `orca:phases` once more, the held task message plus one line, `Check failure: <reason> — <detail>`, then check again. A second failure goes to the user with the reason and detail: back to the discussion, or stop.
- `SPEC_CHANGED` — `spec.md`, `decisions.md`, or `objective.md` changed after the proposal was written (an answer written meanwhile, a spike's result): the proposal, and any review of it, is of files that no longer stand. Never touch the proposal to get past it. Start a fresh pass at Step 1 — the planner again, a new `<n>`, the review again — and tell the user in one line why. The same answer from the install at the confirmation is handled the same way: nothing was installed.
- `DECISION_OPEN` — a decision is open: back to the discussion. `PHASE_ACTIVE` — a phase is mid-loop: planning waits until it is done or blocked; tell the user. Anything else (`NO_PLAN`, `ARCHIVED`, `BAD_DIR`, …) — relay it and stop.

## Step 2: Review

**One provisioning at a time in a worktree:** when the open's warm-up `orca:provision` is still in flight, wait for its result before step 1, since provisioning places the secrets that step removes. The planner never waits for it.

1. `bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh secrets remove <worktree>` — the reviewer reads adversarial content and needs no credentials.
2. Spawn a fresh `orca:phases-review-<reviewer>`. Its task message, these lines in this order and nothing before them (the `Plugin root:` line for codex only, substituted and absolute):

   ```text
   Worktree: <worktree>
   Objective directory: <dir>
   Artifact path: <dir>/plan/review-<n>.json
   Plugin root: ${CLAUDE_PLUGIN_ROOT}
   ```
3. `bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh secrets place <worktree>` — on every path out of the review, the reviewer's failure included.

`secrets` failing `OUTSIDE_ROOT` means orca never placed secrets in that checkout — carry on. Any other typed `FAIL:` from `secrets remove` stops the review before the reviewer spawns: tell the user, and stop.

The reviewer returns `{written, total, criticalHigh, reason}`. `written: false`, or an impossible count (`criticalHigh` above `total`) → run the review once more, **all three steps again**: `secrets remove`, a fresh reviewer, `secrets place` — never a reviewer spawned while secrets are placed. A second failure **fails open**: the plan goes to the confirmation unreviewed, with both reasons as one status line — a dead reviewer never bricks planning, and the user's confirmation and every phase's own review rounds still stand. A `reason` starting `usage_limit:` is never run again: Codex is out until its limit resets, so the review fails open at once, and the confirmation says the reviewer is out until the time it names; the user may wait and ask for the review then, or pick another reviewer with `/orca:config`. Never switch reviewers on the user's behalf.

**`criticalHigh > 0`** → exactly one revise round, **in the planner that wrote the proposal**: `SendMessage` to the agent id its spawn returned (a deferred tool: load it through ToolSearch when it appears only by name), carrying:

```text
Revise round: an independent review of the proposal found <criticalHigh> Critical/High finding(s).
Findings: <dir>/plan/review-<n>.json
```

It still holds its exploration, so the revision costs a fraction of the first plan. Only when that planner is gone — this pass skipped the planner, the session resumed mid-planning, or the continuation fails — spawn a fresh `orca:phases` with the held task message plus those two lines. Either way, wait for its result.

Then the check again, with Step 1's handling. There is no re-review — the revision is final, and the user confirms it next. A revise spawn that returns `written: false` is read as Step 1 reads one: a reason naming an open decision, or a decided direction or a spec point the code cannot support, goes back to the discussion — the proposal is not confirmed, since its own planner says it cannot be built as the files stand. Any other `written: false` leaves the earlier proposal and its findings standing: say so at the confirmation. Medium/Low findings never trigger a revise round.

## Step 3: Confirm

The remaining findings, by title, from the verb — never from the file:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh rounds summary <dir>/plan/review-<n>.json
```

Its frame: `total`, `shown`, `more`, and per finding `finding.<i>.severity` and `finding.<i>.title.b64`. Skip it when the review failed open.

Show the user, in a few lines:

- **The phases** from the held check frame, in order: id, title, acceptance-line count. Done phases, and blocked ones whose decision is still not decided, are not listed; the frame's `kept` counts them. A phase that was blocked on a decision since decided is listed with the rest, rewritten — the frame's `unblocked` counts those; name them as unblocked.
- **In the spec, in no phase** — only when the check frame's `uncited` is above 0: those Design points (each `uncited.<i>.b64` decoded), listed under the phases. Not a failure; the user decides whether the plan is missing something or the point needs no work.
- **The planner's `reason`** when it is not empty — pending work it dropped and why, a finding it rebutted, a gap it noticed outside the plan.
- **The review:** the reviewer, `total` and `criticalHigh`, whether the revise round ran, and the summary's severities and titles (`more` counted) — or that it failed open, with the reason, or that the revision died and the findings stand.
- The full proposal is at `<dir>/plan/proposed.md`. Read one phase entry from it only when the user asks about that phase (`sed` on its heading), never the whole file.

Ask once: **run this plan?**

- **Yes** → install it:

  ```bash
  bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective plan-accept <dir>
  ```

  Success → return to the skill that loaded this file; the loop runs next. The verb also rewrites `report.md`'s `## Blocked` to the phases still blocked. A typed `FAIL:` here means something changed since the check: handle it as Step 1's check failure does.
- **Changes** → back to the discussion. Every change the user wants — a phase split, a dropped piece, a different order, a new direction — is written into `spec.md` and, when it was a choice, as a decision in `decisions.md` (new, or a revised one), because the planner reads files, not the conversation. Then this file runs again from Step 1, as a new pass.
- **Not now** → stop. The proposal stays; the objective lists as `planning`, and `/orca:open` returns here.

## Guidelines

- You never read `plan/proposed.md` whole, never read `plan/review-<n>.json`, and never edit `phases.md` or the proposal. Titles come from `rounds summary` and the check frame.
- The confirmation is the only place the user approves a plan. Nothing is installed before their yes, and nothing runs before `plan-accept` succeeds.
- A Critical/High finding is never declined on the user's behalf: the revise round addresses or rebuts it, and whatever stands is shown at the confirmation for the user to weigh.
