---
description: Let this session's orca objective run unattended — for when the user steps away (overnight, say) and wants it to keep going. From now until the running phases are finished and the final verification is settled, the session never stops to ask: every question the objective's planning gate or phase loop would put to the user, it decides itself and records as a decision; a check or verification it cannot run right now (a locked screen, a missing service, no network) is deferred, not a reason to stop. At the end it lists every decision it made and everything it deferred. Works on the objective this session opened with `/orca:new` or `/orca:open`.
args: <optional extra instructions>
user-invocable: true
disable-model-invocation: true
---

# Orca: auto

The user is stepping away and wants this session's objective to keep moving without them. Until the pass ends, **do not stall**: wherever the objective's instructions (`${CLAUDE_PLUGIN_ROOT}/skills/new/{planning,loop}.md`, the discussion's go) say to ask the user, make the call yourself and keep going. Any `<args>` are the user's extra instructions for this stretch; they win over this file.

## Deciding instead of asking

- **Pick what you would have recommended.** Every ask the loop names — the plan confirmation, the implementer's questions, a disputed finding, a stall, a red check that will not go green, a failed final verification — gets your own ruling. Lean narrow: the option that delivers the objective's idea with the least new work, never one that widens it.
- **Record it as the Rulings say**, the `rounds record` and the decided `decisions.md` entry (through `objective decision-add`), with a `**Why:**` that says it was decided unattended and why. These are the list the user reads at the end.
- **The plan confirmation is recorded after the install.** `plan-accept` refuses a proposal older than `decisions.md` (`SPEC_CHANGED`), so run it first and add the confirmation's decided entry once it succeeds. A `SPEC_CHANGED` it returns is a fresh planning pass, as the gate says, not a stop.
- **Never "decide later"** and never end a turn on a question. A stall you would continue, continue — a `cap` or `grew` stall whose findings are new is progress; a finding that keeps coming back with no progress (`reappeared`, again and again), commit anyway (the report marks it unverified).
- **A closed fork is decided as any ask is.** Where an instruction would put an AskUserQuestion to the user, pick the option you would have recommended and record it the same way.
- **No interview is started unattended.** `/orca:interview` questions the user about the spec, and there is no one to answer: the spec stands as its files have it.
- **A spike runs only when `<args>` ask for it.** Otherwise an assumption that wants testing is listed at the close as a spike worth running, and the pass goes on without it.
- **Open decisions in the discussion**, if any remain, are settled the same way and the plan goes ahead. An answer that would grow the objective beyond its idea is not yours to give: leave it out of this pass (`deferred`) and list it.

## Deferring what cannot run

A check, test, or verification that cannot run right now — not one that runs and fails — is deferred, and the work goes on:

- Tell the implementer, in its requests, that verifications it cannot run are deferred: it records the exact steps to run them as follow-ups and carries on implementing.
- A red check that is red only because it could not run → `rounds record <phase-dir> checks-override "deferred: <why it could not run>"`.
- A red check that predates the objective — the implementer's notes say it is red at the base too — is a baseline entry, recorded unattended as the loop's fix-checks ask describes (`objective baseline <dir> add`, then the checks request to re-answer with `checks.baseline`), with its decided entry's `**Why:**` saying it was decided unattended.
- A reviewer finding that is only "this was not verified" → settle the dispute as a decline with the same reason.
- When the deferred check becomes runnable later in the pass, run it then.

A check that runs and fails is a real failure: it gets fixed through the rounds as usual.

## What still stops the pass

Only what needs the user's own hands: a permission prompt, the worktree move declined, the reviewer unavailable (`/orca:doctor`), history rewritten under the base (`diverged`), a verb's typed failure the instructions say to stop on. Stop there, leave the files saying where it is, and put the cause at the top of the close.

## The close

When the pass ends, close as the loop's Step 9 says, then add:

- **Decisions made** — each one this stretch recorded: its id, the question, what you chose, and why, one line each.
- **Deferred** — each check or verification put off: what it is, why it could not run, and where its steps are (the report's follow-up ids).

This is what the user reads when they come back, so make it complete.

## Starting

Run `bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective current "$PWD"`. `none` → this skill works inside an objective: `/orca:new <idea>` or `/orca:open` first, then `/orca:auto`. Stop.

Otherwise say in one line that the session now runs unattended, then carry the objective on from where it stands — the planning gate if a plan awaits confirmation, the loop if phases are pending or active — exactly as `/orca:open`'s routing would, with the rules above. If the session is not in `bypassPermissions` mode, say so in that line: a permission prompt is the one thing that will still stop it.
