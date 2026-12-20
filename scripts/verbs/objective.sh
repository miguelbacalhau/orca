# shellcheck shell=bash disable=SC2154
#
# orca objective — an objective's state files, its owner claim, the
# listing with derived states, and the bounded digest. An objective is a
# directory of line-oriented files; everything a caller needs to know
# about one is read from them here, so no skill parses them itself.
#
# Usage:
#   orca.sh objective new <repo> <slug> <base-ref> [--idea <file>|-]
#   orca.sh objective open <dir>
#   orca.sh objective release <repo> [--session <id>]
#   orca.sh objective current <repo>
#   orca.sh objective idle <dir>
#   orca.sh objective list <repo> [--all]
#   orca.sh objective digest <dir>
#   orca.sh objective plan-accept <dir> [--check]
#   orca.sh objective phase-add <dir> <block-file>
#   orca.sh objective phase-start <dir> <P>
#   orca.sh objective phase-done <dir> <P> <sha>
#   orca.sh objective phase-block <dir> <P> <D>
#   orca.sh objective verify-done <dir> pass|fail [<why>]
#   orca.sh objective baseline <dir> add <description> <reason>
#   orca.sh objective decision-add <dir> <file|->
#   orca.sh objective spike-start <dir> <minutes> <question-file|->
#   orca.sh objective spike-end <dir> <S> [--abandon]
#   orca.sh objective archive <dir> [--abandon] [--note <text>]
#   orca.sh objective unarchive <dir>
#
# <repo> is any path inside the repository; <dir> is an objective
# directory, <repo-root>/.orca/objectives/<YYYYMMDD-HHMMSS>-<slug>,
# holding objective.md (anything else is BAD_DIR).
#
# ---- the files ------------------------------------------------------------
#
#   objective.md   `# <title>`, then the header lines `**Base:**`,
#                  `**Base commit:**`, `**Branch:**`, `**Worktree:**`
#                  (values in backticks), then `## Idea`.
#   spec.md        `# Spec`, then `## Outcome`, `## Non-goals`,
#                  `## Constraints`, `## Design`, in that order. The
#                  first non-blank line under `## Outcome` is the one
#                  the digest shows. `## Design` holds the design
#                  points, one `### <title>` each; a section is named
#                  by its heading path, `<## title>` or `<## title> ›
#                  <### title>` (headings inside a fenced block are not
#                  headings; titles are compared trimmed, runs of
#                  blanks as one). An objective from before the split
#                  keeps the first three sections at the end of
#                  objective.md until open, plan-accept, phase-add, or
#                  phase-start moves them (below); list and digest read
#                  them there and write nothing.
#   decisions.md   entries `## D<n> — <question>` with a `**State:**`
#                  line (open | decided | deferred) and `**Source:**`,
#                  `**Options:**`, `**Decision:**`, `**Why:**`
#                  (`**Evidence:**` and `**Extends:**` lines are the
#                  discussion's, never read here)
#   spec-cited     `P<n><TAB><id>` per pending or blocked phase: what
#                  the spec sections it cites said when its plan was
#                  accepted (plan-accept writes every row, phase-add its
#                  own, each installed together with phases.md) —
#                  phase-start and the digest compare against it; a
#                  record that cannot be read, or lacks a phase's row,
#                  reads as changed
#   spec-verified  spec.md's hash as the last verify-done saw it: a
#                  spec that changed since makes the final verification
#                  stale (state `verify`)
#   spikes/S<n>.md   one per spike: `# S<n> — <the question's first
#                  line>`, then `**State:**` (running | done |
#                  abandoned), `**Commit:**`, `**Timebox:**`,
#                  `**Started:**`, and once ended `**Ended:**`, for a
#                  done one `**Verdict:**` (yes | no | partial |
#                  inconclusive) and `**Answer:**`; then `## Question`
#                  and the findings' `## ` sections — written by
#                  spike-start and spike-end only
#   spikes/S<n>.draft.md   the spike agent's findings until spike-end
#                  folds them in: a `**Verdict:**` line, an `**Answer:**`
#                  line, then `## ` sections
#   phases.md      entries `## P<n> — <title>` with a `**State:**` line
#                  (pending | active | done | blocked) and `**Source:**`,
#                  `**Decisions:**`, `**Spec:**`, `**Goal:**`,
#                  `**Acceptance:**`, `**Commit:**`, `**Blocked on:**`.
#                  `**Spec:**` cites the spec.md sections the phase
#                  realizes by heading path, separated by `;` (` > `
#                  reads as ` › `); `none`, or no line, cites nothing
#   report.md      `# Report: <title>`, `**Deliverable:**`, `**Deliverable
#                  state:**`, `**Final verification:**` (once verify-done
#                  ran), then `## Phases` (one `### ` entry per done
#                  phase), `## Blocked`, `## Follow-ups` (`- F<n> · ...`
#                  lines), `## Landing` — written by phase-done,
#                  phase-block, and verify-done only
#   followups      the follow-up ledger behind report.md's ids, one line
#                  per id ever given: F<n><TAB>P<n><TAB><kind><TAB>
#                  <title><TAB><file><TAB><detail>
#   baseline       failures known red at the objective's base, one line
#                  per entry: B<n><TAB><description><TAB><reason> —
#                  written by `baseline add` only; a phase response's
#                  checks.baseline names them (rounds.sh)
#   taints         the ledger of what turned the deliverable state
#                  unverified, one line per event:
#                  <P<n>|final|archive><TAB><kind><TAB><sha>, kind
#                  checks | unfixed | unreviewed | verify-fail | archive
#                  (legacy: a first line `-<TAB>legacy<TAB>-` when the
#                  report was unverified before the ledger existed)
#   plan/proposed.md   a planner proposal not yet accepted
#   plan/notes/P<n>.md  the planner's exploration notes for a phase:
#                  `# Exploration: P<n> — <title>` first, the phase's
#                  heading text; never validated beyond that line
#   phases/P<n>/   brief.md, exploration.md (phase-start's copy of the
#                  phase's notes, when they match), base, worktree, and
#                  the round engine's files (reviews/, responses/,
#                  declines.md, overrides, action, trees, snapshot)
#   phases/P<n>/action the round engine's last frame for that phase
#   owner          the claim: session=, host=, machine=, pid=, pidstart=,
#                  taken= (host= for display; machine= judges sameness)
#   archived       present once archived: state=landed|abandoned (plus
#                  date=, tip=, note=)
#
# Only headings and `**Key:**` lines are read, never prose. Only an
# entry's first line of each key counts; the value is its first word
# (Source: the whole line). A decision whose state is neither decided
# nor deferred counts as open; a phase whose state is not active, done,
# or blocked counts as pending. A follow-up is taken — no longer open —
# once a decision's `**Source:**` cites its F<n>.
#
# ---- subcommands ----------------------------------------------------------
#
# new — the files and the branch, no worktree: refuses outside the bare layout
#   (NOT_BARE) and on an existing feature/<slug> (BRANCH_EXISTS), an
#   existing objective with the slug (OBJECTIVE_EXISTS), or an existing
#   <repo-root>/orca-<slug> (WORKTREE_EXISTS); the slug is lowercase
#   kebab-case (BAD_SLUG) and the base must name a commit (BAD_REF),
#   recorded as both the ref and its commit. An empty <base-ref> ('') is
#   the bare repository's default branch — the branch its HEAD names;
#   a detached or unset HEAD is BAD_REF. --idea names a file (`-`:
#   stdin) whose text, trailing newlines dropped, is written verbatim
#   under objective.md's `## Idea`, the file's last section; an
#   unreadable one is BAD_ARGS, before anything is written. Writes
#   objective.md, spec.md (`# Spec` and its four empty sections),
#   decisions.md (`# Decisions`), and phases.md (`# Phases`) — a file
#   that cannot be written is WRITE_ERROR and the fresh directory is
#   removed — then
#   creates feature/<slug> at the base commit — the one collision point:
#   a branch that appeared since the checks is BRANCH_EXISTS, and the
#   fresh directory is removed. Frame: rc, dir, worktree, branch, base
#   (the base commit).
#
# open — claims the objective for this session, then arrives in its
#   worktree through `worktree-item --no-provision` (created off the base
#   commit the first time, then reused or branch_resumed). Nothing is
#   provisioned here: secrets and `.orca/setup` are the caller's
#   `orca.sh provision <worktree> <arrival>` afterwards (orca:provision),
#   so the verb stays fast and quiet. The claim, by the owner's verdict
#   (obj_judge over the owner file, below):
#     no owner                      claimed
#     this session, live            kept (nothing written)
#     this session, not live        claimed (the pid is refreshed)
#     another session, live|unknown OWNED_ELSEWHERE, nothing done
#     another session, stale        stolen
#   A claim lasts as long as the session that took it: another session's
#   claim reads stale once its process is provably gone (pid and start
#   time, on this machine), and also while its process is the very one
#   this shell runs under — one Claude Code process hosts one session at
#   a time, so a claim it holds under another session id was left by a
#   conversation that ended there (/clear, /resume). A live session
#   keeps its claim however long it sits idle; the hooks module releases
#   it when the session ends (release, below).
#   No CLAUDE_CODE_SESSION_ID is NO_SESSION_ID and an archived objective
#   ARCHIVED (restore it first), both before anything is written. The
#   archived check and the claim's read and write run under the claim
#   lock (refs/orca/claim/<dir name>, below), so of two sessions opening at once
#   exactly one claims and the other reads its claim, and an open that
#   waited behind an archive is ARCHIVED; a lock held past the wait is
#   CLAIM_BUSY. A
#   claim releases every other objective this session owned, so a
#   session owns one objective at a time. Under the same lock, after
#   the claim, an objective with no spec.md gets one: objective.md's
#   text from its last `## Outcome` line on moves there, followed by an
#   empty `## Design` (spec=migrated), or the empty skeleton is written
#   when objective.md has no such line (spec=created). The moved text
#   is written to spec.md.migrating, objective.md is rewritten without
#   it, and the file is renamed to spec.md. A move that stopped in
#   between is never resumed: a spec.md.migrating already there is
#   SPEC_INTERRUPTED, its detail saying what to do by hand (delete the
#   staged file while objective.md still ends in the sections, rename
#   it to spec.md only when objective.md was already cut), and a file
#   that cannot be read or safely replaced (a symlink, not a regular
#   file) is WRITE_ERROR — nothing written on either. plan-accept,
#   phase-add, and phase-start do the same before they read anything,
#   taking the claim lock for it (CLAIM_BUSY) only while spec.md is
#   missing. Output: the objective's
#   OBJECTIVE: line (as `list`), then one frame:
#     rc, dir, claim (claimed | kept | stolen — an ended session's
#     claim taken over), spec (present | created | migrated),
#     worktree, branch,
#     base (the base commit), arrival (created | reused |
#     branch_resumed — provision's <arrival>), head
#   A branch of the objective's name that does not descend from its base
#   commit is BRANCH_FOREIGN, and a saved worktree path that exists but
#   is not a worktree root of this
#   repository on the objective's branch (another branch, a detached
#   HEAD, another repository, a plain directory) is WORKTREE_MISMATCH,
#   checked before arrival, as in phase-start. worktree-item's typed
#   failure (WORKTREE_FAILED, ...) passes through; the claim stays, and a
#   re-run continues where it stopped.
#
# release — drops a session's claims when it ends (the hooks module runs it
#   on session.end): removes the owner file of every objective of the
#   repository that names the session — --session <id>, else
#   CLAUDE_CODE_SESSION_ID (neither: NO_SESSION_ID) — archived ones
#   included. Each is re-read under that objective's claim lock and removed
#   only while it still names the session, so a claim another session took
#   meanwhile stays. Nothing to release is a no-op. Frame: rc, released (how
#   many owner files were removed).
#
# current — read-only. Frame: rc, dir (the objective whose owner names
#   this session's CLAUDE_CODE_SESSION_ID, archived ones skipped; the
#   most recently claimed should several) or `none`. NO_SESSION_ID
#   without a session id.
#
# idle — read-only: the gate for work on the objective's branch outside
#   the phase loop (/orca:review's address flow). This session owns the
#   objective (NOT_OWNER otherwise — no owner, a stale one, or another
#   session's, the detail naming the verdict), no phase is active
#   (PHASE_ACTIVE), and no phase keeps a base a commit made now would
#   fall inside: none blocked (PHASE_BLOCKED), none restarted and
#   pending (RESTART_PENDING); NO_SESSION_ID and ARCHIVED as open.
#   Frame: rc, dir, state.
#
# list — read-only. One line per objective directory, oldest first,
#   archived ones only with --all:
#     OBJECTIVE:<TAB><dir><TAB><slug><TAB><state><TAB>open:<n><TAB>pending:<n><TAB>blocked:<n><TAB>followups:<n><TAB>owner:<verdict>
#   open = open decisions, pending/blocked = phases, followups = open
#   follow-ups, owner none | mine | live | stale | unknown (open's verdict:
#   a claim this shell's process holds under another session id is
#   stale). The state is
#   derived, never stored — the first rule that holds:
#     archived    the archived file, state=landed (or no state)
#     abandoned   the archived file, state=abandoned
#     active      a phase is active
#     planning    plan/proposed.md exists and no decision is open
#     blocked     a phase is blocked
#     discussing  a decision is open, or there are no phases
#     ready       a phase is pending
#     landed      every phase done, and the branch has moved past the
#                 base commit and is merged into the trunk (the branch
#                 the repository's HEAD names) or the trunk's upstream
#                 remote-tracking ref
#     verify      every phase done, and no final verification on record
#                 covers the last one (verify-done)
#     idle        every phase done and verified
#
# digest — read-only, at most 40 lines whatever the objective's size,
#   plain text: title and outcome line (spec.md's, else objective.md's),
#   the spec (`<n> design points`, `no design points`, or `missing`
#   without a spec.md), state, worktree (clean | dirty |
#   absent | unknown, untracked files counted) and branch, decision counts with the open ones listed by id
#   and question (at most 8, the rest counted), phases done of total
#   with one line per phase (id, state, commit or blocked-on, title —
#   the active phase always, every other phase not done next, then the
#   latest done ones, at most 13 in file order, the rest counted by
#   state), the active phase's last action, the final verification on
#   record (or none), the baseline (`none`, or `<n> known red at base —
#   B1, B2`), the spec (its design points by count, then ` — changed
#   under P2, P3: replan` naming the pending and blocked phases whose
#   cited sections changed since the plan was accepted),
#   the spikes (`none`, the count, or `3 (running: S3)`),
#   open follow-ups by count, and the last report
#   entry's heading. Titles are
#   truncated to 60 bytes; nothing is quoted from a body.
#
# ---- phase subcommands ----------------------------------------------------
#
# A phase block is a phases.md entry: its `## P<n> — <title>` heading
# through its last non-blank line before the next `## ` heading. Every
# subcommand below refuses an archived objective (ARCHIVED) and changes
# nothing on any failure — but for a missing spec.md, which plan-accept
# (--check too), phase-add, and phase-start write first, as open does.
#
# plan-accept — validates plan/proposed.md (a whole phases.md: an
#   optional preamble, then phase blocks) and, without --check, installs
#   it as phases.md and removes the proposal. The rules:
#     a missing proposal                               NO_PLAN
#     a decision is open                               DECISION_OPEN
#     a phase is active                                PHASE_ACTIVE
#     a `## ` heading that is not `## P<n> — <title>`,
#       a repeated id, or a new id (one phases.md does
#       not hold) that does not continue the sequence
#       — the highest existing id + 1, then + 1, in
#       file order                                     PLAN_BAD_ID
#     a done block, or a blocked one whose `**Blocked
#       on:**` decision is not decided, dropped or not
#       byte for byte the same (trailing blank lines
#       aside)                                         PLAN_REWRITES_DONE
#     any other phase not pending, with a `**Blocked
#       on:**` line, without a Goal, or without an
#       acceptance line (`- ` under `**Acceptance:**`) PLAN_BAD_PHASE
#     a referenced decision missing or not decided     PLAN_UNDECIDED
#     a `**Spec:**` citation of a new or rewritten
#       phase that names no section of spec.md, or more
#       than one                                       PLAN_BAD_SPEC
#     a pending phase with a recorded phases/P<n>/base
#       (a restarted one) after a pending phase without
#       one — the restarted phase must run first        PLAN_BAD_ORDER
#     a pending or unblocked phase dropped after it was
#       attempted (phases/P<n>/ holds a base or round
#       state) while its work may remain — the worktree
#       dirty, or the branch moved past that base       PLAN_DROPS_WORK
#   The next id is one past the highest of phases.md's and the
#   phases/P<n>/ directories', so an id that ever held state is never
#   given again.
#   Before any of those, with --check too: spec.md, decisions.md, or
#   objective.md newer than plan/proposed.md is SPEC_CHANGED — the
#   proposal was written, and reviewed, against files that have changed
#   since, and is planned again. On install phases.md and spec-cited go
#   in together: a record that cannot be staged installs nothing, and
#   the proposal is removed only once both are in.
#   Pending phases, and blocked ones whose decision is now decided, may
#   be rewritten (same id, pending, no Blocked on line), reordered, or
#   dropped. On install, every unblocked phase the proposal keeps starts
#   over: its earlier attempt's round state (reviews/, responses/,
#   declines.md, overrides, action, notes.md, brief.md, exploration.md)
#   moves to the first free phases/P<n>/superseded/<k>/, base staying, so `rounds next`
#   answers `implement 0` against the replanned brief. Then report.md's
#   `## Blocked` (when there is a report) is rewritten from the new
#   phases.md — the phases still blocked, or `None`. Frame: rc, accepted
#   (no with --check, else yes), kept (done and still-blocked phases
#   carried over), unblocked (blocked phases whose decision is now
#   decided), restarted (the unblocked phases the proposal keeps, which
#   start over — comma-separated, or `-`), phases (the rest),
#   and for i = 1..phases, in file order: phase.<i>.id,
#   phase.<i>.title.b64, phase.<i>.acceptance; then uncited — how many
#   `Design › <point>` sections no phase of the proposal cites, done
#   phases included (a phase citing `Design` whole cites them all) —
#   and uncited.<i>.b64, each one's path. Reported, never a failure.
#
# phase-add — appends the one phase block in <block-file> to phases.md
#   under the next id (whatever id its heading carries; the frame names
#   the one given): refused while a phase is active (PHASE_ACTIVE) or a
#   decision open (DECISION_OPEN); the file must hold exactly one phase
#   block and nothing before it (PLAN_BAD_PHASE), a `## P<n> — <title>`
#   heading (PLAN_BAD_ID), `**Source:** loop` (/orca:loop) or `verify` (a
#   final verification's fix phase), pending, a Goal and an acceptance
#   line (PLAN_BAD_PHASE), every referenced decision decided
#   (PLAN_UNDECIDED), every `**Spec:**` citation one section of spec.md
#   (PLAN_BAD_SPEC); refused too while a phase is blocked (PHASE_BLOCKED)
#   or a restarted phase — pending with a recorded base — waits to run
#   (RESTART_PENDING).
#   A missing block file is NO_FILE. The new phase's row is added to
#   spec-cited, the other rows kept. Frame: rc, phase, acceptance.
#
# phase-start — pending|active -> active. Refused for a done or blocked
#   phase (PHASE_STATE), an unknown one (NO_PHASE), while another phase
#   is active (PHASE_ACTIVE), and a pending one while any phase is
#   blocked (PHASE_BLOCKED: the pass stops until the decision is made and
#   the plan redone) or a decision is open (DECISION_OPEN), and a pending
#   one with no recorded base while another pending phase has one
#   (RESTART_PENDING: a restarted phase keeps its earlier base, so it
#   runs before anything else commits), and a pending one whose
#   `**Spec:**` line cites a section spec.md no longer has, or has
#   twice (PLAN_BAD_SPEC — it stays pending; an active phase is not
#   checked, and resumes), and a pending one whose cited sections read
#   differently from when its plan was accepted (SPEC_CHANGED — it
#   stays pending until a plan is accepted again; a phase with no
#   spec-cited row, from before the record existed, is not judged). Arrives in the worktree through
#   `worktree-item --no-provision` (as open: provisioning is the caller's,
#   after this verb, and never fatal), writes
#   phases/P<n>/base — the worktree's HEAD — only when it holds no
#   commit yet, so a re-start resumes against the same base, renders
#   phases/P<n>/brief.md (the block without its State, Source, Commit,
#   and Blocked on lines; the paths of objective.md and spec.md; under
#   `## Spec` each cited section as `### <path>` and its body — a whole
#   section's `### ` points one level down — or `None.`, or for a
#   citation that does not resolve the line `Not in spec.md — renamed
#   or removed since the plan.`; then under `## Decisions` every
#   referenced decision's entry) and
#   phases/P<n>/worktree (the work tree the round engine guards), and
#   only then marks the phase active. A pending phase's
#   plan/notes/P<n>.md is copied to phases/P<n>/exploration.md when its
#   first line is exactly `# Exploration: ` plus the phase's heading text
#   (`P<n> — <title>`); with no such note — absent, a symlink, another
#   title — nothing is copied and an exploration.md already there is
#   removed. An active phase keeps the copy it has, or none. Frame: rc,
#   dir (the phase directory), phase, started (yes when it was pending,
#   no when already active), base, base_kept (yes|no), brief, exploration
#   (the copy's path, empty when there is none), worktree, branch,
#   arrival, head.
#
# phase-done — active -> done with `**Commit:** <sha>` (any name of a
#   commit, recorded in full; else BAD_REF; not active is PHASE_STATE).
#   With a recorded phases/P<n>/base, a sha equal to it or not
#   descending from it is BAD_COMMIT: the phase's own commit is past
#   its base.
#   Reads the phase's facts from `rounds facts` — the round engine's own
#   classification — before writing anything: no responses/round-0.json
#   is BAD_ROUNDS, a malformed file BAD_JSON, a gap BAD_ROUNDS.
#   Then report.md (created when absent) gets, by replacing or adding:
#     ### P<n> — <title> — <sha, 7>
#     - Decisions: D1, D3 | none
#     - Review: <reviewer(s)>, <N> rounds, Critical/High fixed <n>
#     - Fixed after the last review: <titles>        (omitted when none)
#     - Declined: <title — reason; ...>              (omitted when none)
#     - Follow-ups: F4, F5                           (omitted when none)
#     - Checks: pass[ (known red at base: B1, B2)] | fail[ — <commands>]
#   under `## Phases`; `## Blocked` rewritten from phases.md (`None`, or
#   `P<n> — waiting on D<n>: <question>` per blocked phase); the
#   phase's follow-ups under `## Follow-ups`; `## Landing` when absent.
#   The reviewer is who `rounds record reviewer` says wrote the reviews
#   (`codex`, or `codex ×2, claude ×1` when it varied); with nothing
#   recorded, the pinned `reviewer=` in .orca/config, else preflight's
#   detection (codex at the minimum version, else claude);
#   N is the reviews' count; Critical/High fixed counts a response's
#   `fixed` on a gating finding of the review it answers; fixed after
#   the last review are the `fixed` titles of a response answering the
#   last review; Declined lists declines.md's settled rulings; Checks
#   are the latest response's, with the baseline ids it names (a red
#   that is only a baseline entry's is a pass).
#   Follow-ups, in this order: the last review's `another work item`
#   findings (`out of scope · <title> — <file>`), Medium/Low findings
#   the implementer's latest word on is `declined` and no ruling settled
#   (`left unfixed (Medium|Low) · <title> — <reason>`), and the latest
#   response's followups[] (`gap · <title> — <why>`). Each line reads
#   `- F<n> · P<n> · <kind> · <title>[ — <detail>]`. Ids come from the
#   followups ledger: one already given to the same title and file is
#   reused (not added twice), a new one is the highest id in the
#   ledger or report.md + 1, so an id is never given twice.
#   `**Deliverable state:**` goes down here, never up: a phase committed
#   with red checks in its latest response, with gating findings left
#   in its last review, or with no review at all turns `verified` into
#   `unverified — P<n> (<sha, 7>) committed <why>` (an `unverified`
#   line is kept), and appends `P<n><TAB>checks|unfixed|unreviewed<TAB>
#   <sha>` to taints whatever the state was. Frame: rc, phase, commit, headline.b64 (the
#   entry's heading text), followups_added (new ids), deliverable_state
#   (verified | unverified), report.
#
# phase-block — active -> blocked with `**Blocked on:** <D>` (the
#   decision must exist: NO_DECISION; not active is PHASE_STATE), then
#   report.md's `## Blocked` rewritten as phase-done does (report.md
#   created when absent). Every later pending phase waits behind it.
#   Frame: rc, phase, blocked_on, waiting (pending phases after it).
#
# verify-done — records the final verification of the branch tip, run
#   once every phase is done (not so: PHASE_STATE; no phase at all:
#   NO_PHASE), and spec.md's hash in spec-verified, so a spec that
#   changes afterwards makes the verification stale (state `verify`,
#   never `idle`): report.md's `**Final verification:**` line set to
#   `pass after <P> (<sha, 7>)` or `fail after <P> (<sha, 7>) — <why>`,
#   <P> the last phase, <sha> the branch tip (GIT_ERROR when it cannot
#   be read). A fail needs <why> (BAD_ARGS), appends
#   `final<TAB>verify-fail<TAB><tip>` to taints, and turns a `verified`
#   deliverable state into `unverified — final verification failed after
#   <P> (<sha, 7>): <why>`. A pass restores an `unverified` state to
#   `verified` when taints exists and every line's kind is checks or
#   verify-fail — red checks a phase committed over and a failed
#   verification are what a passing one re-checks — and keeps one
#   history line under it: `(was <the unverified value>; restored by
#   final verification after <P> (<sha, 7>))`. Any other kind (unfixed,
#   unreviewed, archive, legacy) is permanent, and no taints file means
#   no restore. The line ends the derived `verify` state
#   until a phase is added after <P>. Frame: rc, result, phase, tip,
#   deliverable_state, restored (yes | no), report.
#
# baseline add — appends `B<n><TAB><description><TAB><reason>` to
#   <dir>/baseline, <n> one past the highest id there (from B1; ids are
#   never reused), control bytes in both arguments as spaces. An empty
#   description or reason is BAD_ARGS; refused on an archived objective
#   (ARCHIVED). Frame: rc, id, wrote (baseline).
#
# decision-add — appends one decisions.md entry under the next id: the
#   input (<file>, or `-` for stdin; a missing file is NO_FILE) is one
#   entry whose first non-blank line is `## — <question>`, with no id;
#   the verb makes it `## D<n> — <question>`, <n> one past the highest
#   `## D<n>` in decisions.md (D1 in an empty or absent one), and appends
#   it after one blank line. Refused (BAD_ENTRY, nothing written) when
#   the first line is not that heading, another `## ` heading follows,
#   or the entry's first `**State:**` line is missing or not open,
#   decided, or deferred; on an archived objective, ARCHIVED. Settling or
#   editing an existing entry stays an in-place edit. Frame: rc, id,
#   wrote (decisions.md).
#
# ---- spike subcommands ----------------------------------------------------
#
# A spike is a question and a timebox, worked in a scratch worktree that
# is thrown away: <repo-root>/.orca/spikes/<objective dir name>-S<n>,
# detached, never on the objective's branch. That path is always built
# from the objective's directory and the id, never read from a file.
#
# spike-start — opens spike S<n> and its scratch worktree. <minutes> is
#   the timebox, an integer from 1 to 120 (BAD_ARGS) — recorded, never
#   enforced; the question is the file's text (`-`: stdin; a missing
#   file is NO_FILE; a relative path is the caller's, read from the
#   directory the verb was run in), leading and trailing blank lines
#   dropped, empty is BAD_ARGS. Refused on an archived objective (ARCHIVED) and on one
#   without its header (BAD_DIR); open decisions, an active or blocked
#   phase, and the owner are no gate — a spike never touches the
#   branch. <n> is one past the highest S<n> among spikes/S*.md,
#   spikes/S*.draft.md, and the scratch worktrees of this objective, so
#   an id is never given twice (none past S999999, a spikes/ or
#   .orca/spikes/ that cannot be listed, or a file or directory already
#   at the new id's paths: WRITE_ERROR, nothing written). The
#   worktree is added detached at the
#   objective's branch tip, or at its base commit when the branch is
#   gone (one retry on a lock-shaped failure, then WORKTREE_FAILED with
#   nothing written and whatever checkout the failed add left removed;
#   spikes/, .orca/, or .orca/spikes/ as a symlink is WRITE_ERROR); uncommitted work in the objective's own worktree is
#   not in it. Then spikes/S<n>.md is written: the header (`State:
#   running`, the commit, `<minutes>m`, the start in UTC) and
#   `## Question`; its heading's title is the question's first line, at
#   most 100 bytes. Runs under the claim lock (CLAIM_BUSY). Frame: rc, id
#   (S<n>), spike (spikes/S<n>.md), draft (spikes/S<n>.draft.md, for the
#   agent to write), worktree, commit, minutes.
#
# spike-end — closes spike <S> (NO_SPIKE when spikes/<S>.md is missing,
#   not a regular file in a real spikes/ directory, or without a State;
#   BAD_ARGS for an id that is not S<n>) and removes its scratch
#   worktree; runs on an archived objective too, since it only cleans.
#   Runs under the claim lock from its first read to its last removal
#   (CLAIM_BUSY): of two ends, or an end and an archive, the second sees
#   what the first wrote. Without --abandon the draft must be a regular
#   file (NO_FINDINGS) whose first `**Verdict:**` line reads yes, no,
#   partial, or inconclusive and whose first `**Answer:**` line has text
#   — spaces and tabs around a value do not count, and a later line
#   never stands in for an empty first one (BAD_FINDINGS); the findings
#   are judged before anything is touched, so on either failure nothing
#   changes, the worktree included. Then spikes/<S>.md is rewritten: `State` done (abandoned
#   with --abandon), `**Ended:**`, for a done one `**Verdict:**` and
#   `**Answer:**` after the header lines, `## Question` kept, then the
#   draft from its first `## ` heading on (with --abandon whatever draft
#   there is, or nothing) — rendered whole beside the file and renamed
#   over it, WRITE_ERROR with nothing changed when that fails; the draft
#   is removed. The scratch worktree goes with `git worktree remove
#   --force` — a dirty one too — and by nothing else: only a real
#   directory whose resolved path is still
#   <repo-root>/.orca/spikes/<name>, no symlink on the way, is handed to
#   git, and nothing is deleted by hand. One that stays is a
#   `REMOVE_FAILED:<TAB><path>` line and removed=no. A spike already
#   done or abandoned is not rewritten: a draft still beside it is
#   removed unread, its worktree is swept the same way, and the frame
#   says ended=no, with the verdict its header
#   carries (`-` for an abandoned one). Frame: rc, id, ended (yes
#   | no), state (done | abandoned), verdict (or `-`), removed (yes | no
#   | absent — there was none), spike.
#
# ---- archive subcommands --------------------------------------------------
#
# archive — retires the objective, landed or not; the directory stays.
#   Runs under the claim lock, taken before any check (CLAIM_BUSY while
#   another holds it), like open's claim and unarchive. Refused (nothing done) while another session's
#   claim reads live or unknown (OWNED_ELSEWHERE; this session's own or
#   a stale one, by open's verdict, passes),
#   and when the worktree is not this repository's, has another branch
#   checked out, holds this shell's current directory, or the branch is
#   checked out anywhere else (WORKTREE_IN_USE). It is landed when the
#   worktree is clean (or absent) and the branch moved past its base and
#   is merged into the trunk — the derived `landed` test; anything else
#   needs --abandon (NOT_LANDED without it). Then, in order: when the
#   worktree is dirty and no unfinished phase has a recorded base (whose
#   review would cover the work), report.md's `**Deliverable state:**`
#   goes down to `unverified — uncommitted work set aside by archive
#   outside any phase, never checked or reviewed` (report.md created when
#   absent; an unverified line is kept) and taints gains
#   `archive<TAB>archive<TAB><tip|->`; the
#   worktree's uncommitted work becomes one `wip: <slug> — set aside,
#   partial work` commit on the branch, the branch tip is kept at
#   refs/orca/archive/<slug> (a hidden ref, so `git gc` keeps it), the
#   decision is written to `archiving` before anything is removed:
#     state=landed|abandoned  date=<iso>  tip=<sha|->  note=<text, one line>
#   then the worktree is removed (never --force: git re-checks it), the
#   branch deleted, the owner file removed, and `archiving` becomes
#   `archived`. Once the worktree is gone the objective's spikes are
#   swept: every spikes/S<n>.md still `running` becomes `abandoned` with
#   its `**Ended:**`, and every scratch worktree of the objective is
#   removed as spike-end removes one — a symlinked spikes/ or draft is
#   left alone, and a failure there never fails the archive. An
#   interruption anywhere after `archiving` is written
#   leaves it in place: open and every phase subcommand refuse it
#   (ARCHIVED), list counts it archived, and re-running archive finishes
#   from it without judging the gate again — a dirty worktree salvaged
#   once more, a branch that moved since kept at its new tip — while
#   unarchive restores from it like from `archived`. An archived
#   objective is a no-op. Frame: rc, dir, state, tip, ref (the kept ref,
#   or `-` with no branch), salvaged (committed | clean | no-worktree |
#   resumed), worktree (removed | absent), branch
#   (removed | absent), already (no; yes for the no-op, with dir, state,
#   tip only).
#
# unarchive — under the claim lock (CLAIM_BUSY), recreates the branch at refs/orca/archive/<slug> (else the
#   recorded tip, when that commit survives; NO_ARCHIVE when neither
#   does), removes `archived`, then drops the ref. A branch of that name
#   at another commit is BRANCH_EXISTS; at the same commit it is kept.
#   The worktree is not re-added — the next `open` arrives through
#   worktree-item (branch_resumed), and its caller provisions it. Nothing
#   archived is a no-op. Frame:
#   rc, dir, restored (yes | no), branch (restored | exists | none — no
#   tip was ever kept), tip.
#
# any subcommand:
#   FAIL:<TAB><reason><TAB><detail>    exit 1
#     reasons: BAD_ARGS BAD_DIR BAD_SLUG BAD_REF NOT_GIT OLD_GIT NOT_BARE
#              BRANCH_EXISTS OBJECTIVE_EXISTS WORKTREE_EXISTS
#              NO_SESSION_ID ARCHIVED OWNED_ELSEWHERE CLAIM_BUSY
#              NO_PLAN NO_FILE NO_PHASE NO_DECISION DECISION_OPEN
#              PHASE_ACTIVE PHASE_STATE PHASE_BLOCKED PLAN_BAD_ID
#              PLAN_BAD_PHASE PLAN_REWRITES_DONE PLAN_UNDECIDED PLAN_BAD_SPEC SPEC_CHANGED
#              PLAN_DROPS_WORK PLAN_BAD_ORDER RESTART_PENDING NOT_OWNER
#              BAD_ROUNDS BAD_JSON
#              NOT_LANDED WORKTREE_IN_USE WORKTREE_MISMATCH BRANCH_FOREIGN
#              NO_ARCHIVE BAD_ENTRY BAD_COMMIT SPEC_INTERRUPTED
#              NO_SPIKE NO_FINDINGS BAD_FINDINGS WORKTREE_FAILED
#              WRITE_ERROR GIT_ERROR, and worktree-item's own
#
# Sourced by orca.sh with the verb arguments in place; lib.sh is already
# loaded.

obj_spec_skeleton='# Spec

## Outcome

## Non-goals

## Constraints

## Design
'
objective_usage="usage: orca.sh objective new <repo> <slug> <base-ref> [--idea <file>|-] | open <dir> | release <repo> [--session <id>] | current <repo> | idle <dir> | list <repo> [--all] | digest <dir> | plan-accept <dir> [--check] | phase-add <dir> <block-file> | phase-start <dir> <P> | phase-done <dir> <P> <sha> | phase-block <dir> <P> <D> | verify-done <dir> pass|fail [<why>] | baseline <dir> add <description> <reason> | decision-add <dir> <file|-> | spike-start <dir> <minutes> <question-file|-> | spike-end <dir> <S> [--abandon] | archive <dir> [--abandon] [--note <text>] | unarchive <dir>"
obj_tab='	'

# ---- repository and directory resolution ----------------------------------

obj_resolve_repo() { # <path> — sets common_dir, repo_root, is_bare
  [ -d "$1" ] || fail BAD_ARGS "not a directory: $1"
  cd "$1" 2>/dev/null || fail BAD_ARGS "cannot enter $1"
  resolve_repo
  # Canonical, so a directory built from it compares equal to a
  # canonicalized <dir> argument.
  repo_root="$(canonicalize "$repo_root")"
}

obj_require_dir() { # <dir> — sets obj_dir (canonical) and resolves its repository
  local canon parent
  is_run_dir "$1" || fail BAD_DIR "'$1' is not an absolute, existing directory inside a .orca/"
  canon="$(canonicalize "$1")"
  parent="$(dirname "$canon")"
  [ "${parent##*/}" = objectives ] && [ "$(basename "$(dirname "$parent")")" = .orca ] \
    || fail BAD_DIR "'$1' is not a directory directly under a .orca/objectives/"
  obj_is_objective_name "${canon##*/}" \
    || fail BAD_DIR "'$1' is not named <YYYYMMDD-HHMMSS>-<slug>"
  [ -f "$canon/objective.md" ] || fail BAD_DIR "'$1' has no objective.md"
  obj_dir="$canon"
  obj_resolve_repo "$(dirname "$(dirname "$parent")")"
}

obj_slug_of() { # <dir> — the slug: the directory name past its timestamp
  local name="${1##*/}"
  printf '%s' "${name#[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9]-}"
}

obj_is_objective_name() { # <name> — <YYYYMMDD-HHMMSS>-<slug>
  [[ $1 =~ ^[0-9]{8}-[0-9]{6}-[a-z0-9]+(-[a-z0-9]+)*$ ]]
}

# obj_dirs — every objective directory of the resolved repository, one
# per line, oldest first (timestamped names sort chronologically).
obj_dirs() {
  local d
  for d in "$repo_root/.orca/objectives"/*; do
    [ -d "$d" ] && [ -f "$d/objective.md" ] && obj_is_objective_name "${d##*/}" && printf '%s\n' "$d"
  done
}

obj_session() { # sets obj_sid from the environment, or fails NO_SESSION_ID
  obj_sid="${CLAUDE_CODE_SESSION_ID:-}"
  [ -n "$obj_sid" ] || fail NO_SESSION_ID "CLAUDE_CODE_SESSION_ID is not set — objectives are owned by a Claude Code session; run this from one"
}

# ---- file readers ---------------------------------------------------------

# obj_header <file> <key> — the first `**<key>:**` line's value, outer
# backticks stripped; empty when absent.
obj_header() {
  [ -f "$1" ] || return 0
  LC_ALL=C awk -v key="**$2:** " '
    index($0, key) == 1 {
      v = substr($0, length(key) + 1)
      sub(/^ +/, "", v); sub(/ +$/, "", v)
      if (v ~ /^`.*`$/) v = substr(v, 2, length(v) - 2)
      print v
      exit
    }' "$1"
}

# obj_entries <file> <D|P> — one TSV row per entry:
#   id<TAB>state<TAB>commit<TAB>blocked-on<TAB>source<TAB>title
# empty fields as `-` (a tab-split read would collapse them), tabs and
# CRs in values as spaces.
obj_entries() {
  [ -f "$1" ] || return 0
  LC_ALL=C awk -v kind="$2" '
    function flush() {
      if (id != "") print id "\t" val("State") "\t" val("Commit") "\t" val("Blocked on") "\t" val("Source") "\t" title
      id = ""; split("", seen)
    }
    function val(k) { return (k in seen && seen[k] != "") ? seen[k] : "-" }
    function first(s) { sub(/^ +/, "", s); sub(/[ ,;].*$/, "", s); return s }
    { gsub(/[\t\r]/, " ") }
    $0 ~ ("^## " kind "[1-9][0-9]* — ") {
      flush()
      rest = substr($0, 4)
      id = rest; sub(/ .*$/, "", id)
      title = rest; sub(/^[^ ]+ — /, "", title); sub(/ +$/, "", title)
      if (title == "") title = "-"
      next
    }
    /^## / { flush(); next }
    id != "" && match($0, /^\*\*[A-Za-z ]+:\*\* ?/) {
      k = substr($0, 3); sub(/:\*\*.*$/, "", k)
      if (k in seen) next
      v = substr($0, RLENGTH + 1); sub(/ +$/, "", v)
      seen[k] = (k == "Source") ? v : first(v)
    }
    END { flush() }' "$1"
}

# obj_followups <dir> — the F ids listed under report.md's ## Follow-ups,
# one per line.
obj_followups() {
  [ -f "$1/report.md" ] || return 0
  LC_ALL=C awk '
    /^## / { inside = ($0 ~ /^## Follow-ups *$/); next }
    inside && match($0, /^- F[1-9][0-9]*( |$)/) { id = substr($0, 3, RLENGTH - 2); sub(/ $/, "", id); print id }
  ' "$1/report.md"
}

# obj_last_entry <dir> — the last `### ` heading under report.md's
# ## Phases, without its marker; empty when none.
obj_last_entry() {
  [ -f "$1/report.md" ] || return 0
  LC_ALL=C awk '
    /^## / { inside = ($0 ~ /^## Phases *$/); next }
    inside && /^### / { last = substr($0, 5) }
    END { gsub(/[\t\r]/, " ", last); print last }
  ' "$1/report.md"
}

# ---- derived facts --------------------------------------------------------

# obj_load <dir> — reads the objective's files once and sets:
#   obj_decisions obj_phases   obj_entries rows
#   obj_open obj_decided obj_deferred         decision counts
#   obj_total obj_done obj_active obj_blocked obj_pending   phase counts
#   obj_active_id              the first active phase, or empty
#   obj_last_id                the last phase in file order, or empty
#   obj_verification           report.md's `**Final verification:**` value
#   obj_followups_open         open follow-ups
#   obj_branch obj_base_commit obj_worktree   from objective.md's header
#   obj_state                  the derived state
obj_load() {
  local dir="$1" id state source cited="" fid
  obj_decisions="$(obj_entries "$dir/decisions.md" D)"
  obj_phases="$(obj_entries "$dir/phases.md" P)"
  obj_open=0 obj_decided=0 obj_deferred=0
  obj_total=0 obj_done=0 obj_active=0 obj_blocked=0 obj_pending=0 obj_active_id="" obj_last_id=""
  while IFS="$obj_tab" read -r id state _ _ source _; do
    [ -n "$id" ] || continue
    case "$state" in
      decided) obj_decided=$((obj_decided + 1)) ;;
      deferred) obj_deferred=$((obj_deferred + 1)) ;;
      *) obj_open=$((obj_open + 1)) ;;
    esac
    cited="$cited $(printf '%s' "$source" | grep -oE 'F[1-9][0-9]*' | tr '\n' ' ')"
  done <<EOF
$obj_decisions
EOF
  while IFS="$obj_tab" read -r id state _; do
    [ -n "$id" ] || continue
    obj_total=$((obj_total + 1))
    obj_last_id="$id"
    case "$state" in
      done) obj_done=$((obj_done + 1)) ;;
      active)
        obj_active=$((obj_active + 1))
        [ -n "$obj_active_id" ] || obj_active_id="$id" ;;
      blocked) obj_blocked=$((obj_blocked + 1)) ;;
      *) obj_pending=$((obj_pending + 1)) ;;
    esac
  done <<EOF
$obj_phases
EOF
  obj_followups_open=0
  while IFS= read -r fid; do
    [ -n "$fid" ] || continue
    in_list "$fid" "$cited" || obj_followups_open=$((obj_followups_open + 1))
  done <<EOF
$(obj_followups "$dir" | LC_ALL=C sort -u)
EOF
  obj_branch="$(obj_header "$dir/objective.md" Branch)"
  obj_base_commit="$(obj_header "$dir/objective.md" "Base commit")"
  obj_worktree="$(obj_header "$dir/objective.md" Worktree)"
  obj_verification="$(obj_header "$dir/report.md" "Final verification")"
  obj_derive_state "$dir"
}

# obj_verified <dir> — the final verification on record covers the last phase:
# report.md's `**Final verification:** <pass|fail> after <P> (<sha>)`
# names obj_last_id. A phase added since makes it stale, and so does a
# spec.md that changed since (spec-verified).
obj_verified() {
  local rec="$1/spec-verified" now
  [[ $obj_verification =~ ^(pass|fail)\ after\ (P[1-9][0-9]*)( |$) ]] || return 1
  [ "${BASH_REMATCH[2]}" = "$obj_last_id" ] || return 1
  # ... and the spec it judged: spec-verified holds spec.md's hash as
  # verify-done saw it. No such file is a verification from before the
  # record existed, and stands; one that cannot be read, or a spec that
  # hashes differently, makes the verification stale.
  [ -e "$rec" ] || [ -L "$rec" ] || return 0
  [ -f "$rec" ] && [ ! -L "$rec" ] && [ -f "$1/spec.md" ] || return 1
  now="$(git hash-object "$1/spec.md" 2>/dev/null)" && [ -n "$now" ] || return 1
  [ "$(head -1 "$rec" 2>/dev/null)" = "$now" ]
}

# obj_marker <dir> — the archive marker: `archived` once an archive
# finished, else `archiving` while one is under way or was interrupted
# (written before anything is removed); empty when neither exists.
obj_marker() {
  if [ -e "$1/archived" ]; then
    printf '%s/archived' "$1"
  elif [ -e "$1/archiving" ]; then
    printf '%s/archiving' "$1"
  fi
}

obj_archived_state() { # <dir> — archived | abandoned, from the archive marker
  if [ "$(lease_owner_field "$(obj_marker "$1")" state)" = abandoned ]; then
    printf 'abandoned'
  else
    printf 'archived'
  fi
}

# obj_landed — the branch moved past its base commit and is merged into
# the trunk, or into the trunk's upstream remote-tracking ref
# (<trunk>@{upstream}, when it resolves): landed on the remote before the
# local trunk is pulled.
obj_landed() {
  local trunk tip up
  [ -n "$obj_branch" ] || return 1
  trunk="$(git --git-dir="$common_dir" symbolic-ref --short HEAD 2>/dev/null)" || return 1
  [ -n "$trunk" ] && [ "$trunk" != "$obj_branch" ] || return 1
  tip="$(git --git-dir="$common_dir" rev-parse -q --verify "refs/heads/$obj_branch^{commit}" 2>/dev/null)" || return 1
  [ "$tip" != "$obj_base_commit" ] || return 1
  git --git-dir="$common_dir" merge-base --is-ancestor "$tip" "refs/heads/$trunk" 2>/dev/null && return 0
  up="$(git --git-dir="$common_dir" rev-parse -q --verify "$trunk@{upstream}^{commit}" 2>/dev/null)" || return 1
  git --git-dir="$common_dir" merge-base --is-ancestor "$tip" "$up" 2>/dev/null
}

obj_derive_state() { # <dir> — sets obj_state; the first rule that holds
  local dir="$1"
  if [ -n "$(obj_marker "$dir")" ]; then
    obj_state="$(obj_archived_state "$dir")"
  elif [ "$obj_active" -gt 0 ]; then
    obj_state=active
  elif [ -f "$dir/plan/proposed.md" ] && [ "$obj_open" -eq 0 ]; then
    obj_state=planning
  elif [ "$obj_blocked" -gt 0 ]; then
    obj_state=blocked
  elif [ "$obj_open" -gt 0 ] || [ "$obj_total" -eq 0 ]; then
    obj_state=discussing
  elif [ "$obj_pending" -gt 0 ]; then
    obj_state=ready
  elif obj_landed; then
    obj_state=landed
  elif ! obj_verified "$dir"; then
    obj_state=verify
  else
    obj_state=idle
  fi
}

# This shell's session process (lease_session_pid), looked up once:
# obj_self_load assigns it in the calling shell, as lease_machine_load
# does the machine, so a loop of $(obj_judge ...) subshells inherits it.
obj_self_pid=""
obj_self_load() {
  [ -n "$obj_self_pid" ] || obj_self_pid="$(lease_session_pid)"
}

# obj_judge <owner-file> — lease_verdict's line, except that another
# session's live claim whose process is this shell's own session process
# reads stale: one Claude Code process hosts one session at a time, so
# the session that claimed it ended there (/clear, /resume) and the
# process went on under another id. Judged only with a session id to
# compare against.
obj_judge() {
  local owner="$1" verdict session
  verdict="$(lease_verdict "$owner")"
  if [ "${verdict%%"$obj_tab"*}" = live ] && [ -n "${CLAUDE_CODE_SESSION_ID:-}" ]; then
    session="$(lease_owner_field "$owner" session)"
    if [ "$session" != "$CLAUDE_CODE_SESSION_ID" ]; then
      obj_self_load
      [ "$(lease_owner_field "$owner" pid)" != "$obj_self_pid" ] || verdict="stale${verdict#live}"
    fi
  fi
  printf '%s' "$verdict"
}

# obj_owner_verdict <dir> — none | mine | live | stale | unknown
obj_owner_verdict() {
  local owner="$1/owner" session
  if [ ! -e "$owner" ]; then
    printf 'none'
    return
  fi
  session="$(lease_owner_field "$owner" session)"
  if [ -n "$session" ] && [ "$session" = "${CLAUDE_CODE_SESSION_ID:-}" ]; then
    printf 'mine'
    return
  fi
  obj_judge "$owner" | cut -f1
}

obj_line() { # <dir> — the OBJECTIVE: line; obj_load must have run for <dir>
  printf 'OBJECTIVE:\t%s\t%s\t%s\topen:%s\tpending:%s\tblocked:%s\tfollowups:%s\towner:%s\n' \
    "$1" "$(obj_slug_of "$1")" "$obj_state" "$obj_open" "$obj_pending" "$obj_blocked" \
    "$obj_followups_open" "$(obj_owner_verdict "$1")"
}

# ---- writers --------------------------------------------------------------

# obj_write <path> — stdin to <path> atomically (temp file + rename);
# a target that is a symlink or not a regular file is WRITE_ERROR. Fed
# by a pipeline it runs in a subshell, whose `fail` ends only that
# subshell: every `... | obj_write` is followed by `|| exit 1`, so the
# verb stops there (the FAIL line is already printed).
obj_write() {
  local target="$1" tmp
  if [ -L "$target" ] || { [ -e "$target" ] && [ ! -f "$target" ]; }; then
    fail WRITE_ERROR "$target is a symlink or not a regular file — nothing written"
  fi
  tmp="$(mktemp "$(dirname "$target")/.obj.XXXXXX" 2>/dev/null)" \
    || fail WRITE_ERROR "could not create a temp file beside $target"
  if ! cat >"$tmp" 2>/dev/null || ! mv -f "$tmp" "$target" 2>/dev/null; then
    rm -f "$tmp" 2>/dev/null
    fail WRITE_ERROR "could not write $target"
  fi
}

obj_write_owner() { # <dir>
  local pid
  pid="$(lease_session_pid)"
  {
    printf 'session=%s\n' "$obj_sid"
    printf 'host=%s\n' "$(hostname)"
    printf 'machine=%s\n' "$(lease_machine)"
    printf 'pid=%s\n' "$pid"
    printf 'pidstart=%s\n' "$(ps -o lstart= -p "$pid" 2>/dev/null)"
    printf 'taken=%s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')"
  } | obj_write "$1/owner" || exit 1
}

# obj_release_others <dir> — drop this session's claim on every other
# objective of the repository.
obj_release_others() {
  local d
  while IFS= read -r d; do
    [ -n "$d" ] && [ "$d" != "$1" ] || continue
    [ -f "$d/owner" ] && [ "$(lease_owner_field "$d/owner" session)" = "$obj_sid" ] \
      && rm -f "$d/owner"
  done <<EOF
$(obj_dirs)
EOF
}

# ---- the claim lock -------------------------------------------------------
# Every check-then-write of `owner` (open's claim, archive's gate and
# removal, unarchive) runs under the claim lock, so two sessions opening
# one objective at once cannot both read "no owner" and both claim it.
# The lock is a ref, refs/orca/claim/<YYYYMMDD-HHMMSS>-<slug>, pointing
# at a blob that names its holder — `<machine><TAB><pid><TAB><lstart>`,
# this orca.sh process. Every change to it is a compare-and-swap by
# `git update-ref <ref> <new> <old>`, which git applies only while the
# ref still holds <old>:
#   take     <old> empty — only while no lock exists
#   recover  <old> the stale holder's blob — a holder on this machine whose
#            process is gone (or whose pid was reused); of several
#            contenders that judged it stale, exactly one swaps, and a
#            lock taken since is never replaced
#   release  `update-ref -d <ref> <mine>` — only while it is still ours
# A live or unreadable holder is waited on, up to ORCA_OBJ_LOCK_TRIES
# checks 0.2 s apart (default 50), then CLAIM_BUSY. The holder releases
# it on exit, whatever the exit.

obj_lock_target() {
  printf '%s\t%s\t%s' "$(lease_machine)" "$$" "$(ps -o lstart= -p "$$" 2>/dev/null)"
}

obj_lock_stale() { # <target> — exit 0 iff it names a gone process on this machine
  local machine pid start rest
  machine="${1%%"$obj_tab"*}"; rest="${1#*"$obj_tab"}"
  pid="${rest%%"$obj_tab"*}"; start="${rest#*"$obj_tab"}"
  [ "$machine" = "$(lease_machine)" ] && [[ $pid =~ ^[0-9]+$ ]] || return 1
  kill -0 "$pid" 2>/dev/null || return 0
  [ "$(ps -o lstart= -p "$pid" 2>/dev/null)" != "$start" ]
}

obj_lock_ref() { printf 'refs/orca/claim/%s' "${obj_dir##*/}"; }

obj_lock() {
  local ref mine blob held text="" tries=0 max="${ORCA_OBJ_LOCK_TRIES:-50}"
  [[ $max =~ ^[1-9][0-9]{0,3}$ ]] || max=50
  ref="$(obj_lock_ref)"
  mine="$(obj_lock_target)"
  blob="$(printf '%s' "$mine" | git --git-dir="$common_dir" hash-object -w --stdin 2>/dev/null)" || blob=""
  is_marker "$blob" || fail GIT_ERROR "could not write the claim lock's holder blob — nothing done"
  while ! git --git-dir="$common_dir" update-ref "$ref" "$blob" "" 2>/dev/null; do
    held="$(git --git-dir="$common_dir" rev-parse -q --verify "$ref" 2>/dev/null)" || held=""
    if [ -n "$held" ]; then
      text="$(git --git-dir="$common_dir" cat-file blob "$held" 2>/dev/null)" || text=""
      if [ -n "$text" ] && obj_lock_stale "$text"; then
        # The swap succeeds only while the ref still holds the stale blob.
        git --git-dir="$common_dir" update-ref "$ref" "$blob" "$held" 2>/dev/null && break
      fi
    fi
    tries=$((tries + 1))
    [ "$tries" -lt "$max" ] \
      || fail CLAIM_BUSY "another claim or archive of $obj_dir is in progress (held by $(printf '%s' "${text:-unknown}" | tr '\t' ' ')) — retry once it is done; nothing done"
    sleep 0.2
  done
  obj_lock_held="$ref" obj_lock_blob="$blob"
  trap obj_unlock EXIT
}

obj_unlock() {
  [ -n "${obj_lock_held:-}" ] || return 0
  git --git-dir="$common_dir" update-ref -d "$obj_lock_held" "$obj_lock_blob" 2>/dev/null
  obj_lock_held=""
}

# obj_claim <dir> — sets obj_claim to claimed | kept | stolen. Runs
# under the claim lock (obj_open).
obj_claim() {
  local dir="$1" owner="$1/owner" session verdict
  if [ ! -e "$owner" ]; then
    obj_claim=claimed
  else
    session="$(lease_owner_field "$owner" session)"
    if [ -n "$session" ] && [ "$session" = "$obj_sid" ]; then
      verdict="$(lease_verdict "$owner")"
      if [ "${verdict%%"$obj_tab"*}" = live ]; then
        obj_claim=kept
        obj_release_others "$dir"
        return
      fi
      obj_claim=claimed
    else
      verdict="$(obj_judge "$owner")"
      case "${verdict%%"$obj_tab"*}" in
        stale) obj_claim=stolen ;;
        *)
          fail OWNED_ELSEWHERE "$dir is owned by session ${session:-unknown} ($(printf '%s' "$verdict" | tr '\t' ' ')) — one session drives an objective at a time; nothing done" ;;
      esac
    fi
  fi
  obj_write_owner "$dir"
  obj_release_others "$dir"
}

# ---- subcommands ----------------------------------------------------------

# obj_new_undo <dir> — a skeleton file could not be written (obj_write
# printed the FAIL line): the fresh directory goes, so nothing of a
# half-made objective holds the slug.
obj_new_undo() {
  rm -rf "$1" 2>/dev/null
  exit 1
}

obj_new() { # <repo> <slug> <base-ref> [--idea <file>|-]
  local slug="$2" base="$3" base_commit stamp dir wt branch d idea=""
  if [ $# -eq 5 ]; then
    [ "$4" = --idea ] || fail BAD_ARGS "$objective_usage"
    if [ "$5" = - ]; then
      idea="$(cat)" || fail BAD_ARGS "could not read the idea from stdin"
    else
      [ -f "$5" ] && [ -r "$5" ] || fail BAD_ARGS "idea file '$5' is not a readable file"
      idea="$(cat -- "$5")" || fail BAD_ARGS "could not read idea file '$5'"
    fi
  fi
  [[ $slug =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] && [ "${#slug}" -le 60 ] \
    || fail BAD_SLUG "'$slug' is not a lowercase kebab-case slug of at most 60 characters"
  obj_resolve_repo "$1"
  [ "$is_bare" = true ] \
    || fail NOT_BARE "conventional checkout at $repo_root — objectives need the bare-with-worktrees layout; run /orca:init to convert"
  if [ -z "$base" ]; then
    # No base named: the bare repository's default branch, resolved here
    # so no caller has to point git at the bare directory itself.
    base="$(git --git-dir="$common_dir" symbolic-ref -q --short HEAD 2>/dev/null)" && [ -n "$base" ] \
      || fail BAD_REF "no base named and the repository's HEAD names no branch — name the branch the objective builds on"
  fi
  base_commit="$(git --git-dir="$common_dir" rev-parse -q --verify "$base^{commit}" 2>/dev/null)" \
    || fail BAD_REF "'$base' does not name a commit in this repository"
  branch="feature/$slug"
  wt="$repo_root/orca-$slug"
  while IFS= read -r d; do
    [ -n "$d" ] && [ "$(obj_slug_of "$d")" = "$slug" ] \
      && fail OBJECTIVE_EXISTS "an objective with slug '$slug' already exists: $d"
  done <<EOF
$(obj_dirs)
EOF
  git --git-dir="$common_dir" rev-parse -q --verify "refs/heads/$branch" >/dev/null 2>&1 \
    && fail BRANCH_EXISTS "$branch already exists — branches are shared with runs and never reused; pick another slug"
  { [ -e "$wt" ] || [ -L "$wt" ]; } \
    && fail WORKTREE_EXISTS "$wt already exists — pick another slug"
  if [ -L "$repo_root/.orca" ] || [ -L "$repo_root/.orca/objectives" ]; then
    fail WRITE_ERROR "$repo_root/.orca or its objectives/ is a symlink — nothing written"
  fi
  mkdir -p "$repo_root/.orca/objectives" 2>/dev/null \
    || fail WRITE_ERROR "could not create $repo_root/.orca/objectives"
  stamp="$(date '+%Y%m%d-%H%M%S')"
  dir="$repo_root/.orca/objectives/$stamp-$slug"
  mkdir "$dir" 2>/dev/null || fail WRITE_ERROR "could not create $dir"
  [ -z "$idea" ] || idea=$'\n'"$idea"$'\n'
  # shellcheck disable=SC2016  # the backticks are markdown, not expansions
  printf '# %s\n\n**Base:** `%s`\n**Base commit:** `%s`\n**Branch:** `%s`\n**Worktree:** `%s`\n\n## Idea\n%s' \
    "$slug" "$base" "$base_commit" "$branch" "$wt" "$idea" | obj_write "$dir/objective.md" || obj_new_undo "$dir"
  printf '%s' "$obj_spec_skeleton" | obj_write "$dir/spec.md" || obj_new_undo "$dir"
  printf '# Decisions\n' | obj_write "$dir/decisions.md" || obj_new_undo "$dir"
  printf '# Phases\n' | obj_write "$dir/phases.md" || obj_new_undo "$dir"
  # The branch is born here, at the base, owned by this objective: git
  # creates a ref only while none exists, so a branch made since the
  # check above loses nothing but this objective's fresh directory.
  if ! git --git-dir="$common_dir" branch "$branch" "$base_commit" >/dev/null 2>&1; then
    rm -rf "$dir"
    fail BRANCH_EXISTS "$branch appeared while the objective was being created — pick another slug; nothing kept"
  fi
  emit_frame rc=0 "dir=$dir" "worktree=$wt" "branch=$branch" "base=$base_commit"
}

# obj_spec_file <dir> — the file holding the objective's outcome,
# non-goals, and constraints: spec.md when it is a regular file, else
# objective.md (an objective from before the split, not yet migrated).
obj_spec_file() {
  if [ -f "$1/spec.md" ]; then printf '%s' "$1/spec.md"; else printf '%s' "$1/objective.md"; fi
}

# obj_legacy_tail — stdin is an objective.md: its text from the last
# `## Outcome` line to the end, trailing blank lines dropped; empty when
# it has no such line. obj_legacy_head — the text before that line,
# trailing blank lines dropped.
obj_legacy_tail() {
  LC_ALL=C awk '
    { line[NR] = $0 }
    /^## Outcome[ \t]*$/ { from = NR }
    END {
      if (!from) exit
      last = NR
      while (last >= from && line[last] ~ /^[ \t\r]*$/) last--
      for (i = from; i <= last; i++) print line[i]
    }'
}

obj_legacy_head() {
  LC_ALL=C awk '
    { line[NR] = $0 }
    /^## Outcome[ \t]*$/ { from = NR }
    END {
      last = (from ? from : NR + 1) - 1
      while (last >= 1 && line[last] ~ /^[ \t\r]*$/) last--
      for (i = 1; i <= last; i++) print line[i]
    }'
}

# obj_ensure_spec — obj_dir must be set. Gives an objective without a
# spec.md one, and sets obj_spec_made:
#   present   spec.md is there; nothing read or written
#   migrated  objective.md's tail (obj_legacy_tail) moved into spec.md
#   created   objective.md has no tail: the empty skeleton
# The move runs under the claim lock (taken here unless the caller holds
# it; the archived check and the spec.md test are repeated under it), so
# of two callers one moves and the other finds spec.md. It reads
# objective.md once and works from that text:
#   1. spec.md.migrating is written: `# Spec`, the tail, `## Design`
#   2. objective.md is rewritten without its tail — only while it still
#      holds, byte for byte, the text that was read, and only after
#      spec.md.migrating read back whole
#   3. spec.md.migrating becomes spec.md
# Nothing is recovered: a spec.md.migrating found at the start means a
# move stopped between those steps, and whether objective.md was already
# cut cannot be told from the files (an idea may end in the very
# sections that moved) — SPEC_INTERRUPTED, naming both files and the
# repair that loses nothing: objective.md still ending in the sections
# is the source (delete the staged file), one already cut leaves the
# staged file the only copy (rename it). objective.md or spec.md as a symlink or a
# non-regular file, or an objective.md that cannot be read, is
# WRITE_ERROR; nothing is written on either.
obj_ensure_spec() {
  local spec="$obj_dir/spec.md" tmp="$obj_dir/spec.md.migrating" md="$obj_dir/objective.md"
  local orig tail head staged locked=0
  if [ -f "$spec" ] && [ ! -L "$spec" ]; then
    obj_spec_made=present
    return 0
  fi
  if [ -z "${obj_lock_held:-}" ]; then
    obj_lock
    locked=1
    obj_require_live
    if [ -f "$spec" ] && [ ! -L "$spec" ]; then
      obj_unlock
      obj_spec_made=present
      return 0
    fi
  fi
  if [ -e "$spec" ] || [ -L "$spec" ]; then
    fail WRITE_ERROR "$spec is a symlink or not a regular file — nothing written"
  fi
  if [ -L "$md" ] || [ ! -f "$md" ]; then
    fail WRITE_ERROR "$md is a symlink or not a regular file — nothing written"
  fi
  if [ -e "$tmp" ] || [ -L "$tmp" ]; then
    fail SPEC_INTERRUPTED "$tmp is left from a move of objective.md's ## Outcome, ## Non-goals, and ## Constraints sections into spec.md that did not finish — nothing done. By hand: when $md still ends in those three sections, it is the intact source — delete $tmp and run this again. Only when $md no longer ends in them is $tmp the only copy: check that it holds the three sections, then rename it to spec.md"
  fi
  # One read; the sentinel keeps the trailing newlines the comparison needs.
  if ! [ -r "$md" ] || ! orig="$(cat "$md" 2>/dev/null && printf x)"; then
    fail WRITE_ERROR "could not read $md — nothing written"
  fi
  orig="${orig%x}"
  tail="$(printf '%s' "$orig" | obj_legacy_tail)" || fail WRITE_ERROR "could not read $md — nothing written"
  if [ -z "$tail" ]; then
    printf '%s' "$obj_spec_skeleton" | obj_write "$spec" || exit 1
    # The move is not a change of intent: both files keep objective.md's
    # time, so a proposal written before it is not made stale by it.
    touch -r "$md" "$spec" 2>/dev/null || true
    obj_spec_made=created
  else
    head="$(printf '%s' "$orig" | obj_legacy_head)" && [ -n "$head" ] \
      || fail WRITE_ERROR "$md holds nothing before its ## Outcome section — nothing written"
    staged="$(printf '# Spec\n\n%s\n\n## Design\n' "$tail"; printf x)"
    printf '%s' "${staged%x}" | obj_write "$tmp" || exit 1
    # objective.md is cut only once the staged file is on disk, whole —
    # read back and equal to what was written — and objective.md is still
    # the text it was built from. So an objective.md found already cut
    # beside a spec.md.migrating means that file is complete (the hand
    # repair SPEC_INTERRUPTED names relies on it).
    if [ "$(cat "$tmp" 2>/dev/null; printf x)" != "$staged" ] || [ ! -s "$tmp" ]; then
      rm -f "$tmp" 2>/dev/null
      fail WRITE_ERROR "$tmp did not read back as written — nothing moved; run it again"
    fi
    if [ "$(cat "$md" 2>/dev/null; printf x)" != "${orig}x" ]; then
      rm -f "$tmp" 2>/dev/null
      fail WRITE_ERROR "$md changed while its sections were being moved to spec.md — nothing moved; run it again"
    fi
    touch -r "$md" "$tmp" 2>/dev/null || true
    printf '%s\n' "$head" | obj_write "$md" || exit 1
    touch -r "$tmp" "$md" 2>/dev/null || true
    mv "$tmp" "$spec" 2>/dev/null || fail WRITE_ERROR "could not rename $tmp to $spec"
    obj_spec_made=migrated
  fi
  [ "$locked" -eq 0 ] || obj_unlock
}

obj_require_live() { # obj_dir must not be archived, or mid-archive
  [ -e "$obj_dir/archived" ] \
    && fail ARCHIVED "$obj_dir is $(obj_archived_state "$obj_dir") — restore it first (/orca:archive --undo)"
  [ -e "$obj_dir/archiving" ] \
    && fail ARCHIVED "an archive of $obj_dir did not finish — re-run /orca:archive to finish it, or /orca:archive --undo to restore it"
  return 0
}

obj_require_header() { # obj_load must have run
  if [ -z "$obj_branch" ] || [ -z "$obj_worktree" ] || ! is_marker "$obj_base_commit"; then
    fail BAD_DIR "$obj_dir/objective.md lacks its Branch, Worktree, or Base commit header line"
  fi
}

# obj_arrive — worktree arrival through worktree-item --no-provision
# (created off the base commit, reused, or branch_resumed); its failure
# exits. Sets obj_arrival_keys, the frame keys open and phase-start print
# after their own.
# obj_check_worktree — the objective's branch, when it exists, must
# descend from the base commit (BRANCH_FOREIGN otherwise: a branch of
# that name that is not this objective's), and the saved worktree, when
# its path exists, must be a worktree root of this repository with the
# objective's branch checked out (WORKTREE_MISMATCH) — before arrival
# touches either.
obj_check_worktree() {
  local common head tip
  tip="$(git --git-dir="$common_dir" rev-parse -q --verify "refs/heads/$obj_branch^{commit}" 2>/dev/null)" || tip=""
  if [ -n "$tip" ] && ! git --git-dir="$common_dir" merge-base --is-ancestor "$obj_base_commit" "$tip" 2>/dev/null; then
    fail BRANCH_FOREIGN "$obj_branch at ${tip:0:7} does not descend from the objective's base ${obj_base_commit:0:7} — another branch took its name; nothing done"
  fi
  [ -e "$obj_worktree" ] || [ -L "$obj_worktree" ] || return 0
  is_worktree_root "$obj_worktree" \
    || fail WORKTREE_MISMATCH "$obj_worktree exists but is not a git worktree root — move it aside; nothing done"
  common="$(git -C "$obj_worktree" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
  [ -n "$common" ] && [ "$(canonicalize "$common")" = "$(canonicalize "$common_dir")" ] \
    || fail WORKTREE_MISMATCH "$obj_worktree is a worktree of another repository — nothing done"
  head="$(git -C "$obj_worktree" symbolic-ref -q --short HEAD 2>/dev/null)"
  [ "$head" = "$obj_branch" ] \
    || fail WORKTREE_MISMATCH "$obj_worktree has ${head:-a detached HEAD} checked out, not $obj_branch — check out $obj_branch there first; nothing done"
}

obj_arrive() {
  local out line in_frame=0 key value arrival="" head=""
  obj_check_worktree
  if ! out="$(bash "$orca_scripts_dir/orca.sh" worktree-item "$repo_root" "$obj_worktree" "$obj_branch" "$obj_base_commit" --no-provision 2>&1)"; then
    printf '%s\n' "$out"
    exit 1
  fi
  while IFS= read -r line; do
    case "$line" in
      @@ORCA@@) in_frame=1; continue ;;
      @@ORCA_END@@) in_frame=0; continue ;;
    esac
    [ "$in_frame" -eq 1 ] || continue
    key="${line%%=*}" value="${line#*=}"
    case "$key" in
      arrival) arrival="$value" ;;
      head) head="$value" ;;
    esac
  done <<EOF
$out
EOF
  obj_arrival_keys=("arrival=$arrival" "head=$head")
}

obj_open() { # <dir>
  [ $# -eq 1 ] || fail BAD_ARGS "$objective_usage"
  obj_require_dir "$1"
  obj_session
  # Under the lock before any check: an open that waited behind an
  # archive sees its `archived` file, and reads the files it left.
  obj_lock
  obj_require_live
  obj_load "$obj_dir"
  obj_require_header
  obj_claim "$obj_dir"
  obj_ensure_spec
  obj_unlock
  obj_arrive
  obj_line "$obj_dir"
  emit_frame rc=0 "dir=$obj_dir" "claim=$obj_claim" "spec=$obj_spec_made" "worktree=$obj_worktree" "branch=$obj_branch" \
    "base=$obj_base_commit" "${obj_arrival_keys[@]}"
}

# obj_release <repo> [--session <id>] — removes the owner files that name
# the session, each re-read under its objective's claim lock.
obj_release() {
  local sid="" d released=0
  case $# in
    1) ;;
    3) [ "$2" = --session ] && [ -n "$3" ] || fail BAD_ARGS "$objective_usage"
       sid="$3" ;;
    *) fail BAD_ARGS "$objective_usage" ;;
  esac
  if [ -z "$sid" ]; then
    obj_session
    sid="$obj_sid"
  fi
  obj_resolve_repo "$1"
  while IFS= read -r d; do
    [ -n "$d" ] && [ -f "$d/owner" ] || continue
    [ "$(lease_owner_field "$d/owner" session)" = "$sid" ] || continue
    obj_dir="$d"
    obj_lock
    if [ -f "$d/owner" ] && [ "$(lease_owner_field "$d/owner" session)" = "$sid" ]; then
      rm -f "$d/owner" 2>/dev/null || fail WRITE_ERROR "could not remove $d/owner"
      released=$((released + 1))
    fi
    obj_unlock
  done <<EOF
$(obj_dirs)
EOF
  emit_frame rc=0 "released=$released"
}

obj_current() { # <repo>
  local d match=""
  obj_session
  obj_resolve_repo "$1"
  while IFS= read -r d; do
    [ -n "$d" ] && [ -f "$d/owner" ] && [ -z "$(obj_marker "$d")" ] || continue
    [ "$(lease_owner_field "$d/owner" session)" = "$obj_sid" ] || continue
    if [ -z "$match" ] || [ "$d/owner" -nt "$match/owner" ]; then match="$d"; fi
  done <<EOF
$(obj_dirs)
EOF
  emit_frame rc=0 "dir=${match:-none}"
}

# obj_idle <dir> — read-only gate for work on the objective's branch
# outside the phase loop (/orca:review's address flow): this session owns
# it and no phase is active.
obj_idle() {
  local session verdict restarted
  obj_require_dir "$1"
  obj_session
  obj_require_live
  obj_load "$obj_dir"
  session="$(lease_owner_field "$obj_dir/owner" session 2>/dev/null)"
  if [ ! -f "$obj_dir/owner" ] || [ "$session" != "$obj_sid" ]; then
    verdict="$(obj_owner_verdict "$obj_dir")"
    fail NOT_OWNER "this session does not own $obj_dir (owner: $verdict${session:+, session $session}) — /orca:open it in this session first; nothing done"
  fi
  obj_require_no_active
  # A blocked or restarted phase keeps its base: a commit made now would
  # sit inside the range its review and resets cover.
  obj_require_no_blocked
  restarted="$(obj_restarted)"
  [ -z "$restarted" ] \
    || fail RESTART_PENDING "$restarted restarts from its earlier base — run it first (/orca:open); nothing done"
  emit_frame rc=0 "dir=$obj_dir" "state=$obj_state"
}

obj_list() { # <repo> [--all]
  local all=0 d
  [ $# -eq 1 ] || { [ $# -eq 2 ] && [ "$2" = --all ]; } || fail BAD_ARGS "$objective_usage"
  [ $# -eq 2 ] && all=1
  obj_resolve_repo "$1"
  # once, before the loop's $(obj_owner_verdict ...) subshells
  lease_machine_load
  [ -z "${CLAUDE_CODE_SESSION_ID:-}" ] || obj_self_load
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    [ "$all" -eq 1 ] || [ -z "$(obj_marker "$d")" ] || continue
    obj_load "$d"
    obj_line "$d"
  done <<EOF
$(obj_dirs)
EOF
}

# obj_trunc_awk — the awk function every digest line truncates through:
# at most <n> bytes, never splitting a UTF-8 sequence, `…` when cut.
obj_trunc_awk='
function trunc(s, n,    c) {
  if (length(s) <= n) return s
  s = substr(s, 1, n - 1)
  while (length(s) > 0) {
    c = substr(s, length(s), 1)
    if (c >= "\200" && c < "\300") { s = substr(s, 1, length(s) - 1); continue }
    if (c >= "\300") s = substr(s, 1, length(s) - 1)
    break
  }
  sub(/ +$/, "", s)
  return s "…"
}'

obj_trunc() { # <text> <n>
  printf '%s\n' "$1" | LC_ALL=C awk -v n="$2" "$obj_trunc_awk"'{ print trunc($0, n) }'
}

# obj_outcome <dir> — the first non-blank line under `## Outcome`: in
# spec.md the first such section, in an unmigrated objective.md
# (obj_spec_file) the last — the one a migration moves, whatever the
# idea above it holds.
obj_outcome() {
  local file last=0
  file="$(obj_spec_file "$1")"
  [ "${file##*/}" = spec.md ] || last=1
  LC_ALL=C awk -v last="$last" '
    /^## / {
      if (inside && !last && found) exit
      inside = ($0 ~ /^## Outcome[ \t]*$/)
      if (inside && last) { found = 0; line = "" }
      next
    }
    inside && !found && /[^ \t\r]/ { gsub(/[\t\r]/, " "); sub(/^ +/, ""); line = $0; found = 1; if (!last) exit }
    END { if (found) print line }
  ' "$file"
}

# obj_tree_state <worktree> — clean | dirty | absent | unknown. Untracked
# files count whatever status.showUntrackedFiles says; a status git
# cannot produce is unknown, never clean.
obj_tree_state() {
  local porcelain
  if ! is_worktree_root "$1"; then
    printf 'absent'
  elif ! porcelain="$(git -C "$1" status --porcelain --untracked-files=all 2>/dev/null)"; then
    printf 'unknown'
  elif [ -n "$porcelain" ]; then
    printf 'dirty'
  else
    printf 'clean'
  fi
}

# obj_action_line <dir> <P> — the phase's last round-engine action.
obj_action_line() {
  local file="$1/phases/$2/action" action round gating minor oos
  if [ ! -f "$file" ]; then
    printf 'Action: %s · none yet\n' "$2"
    return
  fi
  action="$(lease_owner_field "$file" action)"
  round="$(lease_owner_field "$file" round)"
  gating="$(lease_owner_field "$file" gating)"
  minor="$(lease_owner_field "$file" minor)"
  oos="$(lease_owner_field "$file" out_of_scope)"
  if [[ $action =~ ^[a-z-]+$ && $round =~ ^[0-9]+$ && $gating =~ ^[0-9]+$ && $minor =~ ^[0-9]+$ && $oos =~ ^[0-9]+$ ]]; then
    printf 'Action: %s · %s round %s · gating %s, minor %s, out of scope %s\n' \
      "$2" "$action" "$round" "$gating" "$minor" "$oos"
  else
    printf 'Action: %s · unreadable action file\n' "$2"
  fi
}

# obj_baseline_line — the digest's baseline: `none`, or the count of
# failures known red at the base and their ids.
obj_baseline_line() {
  local ids
  ids="$(LC_ALL=C awk -F'\t' '$1 ~ /^B[1-9][0-9]*$/ { printf "%s%s", (n++ ? ", " : ""), $1 } END { if (n) printf "\t%d", n }' \
    "$obj_dir/baseline" 2>/dev/null)"
  if [ -z "$ids" ]; then
    printf 'none'
  else
    printf '%s known red at base — %s' "${ids##*"$obj_tab"}" "${ids%"$obj_tab"*}"
  fi
}

# obj_spec_line — the digest's spec line: how many design points
# (`### ` headings under `## Design`) spec.md holds, or `missing`.
obj_spec_line() {
  local n changed
  if [ ! -f "$obj_dir/spec.md" ]; then
    printf 'missing'
    return
  fi
  n="$(obj_spec_paths "$obj_dir/spec.md" | LC_ALL=C awk 'index($0, "Design › ") == 1 { n++ } END { print n + 0 }')"
  case "$n" in
    0) printf 'no design points' ;;
    1) printf '1 design point' ;;
    *) printf '%s design points' "$n" ;;
  esac
  obj_spec_changed
  changed="$(printf '%s' "$obj_changed" | tr '\n' ' ')"
  [ -z "$changed" ] || printf ' — changed under %s: replan' "$(printf '%s' "${changed% }" | sed 's/ /, /g')"
}

obj_digest() { # <dir>
  local title outcome last
  obj_require_dir "$1"
  obj_load "$obj_dir"
  title="$(LC_ALL=C awk '/^# / { print substr($0, 3); exit }' "$obj_dir/objective.md")"
  outcome="$(obj_outcome "$obj_dir")"
  last="$(obj_last_entry "$obj_dir")"

  printf '# %s\n' "$(obj_trunc "${title:-$(obj_slug_of "$obj_dir")}" 72)"
  printf 'Outcome: %s\n' "$(obj_trunc "${outcome:-not written yet}" 100)"
  printf 'Spec: %s\n' "$(obj_spec_line)"
  printf 'State: %s\n' "$obj_state"
  printf 'Worktree: %s (%s)\n' "${obj_worktree:--}" "$(obj_tree_state "$obj_worktree")"
  printf 'Branch: %s\n' "${obj_branch:--}"
  printf 'Decisions: %s decided, %s open, %s deferred\n' "$obj_decided" "$obj_open" "$obj_deferred"
  printf '%s\n' "$obj_decisions" | LC_ALL=C awk -F'\t' -v max=8 "$obj_trunc_awk"'
    $1 != "" && $2 != "decided" && $2 != "deferred" {
      n++
      if (n <= max) printf "  %s  open  %s\n", $1, trunc($6, 60)
    }
    END { if (n > max) printf "  … %d more open\n", n - max }'
  printf 'Phases: %s of %s done\n' "$obj_done" "$obj_total"
  printf '%s\n' "$obj_phases" | LC_ALL=C awk -F'\t' -v max=13 "$obj_trunc_awk"'
    function norm(s) { return (s == "done" || s == "active" || s == "blocked") ? s : "pending" }
    $1 != "" { n++; id[n] = $1; st[n] = norm($2); commit[n] = $3; on[n] = $4; title[n] = $6 }
    END {
      shown = 0
      # The active phase first: the loop resumes from what the digest lists.
      for (i = 1; i <= n; i++) if (st[i] == "active" && shown < max) { show[i] = 1; shown++ }
      for (i = 1; i <= n; i++) if (st[i] != "done" && !show[i] && shown < max) { show[i] = 1; shown++ }
      for (i = n; i >= 1; i--) if (st[i] == "done" && shown < max) { show[i] = 1; shown++ }
      for (i = 1; i <= n; i++) {
        if (!show[i]) { hidden[st[i]]++; hid++; continue }
        if (st[i] == "done") detail = "done " (commit[i] == "-" ? "-" : substr(commit[i], 1, 7))
        else if (st[i] == "blocked") detail = "blocked on " on[i]
        else detail = st[i]
        printf "  %s  %s  %s\n", id[i], trunc(detail, 24), trunc(title[i], 60)
      }
      if (hid) {
        line = ""
        split("done active blocked pending", order, " ")
        for (k = 1; k <= 4; k++) if (hidden[order[k]]) line = line (line == "" ? "" : ", ") hidden[order[k]] " " order[k]
        printf "  … %d more: %s\n", hid, line
      }
    }'
  [ -n "$obj_active_id" ] && obj_action_line "$obj_dir" "$obj_active_id"
  printf 'Final verification: %s\n' "$(obj_trunc "${obj_verification:-none}" 100)"
  printf 'Baseline: %s\n' "$(obj_trunc "$(obj_baseline_line)" 100)"
  printf 'Spikes: %s\n' "$(obj_trunc "$(obj_spikes_line)" 100)"
  printf 'Follow-ups: %s open\n' "$obj_followups_open"
  printf 'Last report entry: %s\n' "$(obj_trunc "${last:-none}" 80)"
}

# ---- phase blocks ---------------------------------------------------------

obj_nl='
'

# obj_block <file> <id> — the entry `## <id> — ...` verbatim: its heading
# through its last non-blank line; empty when absent.
obj_block() {
  [ -f "$1" ] || return 0
  LC_ALL=C awk -v id="$2" '
    /^## / { if (inside) exit; inside = (index($0, "## " id " — ") == 1) }
    inside { buf[++n] = $0; if ($0 ~ /[^ \t\r]/) last = n }
    END { for (i = 1; i <= last; i++) print buf[i] }' "$1"
}

# obj_headings <file> <D|P> — one line per `## ` heading: the entry's id,
# or `!<TAB><the line>` for a heading that is not `## <kind><n> — <title>`.
obj_headings() {
  LC_ALL=C awk -v kind="$2" '
    /^## / {
      if ($0 ~ ("^## " kind "[1-9][0-9]* — [^ \t\r]")) { id = substr($0, 4); sub(/ .*$/, "", id); print id }
      else { gsub(/[\t\r]/, " "); print "!\t" $0 }
    }' "$1"
}

# ---- the spec's sections ----------------------------------------------------
#
# A section of spec.md is named by its heading path: `<## title>`, or
# `<## title> › <### title>` for a point under it. Headings inside a
# fenced block (a line starting ``` or ~~~ opens and closes one) are not
# headings, and `####` and deeper belong to their point's body.

# obj_spec_awk — awk functions shared by the readers below: norm(s), a
# title trimmed, its runs of blanks collapsed; cite(s), a citation
# normalized the same way, and its first separator, when that is ` > `,
# read as ` › ` — the rest is the title, verbatim, so a title that
# itself starts `> ` or `› ` is cited either way; fence(line), true inside a fenced block (call once
# per line).
# shellcheck disable=SC2016  # awk fields, not expansions
obj_spec_awk='
function norm(s) {
  gsub(/[ \t\r]+/, " ", s); sub(/^ /, "", s); sub(/ $/, "", s)
  return s
}
function cite(s,    a, u) {
  s = norm(s)
  a = index(s, " > "); u = index(s, " › ")
  if (a && (!u || a < u)) s = substr(s, 1, a - 1) " › " substr(s, a + 3)
  return s
}
function fence(line) {
  if (line ~ /^(```|~~~)/) { infence = !infence; return 1 }
  return infence
}'

obj_spec_norm() { # <text> — one citation, normalized
  printf '%s\n' "$1" | LC_ALL=C awk "$obj_spec_awk"'{ print cite($0) }'
}

# obj_spec_paths <file> — one normalized heading path per line, in file
# order; nothing for a missing file.
obj_spec_paths() {
  [ -f "$1" ] || return 0
  LC_ALL=C awk "$obj_spec_awk"'
    fence($0) { next }
    /^## / { section = norm(substr($0, 4)); if (section != "") print section; next }
    /^### / { point = norm(substr($0, 5)); if (section != "" && point != "") print section " › " point }
  ' "$1"
}

# obj_spec_body <file> <path> — the body of the first section with that
# path: for a point, the lines after its `### ` heading up to the next
# `## ` or `### ` heading; for a whole section, everything up to the next
# `## ` heading, its points included. Leading and trailing blank lines
# dropped.
obj_spec_body() {
  [ -f "$1" ] || return 0
  OBJ_PATH="$2" LC_ALL=C awk "$obj_spec_awk"'
    BEGIN { want = ENVIRON["OBJ_PATH"] }
    {
      if (!fence($0)) {
        here = ""
        if ($0 ~ /^## /) { section = norm(substr($0, 4)); here = section; deep = 0 }
        else if ($0 ~ /^### /) { here = section " › " norm(substr($0, 5)); deep = 1 }
        if (here != "") {
          if (inside && !(whole && deep)) exit
          if (!inside && !done && here == want) { inside = 1; done = 1; whole = !deep; next }
        }
      }
      if (inside) { if (n || $0 ~ /[^ \t\r]/) { buf[++n] = $0; if ($0 ~ /[^ \t\r]/) last = n } }
    }
    END { for (i = 1; i <= last; i++) print buf[i] }
  ' "$1"
}

# obj_spec_count <path> — how many sections of the objective's spec.md
# have that path.
obj_spec_count() {
  obj_spec_paths "$obj_dir/spec.md" | OBJ_PATH="$1" LC_ALL=C awk '$0 == ENVIRON["OBJ_PATH"] { n++ } END { print n + 0 }'
}

# obj_check_spec <P> <citations> — every citation of the phase (column 9
# of obj_phase_facts: `;`-separated, or `none`) names exactly one section
# of spec.md, else PLAN_BAD_SPEC.
obj_check_spec() {
  local rest="$2" c n
  [ "$rest" != none ] && [ -n "$rest" ] || return 0
  while [ -n "$rest" ]; do
    c="${rest%%;*}"
    case "$rest" in *";"*) rest="${rest#*;}" ;; *) rest="" ;; esac
    [ -n "$c" ] || continue
    n="$(obj_spec_count "$c")"
    [ "$n" -ne 0 ] || fail PLAN_BAD_SPEC "$1 cites spec section '$c', which spec.md does not have"
    [ "$n" -eq 1 ] || fail PLAN_BAD_SPEC "$1 cites spec section '$c', which spec.md has $n times"
  done
}

# obj_spec_cited_id <citations> — one id for what the cited sections of
# spec.md say now: a hash over each citation and its body, in the order
# cited. `none` (or empty) has an id too. Exit 1, nothing printed, when
# the hash cannot be made.
obj_spec_cited_id() {
  local rest="$1" c id
  id="$({
    while [ -n "$rest" ] && [ "$rest" != none ]; do
      c="${rest%%;*}"
      # Leading parentheses: bash 3.2 misreads a bare `)` inside $( ).
      case "$rest" in (*";"*) rest="${rest#*;}" ;; (*) rest="" ;; esac
      [ -n "$c" ] || continue
      printf '### %s\n' "$c"
      obj_spec_body "$obj_dir/spec.md" "$c"
    done
  } | git hash-object --stdin 2>/dev/null)" || return 1
  [[ $id =~ ^[0-9a-f]{40,64}$ ]] || return 1
  printf '%s' "$id"
}

# obj_spec_changed — sets obj_changed to the pending and blocked phases
# whose cited sections no longer read as they did when the plan was
# accepted, one id per line. The record is spec-cited (`P<n><TAB><id>`
# per phase, written by plan-accept and phase-add). No spec-cited at all
# is a plan from before the record existed: nothing is judged. One that
# is there but cannot be read, a phase without a well-formed row in it,
# and a hash that cannot be made all count as changed — the gate fails
# closed, and the next accepted plan writes the record again.
obj_spec_changed() {
  local rec="$obj_dir/spec-cited" id state cites want now readable=1
  obj_changed=""
  [ -e "$rec" ] || [ -L "$rec" ] || return 0
  [ -f "$rec" ] && [ ! -L "$rec" ] && [ -r "$rec" ] || readable=0
  while IFS="$obj_tab" read -r id state _ _ _ _ _ _ cites; do
    case "$state" in pending | blocked) ;; *) continue ;; esac
    want=""
    [ "$readable" -eq 0 ] \
      || want="$(LC_ALL=C awk -F '\t' -v p="$id" '$1 == p { v = $2 } END { print v }' "$rec" 2>/dev/null)" || want=""
    if [[ $want =~ ^[0-9a-f]{40,64}$ ]] && now="$(obj_spec_cited_id "$cites")" && [ "$want" = "$now" ]; then
      continue
    fi
    obj_changed="$obj_changed${obj_changed:+$obj_nl}$id"
  done <<EOF
$(obj_phase_facts "$obj_dir/phases.md")
EOF
  return 0
}

# obj_spec_rows <phases-file> [<P> <citations>] — sets obj_rows to the
# next spec-cited: with one argument a row for every pending or blocked
# phase of <phases-file> (a plan being accepted against the spec as it
# reads now); with three, the rows on file kept and <P>'s row set (a
# phase added beside a standing plan). GIT_ERROR when a hash cannot be
# made; WRITE_ERROR for a record on file that cannot be read.
obj_spec_rows() {
  local rec="$obj_dir/spec-cited" id state cites hash
  obj_rows=""
  if [ $# -eq 3 ]; then
    if [ -e "$rec" ] || [ -L "$rec" ]; then
      [ -f "$rec" ] && [ ! -L "$rec" ] \
        || fail WRITE_ERROR "$rec is a symlink or not a regular file — nothing written"
      obj_rows="$(LC_ALL=C awk -F '\t' -v p="$2" '$1 != p' "$rec" 2>/dev/null)" \
        || fail WRITE_ERROR "could not read $rec — nothing written"
    fi
    hash="$(obj_spec_cited_id "$3")" || fail GIT_ERROR "could not hash the spec sections $2 cites — nothing written"
    obj_rows="$obj_rows${obj_rows:+$obj_nl}$2$obj_tab$hash"
    return 0
  fi
  while IFS="$obj_tab" read -r id state _ _ _ _ _ _ cites; do
    case "$state" in pending | blocked) ;; *) continue ;; esac
    hash="$(obj_spec_cited_id "$cites")" || fail GIT_ERROR "could not hash the spec sections $id cites — nothing written"
    obj_rows="$obj_rows${obj_rows:+$obj_nl}$id$obj_tab$hash"
  done <<EOF
$(obj_phase_facts "$1")
EOF
  return 0
}

# obj_stage <target> — stdin written to a temp file beside <target>,
# which is not touched; sets obj_staged to the temp's path. WRITE_ERROR
# (nothing written) for a target that is a symlink or not a regular
# file. Never at the end of a pipe: the caller reads obj_staged.
obj_stage() {
  local target="$1"
  if [ -L "$target" ] || { [ -e "$target" ] && [ ! -f "$target" ]; }; then
    fail WRITE_ERROR "$target is a symlink or not a regular file — nothing written"
  fi
  obj_staged="$(mktemp "$(dirname "$target")/.obj.XXXXXX" 2>/dev/null)" \
    || fail WRITE_ERROR "could not create a temp file beside $target"
  if ! cat >"$obj_staged" 2>/dev/null; then
    rm -f "$obj_staged" 2>/dev/null
    fail WRITE_ERROR "could not write $target"
  fi
}

# obj_install_plan <phases-temp> — phases.md and spec-cited installed as
# one: obj_rows staged beside spec-cited first, so a record that cannot
# be written installs nothing; then both renamed, phases.md first.
obj_install_plan() {
  local phases_tmp="$1" rec="$obj_dir/spec-cited"
  if [ -L "$rec" ] || { [ -e "$rec" ] && [ ! -f "$rec" ]; }; then
    rm -f "$phases_tmp" 2>/dev/null
    fail WRITE_ERROR "$rec is a symlink or not a regular file — nothing installed"
  fi
  if ! obj_staged="$(mktemp "$obj_dir/.obj.XXXXXX" 2>/dev/null)" \
    || ! { [ -z "$obj_rows" ] || printf '%s\n' "$obj_rows"; } >"$obj_staged" 2>/dev/null; then
    rm -f "$phases_tmp" "$obj_staged" 2>/dev/null
    fail WRITE_ERROR "could not stage $rec — nothing installed"
  fi
  if ! mv -f "$phases_tmp" "$obj_dir/phases.md" 2>/dev/null; then
    rm -f "$phases_tmp" "$obj_staged" 2>/dev/null
    fail WRITE_ERROR "could not install $obj_dir/phases.md — nothing installed"
  fi
  mv -f "$obj_staged" "$rec" 2>/dev/null \
    || fail WRITE_ERROR "installed phases.md but could not install $rec — run the verb's plan again"
}

# obj_phase_facts <file> — one TSV row per phase entry, `-` for empty:
#   id<TAB>state<TAB>source<TAB>decisions (space-separated D ids)
#   <TAB>goal (1 when a non-empty Goal line)<TAB>acceptance lines<TAB>title
#   <TAB>blocked (1 when a `**Blocked on:**` line)
#   <TAB>spec (the first `**Spec:**` line's citations, each normalized,
#   joined with `;`). This column alone is never `-` for empty: a line
#   that is absent, empty, or `none` reads `none`, because any other
#   value — a literal `-` too — is a citation, and must resolve.
obj_phase_facts() {
  [ -f "$1" ] || return 0
  LC_ALL=C awk "$obj_spec_awk"'
    function dash(s) { return s == "" ? "-" : s }
    function flush() {
      if (id != "") print id "\t" dash(state) "\t" dash(source) "\t" dash(decs) "\t" goal "\t" acc "\t" dash(title) "\t" blocked "\t" (spec == "" ? "none" : spec)
      id = ""
    }
    { gsub(/[\t\r]/, " ") }
    /^## / {
      flush()
      if ($0 ~ /^## P[1-9][0-9]* — /) {
        rest = substr($0, 4)
        id = rest; sub(/ .*$/, "", id)
        title = rest; sub(/^[^ ]+ — /, "", title); sub(/ +$/, "", title)
        state = source = decs = spec = ""
        goal = acc = inacc = blocked = 0
        split("", seen)
      }
      next
    }
    id == "" { next }
    match($0, /^\*\*[A-Za-z ]+:\*\* ?/) {
      k = substr($0, 3); sub(/:\*\*.*$/, "", k)
      v = substr($0, RLENGTH + 1); sub(/^ +/, "", v); sub(/ +$/, "", v)
      inacc = (k == "Acceptance")
      if (k in seen) next
      seen[k] = 1
      if (k == "State") { state = v; sub(/[ ,;].*$/, "", state) }
      else if (k == "Source") source = v
      else if (k == "Goal") goal = (v != "")
      else if (k == "Blocked on") blocked = 1
      else if (k == "Spec") {
        m = split(v, cites, ";")
        for (j = 1; j <= m; j++) {
          c = cite(cites[j])
          if (c != "" && !(m == 1 && c == "none")) spec = spec (spec == "" ? "" : ";") c
        }
      }
      else if (k == "Decisions")
        while (match(v, /D[1-9][0-9]*/)) {
          decs = decs (decs == "" ? "" : " ") substr(v, RSTART, RLENGTH)
          v = substr(v, RSTART + RLENGTH)
        }
      next
    }
    inacc && /^- *[^ ]/ { acc++ }
    END { flush() }' "$1"
}

obj_phase_field() { # <P> <column> — one column of the phase's obj_phase_facts row
  obj_phase_facts "$obj_dir/phases.md" | LC_ALL=C awk -F'\t' -v id="$1" -v col="$2" '$1 == id { print $col; exit }'
}

obj_decision_state() { # <D> — the decision's state from obj_decisions; empty when absent
  printf '%s\n' "$obj_decisions" | LC_ALL=C awk -F'\t' -v id="$1" '$1 == id { print $2; exit }'
}

obj_decision_question() { # <D>
  printf '%s\n' "$obj_decisions" | LC_ALL=C awk -F'\t' -v id="$1" '$1 == id { print $6; exit }'
}

# obj_max_phase — the highest phase number taken, 0 when none: the
# highest of phases.md's ids and the phases/P<n> directories, so an id
# that ever held state is never given again.
obj_max_phase() {
  local d dirs=""
  for d in "$obj_dir"/phases/P*; do
    [ -d "$d" ] && dirs="$dirs${d##*/}$obj_nl"
  done
  { printf '%s\n' "$obj_phases" | cut -f1; printf '%s' "$dirs"; } \
    | LC_ALL=C awk '/^P[1-9][0-9]{0,5}$/ { n = substr($1, 2) + 0; if (n > max) max = n } END { print max + 0 }'
}

# obj_restarted [<except>] — the first pending phase (other than
# <except>) with a recorded phases/P<n>/base: one restarted after a block
# that keeps its earlier base, so nothing may commit before it runs.
obj_restarted() {
  local id state
  while IFS="$obj_tab" read -r id state _; do
    [ -n "$id" ] && [ "$id" != "${1:-}" ] || continue
    case "$state" in active | 'done' | blocked) continue ;; esac
    [ -f "$obj_dir/phases/$id/base" ] && { printf '%s' "$id"; return; }
  done <<EOF
$obj_phases
EOF
}

obj_require_no_blocked() { # obj_load must have run — a blocked phase stops the whole pass
  local ids
  [ "$obj_blocked" -eq 0 ] && return 0
  ids="$(printf '%s\n' "$obj_phases" | LC_ALL=C awk -F'\t' '$2 == "blocked" { printf "%s%s on %s", (n++ ? ", " : ""), $1, $4 }')"
  fail PHASE_BLOCKED "$ids — no phase runs while one is blocked; decide what it waits on, then replan"
}

# obj_require_phase <P> — sets obj_phase_state (pending | active | done |
# blocked) and obj_phase_title; obj_load must have run.
obj_require_phase() {
  local row
  [[ $1 =~ ^P[1-9][0-9]*$ ]] || fail BAD_ARGS "'$1' is not a phase id (P<n>)"
  row="$(printf '%s\n' "$obj_phases" | LC_ALL=C awk -F'\t' -v id="$1" '$1 == id { print; exit }')"
  [ -n "$row" ] || fail NO_PHASE "$1 is not in $obj_dir/phases.md"
  obj_phase_state="$(printf '%s' "$row" | cut -f2)"
  obj_phase_title="$(printf '%s' "$row" | cut -f6)"
  case "$obj_phase_state" in
    active | done | blocked) ;;
    *) obj_phase_state=pending ;;
  esac
}

obj_require_no_open() { # obj_load must have run
  local ids
  [ "$obj_open" -eq 0 ] && return 0
  ids="$(printf '%s\n' "$obj_decisions" | LC_ALL=C awk -F'\t' '$1 != "" && $2 != "decided" && $2 != "deferred" { printf "%s%s", (n++ ? ", " : ""), $1 }')"
  fail DECISION_OPEN "$ids open in decisions.md — settle it first"
}

obj_require_no_active() { # obj_load must have run
  [ "$obj_active" -eq 0 ] || fail PHASE_ACTIVE "$obj_active_id is active — finish or block it first"
}

obj_check_decided() { # <phase> <space-separated D ids>
  local d state
  for d in $2; do
    state="$(obj_decision_state "$d")"
    case "$state" in
      decided) continue ;;
      '') state="not in decisions.md" ;;
      deferred) ;;
      *) state=open ;;
    esac
    fail PLAN_UNDECIDED "$1 realizes $d, which is $state — a phase realizes decided decisions only"
  done
}

# obj_check_new_phase <facts-row> [<sources>] — a phase about to be
# installed: pending with no Blocked on line, a Goal, an acceptance line,
# decided decisions, spec citations that resolve, and (when given) one
# of those space-separated Sources.
obj_check_new_phase() {
  local id state source decs goal acc blocked spec
  IFS="$obj_tab" read -r id state source decs goal acc _ blocked spec <<EOF
$1
EOF
  [ "$state" = pending ] || fail PLAN_BAD_PHASE "$id is '$state' — a new or rewritten phase is pending"
  [ "$blocked" != 1 ] || fail PLAN_BAD_PHASE "$id has a **Blocked on:** line — a new or rewritten phase is pending, blocked on nothing"
  [ -z "${2:-}" ] || in_list "$source" "$2" \
    || fail PLAN_BAD_PHASE "$id has Source '$source' — a phase added this way is **Source:** ${2// / or }"
  [ "$goal" = 1 ] || fail PLAN_BAD_PHASE "$id has no **Goal:** line"
  [ "$acc" -ge 1 ] || fail PLAN_BAD_PHASE "$id has no acceptance line (\`- \` under **Acceptance:**)"
  [ "$decs" = - ] || obj_check_decided "$id" "$decs"
  obj_check_spec "$id" "${spec:-none}"
}

# obj_set_phase <P> <state> [<key> <value>] — rewrites phases.md with the
# phase's first State line set (added after the heading when absent)
# and, when given, its first <key> line set (added after its last
# non-blank line when absent).
obj_set_phase() {
  local content
  content="$(LC_ALL=C awk -v id="$1" -v state="$2" -v key="${3:-}" -v value="${4:-}" '
    function flush(    i, last, done_state, done_key) {
      if (!n) return
      last = 1
      for (i = 1; i <= n; i++) if (buf[i] ~ /[^ \t\r]/) last = i
      for (i = 2; i <= n; i++) {
        if (!done_state && index(buf[i], "**State:**") == 1) { buf[i] = "**State:** " state; done_state = 1 }
        else if (key != "" && !done_key && index(buf[i], "**" key ":**") == 1) { buf[i] = "**" key ":** " value; done_key = 1 }
      }
      print buf[1]
      if (!done_state) print "**State:** " state
      for (i = 2; i <= last; i++) print buf[i]
      if (key != "" && !done_key) print "**" key ":** " value
      for (i = last + 1; i <= n; i++) print buf[i]
      n = 0
    }
    /^## / { flush(); inside = (index($0, "## " id " — ") == 1) }
    inside { buf[++n] = $0; next }
    { print }
    END { flush() }' "$obj_dir/phases.md")" || fail WRITE_ERROR "could not read $obj_dir/phases.md"
  printf '%s\n' "$content" | obj_write "$obj_dir/phases.md" || exit 1
}

# obj_render_brief <P> — the phase's brief.md on stdout: its block
# without the State, Source, Commit, and Blocked on lines, then every
# referenced decision's entry.
obj_render_brief() {
  local d decs block cites c body
  obj_block "$obj_dir/phases.md" "$1" | LC_ALL=C awk '
    NR == 1 { sub(/^## /, "# "); print; next }
    /^\*\*(State|Source|Commit|Blocked on):\*\*/ { next }
    { print }'
  # shellcheck disable=SC2016  # the backticks are markdown, not expansions
  printf '\n**Objective:** `%s`\n**Spec file:** `%s`\n\n## Spec\n' "$obj_dir/objective.md" "$obj_dir/spec.md"
  cites="$(obj_phase_field "$1" 9)"
  if [ "$cites" = none ] || [ -z "$cites" ]; then
    printf '\nNone.\n'
  fi
  while [ -n "$cites" ] && [ "$cites" != none ]; do
    c="${cites%%;*}"
    case "$cites" in *";"*) cites="${cites#*;}" ;; *) cites="" ;; esac
    [ -n "$c" ] || continue
    printf '\n### %s\n' "$c"
    if [ "$(obj_spec_count "$c")" -ne 1 ]; then
      printf '\nNot in spec.md — renamed or removed since the plan.\n'
      continue
    fi
    # A whole section's points sit one level under its own heading here.
    body="$(obj_spec_body "$obj_dir/spec.md" "$c" | LC_ALL=C awk "$obj_spec_awk"'
      !fence($0) && /^### / { sub(/^### /, "#### ") }
      { print }')"
    [ -z "$body" ] || printf '\n%s\n' "$body"
  done
  printf '\n## Decisions\n'
  decs="$(obj_phase_field "$1" 4)"
  if [ "$decs" = - ] || [ -z "$decs" ]; then
    printf '\nNone.\n'
    return
  fi
  for d in $decs; do
    block="$(obj_block "$obj_dir/decisions.md" "$d")"
    [ -n "$block" ] || continue
    printf '\n%s\n' "$(printf '%s\n' "$block" | sed '1s/^## /### /')"
  done
}

# ---- follow-up ids --------------------------------------------------------

# obj_assign_awk — follow-up ids for the candidates on stdin (cand
# lines), against the ledger (ENVIRON OBJ_LEDGER, may be absent) and the
# ids report.md already lists (-v present, space-separated). A title and
# file the ledger knows keeps its id; a new one gets the highest id
# either holds + 1. Prints `L<TAB><ledger row>` per new id, `R<TAB><report
# line>` per raised id report.md does not list yet, then `ids<TAB><F4,
# F5>` and `added<TAB><n>`.
# shellcheck disable=SC2016  # awk fields, not expansions
obj_assign_awk='
BEGIN {
  FS = "\t"
  n = split(present, p, " ")
  for (i = 1; i <= n; i++) { inreport[p[i]] = 1; v = substr(p[i], 2) + 0; if (v > max) max = v }
  ledger = ENVIRON["OBJ_LEDGER"]
  while ((getline line < ledger) > 0) {
    split(line, f, "\t")
    if (f[1] !~ /^F[1-9][0-9]*$/) continue
    v = substr(f[1], 2) + 0; if (v > max) max = v
    k = f[4] "\t" f[5]
    if (!(k in known)) { known[k] = f[1]; row[f[1]] = line }
  }
  close(ledger)
}
$1 == "cand" {
  k = $3 "\t" $4
  if (k in known) id = known[k]
  else {
    id = "F" (++max)
    known[k] = id
    row[id] = id "\t" phase "\t" $2 "\t" $3 "\t" $4 "\t" $5
    print "L\t" row[id]
    added++
  }
  if (id in raised) next
  raised[id] = 1
  ids = ids (ids == "" ? "" : ", ") id
  if (id in inreport) next
  inreport[id] = 1
  split(row[id], f, "\t")
  print "R\t- " id " · " f[2] " · " f[3] " · " f[4] (f[6] != "" ? " — " f[6] : "")
}
END { print "ids\t" ids; print "added\t" added + 0 }'

# ---- the report -----------------------------------------------------------

# obj_report_awk — report.md (stdin) rewritten: the `**Deliverable
# state:**` line replaced by OBJ_STATE when set, and the `**Final
# verification:**` line by OBJ_VERIFY (added after the deliverable state
# when absent); under `## Phases` the
# `### <OBJ_ID> — ` entry replaced by OBJ_ENTRY, or OBJ_ENTRY appended;
# `## Blocked` replaced by OBJ_BLOCKED; OBJ_FOLLOWUPS appended under
# `## Follow-ups` (`None` dropped, or kept when it stays empty); missing
# sections added before `## Landing` (OBJ_LANDING when that is missing
# too). Other sections stay as they are. Values come through ENVIRON,
# never -v, so no escape in a title is interpreted.
# shellcheck disable=SC2016  # awk fields, not expansions
obj_report_awk='
function lines(s, arr) { return s == "" ? 0 : split(s, arr, "\n") }
function emit(s) { out[++on] = s }
function heading(h) {
  while (on > 0 && out[on] ~ /^[ \t\r]*$/) on--
  if (on > 0) emit("")
  emit(h)
  emit("")
}
function body(k, arr,    first, last, j, n) {
  first = 1; last = cnt[k]
  while (first <= last && L[k, first] ~ /^[ \t\r]*$/) first++
  while (last >= first && L[k, last] ~ /^[ \t\r]*$/) last--
  n = 0
  for (j = first; j <= last; j++) arr[++n] = L[k, j]
  return n
}
function put(arr, n,    j) { for (j = 1; j <= n; j++) emit(arr[j]) }
function raw(k,    b, n) { heading(head[k]); n = body(k, b); put(b, n) }
function phases(k,    b, n, j, start, stop) {
  heading(k ? head[k] : "## Phases")
  n = k ? body(k, b) : 0
  start = 0
  if (entry_n) for (j = 1; j <= n; j++) if (index(b[j], "### " id " — ") == 1) { start = j; break }
  if (!start) {
    put(b, n)
    if (entry_n && n) emit("")
    put(E, entry_n)
    return
  }
  for (stop = start + 1; stop <= n && b[stop] !~ /^### /; stop++) ;
  for (j = 1; j < start; j++) emit(b[j])
  put(E, entry_n)
  if (stop <= n) emit("")
  for (j = stop; j <= n; j++) emit(b[j])
}
function blocked(k) { heading(k ? head[k] : "## Blocked"); put(B, blocked_n) }
function followups(k,    b, n, j, m) {
  heading(k ? head[k] : "## Follow-ups")
  n = k ? body(k, b) : 0
  m = 0
  for (j = 1; j <= n; j++) if (b[j] !~ /^None[ \t\r]*$/) { emit(b[j]); m++ }
  put(F, fu_n)
  if (!m && !fu_n) emit("None")
}
# preamble(key, value) — the preamble line starting with key set to
# value, else value inserted after the line starting with `after`, else
# after the last non-blank preamble line.
function preamble(key, value, after,    i, at_line, last) {
  for (i = 1; i <= pn; i++) if (index(pre[i], key) == 1) { pre[i] = value; return }
  at_line = 0; last = 0
  for (i = 1; i <= pn; i++) {
    if (pre[i] ~ /[^ \t\r]/) last = i
    if (after != "" && index(pre[i], after) == 1) at_line = i
  }
  if (!at_line) at_line = last
  for (i = pn; i > at_line; i--) pre[i + 1] = pre[i]
  pre[at_line + 1] = value; pn++
}
function missing() {
  if (did_missing++) return
  if (!("## Phases" in at)) phases(0)
  if (!("## Blocked" in at)) blocked(0)
  if (!("## Follow-ups" in at)) followups(0)
}
BEGIN {
  entry_n = lines(ENVIRON["OBJ_ENTRY"], E)
  blocked_n = lines(ENVIRON["OBJ_BLOCKED"], B)
  fu_n = lines(ENVIRON["OBJ_FOLLOWUPS"], F)
  id = ENVIRON["OBJ_ID"]
  state = ENVIRON["OBJ_STATE"]
  verify = ENVIRON["OBJ_VERIFY"]
  history = ENVIRON["OBJ_HISTORY"]
}
/^## / {
  s++; head[s] = $0; cnt[s] = 0
  name[s] = $0; sub(/[ \t\r]+$/, "", name[s])
  if (!(name[s] in at)) at[name[s]] = s
  next
}
{ if (s == 0) pre[++pn] = $0; else L[s, ++cnt[s]] = $0 }
END {
  if (state != "") preamble("**Deliverable state:**", state, "")
  if (verify != "") preamble("**Final verification:**", verify, "**Deliverable state:**")
  if (history != "") preamble("(was unverified", history, "**Deliverable state:**")
  for (i = 1; i <= pn; i++) emit(pre[i])
  for (k = 1; k <= s; k++) {
    if (at[name[k]] != k) { raw(k); continue }
    if (name[k] == "## Landing") missing()
    if (name[k] == "## Phases") phases(k)
    else if (name[k] == "## Blocked") blocked(k)
    else if (name[k] == "## Follow-ups") followups(k)
    else raw(k)
  }
  if (!("## Landing" in at)) { missing(); heading("## Landing"); emit(ENVIRON["OBJ_LANDING"]) }
  while (on > 0 && out[on] ~ /^[ \t\r]*$/) on--
  for (i = 1; i <= on; i++) print out[i]
}'

# obj_blocked_body [<P> <D>] — `## Blocked`'s lines from phases.md, with
# <P> counted as blocked on <D> when given: `P<n> — waiting on D<n>:
# <question>` per blocked phase, or `None`.
obj_blocked_body() {
  local id state on question lines=""
  while IFS="$obj_tab" read -r id state _ on _; do
    [ -n "$id" ] || continue
    if [ "$id" = "${1:-}" ]; then state=blocked on="$2"; fi
    [ "$state" = blocked ] || continue
    question="$(obj_decision_question "$on")"
    lines="$lines$id — waiting on $on${question:+: $question}$obj_nl"
  done <<EOF
$obj_phases
EOF
  if [ -z "$lines" ]; then printf 'None'; else printf '%s' "${lines%"$obj_nl"}"; fi
}

# obj_write_report <entry-id> <entry> <blocked> <follow-up lines> <state-line>
# [<verification-line>] [<history-line>] — report.md through obj_report_awk,
# created from its header when absent.
obj_write_report() {
  local report="$obj_dir/report.md" title source content
  if [ -f "$report" ]; then
    source="$(cat "$report")" || fail WRITE_ERROR "could not read $report"
  else
    title="$(LC_ALL=C awk '/^# / { print substr($0, 3); exit }' "$obj_dir/objective.md")"
    # shellcheck disable=SC2016  # the backticks are markdown, not expansions
    source="$(printf '# Report: %s\n\n**Deliverable:** `%s`\n**Deliverable state:** verified\n' \
      "${title:-$(obj_slug_of "$obj_dir")}" "$obj_branch")"
  fi
  content="$(printf '%s\n' "$source" | OBJ_ID="$1" OBJ_ENTRY="$2" OBJ_BLOCKED="$3" OBJ_FOLLOWUPS="$4" \
    OBJ_STATE="$5" OBJ_VERIFY="${6:-}" OBJ_HISTORY="${7:-}" OBJ_LANDING="git merge --no-ff $obj_branch" LC_ALL=C awk "$obj_report_awk")" \
    || fail WRITE_ERROR "could not render $report"
  printf '%s\n' "$content" | obj_write "$report" || exit 1
}

# obj_plain <text> — control bytes as spaces, so a value stays one line
# and one tab-separated field.
obj_plain() {
  printf '%s' "$1" | LC_ALL=C tr '\001-\037' ' '
}

# obj_taint <where> <kind> <sha> — one line appended to <dir>/taints, the
# ledger of what turned the deliverable unverified (header). The ledger's
# first line, when the report is unverified already — an objective from
# before the ledger — is `-<TAB>legacy<TAB>-`, which nothing restores.
obj_taint() {
  local file="$obj_dir/taints" rows=""
  if [ ! -e "$file" ]; then
    case "$(obj_header "$obj_dir/report.md" "Deliverable state")" in
      unverified*) rows="-${obj_tab}legacy$obj_tab-$obj_nl" ;;
    esac
  fi
  rows="$rows$1$obj_tab$2$obj_tab$3"
  printf '%s\n%s\n' "$(cat "$file" 2>/dev/null)" "$rows" | sed '/^$/d' | obj_write "$file" || exit 1
}

# obj_restorable — a passing final verification may restore the
# deliverable state: <dir>/taints is a regular file with at least one
# line, and every line's kind is checks or verify-fail.
obj_restorable() {
  [ -f "$obj_dir/taints" ] && [ ! -L "$obj_dir/taints" ] || return 1
  LC_ALL=C awk -F'\t' '
    /^$/ { next }
    NF != 3 || ($2 != "checks" && $2 != "verify-fail") { bad = 1 }
    { n++ }
    END { exit (bad || !n) }' "$obj_dir/taints"
}

# obj_reviewer — the reviewer the session ran: the pinned `reviewer=` in
# .orca/config, else preflight's detection.
obj_reviewer() {
  local pinned=""
  [ -f "$repo_root/.orca/config" ] \
    && pinned="$(grep '^reviewer=' "$repo_root/.orca/config" 2>/dev/null | sed 's/^reviewer=//' | sort -u)"
  case "$pinned" in
    codex | claude) printf '%s' "$pinned"; return ;;
  esac
  codex_binary_check
  if [ "$codex_binary_ok" -eq 1 ]; then printf 'codex'; else printf 'claude'; fi
}

# ---- phase subcommands ----------------------------------------------------

obj_plan_accept() { # <dir> [--check]
  local check=0 proposal heading id state on facts existing ids="$obj_nl" kept_ids="$obj_nl" next kept=0 unblocked=0 i=0 acc title
  local listed=() reset=() uncited=() cited="" point u=0
  [ $# -eq 1 ] || { [ $# -eq 2 ] && [ "$2" = --check ]; } || fail BAD_ARGS "$objective_usage"
  [ $# -eq 2 ] && check=1
  obj_require_dir "$1"
  obj_require_live
  obj_ensure_spec
  obj_load "$obj_dir"
  proposal="$obj_dir/plan/proposed.md"
  [ -f "$proposal" ] && [ ! -L "$proposal" ] || fail NO_PLAN "$proposal is missing or not a regular file — the planner writes it"
  obj_require_no_open
  obj_require_no_active
  # The proposal is of the files as they stood when it was written: one
  # of them changed since means it is planned, and reviewed, again.
  for id in spec.md decisions.md objective.md; do
    [ ! "$obj_dir/$id" -nt "$proposal" ] \
      || fail SPEC_CHANGED "$id changed since plan/proposed.md was written — the proposal is of the files as they were; plan again (the planning gate, a new pass); nothing installed"
  done

  existing="$obj_nl$(printf '%s\n' "$obj_phases" | cut -f1)$obj_nl"
  next=$(($(obj_max_phase) + 1))
  while IFS= read -r heading; do
    [ -n "$heading" ] || continue
    case "$heading" in
      "!$obj_tab"*) fail PLAN_BAD_ID "not a phase heading in plan/proposed.md: ${heading#!"$obj_tab"}" ;;
    esac
    case "$ids" in
      *"$obj_nl$heading$obj_nl"*) fail PLAN_BAD_ID "$heading appears twice in plan/proposed.md" ;;
    esac
    ids="$ids$heading$obj_nl"
    case "$existing" in
      *"$obj_nl$heading$obj_nl"*) ;;
      *)
        [ "$heading" = "P$next" ] \
          || fail PLAN_BAD_ID "new phase $heading does not continue the sequence — the next id is P$next"
        next=$((next + 1)) ;;
    esac
  done <<EOF
$(obj_headings "$proposal" P)
EOF

  while IFS="$obj_tab" read -r id state _ on _; do
    case "$state" in done | blocked) ;; *) continue ;; esac
    # A phase blocked on a decision that is now decided goes back through
    # planning: rewritten (or dropped) like a pending one.
    if [ "$state" = blocked ] && [ "$(obj_decision_state "$on")" = decided ]; then
      unblocked=$((unblocked + 1))
      case "$ids" in *"$obj_nl$id$obj_nl"*) reset+=("$id") ;; esac
      continue
    fi
    case "$ids" in
      *"$obj_nl$id$obj_nl"*) ;;
      *) fail PLAN_REWRITES_DONE "$id ($state) is missing from plan/proposed.md — done phases, and blocked ones whose decision is not decided, are copied verbatim" ;;
    esac
    [ "$(obj_block "$obj_dir/phases.md" "$id")" = "$(obj_block "$proposal" "$id")" ] \
      || fail PLAN_REWRITES_DONE "$id ($state) differs from phases.md — done phases, and blocked ones whose decision is not decided, are copied byte for byte"
    kept_ids="$kept_ids$id$obj_nl"
    kept=$((kept + 1))
  done <<EOF
$obj_phases
EOF

  # A restarted phase — pending with a base recorded by its earlier
  # attempt — keeps that base, so it runs before any phase that has none:
  # a phase committed in between would sit inside its base, where its
  # review and its commit check's resets would take it in.
  local fresh=""
  while IFS= read -r heading; do
    case "$kept_ids" in *"$obj_nl$heading$obj_nl"*) continue ;; esac
    if [ -f "$obj_dir/phases/$heading/base" ]; then
      [ -z "$fresh" ] \
        || fail PLAN_BAD_ORDER "$heading was attempted from a recorded base and must run before $fresh, which plan/proposed.md puts first — order it ahead of every phase that has not started"
    elif [ -z "$fresh" ]; then
      fresh="$heading"
    fi
  done <<EOF
$(obj_headings "$proposal" P)
EOF

  # A phase the proposal drops must have left nothing on the branch.
  while IFS="$obj_tab" read -r id state _; do
    [ -n "$id" ] || continue
    case "$kept_ids" in *"$obj_nl$id$obj_nl"*) continue ;; esac
    case "$ids" in *"$obj_nl$id$obj_nl"*) continue ;; esac
    obj_check_drop "$id"
  done <<EOF
$obj_phases
EOF

  while IFS= read -r facts; do
    [ -n "$facts" ] || continue
    id="${facts%%"$obj_tab"*}"
    case "$kept_ids" in *"$obj_nl$id$obj_nl"*) continue ;; esac
    obj_check_new_phase "$facts"
    i=$((i + 1))
    acc="$(printf '%s' "$facts" | cut -f6)"
    title="$(printf '%s' "$facts" | cut -f7)"
    listed+=("phase.$i.id=$id" "phase.$i.title.b64=$(b64_encode_str "$title")" "phase.$i.acceptance=$acc")
  done <<EOF
$(obj_phase_facts "$proposal")
EOF

  # The Design points no phase of the proposal cites, done phases
  # included — reported, never refused. A phase citing `Design` whole
  # cites every point.
  cited="$(obj_phase_facts "$proposal" | cut -f9 | tr ';' '\n')"
  while IFS= read -r point; do
    [ -n "$point" ] || continue
    printf '%s\n' "$cited" | OBJ_PATH="$point" LC_ALL=C awk '
      $0 == "Design" || $0 == ENVIRON["OBJ_PATH"] { hit = 1 } END { exit !hit }' && continue
    u=$((u + 1))
    uncited+=("uncited.$u.b64=$(b64_encode_str "$point")")
  done <<EOF
$(obj_spec_paths "$obj_dir/spec.md" | LC_ALL=C awk 'index($0, "Design › ") == 1 && !seen[$0]++')
EOF

  if [ "$check" -eq 0 ]; then
    for id in ${reset[@]+"${reset[@]}"}; do obj_supersede_rounds "$id"; done
    # The plan was made against the spec as it reads now: its record and
    # phases.md go in together, and the proposal stays until both are in.
    obj_spec_rows "$proposal"
    obj_stage "$obj_dir/phases.md" <"$proposal"
    obj_install_plan "$obj_staged"
    rm -f "$proposal" 2>/dev/null || fail WRITE_ERROR "installed phases.md but could not remove $proposal"
    obj_refresh_blocked
  fi
  emit_frame rc=0 "accepted=$([ "$check" -eq 1 ] && printf no || printf yes)" "kept=$kept" "unblocked=$unblocked" \
    "restarted=$(obj_join ${reset[@]+"${reset[@]}"})" "phases=$i" ${listed[@]+"${listed[@]}"} \
    "uncited=$u" ${uncited[@]+"${uncited[@]}"}
}

# obj_check_drop <P> — a phase dropped from the plan after it was
# attempted (it has a phases/P<n>/ base or round state) may have left
# its unreviewed changes on the branch. The drop passes only when
# nothing since its base remains: the worktree clean (or absent) and the
# branch still at that base. Else PLAN_DROPS_WORK.
obj_check_drop() {
  local pdir="$obj_dir/phases/$1" base entry attempted=0 tip why=""
  [ -d "$pdir" ] || return 0
  for entry in base $obj_round_state superseded; do
    [ -e "$pdir/$entry" ] && attempted=1
  done
  [ "$attempted" -eq 1 ] || return 0
  base="$(head -1 "$pdir/base" 2>/dev/null)"
  if is_worktree_root "$obj_worktree"; then
    [ "$(obj_tree_state "$obj_worktree")" = clean ] || why="$obj_worktree has uncommitted changes (or no readable status)"
    tip="$(git -C "$obj_worktree" rev-parse -q --verify HEAD 2>/dev/null)"
  else
    tip="$(git --git-dir="$common_dir" rev-parse -q --verify "refs/heads/$obj_branch^{commit}" 2>/dev/null)"
  fi
  if [ -z "$why" ]; then
    if ! is_marker "$base"; then
      why="its base is not recorded"
    elif [ -n "$tip" ] && [ "$tip" != "$base" ]; then
      why="$obj_branch moved past its base ${base:0:7}"
    fi
  fi
  [ -z "$why" ] && return 0
  fail PLAN_DROPS_WORK "$1 was attempted and plan/proposed.md drops it, but its work may still be on the branch: $why — keep it, rewritten as a pending phase that finishes or undoes that work, or revert it first"
}

obj_join() { # <id...> — comma-separated, `-` when none
  local IFS=,
  [ $# -gt 0 ] && printf '%s' "$*" || printf -- '-'
}

# The round state of a phase's earlier attempt: everything the round
# engine, the implementer, the brief, and the exploration notes left in
# phases/P<n>/, but base.
obj_round_state="reviews responses declines.md overrides action notes.md brief.md exploration.md snapshot trees reviewers"

# obj_supersede_rounds <P> — a blocked phase replanned under its id starts
# over: its earlier attempt's round state moves to the first free
# phases/P<n>/superseded/<k>/, so `rounds next` answers `implement 0`
# against the new brief. base stays — the restarted phase is judged from
# the same commit.
obj_supersede_rounds() {
  local pdir="$obj_dir/phases/$1" entry k=1 found=0
  [ -d "$pdir" ] || return 0
  [ ! -L "$obj_dir/phases" ] && [ ! -L "$pdir" ] \
    || fail WRITE_ERROR "$pdir or its parent is a symlink — nothing installed"
  for entry in $obj_round_state; do
    { [ -e "$pdir/$entry" ] || [ -L "$pdir/$entry" ]; } && found=1
  done
  [ "$found" -eq 1 ] || return 0
  while [ -e "$pdir/superseded/$k" ]; do k=$((k + 1)); done
  mkdir -p "$pdir/superseded/$k" 2>/dev/null || fail WRITE_ERROR "could not create $pdir/superseded/$k"
  for entry in $obj_round_state; do
    if [ -e "$pdir/$entry" ] || [ -L "$pdir/$entry" ]; then
      mv "$pdir/$entry" "$pdir/superseded/$k/$entry" 2>/dev/null \
        || fail WRITE_ERROR "could not move $pdir/$entry aside — re-run to finish"
    fi
  done
}

# obj_refresh_blocked — report.md's `## Blocked` rewritten from the
# installed phases.md, when there is a report.
obj_refresh_blocked() {
  [ -f "$obj_dir/report.md" ] || return 0
  obj_phases="$(obj_entries "$obj_dir/phases.md" P)"
  obj_write_report "" "" "$(obj_blocked_body)" "" ""
}

obj_phase_add() { # <dir> <block-file>
  local file="$2" headings id want facts block current restarted
  obj_require_dir "$1"
  obj_require_live
  obj_ensure_spec
  obj_load "$obj_dir"
  obj_require_no_active
  obj_require_no_open
  obj_require_no_blocked
  restarted="$(obj_restarted)"
  [ -z "$restarted" ] \
    || fail RESTART_PENDING "$restarted restarts from its earlier base and must run before any new phase — run it first (/orca:open); nothing added"
  [ -f "$file" ] || fail NO_FILE "$file is missing or not a regular file"
  headings="$(obj_headings "$file" P)"
  case "$headings" in
    '' | *"$obj_nl"*) fail PLAN_BAD_PHASE "$file must hold exactly one phase block — one \`## P<n> — <title>\` heading" ;;
    "!$obj_tab"*) fail PLAN_BAD_ID "not a phase heading in $file: ${headings#!"$obj_tab"}" ;;
  esac
  LC_ALL=C awk '/^## / { exit } /[^ \t\r]/ { bad = 1; exit } END { exit bad }' "$file" \
    || fail PLAN_BAD_PHASE "$file has text before its phase heading"
  id="$headings"
  want="P$(($(obj_max_phase) + 1))"
  facts="$(obj_phase_facts "$file")"
  obj_check_new_phase "$facts" "loop verify"
  block="$(obj_block "$file" "$id")"
  block="## $want — ${block#"## $id — "}"
  current="$(cat "$obj_dir/phases.md" 2>/dev/null)"
  obj_spec_rows "" "$want" "$(printf '%s' "$facts" | cut -f9)"
  obj_stage "$obj_dir/phases.md" <<EOF
${current:-# Phases}

$block
EOF
  obj_install_plan "$obj_staged"
  emit_frame rc=0 "phase=$want" "acceptance=$(printf '%s' "$facts" | cut -f6)"
}

# obj_exploration_note <P> — the path of the planner's notes for the
# phase on stdout, when they are this phase's: plan/notes/P<n>.md a
# regular file, reached through no symlink, whose first line is
# `# Exploration: ` plus the phase's heading text. Else nothing — a note
# left by a dropped phase never reaches the one that took a title after
# it.
obj_exploration_note() {
  local note="$obj_dir/plan/notes/$1.md" heading first=""
  [ ! -L "$obj_dir/plan" ] && [ ! -L "$obj_dir/plan/notes" ] && [ ! -L "$note" ] && [ -f "$note" ] || return 0
  heading="$(obj_block "$obj_dir/phases.md" "$1" | sed -n 1p)"
  IFS= read -r first <"$note" 2>/dev/null || [ -n "$first" ] || return 0
  [ "$first" = "# Exploration: ${heading#"## "}" ] && printf '%s' "$note"
  return 0
}

# obj_place_exploration <P> <pdir> <started> — phases/P<n>/exploration.md
# for the phase being started; sets obj_exploration to its path, or
# empty. A pending phase gets the current matching note or none (a copy
# an interrupted start left is replaced or removed); an active one keeps
# what its start gave it.
obj_place_exploration() {
  local target="$2/exploration.md" note
  obj_exploration=""
  if [ "$3" = yes ]; then
    note="$(obj_exploration_note "$1")"
    if [ -n "$note" ]; then
      obj_write "$target" <"$note" || exit 1
    elif [ -e "$target" ] || [ -L "$target" ]; then
      rm -f "$target" 2>/dev/null || fail WRITE_ERROR "could not remove $target"
    fi
  fi
  if [ -f "$target" ] && [ ! -L "$target" ]; then
    obj_exploration="$target"
  fi
}

obj_phase_start() { # <dir> <P>
  local p="$2" pdir started=no base base_kept=yes brief restarted
  obj_require_dir "$1"
  obj_require_live
  obj_ensure_spec
  obj_load "$obj_dir"
  obj_require_header
  obj_require_phase "$p"
  case "$obj_phase_state" in
    pending) started=yes ;;
    active) ;;
    *) fail PHASE_STATE "$p is $obj_phase_state — only a pending or active phase starts" ;;
  esac
  [ "$obj_active" -eq 0 ] || [ "$obj_active_id" = "$p" ] \
    || fail PHASE_ACTIVE "$obj_active_id is active — one phase runs at a time"
  # A new phase starts only when the pass may run; an active one resumes.
  if [ "$started" = yes ]; then
    obj_require_no_blocked
    obj_require_no_open
    if [ ! -f "$obj_dir/phases/$p/base" ]; then
      restarted="$(obj_restarted "$p")"
      [ -z "$restarted" ] \
        || fail RESTART_PENDING "$restarted restarts from its earlier base and runs before $p — start $restarted first; nothing done"
    fi
    # A citation spec.md no longer has stops a phase before it starts;
    # an active one resumes, and its brief marks the section instead.
    obj_check_spec "$p" "$(obj_phase_field "$p" 9)"
    # Nor does a phase start on sections that changed since its plan
    # was accepted: its acceptance lines were written for the old text.
    obj_spec_changed
    case "$obj_nl$obj_changed$obj_nl" in
      *"$obj_nl$p$obj_nl"*)
        fail SPEC_CHANGED "the spec sections $p cites changed since the plan was accepted — replan (the planning gate) before it starts; nothing done" ;;
    esac
  fi
  pdir="$obj_dir/phases/$p"
  if [ -L "$obj_dir/phases" ] || [ -L "$pdir" ]; then
    fail WRITE_ERROR "$pdir or its parent is a symlink — nothing written"
  fi

  obj_arrive
  mkdir -p "$pdir" 2>/dev/null || fail WRITE_ERROR "could not create $pdir"
  base="$(head -1 "$pdir/base" 2>/dev/null)"
  if ! is_marker "$base" || ! git --git-dir="$common_dir" cat-file -e "$base^{commit}" 2>/dev/null; then
    base="$(git -C "$obj_worktree" rev-parse -q --verify HEAD 2>/dev/null)" \
      || fail GIT_ERROR "could not read HEAD in $obj_worktree"
    printf '%s\n' "$base" | obj_write "$pdir/base" || exit 1
    base_kept=no
  fi
  brief="$(obj_render_brief "$p")"
  printf '%s\n' "$brief" | obj_write "$pdir/brief.md" || exit 1
  obj_place_exploration "$p" "$pdir" "$started"
  # The round engine guards this work tree's tree (rounds.sh, the tree guard).
  printf '%s\n' "$obj_worktree" | obj_write "$pdir/worktree" || exit 1
  [ "$started" = yes ] && obj_set_phase "$p" active
  emit_frame rc=0 "dir=$pdir" "phase=$p" "started=$started" "base=$base" "base_kept=$base_kept" \
    "brief=$pdir/brief.md" "exploration=$obj_exploration" "worktree=$obj_worktree" "branch=$obj_branch" "${obj_arrival_keys[@]}"
}

obj_phase_done() { # <dir> <P> <sha>
  local p="$2" sha short base facts line key value decisions entry heading checks
  local rounds=0 chfixed=0 fixed_after="" declined="" pass="" baseline="" reviewers="" commands="" verdict="" cands=""
  local assigned ledger_rows="" report_lines="" ids="" added=0 current state_line="" why final=verified
  obj_require_dir "$1"
  obj_require_live
  obj_load "$obj_dir"
  obj_require_phase "$p"
  [ "$obj_phase_state" = active ] || fail PHASE_STATE "$p is $obj_phase_state — only an active phase is done"
  sha="$(git --git-dir="$common_dir" rev-parse -q --verify "$3^{commit}" 2>/dev/null)" \
    || fail BAD_REF "'$3' does not name a commit in this repository"
  short="${sha:0:7}"
  # The phase's commit is past its recorded base: never the base itself
  # (a check of the wrong commit), never off its line.
  base="$(head -1 "$obj_dir/phases/$p/base" 2>/dev/null)"
  if [ -n "$base" ]; then
    [ "$sha" != "$base" ] \
      || fail BAD_COMMIT "$short is $p's base — the phase's own commit is past it; nothing written"
    git --git-dir="$common_dir" merge-base --is-ancestor "$base" "$sha" 2>/dev/null \
      || fail BAD_COMMIT "$short does not descend from $p's base ${base:0:7} — not this phase's commit; nothing written"
  fi

  # The round engine judges the phase's findings — one classification for
  # its gates and this report.
  [ -d "$obj_dir/phases/$p" ] || fail BAD_ROUNDS "$obj_dir/phases/$p/responses/round-0.json is missing — the phase never ran"
  facts="$(bash "$orca_scripts_dir/orca.sh" rounds facts "$obj_dir/phases/$p")" \
    || { printf '%s\n' "$facts" | grep '^FAIL:'; exit 1; }
  while IFS= read -r line; do
    key="${line%%"$obj_tab"*}" value="${line#*"$obj_tab"}"
    case "$key" in
      rounds) rounds="$value" ;;
      chfixed) chfixed="$value" ;;
      fixed_after) fixed_after="$value" ;;
      declined) declined="$value" ;;
      pass) pass="$value" ;;
      baseline) baseline="$value" ;;
      reviewers) reviewers="$value" ;;
      commands) commands="$value" ;;
      verdict) verdict="$value" ;;
      cand) cands="$cands$line$obj_nl" ;;
    esac
  done <<EOF
$facts
EOF

  assigned="$(printf '%s' "$cands" | OBJ_LEDGER="$obj_dir/followups" LC_ALL=C awk \
    -v phase="$p" -v present="$(obj_followups "$obj_dir" | tr '\n' ' ')" "$obj_assign_awk")"
  while IFS= read -r line; do
    key="${line%%"$obj_tab"*}" value="${line#*"$obj_tab"}"
    case "$key" in
      L) ledger_rows="$ledger_rows$value$obj_nl" ;;
      R) report_lines="$report_lines$value$obj_nl" ;;
      ids) ids="$value" ;;
      added) added="$value" ;;
    esac
  done <<EOF
$assigned
EOF

  decisions="$(obj_phase_field "$p" 4)"
  if [ "$decisions" = - ] || [ -z "$decisions" ]; then decisions=none; else decisions="$(commas "$decisions")"; fi
  if [ "$pass" = false ]; then checks=fail; else checks="pass${baseline:+ (known red at base: $baseline)}"; fi
  heading="$p — $obj_phase_title — $short"
  entry="### $heading$obj_nl- Decisions: $decisions"
  entry="$entry$obj_nl- Review: ${reviewers:-$(obj_reviewer)}, $rounds round$([ "$rounds" = 1 ] || printf s), Critical/High fixed $chfixed"
  [ -z "$fixed_after" ] || entry="$entry$obj_nl- Fixed after the last review: $fixed_after"
  [ -z "$declined" ] || entry="$entry$obj_nl- Declined: $declined"
  [ -z "$ids" ] || entry="$entry$obj_nl- Follow-ups: $ids"
  entry="$entry$obj_nl- Checks: $checks${commands:+ — $commands}"

  case "$verdict" in
    checks) why="with checks failing" ;;
    unfixed) why="with Critical/High findings unresolved" ;;
    unreviewed) why="unreviewed" ;;
    *) why="" ;;
  esac
  current="$(obj_header "$obj_dir/report.md" "Deliverable state")"
  case "$current" in
    unverified*) final=unverified ;;
    *)
      if [ -n "$why" ]; then
        state_line="**Deliverable state:** unverified — $p ($short) committed $why"
        final=unverified
      fi ;;
  esac

  [ -z "$why" ] || obj_taint "$p" "$verdict" "$sha"
  if [ -n "$ledger_rows" ]; then
    printf '%s\n%s' "$(cat "$obj_dir/followups" 2>/dev/null)" "$ledger_rows" \
      | sed '/^$/d' | obj_write "$obj_dir/followups" || exit 1
  fi
  obj_write_report "$p" "$entry" "$(obj_blocked_body)" "${report_lines%"$obj_nl"}" "$state_line"
  obj_set_phase "$p" 'done' Commit "$sha"
  emit_frame rc=0 "phase=$p" "commit=$sha" "headline.b64=$(b64_encode_str "$heading")" \
    "followups_added=$added" "deliverable_state=$final" "report=$obj_dir/report.md"
}

obj_phase_block() { # <dir> <P> <D>
  local p="$2" d="$3" waiting
  [[ $d =~ ^D[1-9][0-9]*$ ]] || fail BAD_ARGS "'$d' is not a decision id (D<n>)"
  obj_require_dir "$1"
  obj_require_live
  obj_load "$obj_dir"
  obj_require_phase "$p"
  [ "$obj_phase_state" = active ] || fail PHASE_STATE "$p is $obj_phase_state — only an active phase blocks"
  [ -n "$(obj_decision_state "$d")" ] || fail NO_DECISION "$d is not in decisions.md — write the open decision first"
  obj_write_report "$p" "" "$(obj_blocked_body "$p" "$d")" "" ""
  obj_set_phase "$p" blocked "Blocked on" "$d"
  waiting="$(printf '%s\n' "$obj_phases" | LC_ALL=C awk -F'\t' -v id="$p" '
    $1 == id { after = 1; next }
    after && $2 != "active" && $2 != "done" && $2 != "blocked" && $1 != "" { n++ }
    END { print n + 0 }')"
  emit_frame rc=0 "phase=$p" "blocked_on=$d" "waiting=$waiting"
}

obj_verify_done() { # <dir> pass|fail [<why>]
  local result="$2" why="${3:-}" tip short line current state_line="" history="" final=verified restored=no spec_id
  case "$result" in
    pass) [ -z "$why" ] || fail BAD_ARGS "a pass takes no reason — $objective_usage" ;;
    fail) [ -n "$why" ] || fail BAD_ARGS "a fail names what failed — $objective_usage" ;;
    *) fail BAD_ARGS "'$result' is not pass or fail — $objective_usage" ;;
  esac
  obj_require_dir "$1"
  obj_require_live
  obj_load "$obj_dir"
  obj_require_header
  [ "$obj_total" -gt 0 ] || fail NO_PHASE "no phase in phases.md — nothing to verify"
  [ "$obj_done" -eq "$obj_total" ] \
    || fail PHASE_STATE "$obj_done of $obj_total phases done — the final verification runs once every phase is done"
  tip="$(git --git-dir="$common_dir" rev-parse -q --verify "refs/heads/$obj_branch^{commit}" 2>/dev/null)" \
    || fail GIT_ERROR "could not read the tip of $obj_branch"
  short="${tip:0:7}"
  why="$(printf '%s' "$why" | LC_ALL=C tr '\001-\037' ' ')"
  line="**Final verification:** $result after $obj_last_id ($short)${why:+ — $why}"
  current="$(obj_header "$obj_dir/report.md" "Deliverable state")"
  case "$current" in
    unverified*)
      final=unverified
      if [ "$result" = pass ] && obj_restorable; then
        state_line="**Deliverable state:** verified"
        history="(was $current; restored by final verification after $obj_last_id ($short))"
        final=verified restored=yes
      fi ;;
    *)
      if [ "$result" = fail ]; then
        state_line="**Deliverable state:** unverified — final verification failed after $obj_last_id ($short): $why"
        final=unverified
      fi ;;
  esac
  [ "$result" = pass ] || obj_taint final verify-fail "$tip"
  spec_id="$(git hash-object "$obj_dir/spec.md" 2>/dev/null)" && [ -n "$spec_id" ] \
    || fail GIT_ERROR "could not hash $obj_dir/spec.md — nothing written"
  obj_write_report "" "" "$(obj_blocked_body)" "" "$state_line" "$line" "$history"
  # Written last: a failure here leaves the old hash, and the
  # verification reads stale, never as covering a spec it did not judge.
  printf '%s\n' "$spec_id" | obj_write "$obj_dir/spec-verified" || exit 1
  emit_frame rc=0 "result=$result" "phase=$obj_last_id" "tip=$tip" \
    "deliverable_state=$final" "restored=$restored" "report=$obj_dir/report.md"
}

obj_baseline() { # <dir> add <description> <reason>
  local desc reason last
  [ "$2" = add ] || fail BAD_ARGS "$objective_usage"
  desc="$(obj_plain "$3")" reason="$(obj_plain "$4")"
  [ -n "${desc// /}" ] && [ -n "${reason// /}" ] \
    || fail BAD_ARGS "a baseline entry needs a description and a reason — $objective_usage"
  obj_require_dir "$1"
  obj_require_live
  last="$(LC_ALL=C awk -F'\t' '$1 ~ /^B[1-9][0-9]*$/ && substr($1, 2) + 0 > max { max = substr($1, 2) + 0 } END { print max + 0 }' \
    "$obj_dir/baseline" 2>/dev/null)" || last=0
  printf '%s\n%s\n' "$(cat "$obj_dir/baseline" 2>/dev/null)" "B$((last + 1))$obj_tab$desc$obj_tab$reason" \
    | sed '/^$/d' | obj_write "$obj_dir/baseline" || exit 1
  emit_frame rc=0 "id=B$((last + 1))" wrote=baseline
}

obj_decision_add() { # <dir> <file|->
  local file="$2" entry existing last state
  obj_require_dir "$1"
  obj_require_live
  if [ "$file" = - ]; then
    entry="$(cat)" || fail BAD_ARGS "could not read the entry from stdin"
  else
    [ -f "$file" ] || fail NO_FILE "$file is missing or not a regular file"
    entry="$(cat "$file")" || fail NO_FILE "could not read $file"
  fi
  entry="$(printf '%s\n' "$entry" | LC_ALL=C awk 'NF { started = 1 } started { print }')"
  [[ ${entry%%"$obj_nl"*} =~ ^##\ —\ [^[:space:]] ]] \
    || fail BAD_ENTRY "the entry's first line must be \`## — <question>\` (no id): got '${entry%%"$obj_nl"*}'"
  [ "$(printf '%s\n' "$entry" | grep -c '^## ')" = 1 ] \
    || fail BAD_ENTRY "the input must hold exactly one entry — one \`## \` heading"
  state="$(printf '%s\n' "$entry" | LC_ALL=C awk '/^\*\*State:\*\* / { v = substr($0, 12); sub(/^ +/, "", v); sub(/[ ,;].*$/, "", v); print v; exit }')"
  case "$state" in
    open | decided | deferred) ;;
    '') fail BAD_ENTRY "the entry has no \`**State:**\` line" ;;
    *) fail BAD_ENTRY "the entry's state is '$state', not open, decided, or deferred" ;;
  esac
  last="$(LC_ALL=C awk 'match($0, /^## D[1-9][0-9]* /) { n = substr($0, 5, RLENGTH - 5) + 0; if (n > max) max = n } END { print max + 0 }' \
    "$obj_dir/decisions.md" 2>/dev/null)" || last=0
  entry="## D$((last + 1)) ${entry#"## "}"
  existing="$(cat "$obj_dir/decisions.md" 2>/dev/null)"
  if [ -n "$existing" ]; then
    printf '%s\n\n%s\n' "$existing" "$entry"
  else
    printf '%s\n' "$entry"
  fi | obj_write "$obj_dir/decisions.md" || exit 1
  emit_frame rc=0 "id=D$((last + 1))" wrote=decisions.md
}

# ---- archive and unarchive ------------------------------------------------

# ---- spikes ---------------------------------------------------------------

# obj_spike_path <S> — the spike's scratch worktree. The only source of
# that path: it is built from the objective's directory, never read.
obj_spike_path() {
  printf '%s' "$repo_root/.orca/spikes/${obj_dir##*/}-$1"
}

# obj_spikes_dir_ok — exit 0 iff the objective's spikes/ is a real
# directory. A symlinked one is never read or written through.
obj_spikes_dir_ok() {
  [ -d "$obj_dir/spikes" ] && [ ! -L "$obj_dir/spikes" ]
}

# obj_spike_ids — the ids this objective's spikes have taken, one per
# line: from spikes/S<n>.md, spikes/S<n>.draft.md, and its scratch
# worktrees.
obj_spike_ids() {
  local f name
  for f in "$obj_dir"/spikes/S*.md "$repo_root/.orca/spikes/${obj_dir##*/}"-S*; do
    [ -e "$f" ] || [ -L "$f" ] || continue
    name="${f##*/}"
    name="${name#"${obj_dir##*/}-"}"
    name="${name%.md}"; name="${name%.draft}"
    [[ $name =~ ^S[1-9][0-9]{0,5}$ ]] && printf '%s\n' "$name"
  done
  return 0
}

# obj_spike_files — the objective's spikes/S<n>.md files, by id: regular
# files in a real spikes/ directory only.
obj_spike_files() {
  local f name
  obj_spikes_dir_ok || return 0
  for f in "$obj_dir"/spikes/S*.md; do
    name="${f##*/}"; name="${name%.md}"
    [ -f "$f" ] && [ ! -L "$f" ] && [[ $name =~ ^S[1-9][0-9]{0,5}$ ]] && printf '%s\t%s\n' "${name#S}" "$f"
  done | sort -n | cut -f2
}

# obj_spike_field <file> <key> [head] — the value of the file's first
# line opening `**<key>:**`, spaces, tabs, and a carriage return trimmed
# from both ends, nothing else changed; empty when that first line has
# no value. With `head`, only the header is read: the lines after the
# title up to the first that is not a `**Key:**` line — never the
# question or the findings below.
obj_spike_field() {
  [ -f "$1" ] || return 0
  LC_ALL=C awk -v key="**$2:**" -v head="${3:-}" '
    head != "" && NR > 1 && !/^\*\*[A-Za-z ]+:\*\*/ { exit }
    index($0, key) == 1 {
      v = substr($0, length(key) + 1)
      sub(/^[ \t\r]+/, "", v); sub(/[ \t\r]+$/, "", v)
      print v
      exit
    }' "$1"
}

# obj_spikes_line — the digest's spikes: `none`, the count, or the count
# and the ids still running.
obj_spikes_line() {
  local f n=0 running=""
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    n=$((n + 1))
    if [ "$(obj_spike_field "$f" State head)" = running ]; then
      f="${f##*/}"
      running="$running${running:+, }${f%.md}"
    fi
  done <<EOF
$(obj_spike_files)
EOF
  if [ "$n" -eq 0 ]; then
    printf 'none'
  elif [ -n "$running" ]; then
    printf '%s (running: %s)' "$n" "$running"
  else
    printf '%s' "$n"
  fi
}

# obj_spike_remove <S> — removes the spike's scratch worktree, and only
# ever through `git worktree remove`: on a real directory whose resolved
# path is still <repo-root>/.orca/spikes/<name> — no symlink anywhere on
# the way — and nothing is deleted by hand but an empty directory a
# failed `worktree add` left. Sets obj_spike_removed to yes | no |
# absent, and prints a REMOVE_FAILED line when the path stays. Never
# fails.
obj_spike_remove() {
  local wt
  obj_spike_removed=absent
  [[ $1 =~ ^S[1-9][0-9]{0,5}$ ]] || return 0
  wt="$(obj_spike_path "$1")"
  [ -e "$wt" ] || [ -L "$wt" ] || return 0
  if [ ! -L "$wt" ] && [ -d "$wt" ] \
    && [ "$(canonicalize "$wt")" = "$(canonicalize "$repo_root")/.orca/spikes/${wt##*/}" ]; then
    git --git-dir="$common_dir" worktree remove --force "$wt" >/dev/null 2>&1 || true
    if [ -d "$wt" ] && [ ! -L "$wt" ]; then
      rmdir "$wt" 2>/dev/null && git --git-dir="$common_dir" worktree prune >/dev/null 2>&1
    fi
  fi
  if [ -e "$wt" ] || [ -L "$wt" ]; then
    obj_spike_removed=no
    printf 'REMOVE_FAILED:\t%s\n' "$wt"
  else
    obj_spike_removed=yes
  fi
}

# obj_spike_close <file> <state> <verdict> <answer> <draft> — ends the
# spike file in place: its State line set, `**Ended:**` (and for a done
# one Verdict and Answer) after the header lines, the rest kept, then
# <draft> (empty for none) from its first `## ` heading on. The whole
# file is rendered beside it first and renamed over it only when every
# read succeeded and the result carries the new state; otherwise exit 1
# and <file> is untouched. The caller holds the claim lock.
obj_spike_close() {
  local file="$1" state="$2" draft="$5" tmp
  [ -f "$file" ] && [ ! -L "$file" ] && [ -r "$file" ] || return 1
  tmp="$(mktemp "${file%/*}/.obj.XXXXXX" 2>/dev/null)" || return 1
  if OBJ_STATE="$state" OBJ_VERDICT="$3" OBJ_ANSWER="$4" OBJ_ENDED="$(date -u '+%Y-%m-%dT%H:%M:%SZ')" LC_ALL=C awk '
      function tail_lines() {
        print "**Ended:** " ENVIRON["OBJ_ENDED"]
        if (ENVIRON["OBJ_STATE"] == "done") {
          print "**Verdict:** " ENVIRON["OBJ_VERDICT"]
          print "**Answer:** " ENVIRON["OBJ_ANSWER"]
        }
      }
      NR == 1 { print; next }
      !past && /^\*\*State:\*\*/ { print "**State:** " ENVIRON["OBJ_STATE"]; next }
      !past && /^\*\*(Ended|Verdict|Answer):\*\*/ { next }
      !past && /^\*\*[A-Za-z ]+:\*\*/ { print; next }
      !past { tail_lines(); past = 1 }
      { buf[++n] = $0; if ($0 ~ /[^ \t\r]/) last = n }
      END {
        if (!past) tail_lines()
        for (i = 1; i <= last; i++) print buf[i]
      }' "$file" >"$tmp" 2>/dev/null \
    && { [ -z "$draft" ] || LC_ALL=C awk '
      /^## / { inside = 1 }
      inside { buf[++n] = $0; if ($0 ~ /[^ \t\r]/) last = n }
      END { if (last) print ""; for (i = 1; i <= last; i++) print buf[i] }' "$draft" >>"$tmp" 2>/dev/null; } \
    && [ "$(obj_spike_field "$tmp" State head)" = "$state" ] \
    && mv -f "$tmp" "$file" 2>/dev/null; then
    return 0
  fi
  rm -f "$tmp" 2>/dev/null
  return 1
}

# obj_spike_sweep — archive's cleanup, under the claim lock archive
# holds: every spike still running is abandoned, and every scratch
# worktree of the objective removed. A spike file or draft that is not a
# regular file in a real spikes/ directory is left alone. Nothing here
# fails the archive.
obj_spike_sweep() {
  local f id draft
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    [ "$(obj_spike_field "$f" State head)" = running ] || continue
    id="${f##*/}"; id="${id%.md}"
    draft="$obj_dir/spikes/$id.draft.md"
    [ -f "$draft" ] && [ ! -L "$draft" ] || draft=""
    if obj_spike_close "$f" abandoned "" "" "$draft" && [ -n "$draft" ]; then
      rm -f "$draft" 2>/dev/null
    fi
  done <<EOF
$(obj_spike_files)
EOF
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    obj_spike_remove "$id" >/dev/null 2>&1
  done <<EOF
$(obj_spike_ids | sort -u)
EOF
  return 0
}

obj_spike_start() { # <dir> <minutes> <question-file|->
  local minutes="$2" src="$3" question title n id wt commit file out lower
  # A relative question file is the caller's, read from where they stand.
  case "$src" in - | /*) ;; *) src="$PWD/$src" ;; esac
  obj_require_dir "$1"
  obj_require_live
  obj_load "$obj_dir"
  obj_require_header
  [[ $minutes =~ ^[1-9][0-9]{0,2}$ ]] && [ "$minutes" -le 120 ] \
    || fail BAD_ARGS "'$minutes' is not a timebox in minutes, an integer from 1 to 120"
  if [ "$src" = - ]; then
    question="$(cat)" || fail BAD_ARGS "could not read the question from stdin"
  else
    [ -f "$src" ] || fail NO_FILE "$src is missing or not a regular file"
    question="$(cat -- "$src" 2>/dev/null)" || fail NO_FILE "could not read $src"
  fi
  question="$(printf '%s\n' "$question" | LC_ALL=C awk '
    { sub(/\r$/, "") }
    !n && !/[^ \t]/ { next }
    { buf[++n] = $0; if ($0 ~ /[^ \t]/) last = n }
    END { for (i = 1; i <= last; i++) print buf[i] }')"
  [ -n "$question" ] || fail BAD_ARGS "the question is empty"
  commit="$(git --git-dir="$common_dir" rev-parse -q --verify "refs/heads/$obj_branch^{commit}" 2>/dev/null)" \
    || commit="$obj_base_commit"

  # The id is taken and the files written under the lock: of two starts
  # at once, each gets its own.
  obj_lock
  obj_require_live
  if [ -L "$repo_root/.orca" ] || [ -L "$obj_dir/spikes" ] || [ -L "$repo_root/.orca/spikes" ] \
    || { [ -e "$obj_dir/spikes" ] && [ ! -d "$obj_dir/spikes" ]; } \
    || { [ -e "$repo_root/.orca/spikes" ] && [ ! -d "$repo_root/.orca/spikes" ]; }; then
    fail WRITE_ERROR "$obj_dir/spikes or $repo_root/.orca/spikes is a symlink or not a directory — nothing written"
  fi
  # A directory that cannot be listed would hide the ids already taken.
  for out in "$obj_dir/spikes" "$repo_root/.orca/spikes"; do
    [ ! -e "$out" ] || { [ -r "$out" ] && [ -w "$out" ] && [ -x "$out" ] && ls "$out" >/dev/null 2>&1; } \
      || fail WRITE_ERROR "$out cannot be listed or written — nothing written"
  done
  n="$(obj_spike_ids | LC_ALL=C awk '{ v = substr($0, 2) + 0; if (v > max) max = v } END { print max + 1 }')"
  [ "$n" -le 999999 ] || fail WRITE_ERROR "$obj_dir has no spike id left past S999999 — nothing written"
  id="S$n"
  wt="$(obj_spike_path "$id")"
  file="$obj_dir/spikes/$id.md"
  for out in "$file" "$obj_dir/spikes/$id.draft.md" "$wt"; do
    [ ! -e "$out" ] && [ ! -L "$out" ] || fail WRITE_ERROR "$out is already there — nothing written"
  done
  mkdir -p "$obj_dir/spikes" "$repo_root/.orca/spikes" 2>/dev/null \
    || fail WRITE_ERROR "could not create $obj_dir/spikes or $repo_root/.orca/spikes"
  # A failed add can still leave the checkout behind (a failing
  # post-checkout hook does): whatever it left is removed before the one
  # lock retry and before the failure.
  if ! out="$(git --git-dir="$common_dir" worktree add --detach "$wt" "$commit" 2>&1)"; then
    obj_spike_remove "$id" >/dev/null 2>&1
    # Matched in the shell, not through a pipe: grep leaving early on a
    # long diagnostic would fail the pipeline and skip the retry.
    lower="$(printf '%s' "$out" | tr '[:upper:]' '[:lower:]')"
    if [ "$obj_spike_removed" != no ] && [[ $lower == *.lock* || $lower == *"another git process"* ]]; then
      sleep 1
      out="$(git --git-dir="$common_dir" worktree add --detach "$wt" "$commit" 2>&1)" || wt=""
    else
      wt=""
    fi
    if [ -z "$wt" ]; then
      obj_spike_remove "$id" >/dev/null 2>&1
      wt="$(obj_spike_path "$id")"
      [ "$obj_spike_removed" != no ] || out="$out — $wt was left behind; remove it with git worktree remove --force"
      fail WORKTREE_FAILED "could not add the scratch worktree: $(printf '%s' "$out" | tr '\n' ' ' | tail -c 400)"
    fi
  fi
  # 98: the truncation keeps n - 1 bytes and adds a three-byte ellipsis,
  # so the title stays within 100.
  title="$(obj_trunc "$(printf '%s\n' "$question" | sed -n 1p | tr '\t' ' ')" 98)"
  # shellcheck disable=SC2016  # the backticks are markdown, not expansions
  if ! printf '# %s — %s\n**State:** running\n**Commit:** `%s`\n**Timebox:** %sm\n**Started:** %s\n\n## Question\n\n%s\n' \
    "$id" "$title" "$commit" "$minutes" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$question" | obj_write "$file"; then
    obj_spike_remove "$id" >/dev/null 2>&1
    exit 1
  fi
  obj_unlock
  emit_frame rc=0 "id=$id" "spike=$file" "draft=$obj_dir/spikes/$id.draft.md" "worktree=$wt" "commit=$commit" "minutes=$minutes"
}

obj_spike_end() { # <dir> <S> [--abandon]
  local id="$2" abandon=0 file draft state verdict="-" answer=""
  [ $# -eq 3 ] && abandon=1
  obj_require_dir "$1"
  [[ $id =~ ^S[1-9][0-9]{0,5}$ ]] || fail BAD_ARGS "'$id' is not a spike id (S<n>)"
  file="$obj_dir/spikes/$id.md"
  draft="$obj_dir/spikes/$id.draft.md"
  # Under the lock from the first read to the last removal: of two ends,
  # or an end and an archive, the second sees what the first wrote.
  obj_lock
  obj_spikes_dir_ok && [ -f "$file" ] && [ ! -L "$file" ] || fail NO_SPIKE "$file is missing or not a regular file"
  state="$(obj_spike_field "$file" State head)"
  case "$state" in
    'done' | abandoned)
      [ "$state" = abandoned ] || verdict="$(obj_spike_field "$file" Verdict head)"
      # A draft still here was folded in by an end that stopped short, or
      # arrived after the spike was closed: either way it is no longer
      # anyone's, and the closed file is never rewritten.
      [ ! -f "$draft" ] || [ -L "$draft" ] || rm -f "$draft" 2>/dev/null || true
      obj_spike_remove "$id"
      emit_frame rc=0 "id=$id" ended=no "state=$state" "verdict=${verdict:--}" "removed=$obj_spike_removed" "spike=$file"
      return ;;
    running) ;;
    *) fail NO_SPIKE "$file has no **State:** line reading running, done, or abandoned — nothing changed" ;;
  esac
  # The findings are judged before anything is touched: a bad draft
  # leaves the spike running, its draft and its worktree in place.
  if [ "$abandon" -eq 0 ]; then
    [ -f "$draft" ] && [ ! -L "$draft" ] && [ -r "$draft" ] \
      || fail NO_FINDINGS "$draft is missing — the spike left no findings; end it with --abandon, or have them written first"
    verdict="$(obj_spike_field "$draft" Verdict)"
    answer="$(obj_spike_field "$draft" Answer)"
    case "$verdict" in
      yes | no | partial | inconclusive) ;;
      *) fail BAD_FINDINGS "$draft's first **Verdict:** line does not read yes, no, partial, or inconclusive — nothing changed" ;;
    esac
    [ -n "$answer" ] || fail BAD_FINDINGS "$draft's first **Answer:** line has no text — nothing changed"
    state='done'
  else
    state=abandoned
    [ -f "$draft" ] && [ ! -L "$draft" ] || draft=""
  fi
  obj_spike_close "$file" "$state" "$verdict" "$answer" "$draft" \
    || fail WRITE_ERROR "could not rewrite $file — nothing changed"
  [ -z "$draft" ] || rm -f "$draft" 2>/dev/null || fail WRITE_ERROR "wrote $file but could not remove $draft"
  obj_spike_remove "$id"
  emit_frame rc=0 "id=$id" ended=yes "state=$state" "verdict=$verdict" "removed=$obj_spike_removed" "spike=$file"
}

obj_archive_ref() { # the hidden ref an archived objective's tip is kept under
  printf 'refs/orca/archive/%s' "$(obj_slug_of "$obj_dir")"
}

# obj_require_unowned — another session's live or unknown claim refuses;
# this session's own, a stale one (obj_judge), or none passes.
obj_require_unowned() {
  local session verdict
  [ -e "$obj_dir/owner" ] || return 0
  session="$(lease_owner_field "$obj_dir/owner" session)"
  [ -n "$session" ] && [ "$session" = "${CLAUDE_CODE_SESSION_ID:-}" ] && return 0
  verdict="$(obj_judge "$obj_dir/owner")"
  [ "${verdict%%"$obj_tab"*}" = stale ] && return 0
  fail OWNED_ELSEWHERE "$obj_dir is owned by session ${session:-unknown} ($(printf '%s' "$verdict" | tr '\t' ' ')) — archive it from that session, or once it has ended; nothing done"
}

# obj_branch_holders — the worktrees with the objective's branch checked
# out, one path per line.
obj_branch_holders() {
  git --git-dir="$common_dir" worktree list --porcelain 2>/dev/null | LC_ALL=C awk -v b="refs/heads/$obj_branch" '
    /^worktree / { path = substr($0, 10) }
    $0 == "branch " b { print path }'
}

# obj_check_footprint <tree> <caller-cwd> — refuses (WORKTREE_IN_USE,
# nothing done) a worktree that is not this repository's, is on another
# branch, holds the caller's current directory, or a branch checked out
# elsewhere.
obj_check_footprint() {
  local tree="$1" here="$2" common head real holder
  if [ "$tree" != absent ]; then
    common="$(git -C "$obj_worktree" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
    [ -n "$common" ] && [ "$(canonicalize "$common")" = "$(canonicalize "$common_dir")" ] \
      || fail WORKTREE_IN_USE "$obj_worktree is not a worktree of this repository — nothing done"
    head="$(git -C "$obj_worktree" symbolic-ref -q --short HEAD 2>/dev/null)"
    [ "$head" = "$obj_branch" ] \
      || fail WORKTREE_IN_USE "$obj_worktree has ${head:-a detached HEAD} checked out, not $obj_branch — nothing done"
    real="$(canonicalize "$obj_worktree")"
    case "$here/" in
      "$real/"*) fail WORKTREE_IN_USE "this shell stands inside $obj_worktree — cd out of it first; nothing done" ;;
    esac
  fi
  while IFS= read -r holder; do
    [ -n "$holder" ] || continue
    [ "$tree" != absent ] && [ "$(canonicalize "$holder")" = "$(canonicalize "$obj_worktree")" ] && continue
    fail WORKTREE_IN_USE "$obj_branch is checked out at $holder — nothing done"
  done <<EOF
$(obj_branch_holders)
EOF
}

# obj_salvage — the worktree's uncommitted work as one wip: commit on the
# branch. Sets obj_salvaged to committed | clean.
obj_salvage() {
  local msg
  msg="wip: $(obj_slug_of "$obj_dir") — set aside, partial work"
  is_banned "$msg" && msg="wip: set aside, partial work"
  git -C "$obj_worktree" add -A >/dev/null 2>&1 \
    || fail GIT_ERROR "git add -A failed in $obj_worktree — nothing removed"
  if git -C "$obj_worktree" diff --cached --quiet 2>/dev/null; then
    obj_salvaged=clean
    return
  fi
  git -C "$obj_worktree" commit -q -m "$msg" >/dev/null 2>&1 \
    || fail GIT_ERROR "the wip commit failed in $obj_worktree — nothing removed"
  obj_salvaged=committed
}

# obj_unverify_salvage — uncommitted work about to be salvaged into a
# wip: commit is checked and reviewed only by a phase whose base predates
# it: an unfinished phase with a recorded phases/P<n>/base. With none,
# no review will ever see it, so the deliverable state goes down first
# (report.md created when absent), before the commit, so a re-run after
# a failure part way still finds it down.
obj_unverify_salvage() {
  local id state current
  while IFS="$obj_tab" read -r id state _; do
    [ -n "$id" ] && [ "$state" != 'done' ] || continue
    [ -f "$obj_dir/phases/$id/base" ] && return 0
  done <<EOF
$obj_phases
EOF
  obj_taint archive archive "$(git --git-dir="$common_dir" rev-parse -q --verify "refs/heads/$obj_branch^{commit}" 2>/dev/null || printf -- -)"
  current="$(obj_header "$obj_dir/report.md" "Deliverable state" 2>/dev/null)"
  case "$current" in unverified*) return 0 ;; esac
  obj_write_report "" "" "$(obj_blocked_body)" "" \
    "**Deliverable state:** unverified — uncommitted work set aside by archive outside any phase, never checked or reviewed"
}

obj_archive() { # <dir> [--abandon] [--note <text>]
  local abandon=0 note="" tree ref tip state why out here current
  local worktree_out=absent branch_out=absent ref_out=-
  # Before obj_require_dir, which enters the repository root.
  here="$(pwd -P)"
  obj_require_dir "$1"
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --abandon) abandon=1; shift ;;
      --note)
        [ $# -ge 2 ] || fail BAD_ARGS "$objective_usage"
        note="$(printf '%s' "$2" | tr '\t\r\n' '   ')"
        shift 2 ;;
      *) fail BAD_ARGS "$objective_usage" ;;
    esac
  done
  # Held to the end, and taken before any check: no claim lands between
  # the gate and the owner's removal, and an archive that waited behind
  # another sees its `archived` file.
  obj_lock
  if [ -e "$obj_dir/archived" ]; then
    emit_frame rc=0 "dir=$obj_dir" "state=$(obj_archived_state "$obj_dir")" \
      "tip=$(lease_owner_field "$obj_dir/archived" tip)" already=yes
    return
  fi
  obj_load "$obj_dir"
  obj_require_header
  obj_require_unowned
  tree="$(obj_tree_state "$obj_worktree")"
  obj_check_footprint "$tree" "$here"
  ref="$(obj_archive_ref)"

  # An archive interrupted after its decision: `archiving` holds the
  # state, tip, and note it settled on, and the tip is safe at the ref;
  # finish the removals from there, never judging the gate again.
  if [ -e "$obj_dir/archiving" ]; then
    state="$(lease_owner_field "$obj_dir/archiving" state)"
    tip="$(lease_owner_field "$obj_dir/archiving" tip)"
    note="$(lease_owner_field "$obj_dir/archiving" note)"
    [ "$tip" = - ] && tip=""
    obj_salvaged=resumed
    if [ "$tree" = dirty ]; then
      obj_unverify_salvage
      obj_salvage
    fi
    # A branch still there may have moved since (a salvage just now, a
    # hand commit): its tip is what the ref keeps and the marker records.
    current="$(git --git-dir="$common_dir" rev-parse -q --verify "refs/heads/$obj_branch^{commit}" 2>/dev/null)" || current=""
    if [ -n "$current" ] && [ "$current" != "$tip" ]; then
      tip="$current"
      git --git-dir="$common_dir" update-ref "$ref" "$tip" 2>/dev/null \
        || fail GIT_ERROR "could not keep $tip at $ref — re-run to finish"
      printf 'state=%s\ndate=%s\ntip=%s\nnote=%s\n' "$state" "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$tip" "$note" \
        | obj_write "$obj_dir/archiving" || exit 1
    fi
    [ -z "$tip" ] || ref_out="$ref"
    obj_finish_archive
    return
  fi

  if [ "$tree" != dirty ] && [ "$tree" != unknown ] && obj_landed; then
    state=landed
  elif [ "$abandon" -eq 1 ]; then
    state=abandoned
  else
    if [ "$tree" = dirty ]; then
      why="$obj_worktree has uncommitted changes"
    elif [ "$tree" = unknown ]; then
      why="git status failed in $obj_worktree"
    else
      why="$obj_branch has not landed in the trunk"
    fi
    fail NOT_LANDED "$why — pass --abandon to set it aside (uncommitted work salvaged, the tip kept, restorable)"
  fi

  obj_salvaged=no-worktree
  [ "$tree" = dirty ] && obj_unverify_salvage
  [ "$tree" = absent ] || obj_salvage
  tip="$(git --git-dir="$common_dir" rev-parse -q --verify "refs/heads/$obj_branch^{commit}" 2>/dev/null)" \
    || tip="$(git --git-dir="$common_dir" rev-parse -q --verify "$ref^{commit}" 2>/dev/null)" \
    || tip=""
  if [ -n "$tip" ]; then
    git --git-dir="$common_dir" update-ref "$ref" "$tip" 2>/dev/null \
      || fail GIT_ERROR "could not keep $tip at $ref — nothing removed"
    ref_out="$ref"
  fi
  # The decision is recorded before anything is removed: a re-run after
  # an interruption finishes from it, and open refuses meanwhile.
  printf 'state=%s\ndate=%s\ntip=%s\nnote=%s\n' "$state" "$(date '+%Y-%m-%dT%H:%M:%S%z')" "${tip:--}" "$note" \
    | obj_write "$obj_dir/archiving" || exit 1
  obj_finish_archive
}

# obj_finish_archive — the removals and the final marker, from `archiving`
# (obj_archive's locals in scope): the worktree, the branch, the owner,
# then `archiving` becomes `archived`. Each step re-checks what is there,
# so a re-run picks up wherever an interruption left it.
obj_finish_archive() {
  local out
  if is_worktree_root "$obj_worktree"; then
    out="$(git --git-dir="$common_dir" worktree remove "$obj_worktree" 2>&1)" \
      || fail GIT_ERROR "could not remove $obj_worktree: $(printf '%s' "$out" | tr '\n' ' ' | tail -c 300) — re-run to finish"
    worktree_out=removed
  fi
  obj_spike_sweep
  git --git-dir="$common_dir" worktree prune 2>/dev/null
  if git --git-dir="$common_dir" rev-parse -q --verify "refs/heads/$obj_branch" >/dev/null 2>&1; then
    out="$(git --git-dir="$common_dir" branch -D "$obj_branch" 2>&1)" \
      || fail GIT_ERROR "could not delete $obj_branch: $(printf '%s' "$out" | tr '\n' ' ' | tail -c 300) — re-run to finish"
    branch_out=removed
  fi
  rm -f "$obj_dir/owner" 2>/dev/null || fail WRITE_ERROR "could not clear $obj_dir/owner"
  obj_write "$obj_dir/archived" <"$obj_dir/archiving" || exit 1
  rm -f "$obj_dir/archiving" 2>/dev/null || fail WRITE_ERROR "could not remove $obj_dir/archiving"
  emit_frame rc=0 "dir=$obj_dir" "state=$state" "tip=${tip:--}" "ref=$ref_out" "salvaged=$obj_salvaged" \
    "worktree=$worktree_out" "branch=$branch_out" already=no
}

obj_unarchive() { # <dir>
  local ref tip recorded current branch_out=none marker
  obj_require_dir "$1"
  # Under the lock, like archive: never interleaved with one.
  obj_lock
  marker="$(obj_marker "$obj_dir")"
  if [ -z "$marker" ]; then
    emit_frame rc=0 "dir=$obj_dir" restored=no
    return
  fi
  obj_load "$obj_dir"
  [ -n "$obj_branch" ] || fail BAD_DIR "$obj_dir/objective.md lacks its Branch header line"
  ref="$(obj_archive_ref)"
  recorded="$(lease_owner_field "$marker" tip)"
  tip="$(git --git-dir="$common_dir" rev-parse -q --verify "$ref^{commit}" 2>/dev/null)" || tip=""
  if [ -z "$tip" ] && is_marker "$recorded"; then
    tip="$(git --git-dir="$common_dir" rev-parse -q --verify "$recorded^{commit}" 2>/dev/null)" \
      || fail NO_ARCHIVE "neither $ref nor the recorded tip $recorded is in this repository — nothing restored"
  fi
  if [ -n "$tip" ]; then
    current="$(git --git-dir="$common_dir" rev-parse -q --verify "refs/heads/$obj_branch^{commit}" 2>/dev/null)" || current=""
    if [ -z "$current" ]; then
      git --git-dir="$common_dir" branch "$obj_branch" "$tip" >/dev/null 2>&1 \
        || fail GIT_ERROR "could not recreate $obj_branch at $tip — nothing restored"
      branch_out=restored
    elif [ "$current" = "$tip" ]; then
      branch_out=exists
    else
      fail BRANCH_EXISTS "$obj_branch exists at $current, not the archived tip $tip — nothing restored"
    fi
  fi
  rm -f "$obj_dir/archived" "$obj_dir/archiving" 2>/dev/null || fail WRITE_ERROR "could not remove $marker"
  [ -z "$tip" ] || git --git-dir="$common_dir" update-ref -d "$ref" 2>/dev/null || true
  emit_frame rc=0 "dir=$obj_dir" restored=yes "branch=$branch_out" "tip=${tip:--}"
}

objective_cmd="${1:-}"
[ $# -gt 0 ] && shift
case "$objective_cmd" in
  new)
    [ $# -eq 3 ] || [ $# -eq 5 ] || fail BAD_ARGS "$objective_usage"
    obj_new "$@" ;;
  open)
    [ $# -ge 1 ] || fail BAD_ARGS "$objective_usage"
    obj_open "$@" ;;
  release)
    [ $# -ge 1 ] || fail BAD_ARGS "$objective_usage"
    obj_release "$@" ;;
  current)
    [ $# -eq 1 ] || fail BAD_ARGS "$objective_usage"
    obj_current "$@" ;;
  idle)
    [ $# -eq 1 ] || fail BAD_ARGS "$objective_usage"
    obj_idle "$@" ;;
  list)
    [ $# -ge 1 ] || fail BAD_ARGS "$objective_usage"
    obj_list "$@" ;;
  digest)
    [ $# -eq 1 ] || fail BAD_ARGS "$objective_usage"
    obj_digest "$@" ;;
  plan-accept)
    [ $# -ge 1 ] || fail BAD_ARGS "$objective_usage"
    obj_plan_accept "$@" ;;
  phase-add)
    [ $# -eq 2 ] || fail BAD_ARGS "$objective_usage"
    obj_phase_add "$@" ;;
  phase-start)
    [ $# -eq 2 ] || fail BAD_ARGS "$objective_usage"
    obj_phase_start "$@" ;;
  phase-done)
    [ $# -eq 3 ] || fail BAD_ARGS "$objective_usage"
    obj_phase_done "$@" ;;
  phase-block)
    [ $# -eq 3 ] || fail BAD_ARGS "$objective_usage"
    obj_phase_block "$@" ;;
  verify-done)
    [ $# -eq 2 ] || [ $# -eq 3 ] || fail BAD_ARGS "$objective_usage"
    obj_verify_done "$@" ;;
  baseline)
    [ $# -eq 4 ] || fail BAD_ARGS "$objective_usage"
    obj_baseline "$@" ;;
  decision-add)
    [ $# -eq 2 ] || fail BAD_ARGS "$objective_usage"
    obj_decision_add "$@" ;;
  spike-start)
    [ $# -eq 3 ] || fail BAD_ARGS "$objective_usage"
    obj_spike_start "$@" ;;
  spike-end)
    [ $# -eq 2 ] || { [ $# -eq 3 ] && [ "$3" = --abandon ]; } || fail BAD_ARGS "$objective_usage"
    obj_spike_end "$@" ;;
  archive)
    [ $# -ge 1 ] || fail BAD_ARGS "$objective_usage"
    obj_archive "$@" ;;
  unarchive)
    [ $# -eq 1 ] || fail BAD_ARGS "$objective_usage"
    obj_unarchive "$@" ;;
  *) fail BAD_ARGS "$objective_usage" ;;
esac
