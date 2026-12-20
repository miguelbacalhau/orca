---
description: Use when a question in this session's orca objective needs evidence rather than opinion — whether an approach works, how a library behaves, how hard something is. Runs a timeboxed throwaway experiment in a scratch worktree and keeps only the findings; no code is kept.
args: <question>
user-invocable: true
disable-model-invocation: false
---

# Orca: spike

Some questions in an objective are not settled by discussing them: whether an approach works at all, how a library really behaves, how hard a change is. A spike answers one by trying it — a question and a timebox, worked by one `orca:spike` agent in a scratch worktree that is thrown away afterwards. What stays is `<dir>/spikes/S<n>.md`: a verdict, a one-line answer, and what was tried and learned. No code is kept, nothing is committed, and the objective's branch and worktree are never touched.

You — this session — write the question, start the spike, and take its result into the objective's files. You never edit code. Shell calls go through `bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh` with your own Bash tool.

## Step 1: Gate

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective current "$PWD"
```

One frame: `dir`, the objective this session owns, or `none`. `none`, or a `NO_SESSION_ID` failure → refuse in one line: a spike belongs to an objective — `/orca:new <idea>` starts one, `/orca:open` continues one. Stop. Otherwise hold `<dir>`.

## Step 2: When to run

- **The user asked for it**, in any words — typed the command, or said to try it, test it, find out: run it at once.
- **It is your own idea** — you invoked this skill because the conversation reached a question worth an experiment: propose it first, in one line — the question and the timebox — and run it on a yes.

Never spike what reading the code answers: read it. Never spike a question of taste or priority: that is the user's to decide, or a council's to weigh in on.

## Step 3: The question

Write, from the conversation and `<args>`, **one answerable question** and what would count as a yes — two to five lines, specific enough that someone with no context could go and find out: the approach or library by name, the behavior in doubt, the condition that matters. Two questions are two spikes.

The timebox is what the user named, in minutes, from 1 to 120; else 15.

## Step 4: Start it

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective spike-start <dir> <minutes> - <<'EOF'
<the question>
EOF
```

One plain command, the question on stdin in a quoted heredoc. Its frame: `id` (`S<n>`), `spike`, `draft`, `worktree`, `commit`, `minutes`. A typed `FAIL:` → relay its reason and detail in one line and stop: `ARCHIVED` (restore the objective first), `WORKTREE_FAILED` (the scratch worktree could not be added), `CLAIM_BUSY` (another verb holds the objective for a moment — once more, then stop), anything else as it reads.

Then spawn one `orca:spike` agent **in the background**, its task message exactly:

```text
Worktree: <worktree>
Spike: <spike>
Findings: <draft>
Timebox: <minutes>m
Objective directory: <dir>
Plugin root: ${CLAUDE_PLUGIN_ROOT}
```

(the plugin root substituted, absolute). Hold the spike's `id` against the agent it started. Several spikes may run at once: start each with its own `spike-start`, then spawn their agents in one message.

Every spike that started has an agent or is ended — never left running with nobody working it. When a later `spike-start` fails, still spawn the agents of the ones that started. When a spawn fails, or you stop before spawning, end that spike at once with `spike-end <dir> <S> --abandon` (Step 6) and say so in one line with the cause.

When this session's open returned `orca_in_scope: no` and the session is not in `bypassPermissions`, say once, in one line, that the spike's writes under `<repo-root>/.orca/` will be asked about.

Say in one line that it is running — the id, the question, the timebox.

## Step 5: The conversation goes on

A spike does not hold the turn. Go on with whatever the conversation was doing — the discussion, another question, another spike. The timebox is the agent's budget, not a deadline you enforce: when the user wants it stopped, stop the agent and end the spike with `--abandon` (Step 6).

## Step 6: Its result

When the agent returns — `{status, verdict, answer, findings}` — close the spike:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective spike-end <dir> <S>
```

It folds the findings into `<dir>/spikes/<S>.md`, removes the draft, and removes the scratch worktree. Its frame: `ended`, `state`, `verdict`, `removed`, `spike`.

- `NO_FINDINGS` or `BAD_FINDINGS`, a `status: error`, or an agent that died or was stopped → the spike produced nothing usable:

  ```bash
  bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective spike-end <dir> <S> --abandon
  ```

  Say so in one line, with the cause. Whatever the agent did write is kept in the file.
- `ended=no` → the spike was already closed — by an archive, or by an earlier end; a draft that came in after it closed is removed, not folded in. Its `state` and `verdict` are the file's, not the agent's: for `state=abandoned`, say in one line that the spike was abandoned before its result came in, and stop here — the agent's answer is evidence for nothing, and Step 7 does not run. For `state=done`, relay the file's verdict and go on.
- `removed=no` (a `REMOVE_FAILED:` line names the path) → say in one line that the scratch worktree is still there, with its path; nothing else depends on it.
- `NO_SPIKE` or anything else → relay it.

Relay the result in two lines — the verdict and the answer, then the file's path. Read the file's `## Learned` section (`sed -n '/^## Learned$/,/^## /p' <spike>`) only when the conversation needs the detail; never read the whole file by default, and never paste it.

## Step 7: What it settles

This step runs only for a spike that ended `done`, and only while this session still owns the objective the spike was started for: check `objective current` again when the result arrives after other work, and when it no longer names that directory — released, archived, or another objective claimed — relay the result and the file's path and write nothing.

A spike is evidence for something. Write what it settles at once, as the discussion writes any answer (`${CLAUDE_PLUGIN_ROOT}/skills/new/discussion.md`):

- **The decision it informs** gets an `**Evidence:** S<n>` line: on a new entry added through `objective decision-add` when the spike settled the question, or added after `**Why:**` to the entry it settles, edited in place. A spike that left the question open changes no decision's state — say what is still unknown.
- **The spec's `## Design`** is updated when the result fixes a design point, with `(S<n>)` where the point rests on it.
- `inconclusive` settles nothing: say so, and offer a narrower spike, a longer timebox, or the user's call.

## Guidelines

- You never edit code, and never read or write the scratch worktree: it is the agent's, and it is gone once the spike ends.
- A spike's code is never copied into a phase. When a phase needs what the spike tried, the phase builds it again, under review — the findings say how.
- A spike never commits and never touches `feature/<slug>` or the objective's worktree. It starts from the branch as committed: uncommitted work in the objective's worktree is not in it.
- A spike runs while decisions are open and while a phase is active or blocked: it changes nothing a phase reads until you write its result into the files.
- An abandoned objective's running spikes are abandoned with it: `/orca:archive` sweeps their scratch worktrees.
