# Orca: objective — the discussion

This file is read by `/orca:new` once its research returns, by `/orca:open` when an objective's state routes to the discussion, and again whenever the conversation comes back to an objective's intent — after a spike, a council, an interview, a small change, a phase the loop blocked. The discussion is where the session stands while an objective's intent is unsettled: unhurried, adversarial about scope, free to span as many rounds and sessions as the idea needs, and returned to at any time. It is not a mode. While it runs the session may read code, walk the user through it, and take any action listed under Actions below; none of them ends it. The files are the only memory: what the conversation settles is in them, and nothing a later turn needs lives only in the conversation. Its product is three files in the objective directory `<dir>`: `objective.md` — the title over the idea — `spec.md` — the outcome, the non-goals, the constraints, the design — and `decisions.md` — one entry per question the discussion raises, written the moment it is settled, and written `open` while it is not. There is no single document at the end: each answer lands as it is given, so a discussion that stops mid-way leaves the files saying exactly where it stopped.

The files hold intent and design at decision grade. A design point belongs in `spec.md`'s `## Design` when it was discussed or spiked, or when changing it later would change user-visible behavior or need discussing again: the approach, data shapes, interfaces that cross components (CLI flags, file formats, hook contracts), error and edge-case behavior, where the change lives. The planner (`orca:phases`) keeps the rest — file lists, ordering, phase cuts, internal helpers, and any sub-design the spec is silent on — and still explores the code itself; it builds within the spec and never overrides it. An empty `## Design` is fine: then the design is the planner's. Good questions come from friction between the idea and the code as it is, so `/orca:new` researches first and asks from that picture.

## The files

**`objective.md`.** Its header lines — `**Base:**`, `**Base commit:**`, `**Branch:**`, `**Worktree:**` — belong to the verbs: never edit them. Write only:

- `# <title>` — the first line starts as the slug; replace it with a short human title once the idea has one.

`## Idea` is the user's idea verbatim, written by `objective new` when the objective is created; leave it as it is.

**`spec.md`.** `# Spec`, then fixed `## ` headings in a fixed order; write under them:

- `## Outcome` — what exists when this is done that does not exist now. **The first line is a one-sentence outcome** (it is the line of `spec.md` that `/orca:open`'s digest shows); one or two paragraphs may follow.
- `## Non-goals` — bullets of explicitly excluded scope, each with its why where one was discussed.
- `## Constraints` — bullets: code it must integrate with, compatibility or performance expectations, bounds on scope — each with its why.
- `## Design` — the design points, one `### <point title>` each, the point under it at decision grade, with `(D4)` or `(S2)` where a decision or a spike settled it.

The four `## ` headings are fixed, in that order; design points are `### ` headings under `## Design` and nowhere else. A point's title is its id — the phases cite it as `Design › <title>` — so it is short, unique in the file, and without `;`, ` › `, or ` > `. Renaming a point a pending phase cites means a replan. The spec is current truth only: no history, no "previously", no TBD — a point not yet settled is an `open` decision, not a spec line, and the why is in `decisions.md`. Fenced code blocks (a data shape, a CLI example) are fine; a heading inside a fence is not a heading.

Rewrite a section in place whenever the discussion changes it; the file is small.

**`decisions.md`.** One entry per question, appended under `# Decisions`:

```markdown
## D3 — <the question, one line>
**State:** open | decided | deferred
**Source:** discussion
**Options:** <A> · <B>
**Decision:** <the chosen option>
**Why:** <the reason>
**Evidence:** S2, S3
**Extends:** <what this adds beyond the idea, one line>
```

- **Ids** continue the sequence — `objective decision-add` gives each new entry one past the highest `## D<n>` in the file — and are never reused or renumbered.
- **State.** `open` — raised, not settled; planning cannot start while one remains. `decided` — settled; `**Decision:**` and `**Why:**` are filled. `deferred` — the user chose to leave it out of this pass: `**Why:**` says why, and the planner plans nothing that depends on it. A decision a blocked phase waits on is never deferred: while a phase is blocked no phase runs, so deferring it stops the objective. Settle it — dropping or undoing that phase's work is a decision too. `**Decision:**` is written only on a decided entry.
- **Source** is `discussion` for anything raised here. A decision that takes up a follow-up from the report cites it instead — `**Source:** F4` — and that is what marks the follow-up taken; never edit the report's list.
- **Options** are the real shapes the question had, on one line, separated by ` · `.
- **Evidence** is optional, after `**Why:**`: the spikes (`<dir>/spikes/S<n>.md`) whose findings the decision rests on. Add it when a spike settled or informed the question; the verbs do not read it.
- **Extends** goes only on a decided entry whose decision takes on work the idea does not ask for (Scope, below), naming that work. A decision that keeps the scope, narrows it, or splits work out gets no `**Extends:**` line.
- **One line per key**, nothing else between them but the entry's own lines: the verbs read only headings and `**Key:**` lines, and only each key's first line.

Write an entry the moment its question is raised (`open`) or settled (`decided`) — not in a batch after the round. Append a new entry with `objective decision-add`, one plain command with the entry on stdin in a quoted heredoc (or in a file you Write, named instead of `-`), its heading `## — <question>` with no id: the verb assigns the next `D<n>` and returns it as the frame's `id`. Never chain it with another command:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh objective decision-add <dir> - <<'EOF'
## — <the question, one line>
**State:** open
**Source:** discussion
**Options:** <A> · <B>
**Why:** <the reason>
EOF
```

To settle or change an entry, read only that entry (`sed -n '/^## D3 — /,/^## D/p'` on its heading — never the whole file, which grows with the objective) and edit it in place. A decided entry that a done phase realizes is history: a change of mind about it is a new entry whose `**Why:**` names the one it overturns.

**What is a decision and what is not.** A question with options the user chose between — a direction, an overturned project decision, an unknown neither the idea nor the code settles — is a D-entry, *and* its result is written into `spec.md`, under the section it shapes. The outcome, a non-goal, a constraint, or a design point the user simply states goes into `spec.md` only. When in doubt, a choice between named alternatives is a decision; a fact about the goal is not. An overturn is a new D-entry whose `**Why:**` names the one it overturns, and the spec is updated in place — it says only what holds now.

**What never lands in the files:** the research report, or anything quoted from it. Whatever mattered in the research lands as the user's answer to a question it raised.

## Scope

**The idea is the scope.** `## Idea` is what the user asked for. The discussion sharpens it; it does not grow it. Weigh everything the discussion touches against the idea:

- **Inside the idea** — a direction, an unknown, or a tension the idea meets on the way to its outcome. Discuss it.
- **Beside the idea** — something the research noticed nearby: a pre-existing bug, an inconsistent neighbour, stale docs, a cleanup the change would make easy. That is not a question. Write it into `spec.md`'s `## Non-goals` (`not fixed here: <it> — outside the idea`) and name it in one line, so the user can pull it in. It becomes a D-entry only when the outcome cannot be delivered without it; then it is inside, and the entry's `**Why:**` says why the outcome needs it.
- **Beyond the idea** — an answer, the user's or one you are about to recommend, that widens the outcome: a pivot, another surface, a second problem, an item an earlier answer left out. Before recording it, say so in one line — what the idea asked for, what this adds — and offer the split first: its own `/orca:new`, with this objective kept to the idea. The user decides. A widening the user takes in is a decided entry with an `**Extends:**` line, and the outcome is rewritten to include it.

**Lean narrow.** Recommend the option that delivers the idea with the least new work, unless the idea itself needs more. "We are touching it anyway", "polishing what will be replaced is wasted", and "so the docs ship with it" are reasons to name an extension, not to recommend one. Never offer back what the user already left out: a `deferred` entry, a non-goal, a follow-up they passed on.

**A widening's own questions** come only once the user has taken it in. Even then, ask only what the user must choose. What the planner can settle from the code (naming, wiring, which component carries it) is not a question.

## Opening

**From `/orca:new`, open with an informed reflection, not a batch of questions.** The first message reflects the idea back against the research:

- what the system does *today* in the touched area, stated explicitly — the correctability valve: if the research got it wrong, the user sees it here and fixes it in one reply;
- the two or three shapes the idea could take against that reality, and what each implies ("the current middleware has no user identity at that layer — extend it, or hang this elsewhere?");
- the tensions the research found, named plainly — those beside the idea (Scope, above) in one line as what this objective leaves alone, not as questions.

If the research shows the codebase fights the idea — an approach the architecture resists, an interface the code refuses — say so now, where changing course is cheap. Without a research report (it died, or there was nothing to explore), open with the intent-only version: the idea restated and its most load-bearing unknown.

**From `/orca:open`,** open with what the digest says is unsettled: the open decisions first, each read from its own entry when the conversation reaches it. An open decision the loop raised (`**Source:** P2 …`) blocked a phase; once it is decided, the pending and blocked phases are replanned before the loop resumes, so say so when it settles. New work brought to an objective whose phases are all done is beyond the idea unless it finishes what the idea asked for, so offer the split first.

Then ask about the single most load-bearing unknown. The research is the question generator, and it yields three kinds of questions — each one a D-entry, `open` the moment it is asked:

- **Direction questions** — which of the possible shapes the user actually wants, and why.
- **Decision questions** — "the decision log says X was chosen deliberately — does this idea overturn that?" An overturned project decision becomes a D-entry here, never an edit to the log.
- **Unknown questions** — what neither the idea nor the code decides; every one settled here is one the planner and the implementers will not have to guess at.

## Pacing

- Two or three open questions a round, each grounded in the last answer. The discussion is multi-round by design; it is done when the files state the intent with no gaps and the user has nothing to add, not when a topic list is exhausted.
- No topic list administered as a form. The list below is coverage to have reached *by the end*; batching it into one round is exactly the failure this discussion is designed against.
- **AskUserQuestion is not used for open direction questions.** A direction's options are the discussion's to find, and canned ones turn it into multiple choice. It is for the closed forks the interview raises (`/orca:interview`): a question the spec has already narrowed to two to four concrete options.
- Depth in proportion to what is missing: a rich idea gets the reflection plus a couple of sharp questions; a one-liner gets the full multi-round discussion. Never re-ask what the idea or the files already answer.

Coverage to reach by the end — through conversation, not as a checklist:

- The outcome: what exists when this is done that does not exist now.
- What it must do, and explicitly what it must not — the non-goals.
- Direction: which shape the idea takes against the current system, wherever there were shapes to choose between — with the *why* behind each choice.
- Inputs and outputs: what data, events, or actions go in; what results, side effects, or artifacts come out.
- Constraints: existing code it must integrate with, compatibility or performance expectations, bounds on scope.

Push back throughout. Play devil's advocate on scope (the user's own widenings included), hunt for unstated non-goals, and use the research to make ambiguities concrete: a named tension the user must resolve beats a generic "any non-goals?" every time.

## Actions

Each of these is available whenever its verb allows it, whatever the objective's state, and each returns to the discussion:

| Action | When it helps | What decides it is legal |
|---|---|---|
| `/orca:spike` | a question needs evidence, not opinion | `spike-start` (any state but archived) |
| `/orca:council` | a judgment call worth other models' opinions | nothing — it is read-only |
| research again | the conversation moved to code the first report did not cover | nothing — it is read-only |
| `/orca:interview` | a spec draft exists and may have gaps | `objective current`; not while a phase is active |
| `/orca:loop` | a small change the user wants now | `phase-add` (`DECISION_OPEN`, `PHASE_ACTIVE`, `PHASE_BLOCKED`) |
| go | the files meet the quality bar | the hand-off's `open:0` check |

- **Invoke the skills through the Skill tool** — `orca:spike`, `orca:council`, `orca:interview`, `orca:loop` — when the user asks for one, or when the conversation reaches what its row names; each skill says when it runs at once and when it proposes itself first.
- **Research again** is the `research.workflow.js` call of `/orca:new`'s Step 2, with a narrower prompt: the objective's worktree as the repository, the idea, and the one area or question the conversation reached. Its report is as disposable as the first.
- **A refusal from a verb is relayed as what stands in the way, never worked around.** `phase-add` refusing `DECISION_OPEN` means a decision is still open: say which, and go on with the discussion.
- **A result is written into the files like any answer.** A spike's verdict or a council's view settles nothing by itself: what the user takes from it becomes a decided entry (a spike with its `**Evidence:**` line) and, where it fixes the design, a `## Design` point. `/orca:loop` adds its own phase and may add a Design point for it; it never changes a point already there — a small change that needs one changed is this discussion's to settle first.
- **Changing the spec under a plan.** Once phases exist, a change to a section a pending or blocked phase cites, or a renamed point, means a replan before the loop goes on. That is recorded by the verbs, not remembered: `phase-start` refuses such a phase (`SPEC_CHANGED`; `PLAN_BAD_SPEC` for a heading that is gone) and the digest's `Spec:` line reads `changed under P2: replan` until the planning gate has run again. Say so when the change is made, in one line. A phase the loop blocked on a contract-changing ruling waits on its `open` entry here — settle that entry in place, under its id — and the pending and blocked phases are replanned once it is decided.
- **While a phase is active** (the digest's `State: active`), the sections it cites are its contract and are not edited from the discussion: what they leave open is the loop's to rule on (`${CLAUDE_PLUGIN_ROOT}/skills/new/loop.md`, Rulings), which blocks the phase first when the contract must change. Sections it does not cite, and new decisions, are written from the discussion as always. `/orca:interview` is not available until the phase is done or blocked: it walks the whole spec, cited sections included, and refuses at its gate.
- **Changing the spec once everything is verified.** A final verification covers the spec it judged. Any edit to `spec.md` afterwards makes it stale — the state reads `verify`, not `idle`, until the verification has run again — so say so when an idle objective's spec is changed.

## The quality bar

The planner must be able to act on the files without guessing. Every tension and unknown the research surfaced inside the idea appears either *settled* — a decided entry, a constraint, or a non-goal — or *explicitly left* — an `open` entry still to discuss, or a `deferred` one the user chose to leave out. One beside the idea is a non-goal. Nothing is left silent. No Design point is tentative: one still in question is an `open` entry, not a spec line. The files carry reasoning, not just conclusions: a non-goal with its why survives contact with an autonomous implementer; a bare bullet invites reinterpretation.

## Ending

The user says go, stops, or simply does something else; the files already say where things stand, so nothing is wrapped up and nothing is read back.

- **Go** → the hand-off of `${CLAUDE_PLUGIN_ROOT}/skills/new/provision.md`: it confirms no decision is open, then planning, then the loop. The planning gate shows the user the plan built from the files, and that is the one confirmation.
- **Stop** → tell them in one line that the objective stays where its files leave it and `/orca:open <slug>` picks it up from any session.
- **Something else** — an action above, a question about the code, another task → do it. The discussion is still there to come back to.

**Offer the start; don't wait to be told.** The moment the files meet the quality bar — no decision `open`, nothing the research raised left silent — say so in one line and ask once whether to start planning, in prose. When `## Design` holds points nobody has stress-tested, name `/orca:interview` in the same line as the other way forward. The offer carries the scope check. List the entries that extend the idea:

```bash
awk '/^## D/{h=$0} /^\*\*Extends:\*\*/{sub(/^\*\*Extends:\*\* */, ""); print h " — " $0}' <dir>/decisions.md
```

Name each in a few words, as what the objective has grown by beyond the idea. When the list is empty, say the objective stays within the idea. A yes is the go. A user who says go on their own is not asked again, but still gets the scope check, in one line; a go given while a decision is still open stands once that decision is settled, so the session goes on to planning without asking again. Anything else they add reopens the discussion, and the offer comes again once the bar is met again.

## Guidelines

- One objective is one outcome: the idea's. If the discussion uncovers two independent efforts, say so: the second is its own `/orca:new`, and that is the option you recommend.
- The files are written as the discussion goes. Never keep a settled answer only in the conversation — a session that ends loses it.
- The research report is disposable: never persisted, never pasted to the user.
