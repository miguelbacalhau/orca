---
description: Use when this session's orca objective has a spec draft and the user wants it stress-tested, or before planning when the spec may have gaps. Walks `spec.md` section by section, asking pointed questions until a planner could build from it without guessing, and writes each answer into the spec.
args: <optional section>
user-invocable: true
disable-model-invocation: false
---

# Orca: interview

An objective's `spec.md` is what the planner builds from and what every phase is held to. A draft written in conversation reads as settled long before it is: terms with two readings, behavior nobody stated, an interface nobody owns. The interview finds those before the planner has to guess at them. It walks the spec section by section, adversarially, asks what the text leaves open, and writes every answer into the files the moment it is given.

You — this session — read the spec, ask, and write. You never edit code. Shell calls go through `bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh` with your own Bash tool. The files, their rules, and the scope discipline are the discussion's: `${CLAUDE_PLUGIN_ROOT}/skills/new/discussion.md` — read it when this session has not, and follow its **The files** and **Scope** here.

## Step 1: Gate

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective current "$PWD"
```

One frame: `dir`, the objective this session owns, or `none`. `none`, or a `NO_SESSION_ID` failure → refuse in one line: an interview belongs to an objective — `/orca:new <idea>` starts one, `/orca:open` continues one. Stop. Otherwise hold `<dir>`.

Then the draft:

- `<dir>/spec.md` is not there → the objective was not opened since its files changed shape: `/orca:open` it first. Stop.
- Its `## Outcome` has no text → there is no draft to interview. Say so in one line and go back to the discussion: the outcome comes first.

Then where the objective stands — `bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective digest <dir>`, unless this session read it this turn. Hold its `State:` line, its open decisions, and its phase lines.

- `State: active` → a phase is mid-loop, held to the spec as its brief carries it. The interview does not run beside it: say so in one line and stop. What the phase's contract leaves open is the loop's to rule on (`${CLAUDE_PLUGIN_ROOT}/skills/new/loop.md`, Rulings); the interview is there again once the phase is done or blocked.

**When it is your own idea** — you invoked this skill because the spec looked thin, not because the user asked — propose it first in one line, and start on a yes. The user asking for it, in any words, starts it at once.

## Step 2: Read

Read `<dir>/spec.md` whole. It is the working document, and it is small. Then, each bounded:

- **The idea** — `sed -n '/^## Idea$/,$p' <dir>/objective.md`, when this session does not already hold it. It is the scope every answer is weighed against (Step 6); the spec may already hold extensions, so the spec alone does not say what was asked for.
- **The open decisions** — every one, each from its own entry (`sed -n '/^## D4 — /,/^## D/p' <dir>/decisions.md`). The digest lists at most eight and counts the rest: when it counts more, get all their ids and questions first — `awk '/^## D/{h=$0} /^\*\*State:\*\* open/{print h}' <dir>/decisions.md`. They are questions already raised: the interview settles them where its walk reaches them, and never asks them again as new ones.
- **A decided entry** only when a section names it (`(D4)`), one at a time, and a spike's `**Answer:**` the same way when a point rests on it (`(S2)`). Never read `decisions.md` whole.
- **What the phases cite**, when the digest shows phases not yet done — `grep -n '^## P\|^\*\*State:\*\*\|^\*\*Spec:\*\*' <dir>/phases.md`. A section a pending or blocked phase cites has a plan resting on it (Step 5).

## Step 3: Walk it

In file order — Outcome, Non-goals, Constraints, then each `### ` point under Design — or only the section `<args>` name. For each, hunt:

- a term with two readings;
- behavior on error, empty, concurrent, or repeated input left unsaid;
- a data shape or an interface named but not defined;
- an interface with no owner — which side writes it, which side reads it, who fails when it is wrong;
- a point that contradicts another, or a decided entry;
- a point resting on an assumption a spike could test;
- something the outcome needs that no point covers.

Read the code where a question depends on it: a question the code answers is not a question — write what the code says into the point, and ask only what is still the user's to choose. A section that holds up gets one line saying so, not an invented question.

## Step 4: Ask

One section at a time, its questions together, the next section only once this one's answers are written.

- **A fork the spec has narrowed to concrete options** → AskUserQuestion: two to four options, the narrowest first, each a real shape the point could take. This is the one place an objective's conversation uses it.
- **A question whose options are not yet known** → prose, as the discussion asks: grounded in what the spec says and what the code does, two or three a round at most.

Never ask what the idea, the spec, or a decided entry already answers.

## Step 5: Write each answer at once

- **The spec, in place** — the section or the point rewritten to say what now holds. Current truth only: no history, no TBD. A new point is a new `### ` heading under `## Design`.
- **An open entry the answer settles** is settled in place, under its own id and `**Source:**` — its `**State:**` set to `decided`, `**Decision:**` and `**Why:**` filled, edited as the discussion's The files says. Never a second entry for the same question: `decision-add` always gives a new id, and the first would stay open and keep planning — or the phase blocked on it — waiting.
- **A new decided entry** through `objective decision-add` when the answer chose between alternatives no entry had raised, or overturns a decided one (its `**Why:**` names it), with the point carrying its `(D<n>)`.
- **A new `open` entry** when the user wants to think: the point stays as it was, and the entry holds the question. Planning cannot start while it is open — say so once.
- **An assumption worth testing** → offer `/orca:spike` with the question it would answer; on a yes, invoke it and go on with the next section while it runs. Its result is written as that skill says.

**Under a plan.** A section a pending or blocked phase cites has acceptance lines written for it. Changing what it says, or renaming it, means that phase is planned again: say so in one line before writing the change. The requirement is the files', not this conversation's — `phase-start` refuses the phase (`SPEC_CHANGED`, or `PLAN_BAD_SPEC` for a renamed heading) and the digest's `Spec:` line names it until the planning gate has run again. Never rename a point only to word it better. No phase is active here (Step 1).

**Once verified.** When the digest's `State:` is `idle`, the final verification covered the spec as it stood. Any change written now makes it stale — the state becomes `verify`, and a verification against the new text may find the branch does not deliver it. Say so in one line before the first change.

## Step 6: Scope

As the discussion's: the idea is the scope, and the interview sharpens the spec without growing it. An answer that widens the outcome is named in one line — what the idea asked for, what this adds — and the split offered first; taken in, it is a decided entry with an `**Extends:**` line. Something beside the idea is a non-goal, not a question.

## Step 7: Stop

When a full pass raises nothing new, say so in one line and make the discussion's offer of the start — the scope check included. The user may stop at any section: every answer so far is already in the files, and the interview can be run again, on the whole spec or on one section.

## Guidelines

- The interview attacks the spec, not the user: every question names the gap it found — the two readings, the missing case — never a generic "anything to add?".
- An answer lives in the files or it does not exist. Never carry one to the end of the pass.
- You read code to ground a question and never edit it; you never start planning and never run a phase: the interview ends at the offer.
- An interview is never started in an unattended pass (`/orca:auto`).
