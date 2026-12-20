# orca

A Claude Code plugin for autonomous multi-agent development: `/orca:run` takes an idea to a committed integration branch. Runs happen in isolated git worktrees, every stage runs in its own subagent, and an independent reviewer (Codex by default, Claude as fallback) attacks each result before it is committed. The README is the entry point; `docs/` is the authoritative deep description (commands, run anatomy, objectives, worktrees, the verb hook, the CLI) — keep both current when behavior changes, and keep design rationale out of them.

## Layout

- `skills/<name>/SKILL.md` — the seventeen user-facing skills (`run`, `new`, `open`, `review`, `loop`, `auto`, `council`, `spike`, `interview`, …). Instructions a skill loads on demand live beside it (`skills/run/interview.md`; the objective's open, reviewer check, provisioning, and hand-off, discussion, planning, and phase loop in `skills/new/`).
- `agents/<stage>.md` — the twenty-seven agents, loaded as `orca:<stage>`.
- `scripts/` — the deterministic core:
  - `orca.sh` + `lib.sh` + `verbs/*.sh` — the orca CLI: one case-statement dispatcher, a shared lib, one sourced file per verb. Every shell operation the plugin performs goes through this.
  - `*.workflow.js` — the Workflow-tool scripts (work loop, spec gate, research, council). Plain JS, no Node APIs, no TypeScript.
- `hooks/` — one function-hooks module (`hooks.json` → `index.ts`) registering five parts: the run band (`run-band.tsx`, pure logic in `derive.ts`), drawing the session's own run above the prompt read-only over run files and the workflow journal; the objective band (`objective-band.tsx`, pure logic in `derive-objective.ts`), drawing the objective this session owns read-only over its files — the two share one above-prompt slot, its events, and the drawing through `bands.tsx` (layout helpers in `layout.ts`, a size+mtime read cache in `read-cache.ts`), and a live run takes the slot over; and the verb hook (`relay.ts`), the work loop's only way to `orca.sh`: it answers the workflow's `orca:` agent calls by running allow-listed verbs with `$.process.run`, only in bypassPermissions sessions — no fallback, so a session without it fails a run at its first verb; and the pin hook (`pin.ts`), which starts orca's stage agents in the worktree their task message names — an Agent-tool spawn by its `cwd`, a workflow agent by a `cd` prefix on its Bash commands; a spike agent in its scratch worktree under `.orca/spikes/` — refuses their edits elsewhere under the repository root, blocks a restarted workflow agent it could not bind, and fails open; and the switch hook (`switch.ts`), which approves the main session's `EnterWorktree` into the worktree of the objective it has claimed, from a session standing in a worktree, and passes every other permission request on. Its `$.state` contract is `types/index.d.ts`; tests are `tests/run-band.test.ts`, `tests/objective-band.test.ts`, `tests/relay.test.ts`, `tests/pin.test.ts`, and `tests/switch.test.ts` (`claude plugin test .`).
- `tests/*.bats` — Bats suite with hermetic git fixtures (`tests/helpers.bash`). Run with `bats tests/`.
- `docs/` — user-facing reference linked from the README; not shipped.
- `plans/` — design docs for features of orca itself; not shipped.
- `.claude-plugin/plugin.json` — the manifest.

## Design rules

- **Determinism in scripts, judgment in agents.** Scheduling, retries, gating, and git plumbing are code (workflow scripts, shell verbs); anything requiring judgment is a schema'd agent call whose reasoning lands in run artifacts. Don't move logic from scripts into prose instructions or vice versa.
- **State lives in files** under the target repo's `.orca/` (brief, spec, plans, findings, report), never in conversation memory. Three of them are *configuration* rather than run state — `config`, `secrets/`, `setup` — and readiness questions about those belong to `/orca:doctor`, never `/orca:status`.
- **Shell conventions** (see the header comment in `scripts/lib.sh`): typed failures via `fail`, framed output, base64 encoding, absolute-path sourcing, sentinel guard against double-sourcing. Runtime envelope is bash 3.2 + git ≥ 2.31 + coreutils — nothing else.
- No commit produced by an orca run may mention Claude, AI, agents, or orca (`is_banned` in `lib.sh` enforces this).

## Workflow

- Commit directly to `main` — no feature branches in this repo.
- **Never edit the `version` in `plugin.json`.** CI (`.github/workflows/version-bump.yml`) bumps it on every push to main that touches shipped files, sized by Conventional Commits. Pull after pushing to pick up the bot's bump commit.
- Use Conventional Commit messages (`feat:`, `fix:`, `chore:`, …) — CI sizes version bumps from them. Never reference Claude, AI, or co-authorship trailers in commit messages.
- When changing shell scripts or workflows, run the relevant `tests/*.bats` file; add coverage for new verbs or lib functions.
