---
description: Use when the user wants to start a new orca objective — a sizeable piece of work to discuss, specify, plan, and build in phases on its own branch and worktree. Confirm the idea and slug with the user first when invoking it yourself. Not for small changes or for continuing existing work.
args: <idea>
user-invocable: true
disable-model-invocation: false
---

# Orca: new

An objective is work that expects to be iterated on: discussed into decisions, planned into phases, built phase by phase, then re-opened for more. Every piece of it is a file under `<repo-root>/.orca/objectives/<YYYYMMDD-HHMMSS>-<slug>/`, so any session can pick it up later with `/orca:open`. This skill starts one: it creates the objective and opens its workspace, provisions it and researches the idea in parallel, then opens the discussion.

You (this session) keep only what needs the conversation: the discussion, writing the objective's and decisions' entries, asking the user, and sequencing agents. Everything slow or noisy runs in an agent that returns a compact result: creating and opening the objective and the reviewer check in `orca:objective-open`, provisioning in `orca:provision`, research in `orca:research`. Every spawn runs in the background: wait for its notification, and never fabricate a result. Your own shell calls go through `bash ${CLAUDE_PLUGIN_ROOT}/scripts/orca.sh` with your own Bash tool. The work loop's verb hook plays no part, so this skill needs no bypass mode.

**What it does.** It creates the objective's files with the idea and its `feature/<slug>` branch at once, claims it and arrives in its worktree (`<repo-root>/orca-<slug>`), and checks the config and the reviewer; then the worktree is provisioned (secrets, `.orca/setup`) while the touched code is researched at the objective's base. A session started in a worktree moves into the objective's worktree for as long as it drives the objective. Once research returns, the idea is discussed with the user and written into `spec.md` and `decisions.md` as it settles; on the user's go the work is planned into reviewed sequential phases, run, and verified as a whole — a regression becoming one more phase. A user who stops first leaves the objective where its files say, and `/orca:open` picks it up. It requires the bare-repo-with-worktrees layout and needs no bypass mode.

**When the session invokes this.** Only when the user wants a new, sizeable piece of work started — not for a small change inside an open objective (`/orca:loop`), and not to continue one (`/orca:open`). An objective is a branch, a worktree, and a directory that outlive the conversation, so the session never creates one on its own reading of the conversation: Step 1 asks first.

## Input

The idea is the `<idea>` argument. Without one, ask what the user wants to build — the one question that may come before Step 1, since there is nothing to create without an idea.

## Step 1: Create the objective, first

Nothing comes before this: no question, no research. The exceptions are reading the idea itself, and the one confirmation below when the session invoked this skill.

**Who invoked it.** When the user's own message is the command — `/orca:new <idea>` — create at once, as the rest of this step says. When the session invoked the skill, work out the idea and the slug as below, then ask one line before anything else — `Start an objective <slug> for: <idea>?` — with the real slug and the idea in a sentence, and, in the same line, that a slug already taken by a branch or a worktree gets a `-<h4>` suffix. Nothing is spawned and nothing is created before a yes. The yes covers that suffix; the line after the create names the slug the objective got. A no, or a correction, is the user's: take the corrected idea or slug and ask again, or drop it.

**A reference is not an idea.** When the idea is, or leans on, a pointer to a tracked issue — a Linear or Jira key like `ENG-1234`, a GitHub `#123`, an issue URL — resolve it before naming anything: one lookup through whatever this session has for that tracker (a Linear or Jira MCP tool, `gh issue view`), for the issue's title and description. That lookup is reading the idea, not researching it, so it stays a single call. When nothing can resolve it, use what the reference itself carries: a Linear URL ends in the issue's title slug (`…/issue/ENG-1234/fix-login-redirect-loop`). Never name the objective after the identifier alone.

**The slug** comes from what the idea asks for — for a reference, the issue's title, not its key: short lowercase kebab-case, 3–5 words, at most 55 characters (a slug may be 60; the five left over are the `-<h4>` suffix a taken name gets), naming the change (`ENG-1234` titled "Login redirects loop after SSO timeout" → `fix-sso-login-redirect-loop`). If the idea is too vague to name, or a reference resolved to nothing, don't ask for a name. Use a provisional `objective-<h4>`, where `<h4>` is four random hex digits. The slug names the worktree and the branch for the objective's whole life, so a provisional one simply stays.

**The base** is the branch the user named as the starting point, else the trunk (the bare repository's default branch).

Read `${CLAUDE_PLUGIN_ROOT}/skills/new/provision.md`. When this session stands in an `orca-*` worktree — it was driving another objective — leave it first, as that file's Standing in the worktree says (Leaving before another objective). Creating the objective is its open, run with a `Mode: new` task. Spawn **`orca:objective-open`** in the background with this task message:

```text
Mode: new
Plugin root: ${CLAUDE_PLUGIN_ROOT}
Repository: <the session's working directory>
Slug: <slug>
Base: <the branch the user named, or empty>
Idea:
<<<ORCA_IDEA
<the idea, exactly as given; for a resolved reference, followed by the issue's title and description>
ORCA_IDEA>>>
```

(the plugin root substituted, absolute). The agent looks around, creates the objective (its files, with the idea verbatim under `## Idea`, and `feature/<slug>` at the base commit), opens it, and runs the reviewer check. None of those verbs' output or the files they write enter this session. Wait for its one object. Hold `dir` as `<dir>`, `slug`, and `base`, plus what that file's open says to hold. On `status: ok`, stand in the worktree as that file says, before anything else is spawned; a move that fails or is declined stops the skill there. When `slug` differs from yours, a taken branch or worktree got it a `-<h4>` suffix: say which slug the objective got.

- `research_model` / `research_effort` are the research tuning. `config_fail: true` means the config is mangled, so research takes its defaults. Mention once that `/orca:config` repairs it.
- `decisions_log` is the decision log's path when it exists. Never read it here.

**`status: new_failed`**: nothing was written. By `reason`:

- `NOT_BARE` → objectives need the bare-with-worktrees layout. Point at `/orca:init` and stop.
- `OBJECTIVE_EXISTS` → an objective with this slug exists already, likely this same idea. Ask whether to continue it (`/orca:open <slug>`) or start a new one under a `-<h4>`-suffixed slug, then spawn again with that slug.
- `BAD_REF`, or a trunk that does not resolve (a bare repository with a detached or unset `HEAD`) → ask the user which branch the objective builds on, then spawn again with it as `Base:`.
- `BRANCH_EXISTS` / `WORKTREE_EXISTS` / `BAD_SLUG` (the agent's one retry failed too), `NOT_GIT`, `OLD_GIT`, or anything else → relay the detail and stop.

**`status: open_failed`**: the objective exists, but the open failed. The objective is brand new, so of the causes that stop the skill only one can come: `NO_SESSION_ID` → this session has no id to claim with. Relay it (the objective exists, and `/orca:open <slug>` from another session picks it up) and stop. Any other reason follows that file's rule.

**Where research explores** is the open's `worktree`: it holds exactly the code at the base, and once the session has moved it is the session's own directory. When the open returned none (it failed), research is skipped and the discussion runs intent-only.

## Step 2: Provision and research

With the open's object in hand, spawn both in the background, **in one message**:

- **`orca:provision`**, as that file's Provisioning says, on the object's `worktree` and `arrival`. It is the warm-up, so a cold install overlaps the discussion. Skip it when the open failed.
- **Research**, unless the open returned no worktree: one `orca:research` agent through its bundled one-agent workflow. Use the Workflow tool with `scriptPath: "${CLAUDE_PLUGIN_ROOT}/scripts/research.workflow.js"` (the substituted, absolute value) and `args: { prompt, model?, effort? }`. Set `model` / `effort` from `research_model` / `research_effort`, each only when set. The `prompt` carries the repository to explore (the open's `worktree`, which holds exactly the code at the base), the idea verbatim, and, when `decisions_log` is set, a `Project context:` line naming it (it is generated from trunk commit history). Research returns `{ report, died }`. The runId is throwaway: never persist or resume it.

### The provision result

Follow that file's provision result when it lands.

### The research result

Wait for it before the discussion opens — its report is what the opening reflection is built from. The workflow's completion notification may truncate the `{report, died}` result: when the report is cut off, Read the notification's output file for the full result — never reconstruct it from the workflow journal. `died: true` → retry once; a second death, or a repository with nothing to explore, is non-fatal: the discussion runs intent-only.

## Step 3: Discuss

Once research has returned, read `${CLAUDE_PLUGIN_ROOT}/skills/new/discussion.md` and follow it, with the research report in hand. It covers the reflection, the pacing, the actions the session may take from it — a spike, a council, more research, the spec interview, a small change — and how `spec.md` and `decisions.md` are written: entry by entry as the discussion settles them, never as one document at the end.

The discussion is where the session stays until the user says go or stops. An action taken from it returns to it; nothing else moves the objective on.

## Step 4: Hand off

- **The user says go** — once no decision is open, the discussion offers the start itself, and a yes is the go. Hand off as `${CLAUDE_PLUGIN_ROOT}/skills/new/provision.md` says, in the same turn: confirm no decision is open, then planning, then the loop.
- **The user stops** — nothing to do: the files already say where the discussion is. Tell them in one line that the objective stays where its files leave it and `/orca:open <slug>` picks it up from any session — never a state by name: an action taken from the discussion may have moved it.

## Guidelines

- Creating the objective (the `orca:objective-open` spawn) is the first thing this skill does with an idea in hand: the objective exists before anything is researched or discussed. The one thing that comes before it is Step 1's confirmation when the session, not the user, invoked the skill — then nothing is created before the user's yes.
- The research report is disposable: never persisted, never pasted to the user, never written into the objective's files. Whatever matters from it lands through the conversation.
- You never edit code and never touch the worktree: the session may stand in it, and still edits nothing there. The objective's files under `<dir>` are the only ones this skill writes, and only through the discussion (the verbs run in agents): `spec.md` and `decisions.md`, and of `objective.md` the title line alone.
- Never read `.orca/config`, `.orca/setup`, or a setup log into the conversation; the provision agent reports them, and `/orca:doctor` owns fixing them.
