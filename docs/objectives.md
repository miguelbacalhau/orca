# Objectives

An objective is a long-lived unit of work: discussed into decisions, planned into sequential phases, built phase by phase on one branch in one worktree, and re-opened for more whenever there is more to do. Every piece of its state is a file under `.orca/objectives/`, so any session can carry it forward. It is the second way to drive work with orca, beside [a run](anatomy.md).

```text
/orca:new <idea>     → files → worktree → provisioning ∥ research → discussion → decisions
                     → phase plan → plan review → confirm → phase loop → final verification → report
/orca:open [obj]     → digest → discussion · planning · phase loop, by state
/orca:loop [change]  → one small phase added to this session's objective, run now
/orca:spike <question>     → a timeboxed throwaway experiment; only its findings are kept
/orca:interview [section]  → the spec walked section by section, each answer written into it
/orca:auto           → this session's objective runs on unattended: decisions made, unrunnable checks deferred
/orca:archive        → retire it, landed or abandoned; --undo restores it
```

Objectives need the bare-repo-with-worktrees layout but not bypass mode: the session runs `orca.sh` through its own Bash tool, and the verb hook plays no part.

- [The files](#the-files)
- [Derived states](#derived-states)
- [Ownership](#ownership)
- [Creating one: `/orca:new`](#creating-one-orcanew)
- [Spikes](#spikes)
- [The spec interview](#the-spec-interview)
- [Planning and plan review](#planning-and-plan-review)
- [The phase loop](#the-phase-loop)
- [The final verification](#the-final-verification)
- [Blocks and replanning](#blocks-and-replanning)
- [The report and follow-ups](#the-report-and-follow-ups)
- [Re-opening: `/orca:open`](#re-opening-orcaopen)
- [One more phase: `/orca:loop`](#one-more-phase-orcaloop)
- [Unattended: `/orca:auto`](#unattended-orcaauto)
- [Review and PR](#review-and-pr)
- [Archive and undo](#archive-and-undo)
- [The objective band](#the-objective-band)
- [Stage agents](#stage-agents)

## The files

```text
<repo-root>/.orca/objectives/<YYYYMMDD-HHMMSS>-<slug>/
├── objective.md           # title, header lines, idea
├── spec.md                # outcome, non-goals, constraints, design — current truth, rewritten in place
├── decisions.md           # D-entries — written by the session (discussion and loop rulings)
├── phases.md              # P-entries — installed by plan-accept / phase-add, states set by the verbs
├── spec-cited             # per pending or blocked phase, a hash of the spec sections it cites
├── spec-verified          # spec.md's hash as the last final verification saw it
├── spikes/
│   ├── S<n>.md            # one spike: its question, state, verdict, and findings
│   └── S<n>.draft.md      # the spike agent's findings, until spike-end folds them in
├── report.md              # rendered by phase-done, phase-block, and verify-done
├── followups              # the ledger behind the report's follow-up ids
├── baseline               # failures known red at the objective's base — objective baseline add
├── taints                 # the ledger of what turned the deliverable unverified
├── owner                  # the session driving it
├── archiving              # an archive's decision, written before anything is removed
├── archived               # present once archived
├── verify/
│   ├── after-P<n>.md      # a final verification's result, after the last phase P<n>
│   └── fix-after-P<n>.md  # the fix phase it wrote, when an earlier phase's work regressed
├── plan/
│   ├── proposed.md        # the planner's proposal, until accepted
│   ├── notes/P<n>.md      # the planner's exploration notes for a pending phase
│   └── review-<n>.json    # plan-review findings, one per planning pass
└── phases/P<n>/
    ├── brief.md           # rendered by phase-start from the phase, the spec sections it cites, and its decisions
    ├── exploration.md     # phase-start's copy of the phase's exploration notes, when it has any
    ├── base               # HEAD when the phase first started
    ├── notes.md           # the implementer's working notes — the handoff on resume
    ├── reviews/round-<N>.json     # reviewer findings, N from 1
    ├── responses/round-<N>.json   # implementer dispositions, N from 0 (0 = the initial implement)
    ├── trees              # the tree each review and response was of, and recorded drifts
    ├── reviewers          # which reviewer wrote each review round
    ├── worktree           # the work tree the round engine guards
    ├── declines.md        # settled declines (user rulings)
    ├── overrides          # recorded checks overrides and stall continues
    ├── action             # the round engine's last answer
    ├── snapshot           # the tree the commit must hold, and the review round it was taken at
    └── superseded/<k>/    # an earlier attempt's round state, once a replan restarted the phase
```

The worktree is `<repo-root>/orca-<slug>` on branch `feature/<slug>` — the run layout, so a slug a run already holds is refused. A spike's scratch worktree is `<repo-root>/.orca/spikes/<objective directory name>-S<n>`.

Every file is line-oriented: the verbs read only `## ` headings and `**Key:**` lines, never prose. Only an entry's first line of each key counts, and its value is the first word (`**Source:**` takes the whole line).

### `objective.md`

```markdown
# <title>

**Base:** `<branch the objective builds on>`
**Base commit:** `<sha>`
**Branch:** `feature/<slug>`
**Worktree:** `<repo-root>/orca-<slug>`

## Idea
```

`objective new` writes the header lines, which belong to the verbs, and the idea verbatim under `## Idea` (`--idea`). The discussion replaces the title line once the idea has one, and writes nothing else here.

### `spec.md`

```markdown
# Spec

## Outcome
## Non-goals
## Constraints
## Design

### <point title>
```

`objective new` writes the four `## ` headings, in that order; the discussion and the interview write under them and rewrite a section in place whenever it changes. The file says only what holds now: the history is in `decisions.md`.

- **`## Outcome`** — its first non-blank line is the one-sentence outcome the digest shows.
- **`## Design`** — one `### <point title>` per design point: the approach, data shapes, interfaces that cross components (CLI flags, file formats, hook contracts), error and edge-case behavior, where the change lives. A point belongs here when it was discussed or spiked, or when changing it later would change user-visible behavior. File lists, ordering, phase cuts, and internal helpers are the planner's. An empty `## Design` is valid.
- **Citations.** A phase cites the sections it realizes by heading path: `<## title> › <### title>` for one point (`Design › Config format`), or `<## title>` for a whole section. ` > ` is accepted for the first ` › `. Titles are compared with runs of spaces collapsed; a heading inside a fenced code block is not a heading. A citation must match exactly one section, so a point's title is unique in the file and holds no `;`.

**An objective from before `spec.md`** kept `## Outcome`, `## Non-goals`, and `## Constraints` in `objective.md`. `objective open`, `plan-accept`, `phase-add`, and `phase-start` move them into a new `spec.md` once, under the claim lock, and leave `objective.md` ending at its idea; `list` and `digest` read the old file without changing it. A move that was interrupted leaves `spec.md.migrating` and every one of those verbs refuses with `SPEC_INTERRUPTED` until it is repaired by hand: when `objective.md` still ends in the three sections, delete `spec.md.migrating` and run the verb again; only when `objective.md` no longer has them, check that `spec.md.migrating` holds them and rename it to `spec.md`.

### `decisions.md`

```markdown
## D3 — <the question, one line>
**State:** open | decided | deferred
**Source:** discussion | F4 | P2 (implementer question) | P2 round 3 (disputed finding) | P2 round 3 (stall) | P2 (infeasible)
**Options:** <A> · <B>
**Decision:** <the chosen option>      (decided only)
**Why:** <the reason>
**Evidence:** S2, S3                             (only when a spike informed it)
**Extends:** <what it adds beyond the idea>      (only when it does)
```

Ids continue the sequence and are never reused: the session appends each new entry through `objective decision-add <dir> <file|->`, which takes the entry with a `## — <question>` heading, assigns the next `D<n>`, and checks its `**State:**` line (`BAD_ENTRY` otherwise); settling an entry is an edit in place. `**Extends:**` marks a decided entry that takes on work the objective's idea does not ask for, and `**Evidence:**` names the spikes it rests on; the verbs ignore both. A decision that settles a design point is also written into `spec.md`; an overturn is a new entry, and the spec is updated in place. A state that is neither `decided` nor `deferred` counts as open. A `deferred` decision is left out of the current pass: no phase realizes it.

### `phases.md`

```markdown
## P2 — <title>
**State:** pending | active | done | blocked
**Source:** plan | loop
**Decisions:** D1, D3 | none
**Spec:** Design › Config format; Design › Errors | none
**Goal:** <one paragraph>
**Acceptance:**
- <checkable from the worktree>
**Commit:** <sha>          (done only)
**Blocked on:** D7         (blocked only)
```

A state that is not `active`, `done`, or `blocked` counts as pending. `**Spec:**` lists the `spec.md` sections the phase realizes, separated by `;`; an absent or empty line reads as `none`. The file's order is the execution order. The next id is past the highest in `phases.md` and among the `phases/P<n>/` directories, so an id that ever held state is never given again.

### `spikes/S<n>.md`

```markdown
# S2 — <the question's first line, at most 100 bytes>
**State:** running | done | abandoned
**Commit:** `<sha the scratch worktree started at>`
**Timebox:** 30m
**Started:** <UTC time>
**Ended:** <UTC time>                              (once ended)
**Verdict:** yes | no | partial | inconclusive     (done only)
**Answer:** <one line>                             (done only)

## Question
## Tried
## Learned
## Limits
```

Written by `spike-start` and `spike-end` only. Ids run from `S1` and are never reused. See [Spikes](#spikes).

### `owner` and `archived`

`owner` holds `session=`, `host=`, `machine=`, `pid=`, `pidstart=`, and `taken=` lines. `archived` holds `state=landed|abandoned`, `date=`, `tip=`, and `note=`.

## Derived states

An objective's state is never stored. `objective list` derives it from the files, taking the first rule that holds:

| State | When |
|---|---|
| `archived` | the `archived` file says `landed` |
| `abandoned` | the `archived` file says `abandoned` |
| `active` | a phase is `active` — in flight, or interrupted |
| `planning` | `plan/proposed.md` exists and no decision is open |
| `blocked` | a phase is `blocked` |
| `discussing` | a decision is open, or there are no phases |
| `ready` | a phase is `pending` |
| `landed` | every phase done, and the branch moved past its base commit and is merged into the trunk, or into the trunk's upstream remote-tracking ref |
| `verify` | every phase done, and no final verification covers the last phase and the spec as it reads: the report's `**Final verification:**` line is missing or names an earlier phase, or `spec.md` changed since it was recorded (`spec-verified`) |
| `idle` | every phase done and its final verification recorded, pass or fail |

`objective list <repo> [--all]` prints one line per objective — `OBJECTIVE:`, the directory, slug, state, `open:<n>` decisions, `pending:<n>` and `blocked:<n>` phases, `followups:<n>` open, and `owner:<verdict>` — oldest first, archived and abandoned ones only with `--all`.

## Ownership

One session drives an objective at a time, and a claim lasts exactly as long as the session that took it. `objective open` claims it by writing `owner` with this session's `CLAUDE_CODE_SESSION_ID`, its pid, and its machine, judged by the same lease verdicts as a run. `host=` is kept for display; whether an owner is on this machine is judged by a stable machine ID, not the hostname, which on macOS changes with the network:

| Owner | `open` |
|---|---|
| none | claimed |
| this session | kept (claimed afresh when its recorded pid is gone) |
| another session, live or unknown (another machine) | `OWNED_ELSEWHERE` — nothing done |
| another session, ended (`stale`) | taken over without asking (`claim=stolen`) |

Another session's claim reads `stale` — ended — when its process is provably gone (pid and start time, on this machine), and also when its process is the one the caller runs under: a Claude Code process holds one conversation at a time, so a claim it made under an earlier session id was left by a conversation that `/clear` or `/resume` ended there. A live session keeps its claim however long it sits idle. `list`, `idle`, and `archive` judge an owner the same way.

When a session ends — exit, `/clear`, `/resume` into another conversation, logout, a signal — the hooks module runs `objective release <repo> --session <id>` for the ending session's id, which removes every `owner` naming it, each under its claim lock and only while it still names that session. A session that ends without it (a crash, `kill -9`, the hooks module not loaded) leaves a claim that reads `stale` by the rules above.

The check and the write run under a lock — the ref `refs/orca/claim/<dir name>`, naming the holding process and changed only by compare-and-swap — so of two sessions opening one objective at once exactly one claims it and the other gets `OWNED_ELSEWHERE`; a lock still held after a short wait is `CLAIM_BUSY`, and one whose process is gone is taken over by exactly one contender. `objective archive` and `objective unarchive` hold the same lock, taken before any check, so an open that waited behind an archive finds it archived. A claim releases any other objective this session owned. `objective current <repo>` names the objective this session owns, or `none`. A session without a session id cannot claim (`NO_SESSION_ID`). `/clear` ends the session and starts a new session id, so `/orca:loop` refuses until `/orca:open` claims the objective again.

## Where the session stands

A session started in a worktree — your default worktree, usually — drives an objective from inside the objective's own worktree. After every open it moves there with Claude Code's `EnterWorktree`, and it checks again at the start of planning, of each phase, and of the final verification. From then on the session's tools and every agent it starts work in the objective's worktree, and that worktree's path-scoped rules load as files are read. Its root `CLAUDE.md` is not loaded by the move; the agents that edit code or run the checks read it themselves.

- **A session started at the repository root never moves.** Every worktree is inside it already, and a root session that moved would lose `.orca/`.
- **The move is not asked about** for the objective the session has claimed: the [switch hook](switch-hook.md) approves it. Without orca's hooks module Claude Code asks at each move; in bypass mode nothing is asked.
- **When the move fails or is declined, the flow stops.** The objective exists and is claimed, and `/orca:open <slug>` continues it. It goes on without the move only on your explicit word, which needs bypass mode or the repository root in `permissions.additionalDirectories`.
- **While the session stands there, the checkout it was started in is closed to it**, in every permission mode: Claude Code refuses writes there, and shell commands that point git at it (`git -C <that checkout>`, `cd <that checkout> && git …`, `git --git-dir=<repo-root>/.bare`). `.orca/` stays writable with the [scope setting](../README.md#permissions), and `orca.sh` verbs run as before.
- **It stays** until something takes it out: `/orca:archive` of that objective, `/orca:doctor`, `/orca:run`, `/orca:retry`, `/orca:followup`, or `/orca:new` and `/orca:open` of another objective. Each leaves with `ExitWorktree`, keeping the worktree, back to the directory the session was started in. It does not leave at the end of a pass. `/orca:review` moves into the deliverable it addresses comments on, and leaves a run's deliverable again afterwards.
- **A resumed session** comes back standing in the worktree it was in, under the settings of the directory it was started in, and without its claim (the end released it): `/orca:open` claims the objective again. **A `/clear`** ends the session's claim the same way; `/orca:open` claims again and moves only when the session is not standing in the worktree already.
- **A run and an objective in one session are not supported.**

## Creating one: `/orca:new`

1. **Create.** The slug comes from the idea — a provisional `objective-<h4>` when the idea is too vague to name. Before anything else happens, the session spawns `orca:objective-open`, which runs `objective new <repo> <slug> <base> --idea -` with the idea on stdin: that writes the files, the idea verbatim under `## Idea`, and creates `feature/<slug>` at the base commit — the one point where a slug can collide. The base is the branch the user names, else the trunk. It refuses a conventional checkout (`NOT_BARE` → `/orca:init`), an existing branch (`BRANCH_EXISTS`), objective (`OBJECTIVE_EXISTS`), or worktree path (`WORKTREE_EXISTS`). A slug a branch or worktree already holds is retried once with a `-<h4>` suffix; an existing objective with the slug is offered to the user to continue instead.
2. **Open and check the reviewer.** The same agent runs `objective open <dir>`: it claims the objective for the session and creates the worktree off the base commit, provisioning nothing, so it returns at once. From the session's directory it then runs `config validate` and the preflight's `REVIEWER:`/`CODEX:`/`SESSION:`/`ORCA_IN_SCOPE:` lines, and returns one compact object: the objective, its worktree, the reviewer, where the session stands (`session`), and whether the session can reach `.orca/` (`orca_in_scope`). On `no` — a session started in a worktree without `<repo-root>/.orca` in `permissions.additionalDirectories` — the session says so in a line, and again before the first phase: outside bypass mode every write under `.orca/` would be asked about, and `/orca:doctor` writes the setting. None of the verbs' output, and none of the files they write, enter the session. The session holds the reviewer for planning and the loop. A session started in a worktree then moves into the objective's worktree ([Where the session stands](#where-the-session-stands)). Re-checking after `/orca:doctor` or `/orca:config` is another `Mode: open` spawn of the agent, run from wherever the session stands.
3. **Provision and research, in the background.** `orca:provision` runs `orca.sh provision` on the worktree (secrets, then `.orca/setup`) as a warm-up, so a cold install overlaps the discussion, and returns one compact object — the setup output never enters the session. `orca:research` explores the code at the base in the objective's worktree, which already exists and holds exactly that commit. A setup or Codex problem is reported in a line when it lands — with an offer of `/orca:doctor` — and never pauses the discussion.
4. **Discuss.** Once research returns, the session opens with a reflection of the idea against the code and asks two or three open questions at a time. It writes `spec.md`'s sections and one `decisions.md` entry per question as each is raised (`open`) or settled (`decided`), never one document at the end. The research report is never written into the files. The idea is the scope. Something the research notices beside it becomes a non-goal, not a question, unless the outcome needs it. When an answer would widen the outcome, the session says so and offers it as a separate `/orca:new` first. A widening you take in is recorded with an `**Extends:**` line. From the discussion the session can take any of these actions, and comes back to it afterwards; a verb's refusal is relayed, never worked around:

   | Action | For | Allowed |
   |---|---|---|
   | `/orca:spike` | a question that needs evidence | in any state but archived |
   | `/orca:council` | a judgment call worth other models' opinions | always — read-only |
   | research again | code the first report did not cover | always — read-only |
   | `/orca:interview` | a spec draft that may have gaps | when this session owns the objective and no phase is active |
   | `/orca:loop` | a small change wanted now | when no decision is open and no phase is active or blocked |
   | go | planning | when no decision is open |

5. **Hand off.** Once no decision is open, the session offers to start, listing the decisions that extend the idea (or saying there are none). When the user says go, planning runs in the same turn, with no recap and no second question. A user who stops leaves the objective where its files say; `/orca:open` picks it up.

When the session invokes `/orca:new` itself — you described new work without typing the command — it first asks one line, `Start an objective <slug> for: <idea>?`, and creates nothing before a yes. The proposed slug is at most 55 characters, so the `-<h4>` suffix a taken name gets still fits.

## Spikes

A spike answers one question by trying it: `/orca:spike <question>`, in a session that owns an objective. It keeps findings, never code.

1. **Start.** `objective spike-start <dir> <minutes> <question-file|->` takes the next id, adds a scratch worktree at `<repo-root>/.orca/spikes/<objective directory name>-S<n>` — detached at the tip of `feature/<slug>`, or at the base commit when the branch is gone — and writes `spikes/S<n>.md` with `State: running`. The timebox is 1 to 120 minutes (the skill's default is 15). It runs with decisions open and with a phase active or blocked, and on an objective another session owns; only an archived objective refuses (`ARCHIVED`). Uncommitted work in the objective's worktree is not in the scratch worktree. It runs under the claim lock (`CLAIM_BUSY` when another verb holds it). A spikes directory that cannot be listed, or an id whose file, draft, or worktree path is already there, is `WRITE_ERROR`; a failed `git worktree add` is `WORKTREE_FAILED`, with whatever it left removed.
2. **Work.** One `orca:spike` agent, in the background, works the question in the scratch worktree and nowhere else: it may edit anything there, install dependencies, search and fetch documentation, and it never commits and never touches the objective's branch or worktree. The timebox is its budget: once it is spent it starts no new experiment and reports `inconclusive`; nothing kills it. It writes its findings to `spikes/S<n>.draft.md` — a `**Verdict:**` line, an `**Answer:**` line, then `## Tried`, `## Learned`, `## Limits`. The conversation goes on meanwhile, and several spikes can run at once.
3. **End.** `objective spike-end <dir> <S>` checks the draft — it must be there (`NO_FINDINGS`), its first `**Verdict:**` line must read `yes`, `no`, `partial`, or `inconclusive` and its first `**Answer:**` line must have text (`BAD_FINDINGS`) — and on either failure changes nothing, the worktree included. Then it rewrites `spikes/S<n>.md` as `done` with the verdict, the answer, and the draft's sections, removes the draft, and removes the scratch worktree. `--abandon` ends a spike without findings, keeping of whatever draft there is only its `## ` sections — the text from its first `## ` heading on; anything before that is dropped with the draft. It runs under the claim lock. Ending a spike that is already done or abandoned changes nothing in its file (`ended=no`), removes a draft left beside it, and removes the worktree if it is still there.
4. **Use.** The session relays the verdict and the answer, and writes what the spike settles into the files: the decision it informs gets an `**Evidence:** S<n>` line, and `spec.md`'s `## Design` is updated when the result fixes a point. An abandoned spike settles nothing.

The scratch worktree is removed only with `git worktree remove --force`, and only when it is a real directory whose resolved path is still under `<repo-root>/.orca/spikes/`. One that cannot be removed is reported (`removed=no`, a `REMOVE_FAILED:` line with the path) and left for you. `/orca:archive` abandons every spike still running and removes the objective's scratch worktrees. Spikes appear in the digest's `Spikes:` line only.

## The spec interview

`/orca:interview [section]` walks `spec.md` — the outcome, the non-goals, the constraints, then each design point, or only the section named — looking for what a planner would have to guess: a term with two readings, behavior on error or empty or repeated input left unsaid, an interface named but not defined or with no owner, a point that contradicts another or a decided entry, an assumption a spike could test, something the outcome needs that no point covers. It asks one section at a time and writes each answer at once: the spec in place, an open decision settled under its own id, a new decided entry when the answer chose between alternatives, an `open` entry when you want to think.

- It needs an objective this session owns and a `spec.md` whose `## Outcome` has text.
- It does not run while a phase is active; the loop's rulings handle what an active phase's contract leaves open.
- A fork already narrowed to concrete options is asked with a choice of two to four; an open question is asked in prose.
- Changing a section a pending or blocked phase cites means that phase is planned again (`SPEC_CHANGED`, below). Changing the spec of a verified objective makes its final verification stale (`verify`) — unless that verification was recorded before `spec-verified` existed, in which case it stands until a phase is added.
- It stops when a full pass raises nothing new, and offers the start of planning.

## Planning and plan review

Planning turns the decided work into sequential phases and ends at one confirmation.

1. **Plan.** `orca:phases` explores the worktree read-only and writes `plan/proposed.md` — the whole next `phases.md`, with every phase the outcome, the spec's design points, and the decided entries need, each one small, reviewable change. It builds within `spec.md` and never overrides it: every phase carries a `**Spec:**` line citing the sections it realizes, and a design point the code cannot support is reported (`written: false`) and goes back to the discussion. Done phases, and blocked phases whose decision is still undecided, are copied byte for byte; a blocked phase whose decision is now decided is rewritten as pending under its own id; pending phases may be kept, rewritten, reordered, or dropped; new phases continue the id sequence. For every pending phase in the proposal it also writes `plan/notes/P<n>.md`, its exploration notes: `# Exploration: P<n> — <title>` (the phase's heading text), an `**Explored at:**` line naming the worktree HEAD it explored, then `## Read first`, `## Seams and callers`, `## Gotchas`, and `## Rejected`, each omitted when empty — pointers and conclusions, no implementation code. The notes are advisory: the check, the plan review, and the confirmation never read them. A phase that was attempted cannot be dropped while its work may remain — the worktree dirty, or the branch past that phase's base (`PLAN_DROPS_WORK`): it is kept, rewritten to finish or undo that work, or reverted first.
2. **Check.** `objective plan-accept <dir> --check` validates the proposal without installing it. A broken rule is typed — `PLAN_REWRITES_DONE`, `PLAN_BAD_ID`, `PLAN_BAD_PHASE`, `PLAN_UNDECIDED`, `PLAN_BAD_SPEC` (a new or rewritten phase cites a section `spec.md` does not have, or has more than once), `PLAN_DROPS_WORK`, `PLAN_BAD_ORDER` — and goes back to the planner once. The others do not: `DECISION_OPEN` goes back to the discussion, `PHASE_ACTIVE` waits until that phase is done or blocked, and `NO_PLAN` stops. `SPEC_CHANGED` means `spec.md`, `decisions.md`, or `objective.md` is newer than the proposal: it was written against files that have changed, and a fresh pass plans and reviews it again. The frame also lists `uncited` — the design points no phase of the proposal cites; a phase citing `Design` whole cites them all.
3. **Review.** Secrets are stripped from the worktree, a fresh `orca:phases-review-codex` or `orca:phases-review-claude` (the configured or detected reviewer) attacks the proposal against `objective.md`, `spec.md`, `decisions.md`, and the code at the worktree's HEAD — among its hunts, a phase that contradicts, ignores, or extends a design point, and a `**Spec:**` line that cites the wrong section or none where one applies — and secrets are put back. Findings land at `plan/review-<n>.json`. Critical/High findings get exactly one revise round, sent to the planner that wrote the proposal so it revises with its exploration still in hand — a fresh planner, reading its earlier notes first, only when that one is gone — then the check again, with no re-review. A reviewer that fails twice fails open: the plan goes to the confirmation unreviewed, with the reason.
4. **Confirm.** The user sees the proposed phases (id, title, acceptance count, from the check's frame), the design points no phase cites, the planner's notes, and the review's remaining findings by severity and title (`rounds summary`). Yes → `objective plan-accept <dir>` installs it as `phases.md` together with `spec-cited` — one row per pending or blocked phase, a hash of the sections it cites as they read now — and removes the proposal; a record that cannot be written installs nothing, and the same `SPEC_CHANGED` rule applies as at the check; a blocked phase the plan keeps starts over (below). Changes → back to the discussion, written as decisions, then a new pass. Not now → the proposal stays and the objective lists as `planning`.

## The phase loop

The session runs pending phases in file order, one at a time. It never edits code and never judges a round: after every implementer turn and every review, `orca.sh rounds next <phase-dir>` reads the phase directory and prints the one next action.

1. **Start.** The session runs `objective phase-start`: the worktree is arrived in, `base` is recorded (kept on a re-start, so a resumed phase keeps its base), `brief.md` is rendered from the phase block, the `spec.md` sections its `**Spec:**` line cites (under `## Spec`, each under its heading path; `None.` when it cites none), and every decision it lists, `plan/notes/P<n>.md` is copied to `exploration.md` when its first line is `# Exploration: ` plus the phase's heading text (`P<n> — <title>`) — with no such note there is no `exploration.md`, and a resumed phase keeps the copy it has — and the phase becomes `active`. The frame's `exploration` key is the copy's path, or empty. Then `orca:provision` provisions the worktree — again, after a warm-up at open, since phases change dependencies; it waits for a warm-up still in flight, one provisioning at a time — and the implementer starts once it has returned. A provisioning failure is relayed and the implementer told; it does not stop the phase. A pending phase does not start when a section it cites is gone or doubled (`PLAN_BAD_SPEC`), or reads differently from when its plan was accepted (`SPEC_CHANGED`, from `spec-cited`): it stays pending until the planning gate has run again. A `spec-cited` that cannot be read, or lacks the phase's row, counts as changed; an objective with no `spec-cited` at all is not judged. An active phase always resumes: a cited section that has gone is marked in its brief (`Not in spec.md — renamed or removed since the plan.`).
2. **Implement and review, round by round.** One `orca:objective-implement` agent per phase, kept alive by `SendMessage` until the phase's commit stands, runs the targeted checks after every pass — lint, typecheck, and the tests that exercise what the change touches — writes `responses/round-<N>.json` every turn (checks, one disposition per finding, `followups`, status), and keeps `notes.md` current. When the phase has an `exploration.md`, the implementer's task message names it: it reads the notes after the brief, checks every pointer against the code as it is, and follows the brief wherever they differ; the reviewer is never given them. Each review round strips secrets, spawns a fresh `orca:objective-review-codex` or `orca:objective-review-claude` with the brief, the rounds directory — so it verifies earlier `fixed` findings and skips settled declines — and the phase's base, writes `reviews/round-<N>.json`, and puts secrets back. The reviewer's subject is everything since the base, committed or not (`git diff <base>` plus untracked files).
3. **Commit.** `loop snapshot` records the tree to commit in `snapshot`, against the latest review round, and returns that same tree until a new review round exists — across commit-only retries and a resumed session. The commit request names the round being committed, and the implementer answers it in that round's response file. Before committing, it runs the repository's **full** checks once. A red full run leaves the commit unmade, like a failed commit hook: it is that round's red checks, the fix gets a checks request, and the review after the fix is the next round. A failure the user already accepted with a checks override does not block the commit. The implementer writes one Conventional Commit whose body carries a `- chose X over Y: <why>` line per decision the phase realizes, and `loop check` judges it: `accepted`, `needs_commit`, `incomplete`, `diverged`, a banned message reset softly (`violation_reset`), or content that differs from the snapshot reset the same way (`content_reset`, then checks and a review round again).
4. **Done.** `objective phase-done <dir> <P> <sha>` marks the phase done and renders its report entry and follow-ups. The next pending phase starts with a fresh implementer.

`rounds next`'s actions:

| Action | The session |
|---|---|
| `implement 0` | spawns the implementer with the brief |
| `review N` | runs review round N |
| `fix N` | sends a fix request for review N, a re-review to follow |
| `fix-minor N` | sends a fix request for review N's Medium/Low findings, no re-review to follow |
| `fix-checks N` | sends a checks request; when the same failure persists, asks the user: accept it as known red at base for the whole objective (`objective baseline … add`, offered when the implementer's notes say it is red at the base too), carry on with it red for this phase (`rounds record … checks-override`), or stop |
| `ask-questions N` | puts the implementer's questions to the user and sends the answer back |
| `ask-disputes N` | puts each disputed Critical/High to the user: decline it (`rounds record … decline`) or have it fixed |
| `stalled N` | from round 2, a `fixed` finding came back (`why=reappeared`), the gating count grew (`why=grew`), or the round is 5 or later (`why=cap`): the user chooses continue (`rounds record … continue N`), commit anyway, or stop. An equal or smaller count of new gating findings below round 5 moves on to the next review |
| `infeasible N` | tells the user why; the phase blocks on a new open decision |
| `drifted N` | the work tree changed since round N's last file (edits while the session was stopped), or the phase's brief changed under a review not yet answered: sends a revalidation request for round N — targeted checks and dispositions over the current tree — after which a review follows before any commit |
| `commit N` | takes the snapshot and sends the commit request |

The round engine guards the tree: it records the tree each review was asked for (`trees`, against the phase's `worktree` file), and each response carries the tree its checks were of (`tree`, from `rounds tree`), and a work tree that no longer matches the latest one is `drifted N` until the implementer answers that round again over the tree as it is, and a review is required before the round commits. The engine guards the brief the same way: it records `brief.md`'s hash with each review it asks for, and a review whose brief has since changed — or can no longer be read — is not counted: an unanswered one is `drifted`, and an answered one is followed by a fresh review before any commit. Findings routed to `another work item` never gate a round and never reach the implementer as work — a response may leave them out, and the reviewer never raises one again that a response marked `out_of_scope`, unless the change has since grown into the code it names; an unknown severity gates. There is no hard round cap — the stall rule is the brake: from round 5 every round with gating findings asks the user, who may continue it one round at a time. A malformed or missing round file is a typed failure (`BAD_JSON`, `BAD_ROUNDS`), never a guessed action. The verb's full rules are in its header, `scripts/verbs/rounds.sh`.

Every ruling the user makes on the spot — an answer, a dispute settled either way, a red check accepted, a stall's continue or commit anyway — is recorded twice: by `rounds record` or `objective baseline add` where one applies, and as a decided entry in `decisions.md`. A ruling is one of two kinds:

- **It clarifies** — it settles a reading the brief left open without changing a spec section the brief carries, a decision it lists, or an acceptance line. It stays in the phase. When it adds to `spec.md`, the session writes it there, runs `phase-start` again on the active phase to render the brief again, and tells the implementer; a fresh review follows. A later pending phase citing the same section is then held for a replan (`SPEC_CHANGED`).
- **It changes the contract** — a design point the phase cites, a decision it lists, or what an acceptance line asks. It is never applied in place: it is recorded as an `open` decision, the phase is blocked on it, and the pass stops ([Blocks and replanning](#blocks-and-replanning)). The discussion settles it and updates the spec, and planning rewrites the phase.

While a phase is active, the spec sections it cites are changed only this way — not from the discussion and not by the interview. Sections it does not cite, and new decisions, are written from the discussion as always.

### The baseline

A check already red at the objective's base is not any phase's to fix. Accepted as known red at base, it is recorded once for the whole objective in `baseline`, one `B<n><TAB><description><TAB><reason>` line per failure — the check and what in it is red, in stable terms — by `objective baseline <dir> add "<description>" "<reason>"`; ids run from `B1` and are never reused. Every implementer and the final verifier are given its path (`Baseline:`), whether or not it exists yet. A red check whose failure is exactly an entry's — the same check, the same failing items, nothing new — is reported as `checks.pass: true` with the entry's id in `checks.baseline`, and counts as a pass: the phase's report entry reads `Checks: pass (known red at base: B1) — …`, and the deliverable state stays `verified`. Anything else red stays `pass: false`. Only the session records entries: a response naming an id the file does not hold is `BAD_JSON`. A checks override, by contrast, accepts one failure for one phase. `objective digest` counts the entries.

## The final verification

Once no phase is left to take and the state reads `verify`, the loop runs a final verification of the committed branch tip. It runs at the end of every pass that leaves every phase done, `/orca:loop`'s included. A fresh `orca:objective-verify` agent:

1. Refuses a dirty worktree (`dirty`): it verifies the committed tip only.
2. Runs the repository's full checks.
3. Checks every done phase's acceptance lines against the tip. A line that no longer holds is a **regression**, and so is every red check, except one the user accepted with a checks override during a phase (noted as **accepted**) or one a baseline entry describes exactly (listed as **known red at base**; an entry now green is noted in a line).
4. Checks whether the phases together deliver `spec.md`'s outcome, and takes every point under `## Design` against the tip. A shortfall no phase's acceptance line covered is a **gap**: work the plan never had. A design point the branch does not deliver, or delivers differently, is a gap titled `spec: <point>`; a done phase's acceptance line a later phase changed on purpose while the spec still states the old behavior is a gap titled `conflict: <line>`. When an acceptance line and the spec agree and the tip broke both, that is the regression alone.
5. Writes `verify/after-P<n>.md`, and, when there are regressions, one fix phase block (`**Source:** verify`) in `verify/fix-after-P<n>.md`. It never edits code.

The session then acts on the verdict:

| Verdict | The session |
|---|---|
| `pass` | `objective verify-done <dir> pass` |
| `fail` with regressions, the first time | adds the fix phase without asking (`objective phase-add`), runs it like any phase, then verifies again |
| `fail` after a fix phase, or with gaps only | asks you: fix it again, discuss (gaps become decisions, then a replan), correct the spec where the code is right (a `spec:` or `conflict:` gap — the section is rewritten, the decision recorded, and the verification runs again), accept, or stop |
| `dirty` | says so; the state stays `verify` |

Accepting regressions records `objective verify-done <dir> fail "<why>"`, which turns the deliverable `unverified` until a later verification passes. Accepting gaps only records a pass. Stopping records nothing, and `/orca:open` runs the verification again. Every ruling is recorded as a decision. `verify-done` writes the report's `**Final verification:** <pass|fail> after P<n> (<sha>)` line and `spec.md`'s hash to `spec-verified`, which ends the `verify` state until a phase is added after `P<n>` or `spec.md` changes. An objective verified before `spec-verified` existed stays verified until a phase is added.

## Blocks and replanning

At every ask, the user may **decide later**. The session then writes the question as an `open` decision and runs `objective phase-block <dir> <P> D<n>`: the phase becomes `blocked`, the report's `## Blocked` names it, and **the pass stops** — later phases wait too. `phase-start` enforces it: no pending phase starts while any phase is blocked (`PHASE_BLOCKED`) or a decision is open (`DECISION_OPEN`), and `phase-add` is refused while one is blocked. An `infeasible` implementer blocks the phase the same way.

A ruling that changes a phase's contract blocks it the same way, on an `open` decision whose source reads `<P> (contract change)`.

The next `/orca:open` routes to the discussion with the blocking decision first. Once it is decided, the blocked phase and the pending ones go back through planning — the planner rewrites the blocked phase as pending under its id, the plan is reviewed, and the user confirms it — before the loop runs again.

A blocked phase the accepted plan keeps **starts over**, and runs before every pending phase that has not started, since it keeps its earlier base — `plan-accept` refuses another order (`PLAN_BAD_ORDER`), and `phase-start` and `phase-add` refuse to start or add anything else first (`RESTART_PENDING`): `plan-accept` moves its earlier attempt's round state — reviews, responses, declines, overrides, action, notes, brief, exploration notes — to `phases/P<n>/superseded/<k>/`, keeping `base`, so the round engine answers `implement 0` against the new brief. The fresh implementer is pointed at the superseded notes, since the attempt's changes may still be in the worktree.

## The report and follow-ups

`report.md` is written only by `phase-done` and `phase-block`:

```markdown
# Report: <title>

**Deliverable:** `feature/<slug>`
**Deliverable state:** verified | unverified — P2 (a1b2c3d) committed <why>
(was unverified — P2 (a1b2c3d) committed <why>; restored by final verification after P4 (e5f6a7b))      (once restored)
**Final verification:** pass after P4 (e5f6a7b) | fail after P4 (e5f6a7b) — <why>

## Phases

### P2 — <title> — a1b2c3d
- Decisions: D1, D3
- Review: codex, 3 rounds, Critical/High fixed 4     (codex ×2, claude ×1, … when the reviewer varied)
- Fixed after the last review: <titles>        (omitted when none)
- Declined: <title — reason; …>                (omitted when none)
- Follow-ups: F4, F5                           (omitted when none)
- Checks: pass | pass (known red at base: B1, B2) | fail — <commands>

## Blocked

None | P4 — waiting on D7: <question>

## Follow-ups

- F4 · P2 · out of scope · <title> — <file>
- F5 · P2 · left unfixed (Medium) · <title> — <the implementer's reason>
- F6 · P3 · gap · <title> — <why it was left>

## Landing

git merge --no-ff feature/<slug>
```

- **Deliverable state** starts `verified`. A phase committed with red checks in its latest response, with gating findings left in its last review (a stall's commit anyway), or with no review turns it `unverified`, naming the phase, and so does a final verification accepted as failed; the first reason stays on the line. Each such event is also appended to `taints` (`<P<n>|final|archive><TAB><kind><TAB><sha>`, the kind `checks`, `unfixed`, `unreviewed`, `verify-fail`, or `archive`). A final verification that passes restores `verified` when every taint is `checks` or `verify-fail` — exactly what it re-checks — and keeps one `(was unverified …; restored by …)` line under it. Gating findings left unfixed, an unreviewed phase, and work archive set aside are permanent, and so is an `unverified` state with no `taints` file (an objective from before the ledger).
- **Final verification** is written by `verify-done` only, and names the last phase at the time. A phase added later makes it stale, and the objective reads `verify` again.
- **Follow-ups** come from each phase: the last review's `another work item` findings, Medium/Low findings the implementer left declined, and the implementer's `followups[]` (gaps it left on purpose). Ids come from the `followups` ledger: a title and file already listed keeps its id, and no id is given twice. A follow-up is **taken** — no longer counted open — once a decision's `**Source:**` cites it (`**Source:** F4`); the list itself is never edited.

## Re-opening: `/orca:open`

`/orca:open [slug]` lists the objectives and offers the newest — or one this session already owns — never forcing the choice. Another live session's objective is never taken; one whose owner has ended is taken over without asking, and the session says so in a line. An archived or abandoned one is restored with `/orca:archive --undo` first.

`orca:objective-open` runs `objective open`, which claims it and arrives in its worktree, re-adding it when it is gone; a worktree at the saved path on another branch, detached, or not this repository's is `WORKTREE_MISMATCH` (as in `phase-start`). The agent then checks the config and the reviewer and returns one compact object. A session started in a worktree moves into the objective's worktree, leaving another objective's first ([Where the session stands](#where-the-session-stands)). The session then reads `objective digest <dir>` — at most 40 lines, whatever the objective's size: title and outcome, state, worktree (clean, dirty, absent) and branch, the `Spec:` line (`3 design points`, `no design points`, or `missing`, then ` — changed under P2, P3: replan` naming the pending and blocked phases whose cited sections changed since the plan was accepted), decision counts with the open ones listed, one line per phase (the active one always, then the other unfinished ones), the active phase's last action, the final verification on record, the baseline's entries by count and id, the `Spikes:` line (`none`, the count, or `3 (running: S3)`), open follow-ups by count, and the last report entry's heading. The digest is the session's whole starting context; an entry is read only when the conversation turns to it. A route into the phase loop (`active`, or `ready` and run now) provisions nothing at open — the loop's phase start does it; every other route spawns `orca:provision` in the background as a warm-up.

What the state offers first:

| State | Goes to |
|---|---|
| `discussing`, `blocked` | the discussion, open decisions first — a blocking one before anything else |
| `planning` | the planning gate, from where it stopped |
| `ready` | one confirmation, then the phase loop — or, when the `Spec:` line names phases to replan, the planning gate |
| `active` | the phase loop: a fresh implementer resumes the active phase from its notes, its diff, and its latest round |
| `verify` | the phase loop's final verification, after the open's warm-up provisioning lands |
| `idle` | what's next: open follow-ups, new decisions, `/orca:review`, `/orca:pr`, `/orca:archive` |
| `landed` | `/orca:archive`, or more work as `idle` |

These are what the session proposes, not a lock: in any state you can ask for a spike, a council, more research, the interview, or a small change through `/orca:loop`, and the verbs refuse what the files do not allow. `discussing`, `blocked`, and `idle` name `/orca:interview` once the spec has design points.

When the session invokes `/orca:open` itself — you asked to continue or look at an objective without typing the command — it loads the digest, says where the objective stands and what it would do next, and asks: the phase loop, a resumed phase, and the final verification start only on your yes. An objective the session already owns is not opened again; only its digest is read again.

## One more phase: `/orca:loop`

`/orca:loop [instructions]` works only in a session that owns an objective (`objective current`). It refuses with no objective (pointing at `/orca:new` and `/orca:open`), while a phase is `active` or `blocked`, or while a decision is open. Otherwise the session writes one phase block from the conversation — title, goal, one to three acceptance lines, `**Source:** loop` — without asking the user to confirm it, adds it with `objective phase-add <dir> <block-file>` (no planner, no plan review; the phase's own `spec-cited` row is added and the others kept), and runs that one phase through the phase loop, then — once every phase of the objective is done — the final verification. Work it cannot describe in a few lines goes to the objective's discussion instead.

A change that brings a design point of its own appends it to `spec.md` as one new `### ` point under `## Design`, cites it, and removes it again when the phase is not added. `/orca:loop` never changes an existing design point and never contradicts a decided entry: such a change goes to the discussion. When the session invokes it itself, it does so only for a change you asked for in the conversation, and names the phase in one line before adding it.

## Unattended: `/orca:auto`

`/orca:auto [instructions]` works only in a session that owns an objective (`objective current`), and carries it on from its derived state as `/orca:open` routes it — with every ask of the discussion's go, the planning gate, and the phase loop answered by the session instead of the user, until the pass ends. Each answer is recorded as the loop's rulings are: through `rounds record` where the action names one, and as a decided entry in `decisions.md` whose `**Why:**` says it was decided unattended. A check that cannot run is deferred — a `checks-override` reading `deferred: <why>`, its steps recorded as follow-ups — instead of stopping the phase. Only a permission prompt, a declined worktree move, an unavailable reviewer, `diverged` history, or a typed failure the loop stops on ends the pass early. It starts no interview, decides a closed fork as it decides any ask, and runs a spike only when its instructions ask for one. The close lists the decisions it made and the checks it deferred. See [commands](commands.md#orcaauto-instructions).

## Review and PR

- **`/orca:review`** opens an objective's branch like a run's; addressing its comments needs this session to own the objective with no phase active, blocked, or restarted and waiting (`objective idle`, else it points at `/orca:open`): `review discover` follows the deliverable with an `OBJECTIVE_DIR:` line from its `objective.md`, report or not, and a `REPORT:` line once it has a report. Review rounds are recorded in that report under `## Review rounds`, which phases leave as they are. A comment that changes the objective's direction is not addressed in review; it becomes a decision at the next `/orca:open`.
- **`/orca:pr`** publishes an objective whose report says `verified`, with `## Blocked` reading `None`, no phase pending, blocked, or active, and its final verification run since the last phase (not `verify`). The description is composed from `report.md`, `spec.md`'s outcome (`objective.md`'s, for an objective not opened since `spec.md` existed), `objective.md`'s idea, and the decided entries of `decisions.md`.
- **`/orca:status`** lists objectives in their own group, each naming its next command; archived and abandoned ones are counted, not listed.

## Archive and undo

`/orca:archive` retires any objective, one confirmation each; the directory always stays.

- **Landed** — `objective archive <dir>`: the worktree and branch are removed.
- **Spikes** — either way, every spike still `running` becomes `abandoned`, keeping the `## ` sections of whatever draft it had, and the objective's scratch worktrees are removed. A scratch worktree that cannot be removed never fails the archive.
- **Not landed (abandon)** — the confirmation names what is set aside: commits ahead of the trunk, a dirty tree, open follow-ups, pending or blocked phases. `objective archive <dir> --abandon [--note <reason>]` commits uncommitted work as one `wip: <slug> — set aside, partial work` commit — first turning the report's `**Deliverable state:**` to `unverified` when no unfinished phase has a recorded base whose review would cover that work — keeps the branch tip at `refs/orca/archive/<slug>` (a hidden ref `git gc` keeps), removes the worktree and the branch, removes `owner`, and writes `archived`.
- Refused while another session's claim reads live or unknown (`OWNED_ELSEWHERE`), and when the worktree is in use — this shell's current directory, another branch checked out, or the branch checked out elsewhere (`WORKTREE_IN_USE`). A session that moved into the worktree to drive the objective leaves it and archives from the directory it was started in; one started inside that worktree cannot, and the objective archives from a session started elsewhere. Without `--abandon`, an objective that is not landed, or whose worktree is dirty, is `NOT_LANDED`. The decision is written to `archiving` before the worktree and branch are removed; an archive interrupted after that is refused by `open` (`ARCHIVED`), finished by re-running `/orca:archive` from that record, or undone directly. An archived objective is a no-op.
- **`--undo`** — `objective unarchive <dir>` recreates the branch from the kept ref (or the recorded tip), removes `archived`, and drops the ref. The next `/orca:open` re-adds the worktree. A salvaged `wip:` commit stays on the branch; an active phase resumes against its recorded base, so its reviews still cover the salvaged work.

## The objective band

The session that owns an objective shows it live above the prompt, in the slot the [run band](anatomy.md#the-run-band) uses. It finds the objective from the session's directory upward, so it draws the same from the default worktree, a subdirectory of it, the repository root, or the objective's own worktree once the session has moved there. Wherever the session stands, the objective's agents work in the objective's worktree: the [pin hook](pin-hook.md) starts each there.

```text
── orca ─ rate-limit-public-api · discussing · 3 decided · 2 open ──────
  D4  Per-key or per-IP limits?            ○ open
  D5  Where do 429 bodies come from?       ○ open

── orca ─ rate-limit-public-api · P2/4 · 2 follow-ups ──────────────────
  P1  Token bucket + store                 ✓ done a1b2c3d
  P2  Middleware on public routes          ● review r2
  P3  429 responses + headers              ◌ pending
  P4  Docs                                 ◌ pending
```

- **Header** by state: `discussing · <n> decided · <n> open`; `reviewing plan`, then `planning` once a review of the current pass is written; `P<n>/<total>` while a phase is active; `blocked on D<n>`; `ready · <n> pending`; `verify · <n> phases done`; `idle · <n> phases done`; open follow-ups appended when there are any.
- **Rows** while discussing are the open decisions (deferred ones dimmed); otherwise one row per phase. The active phase's tail comes from its `action` file: `implement`, `review rN`, `fix rN (<n> gating)`, `fix minor`, `fix checks`, `waiting on you: dispute rN | stall rN | questions | infeasible`, `committing`.
- **What it follows:** the objective whose `owner` names this session, found by walking up from the session's directory to `.orca/objectives/`. It looks on session start, on every prompt, and after an `objective open` call by the session or one of its agents, then reads that objective's files every 1.5 s. A live run this session launched takes the slot over.
- **When it goes:** at session end (which also releases this session's claim — [Ownership](#ownership)); when the directory, or this session's claim on it, disappears; when it is archived or landed (asked once every phase is done); and when it has sat `idle` through three of your prompts. A new phase brings it back.
- Collapse it with `[-]` or ctrl+x ctrl+a — the same collapse as the run band. It is read-only (`hooks/objective-band.tsx`, logic in `hooks/derive-objective.ts`); the release at session end is `hooks/claim-release.ts`, through the verb.

## Stage agents

| Stage | Role | Model | Effort |
|---|---|---|---|
| `objective-open` | Runs `objective new` (for `/orca:new`), `objective open`, and the reviewer check for the session, returning one compact object | sonnet | low |
| `provision` | Provisions the worktree after the open (a warm-up) or the session's `phase-start` (`orca.sh provision`: secrets, then `.orca/setup`); names a setup failure's cause in one line | sonnet | low |
| `phases` | Read-only planner: writes `plan/proposed.md` from the objective, its decisions, and the code, and `plan/notes/P<n>.md` per pending phase | fable | high |
| `phases-review-codex` | Courier driving the Codex plan review via `orca.sh codex` | sonnet | medium |
| `phases-review-claude` | Performs the plan review itself | opus | high |
| `research` | Explores what the idea touches, before the discussion | fable | high |
| `objective-implement` | Implements, fixes, and commits one phase, kept alive across its rounds: targeted checks every pass, the full checks before its commit | opus | high |
| `objective-verify` | The final verification: full checks, every phase's acceptance, and the spec's outcome and design points on the finished branch; writes the fix phase for a regression | opus | high |
| `spike` | Works one spike's question in its scratch worktree within the timebox, and writes the findings draft | opus | high |
| `objective-review-codex` | Courier driving one round's Codex review via `orca.sh codex` | sonnet | medium |
| `objective-review-claude` | Performs one round's review itself | opus | high |

The reviewer is the configured `reviewer`, else the detected one — the same resolution as a run. Only `research` takes `.orca/config` overrides.
