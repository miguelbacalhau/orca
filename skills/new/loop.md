# Orca: objective — the phase loop

This file is read by `/orca:new` and `/orca:open` once a plan is installed, and by `/orca:loop` for the one phase it adds. It runs an objective's pending phases in order, one at a time, on the objective's branch in its one worktree. Each phase gets one implementer, kept alive for that phase: it implements, fixes every review round, and commits. Each review round gets a fresh reviewer. The phase is done when a round has no Critical/High finding and the commit stands. Once every phase is done, a **final verification** checks the finished branch as a whole, and a regression it finds becomes one more phase.

You sequence it; you never edit code, and you never apply the gate yourself. After every implementer turn and every review, **`rounds next` reads the phase directory and prints the one next action** — you execute it. Counts come from its frame and finding titles from `rounds summary`, so you never read a review or response file whole. The one exception is a dispute: the disputed entries of that round's response, and each disputed finding's own entry in the review, read by its title.

You hold, from the skill that loaded this file: the objective directory `<dir>`, the `worktree`, the `session` value, the `reviewer` (with `codex`, `codex_fix`), and `orca_in_scope` from this session's open, the `orca:objective-open` result (`${CLAUDE_PLUGIN_ROOT}/skills/new/provision.md`). When you no longer hold them (the open happened before a compaction, say), re-open as that file's Re-checking says. **One provisioning at a time in a worktree:** when an earlier `orca:provision` spawn — the open's warm-up — is still in flight, wait for its result before Step 2; when none was spawned, or it has landed, go on. Either way the phase start provisions again, cheap on a warm tree and needed, since phases change dependencies. Every spawn runs in the background: wait for its notification, and never fabricate a result. Shell calls go through `bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh` with your own Bash tool. Later turns go to the implementer by `SendMessage` (a deferred tool: load it through ToolSearch when it appears only by name).

**Where the session stands.** Before every `phase-start` (Step 2) and before the final verification (Step 8), make sure the session stands where `${CLAUDE_PLUGIN_ROOT}/skills/new/provision.md`'s Standing in the worktree says: with `session: worktree` and a session directory that is not `<worktree>` — a `/orca:doctor` in between, a manual exit — move there first. A move that fails or is declined stops the pass, as that file says.

**The session's reach** is the held `orca_in_scope`. When it is `no`, say so in one line before the first phase starts, as `${CLAUDE_PLUGIN_ROOT}/skills/new/provision.md` words it — the implementer and the reviewers would otherwise find out by being asked at every write under `.orca/` — then go on. `n/a` and `-` say nothing.

**The reviewer** is the held `reviewer`. When it is `fail`, or `codex` with the result's `codex: fail`, no phase can be reviewed: relay `codex_fix` (`/orca:doctor` walks every remediation; `/orca:config` picks another reviewer) and stop before any phase starts. Never switch reviewers on the user's behalf.

## Step 1: The next phase

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective digest <dir>
```

From its phase lines (`<P>  <state>  <title>`, where a done phase's state carries its commit and a blocked one's reads `blocked on D<n>`), take the `active` phase when there is one — an interrupted phase, resumed below — else the first `pending` one. A `blocked` phase stops the whole pass: while one is blocked no phase starts (`phase-start` refuses a pending phase with `PHASE_BLOCKED`, or `DECISION_OPEN` while a decision is open) — its decision is settled and the plan redone first. No phase to take → the digest's `State:` decides: `verify` → the final verification (Step 8); anything else → the pass is over (Step 9). A blocked phase → the pass is over (Step 9).

When the skill that loaded this file named one phase (`/orca:loop`), take that phase only, then go to Step 8 when the state reads `verify`, and end the pass. A fix phase the verification adds runs in this pass too.

Below, `<P>` is the phase id and `<phase-dir>` is `<dir>/phases/<P>`.

## Step 2: Start the phase

First check where the session stands (above). Then run it yourself — it is fast and quiet, and provisions nothing:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective phase-start <dir> <P>
```

It arrives in the worktree, keeps or records the phase's base, renders `<phase-dir>/brief.md` from the phase, the `spec.md` sections it cites (`## Spec`), and the decisions it realizes, copies the planner's exploration notes for the phase to `<phase-dir>/exploration.md` when there are any, and marks the phase active. From its frame hold `base` — the commit check's base for the whole phase (a resumed phase keeps its original one) — and `exploration`, the notes' path or empty, and take `worktree` and `arrival`.

A typed `FAIL:` → relay its reason and detail in one line and stop the pass. `PHASE_ACTIVE` means another phase is mid-loop; `RESTART_PENDING` names a restarted phase that must run first — take that one instead; `PHASE_BLOCKED` / `DECISION_OPEN` mean the pass is stopped behind a decision — back to the discussion; `PHASE_STATE` / `NO_PHASE` mean the phase is not startable — the files changed under the pass; `PLAN_BAD_SPEC` means the phase cites a section `spec.md` no longer has — the spec changed since the plan: back to the discussion, then a replan; `SPEC_CHANGED` means the sections it cites read differently from when the plan was confirmed — a clarifying ruling in an earlier phase does this too: say which phase, and go to the planning gate (`${CLAUDE_PLUGIN_ROOT}/skills/new/planning.md`), which plans the pending phases again against the spec as it is; the loop resumes on its confirmation. Anything else (`WORKTREE_FAILED`, `WORKTREE_MISMATCH`, …) is the worktree's.

Then provision the worktree: spawn `orca:provision` in the background with the task message of `${CLAUDE_PLUGIN_ROOT}/skills/new/provision.md`, on this frame's `worktree` and `arrival`. **Wait for its result before the implementer spawns** — the implementer needs the tree provisioned, or to know it is not:

- `status: ok` → on.
- `status: setup_failed` / `setup_timeout` / `failed` → relay `cause` in one line with the `log` path when there is one, and offer `/orca:doctor`. Provisioning is advisory: the phase runs, and the implementer's task message carries one more line, `Provisioning failed: <cause>`, so it knows dependencies may be missing.
- `setup: absent` or `drifted` → one line, as the open's result had it, once per session: when this session already said it, a phase's provision result that repeats it adds nothing. The phase runs.

## Step 3: The implementer

One `orca:objective-implement` per phase, **spawned on the first action that needs it** (Step 4) and continued by `SendMessage` until the phase's commit stands. Its task message:

```text
Worktree: <worktree>
Brief: <phase-dir>/brief.md
Rounds directory: <phase-dir>
Notes: <phase-dir>/notes.md
Base: <base>
Baseline: <dir>/baseline
Plugin root: ${CLAUDE_PLUGIN_ROOT}
```

(the plugin root substituted, absolute: the implementer records each response's checked tree through `orca.sh rounds tree`.) The baseline path is given whether or not the file exists yet: it lists the failures already red at the objective's base, which the implementer reports under `checks.baseline` instead of as red.

When phase-start's `exploration` is not empty, the task message carries one more line, `Exploration: <exploration>` — on every implementer spawn of the phase, fresh, resumed, or restarted. An empty one (a phase `/orca:loop` or the final verification added, or one the planner left no notes for) adds nothing. **The notes are the implementer's only**: never pass the path to a reviewer, and never read the file yourself.

Every turn it writes `<phase-dir>/responses/round-<N>.json` and keeps `notes.md` current, and returns `{status, questions, response}`. Never reuse a previous phase's implementer: the phase boundary is the context reset.

**A resumed phase** — Step 1 took an `active` one — gets a fresh implementer with the resume handoff, since the earlier one is gone with its session. Add to the task message: `Resumed: an earlier implementer worked this brief and is gone. Latest round: <N | none>` — `<N>` the highest `responses/round-<N>.json` in `<phase-dir>` (`ls`), `none` when there is none — and the request the first implementer action below calls for. **Every implementer request needs a live implementer.** A fix, checks, or revalidation request, an answer, settled declines, and the commit request (Step 6) all go to this phase's implementer by `SendMessage` — and when none is live (a resumed phase, or one the session lost), you spawn one first with the resume handoff, that request as its first message. So a resumed phase whose first action is `review N` spawns its implementer when the first request after the review comes, and one that resumes straight at `commit N` spawns it with the handoff and the commit request.

**A restarted phase** — one replanned after a block: `objective plan-accept` moved its earlier attempt's rounds under `<phase-dir>/superseded/<k>/`, and Step 1 took it as `pending` — gets a fresh implementer whose task message carries one more line, `Superseded: an earlier attempt at this phase, under a brief since replanned; its notes: <phase-dir>/superseded/<k>/notes.md`, with `<k>` the highest directory there (`ls <phase-dir>/superseded`). The attempt's changes may still be in the worktree; the implementer reconciles them with the new brief.

## Step 4: The rounds

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh rounds next <phase-dir>
```

One frame: `action`, `round` (`N` below), and the round's `gating`, `minor`, `out_of_scope` counts. Act on it, then run `rounds next` again — after every implementer turn, every review, and every recorded ruling:

- **`implement`** → spawn the implementer (Step 3): the brief is its request.
- **`fix N`** → a fix request naming `<phase-dir>/reviews/round-<N>.json`, a re-review to follow. Medium/Low ride along.
- **`fix-minor N`** → a fix request naming `<phase-dir>/reviews/round-<N>.json`, saying **no re-review follows**: fix or decline the Medium/Low findings. Those edits go unreviewed; the report lists them.
- **`fix-checks N`** → a checks request: the checks it reported are red, make them pass. When `rounds next` answers `fix-checks` again right after a checks request, the failure is not going away: name it in one line from `<phase-dir>/notes.md` (its "what is left"), and ask the user (Rulings, below):
  - **Accept it as known red at base, for the whole objective** — offered only when the notes say the failure predates the change: it is red at `<base>` too. Record it in the objective's baseline with the notes' description of it (the check and what in it is red), then send the implementer a checks request: "`B<n>` is accepted; re-answer with `checks.baseline`", `B<n>` the frame's `id`. Every later phase's implementer reads the same file, so it is never asked about again:

    ```bash
    bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective baseline <dir> add "<description from the notes>" "<the user's reason>"
    ```

  - **Carry on, this phase only** → record it, and the engine stops gating on exactly that failure (a different one later is new, and comes back as `fix-checks`). The report marks the deliverable unverified until a final verification passes:

    ```bash
    bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh rounds record <phase-dir> checks-override "<the user's reason>"
    ```

  - **Stop** → the pass stops; the phase stays active, and `/orca:open` asks again.

- **`review N`** → Step 5.
- **`ask-questions N`** → put the implementer's `questions` to the user, and send the answer back. A question you can answer from the conversation without guessing, answer yourself and say so. On a resumed phase you hold no questions: spawn the implementer with the handoff and the request round `N` was answering (the fix request for `reviews/round-<N>.json`, or for `N` = 0 the initial implement); it returns them again.
- **`ask-disputes N`** → the implementer disputes Critical/High findings of review `N`: a user decision for each (Rulings, below). Find the disputed ones in `<phase-dir>/responses/round-<N>.json` (`outcome` `disputed`, with the implementer's reason), and read each one's own entry in `reviews/round-<N>.json` by its title. Put each to the user: severity, title, `file:line`, the reviewer's body, and the implementer's reason.
  - **Decline it** (the user agrees with the implementer) → a settled decline, then tell the implementer which findings are settled:

    ```bash
    bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh rounds record <phase-dir> decline "<title>" "<file>" "<the user's reason, or the implementer's when the user just agreed>"
    ```

    `<file>` exactly as the review has it, empty for a cross-cutting finding.
  - **Fix it** → a fix request for that finding with the user's reasoning, re-review to follow, until it comes back `fixed`.
- **`stalled N`** → the frame's `why` says which rule fired: `reappeared` — a finding an earlier response marked `fixed` is back; `grew` — more Critical/High findings than the round before; `cap` — round 5 or later, where every round with Critical/High findings asks. Tell the user in one line which, with this round's `gating` (against the previous round's, for `grew`) and the titles from `rounds summary <phase-dir>/reviews/round-<N>.json`, and ask (Rulings, below):
  - **Continue** → `rounds record <phase-dir> continue <N> "<reason>"`; the next action follows.
  - **Commit anyway** → straight to Step 6's commit, without asking `rounds next`. The report marks the deliverable unverified.
  - **Stop** → the pass stops; the phase stays active, and `/orca:open` asks again.
- **`infeasible N`** → the implementer judged the phase unbuildable as briefed. Tell the user why, from `<phase-dir>/notes.md`. The phase needs a different direction, which is a decision: write it `open` (`**Source:** <P> (infeasible)`), block the phase on it (Rulings, "decide later"), and the pass stops.
- **`drifted N`** → the work tree changed since round `N`'s last file was written — an edit while the session was stopped, a hand edit, provisioning that left tracked files behind — so the checks and reviews on file are of a tree that is no longer there. It is also the answer when the phase's brief changed under a review not yet answered (a spec section rendered again): then the review on file judged another contract, and the request below adds that `<phase-dir>/brief.md` changed and is to be read again. The engine set round `N`'s stale response aside. Tell the user in one line, then send the implementer a **revalidation request** for round `N`: the tree changed outside the loop; re-answer round `N` over the tree as it is now — the targeted checks, and, for `N` ≥ 1, the dispositions of `reviews/round-<N>.json` again. On a resumed phase, spawn the implementer with the handoff and this request. Then `rounds next`: a review always follows before anything commits.
- **`commit N`** → Step 6.

A typed `FAIL:` from `rounds next` — `BAD_JSON` or `BAD_ROUNDS` naming a response file → send the implementer back once with the detail, to rewrite that file. A second failure, or one naming a review file, `BAD_DIR`, or anything else → relay the detail and stop the pass.

### Rulings

Every ruling the user makes on the spot — an answer to the implementer's questions, a dispute settled either way, a red check accepted, a stall's continue or commit anyway — is a decision, **recorded twice**: once by `rounds record` or `objective baseline add` where the action above names one (so the engine advances), and once as a decided entry in `<dir>/decisions.md` (so the objective remembers why). Two kinds of ruling, told apart before anything is written:

- **A ruling that clarifies** — it settles a reading the brief left open, without changing a `## Spec` section the brief carries, a decision it lists, or one of its acceptance lines. It stays in the phase. When it adds to what `<dir>/spec.md` says (a new line under a section, a new point), write that there too, in place — the one section, read with `sed` on its heading, never the whole file, and never a renamed heading: the phase cites it by that heading. Then, while the phase is active, run `objective phase-start <dir> <P>` again before anything else — on an active phase it only renders the brief again (`started=no`, the base kept) — and tell the implementer, in the message that carries the ruling, that `<phase-dir>/brief.md` changed and to read it again. `rounds next` then asks for a fresh review before any commit: a review counts only for the brief it was asked against.
- **A ruling that changes the contract** — it changes a Design point the phase cites, overturns a decision the phase lists, or changes what an acceptance line asks. The brief cannot carry that: it is rendered from the phase's own block, which would still state the old contract beside the new one. So it is never applied in place, and `spec.md` is not edited here. Record it as an `open` entry naming the change (`**Source:** <P> (contract change)`), block the phase on it (as **Decide later**, below), and the pass stops: the discussion settles it — an entry that overturns the old one, and the spec edit — and planning rewrites the phase under its id.

**With no phase active** — a ruling on the final verification (Step 8) — there is no brief to render and no implementer to tell: never run `phase-start` on a done phase. A spec corrected there to match what the branch does is the ruling itself: write the section and the decision, then run the verification again (Step 8), which reads the spec as it now is. A correction that needs code is not a ruling: it goes through Step 8's **Discuss**.

Append it with `objective decision-add`, one plain command with the entry on stdin in a quoted heredoc (or in a file you Write, named instead of `-`). The entry's heading carries no id: the verb assigns the next `D<n>` and returns it as the frame's `id`. Never chain it with another command, and never read the whole file:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective decision-add <dir> - <<'EOF'
## — <the question, one line>
**State:** decided
**Source:** <P> (implementer question) | <P> round <N> (disputed finding) | <P> round <N> (red checks) | <P> round <N> (stall)
**Options:** <A> · <B>
**Decision:** <the user's choice>
**Why:** <the user's reason>
EOF
```

A ruling that takes on work the objective's idea does not ask for carries an `**Extends:** <what it adds>` line after `**Why:**`, as the discussion's entries do. That covers a disputed finding fixed for something outside the phase's brief, or an implementer question answered with more work. When you present such a finding or question, say in one line that fixing it reaches beyond the idea.

**Decide later** — offered at every one of these asks, for a user who does not want to settle it now — is the same entry with `**State:** open` and no `**Decision:**` line, added the same way, then, with `D<n>` the `id` it returned:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective phase-block <dir> <P> D<n>
```

**The pass stops** — every later phase waits too, since a later decision can change their scope. Tell the user the phase is blocked on `D<n>`; it can be settled now — follow `${CLAUDE_PLUGIN_ROOT}/skills/new/discussion.md`, then `${CLAUDE_PLUGIN_ROOT}/skills/new/planning.md`, as `/orca:open` would — or later through `/orca:open`. Once it is decided, the pending and blocked phases are replanned and confirmed before the loop runs again.

## Step 5: Review round N

1. `bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh secrets remove <worktree>` — the reviewer reads adversarial content and needs no credentials.
2. Spawn a fresh `orca:objective-review-<reviewer>`. Its task message, these lines in this order and nothing before them:

   ```text
   Worktree: <worktree>
   Brief: <phase-dir>/brief.md
   Artifact path: <phase-dir>/reviews/round-<N>.json
   Declines: <phase-dir>/declines.md
   Rounds directory: <phase-dir>
   Base: <base>
   Plugin root: ${CLAUDE_PLUGIN_ROOT}
   ```

   The declines path is given whether or not the file exists yet; the review covers everything since the base, committed or not; the `Plugin root:` line is for codex only, substituted and absolute. Never the exploration path: the reviewer judges the change against the brief alone.
3. `bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh secrets place <worktree>` — on every path out of the round, the reviewer's failure included.

`secrets` failing `OUTSIDE_ROOT` means orca never placed secrets in that checkout — carry on. Any other typed `FAIL:` from `secrets remove` stops the round before the reviewer spawns: tell the user, and stop the pass.

The reviewer returns `{written, total, criticalHigh, reason}`. `written: true` → record which reviewer wrote round `N`, for the report's Review line: `bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh rounds record <phase-dir> reviewer <N> <reviewer>`. `written: false` → run the round once more, **all three steps again** — `secrets remove`, a fresh reviewer, `secrets place`, never a reviewer spawned while secrets are placed; a second failure → relay both reasons and ask the user: retry the round (the same three steps), or stop. A `reason` starting `usage_limit:` is never run again at once: tell the user the reviewer is out until the time it names, and ask — retry the round once the limit resets, or stop (`/orca:config` picks another reviewer; never switch on the user's behalf). Then `rounds next`.

## Step 6: Commit

Take a snapshot of exactly what the commit should hold — the tree `git add -A` would commit now, after the last checks and review — then send the commit request — to the live implementer, or to one spawned with the resume handoff and the commit request when none is (Step 3) — then judge the result against it. **The commit request names its round `N`**: the `N` of `commit N`, or of `stalled N` for a commit anyway. The implementer answers it in `responses/round-<N>.json` — creating it when the commit follows a clean review it never answered — so whatever the commit turn reports, a failed hook included, is round `N`'s, and the next review is `N+1`:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh loop snapshot <worktree> <phase-dir>
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh loop check <worktree> <base> <tree>
```

`<tree>` is the snapshot's `tree`. Run `loop snapshot` before **every** commit request — the first, each commit-only retry (`needs_commit` without a hook failure, `incomplete`, `violation_reset`), and a commit resumed in a new session: it records the tree in `<phase-dir>/snapshot` against the latest review round and returns that same tree (`kept=yes`) until a new review round exists, so a hook's change during a failed attempt is never blessed. It is retaken (`kept=no`) only after checks and a review round have run again (a failed hook's fix pass, a `content_reset`).

The implementer runs the repository's **full** checks at the start of the commit turn, before it commits. During the rounds it ran only the checks that cover the change. A red full run leaves the commit unmade, the same as a failed commit hook: `checks.pass: false` in round `N`'s response, with the commands and the failure.

The commit request asks for the body to carry one `- chose <the decision> over <the other options>: <why>` line per decision the brief lists — the trunk's decision log is rendered from them.

**A red commit turn first.** Unless `check` says `accepted` or `diverged`, run `rounds next` before anything else. `fix-checks N` means the commit turn reported red checks — the full run or a commit hook failed — whatever `check` said: `needs_commit`, or `incomplete` when the branch already holds commits past the base (a salvaged `wip:` commit) and the hook left changes staged. That is never a commit problem: send the checks request (naming the full run or the hook as what failed), then record that the fix needs a review — `bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh rounds record <phase-dir> rereview <N>` — so `rounds next` answers `review N+1` (Step 5) instead of counting an edit no review has seen as reviewed; then follow `rounds next` to a fresh snapshot and the commit request again. Never resend the commit request over a red commit turn.

Otherwise, act on `check`'s `action`:

- `accepted` → the commit stands: `head` is its hash, `message.b64` its message. On to Step 7, in a command of its own: never chain `phase-done` after `loop check`.
- `needs_commit` → no commit happened and `rounds next` still says `commit N`: the commit turn's checks are green, or red only on a failure the user accepted. Under a checks override, a hook or full run failing on the very failure the user accepted still blocks every commit: ask the user. Otherwise send the request back, naming that no commit happened.
- `incomplete` → the commit left files behind; send it back to commit them too.
- `violation_reset` → the message carried attribution and the commit was undone, changes left staged; send the request back with the warning that the message must not mention Claude, AI, agents, orca, or carry an attribution trailer.
- `content_reset` → the commit held changes made after the snapshot — a commit hook that rewrote code, or an edit during the commit turn — so nothing checked or reviewed them. The commit was undone with everything left staged. Tell the user what changed (`git -C <worktree> diff --cached --stat <tree>` is enough), send the implementer a checks request saying why — the commit was undone, and the staged changes need the checks run over them — then `rounds record <phase-dir> rereview <N>`, and follow `rounds next` (`review N+1`, Step 5) from there to a fresh snapshot and commit. A hook that only reformats converges on the next commit, since its output is now in the snapshot.
- `diverged` → the history under the base was rewritten. Stop the pass and show the user `git -C <worktree> log <base>`; never repair it yourself.

A second failure of any kind → ask the user how to proceed. Never commit, amend, or reset yourself.

## Step 7: Phase done

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective phase-done <dir> <P> <head>
```

Run it on its own, with `<head>` from an `accepted` `check` you have read — never chained after the commit check in one Bash command: a commit that did not stand would be recorded as the phase's. It refuses (`BAD_COMMIT`) a sha equal to the phase's base or not descending from it. It renders the phase's report entry and follow-ups into `<dir>/report.md` from the phase's files. Relay its frame in a line or two: the entry's heading (`headline.b64`, decoded), the follow-ups it added (`followups_added`), and — when `deliverable_state` reads `unverified` — that the deliverable is now unverified (a checks override, until a final verification passes; or a stall's commit anyway, for good). A typed `FAIL:` → relay it and stop the pass; the commit stands, and the phase stays active for `/orca:open` to finish.

The phase's implementer is done. Back to Step 1 for the next phase.

## Step 8: The final verification

Every phase is done, and the digest's `State:` reads `verify`: no final verification covers the last phase. Each phase ran the full checks before its commit, but nothing has re-checked an earlier phase's acceptance since later phases built on it, or asked whether the phases together deliver the outcome. `<P>` below is the last phase in the digest.

Check where the session stands (above). Wait for an `orca:provision` still in flight (`/orca:open`'s warm-up), then spawn `orca:objective-verify`. Secrets stay placed, since it runs the checks as the implementer does:

```text
Worktree: <worktree>
Objective directory: <dir>
Last phase: <P>
Result: <dir>/verify/after-<P>.md
Fix phase: <dir>/verify/fix-after-<P>.md
Baseline: <dir>/baseline
```

It returns `{status, regressions, gaps, accepted, summary, result, fix_phase}`. Relay `summary` in a line, with the `result` path. Then, by `status`:

- **`pass`** → record it, then Step 9:

  ```bash
  bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective verify-done <dir> pass
  ```

  When its frame's `restored` reads `yes`, say the deliverable is verified again: only red checks or a failed verification had made it unverified, and this pass re-checked them.

- **`fail` with `regressions` above 0, the first time** — `<P>` is not itself a verification's fix phase: its `**Source:**` line (`sed -n '/^## <P> — /,/^## /p' <dir>/phases.md | grep -m1 '^\*\*Source:\*\*'`) does not read `verify`. Add the fix phase without asking. It restores what the confirmed plan already promised, and it runs through its own implementer and review rounds:

  ```bash
  bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective phase-add <dir> <fix_phase>
  ```

  Name the regressions and the `phase` id from its frame, then back to Step 1. The phase runs in this pass, and this step runs again after it. Gaps wait for that re-verification. A typed `FAIL:` from `phase-add` → relay it, and Step 9.
- **`fail` otherwise** — a fix phase already ran and the re-verification still fails, or there are only gaps — ask the user. Record the ruling as a decision (Rulings, with `**Source:** final verification after <P>`):
  - **Fix it** (regressions) → add the fix phase as above, and back to Step 1.
  - **The spec is wrong, the code is right** (a `spec:` or `conflict:` gap) → the user corrects the spec: write the section in place and the decision (Rulings), then run this step again from its start — nothing else changes.
  - **Discuss** → a gap, or a regression that needs a different direction, becomes a decision: follow `${CLAUDE_PLUGIN_ROOT}/skills/new/discussion.md`, then `${CLAUDE_PLUGIN_ROOT}/skills/new/planning.md`, as `/orca:open` would. The plan's new phases run, and the verification follows them.
  - **Accept** → with regressions, `objective verify-done <dir> fail "<summary>"`: the deliverable becomes unverified, until a later final verification passes. With gaps only, the user judges the outcome delivered: `objective verify-done <dir> pass`.
  - **Stop** → nothing recorded. The state stays `verify`, and `/orca:open` runs the verification again.
- **`dirty`** → the worktree holds uncommitted changes (`summary` names them), and the verification checks only the committed tip. Tell the user, and Step 9. The state stays `verify`.
- **`error`**, or no JSON → spawn it once more. A second failure → relay both causes and ask: retry, accept it failed (`objective verify-done <dir> fail "<the cause>"`), or stop.

A typed `FAIL:` from `verify-done` → relay it, and Step 9.

## Step 9: The end of the pass

The pass ends when no phase is left to take and the verification is settled, a phase blocks, or the user stops it; every stop leaves the files saying exactly where it is. Close with: the phases done this pass, each with its heading and commit; the final verification's result, when it ran; the follow-ups added, by count; any deliverable-state downgrade and why; and what comes next — the blocking decision, the active phase `/orca:open` resumes, or, when every phase is done, `/orca:review`, `/orca:pr`, `/orca:archive`, or more work through `/orca:open`.

## Guidelines

- You never edit code, never read a review or response file beyond what a dispute needs, and never edit `phases.md`, `report.md`, `baseline`, `declines.md`, `overrides`, or `trees` — the verbs own them. This loop writes `decisions.md`, entry by entry, through `objective decision-add`, and `spec.md` only where a clarifying ruling adds to it or a final-verification ruling corrects it (Rulings) — nothing else.
- Never decline a Critical/High finding on the user's behalf. Disputes, stalls, and the implementer's questions are the user's decisions; everything else the engine settles.
- Out-of-scope findings never reach the implementer as work: they become the phase's follow-ups, rendered by `phase-done`.
- The final verification never edits code and never plans new work. A regression becomes a fix phase; a gap goes to the user.
