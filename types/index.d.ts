// orca's $.state contract: what the hooks module keeps in $.state so it
// survives a hot reload — the run band's run and band (hooks/run-band.tsx),
// the objective band's objective and band (hooks/objective-band.tsx), the
// verb hook's permission gate (hooks/relay.ts), and the pin hook's bindings
// (hooks/pin.ts).

// One work item as the work-loop launch passed it.
export type OrcaItem = { id: string; title: string; deps: string[] }

// The one orca workflow this session launched and the band follows.
export type OrcaRun = {
  // `spec` for spec.workflow.js, `build` for work-loop.workflow.js.
  kind: 'spec' | 'build'
  runDir: string
  slug: string
  runId: string
  taskId: string
  // <transcriptDir>/journal.jsonl from the launch result; null when the
  // result carried no transcript directory and none could be derived.
  journal: string | null
  // When the launch was seen (ms since the epoch): run files older than
  // this belong to an earlier launch over the same run directory.
  since: number
  items: OrcaItem[]
  // The spec launch's reviewer (codex, claude); null for a build launch.
  reviewer: string | null
  // The spec workflow's task notification arrived with status completed.
  specEnded: boolean
  // Prompts the person sent since the spec became ready with no launch.
  idlePrompts: number
}

export type OrcaTone = 'done' | 'live' | 'wait' | 'blocked' | 'cut' | 'queued'

export type OrcaRow = { id: string; title: string; mark: string; status: string; tone: OrcaTone }

// What the band draws; null draws nothing.
export type OrcaBand = {
  slug: string
  // `spec`, `build`, `integrate` or `integrate · <stage>`, `wrapping up`.
  phase: string
  // The spec state (drafting, reviewing, revising, ready), or `<merged>/<total> merged`.
  detail: string
  rows: OrcaRow[]
  // Whether item stages came from the workflow journal or from run files
  // alone; `objective` for the objective band, which has no journal.
  source: 'journal' | 'files' | 'objective'
}

// The objective this session owns — its `owner` file names this session —
// and the objective band follows.
export type OrcaObjective = {
  // <repo-root>/.orca/objectives/<YYYYMMDD-HHMMSS>-<slug>
  dir: string
  slug: string
  // <repo-root>: where the walk up from the session's cwd found .orca/.
  repoRoot: string
  // Prompts the person sent while the objective sat idle.
  idlePrompts: number
}

// An objective the band let go of while this session still owns it (idle
// through three prompts, or landed), with the band it showed then: a rescan
// takes it up again only once its files draw a different band.
export type OrcaObjectiveDropped = { dir: string; band: string }

// One stage agent the pin hook knows, by agent id.
export type OrcaPin = {
  // The worktree the agent is bound to; null for a workflow agent that is
  // known and not pinned (its line named no usable worktree, or it is blocked).
  worktree: string | null
  // The repository root the worktree sits under, when it is not the directory
  // that holds it: a spike's scratch worktree is at <root>/.orca/spikes/<name>.
  // Absent on a binding made before this key existed; the parent is used then.
  root?: string
  // Started by a workflow script's agent(): bound by id and dropped when it
  // stops. false for an Agent-tool agent, whose spawn ran it in the worktree
  // and whose binding is kept for the session.
  workflow: boolean
  // A restarted workflow agent no spawn answered for: its writing tools and
  // its StructuredOutput are denied.
  blocked?: true
}

declare module 'claude-code' {
  interface PluginState {
    orca: {
      run: OrcaRun | null
      band: OrcaBand | null
      objective: OrcaObjective | null
      objectiveBand: OrcaBand | null
      objectiveDropped: OrcaObjectiveDropped | null
      // The session's permission mode as the classic hook events last
      // reported it; null until one has. The verb hook runs verbs only while
      // it is bypassPermissions.
      permissionMode: string | null
      // The pin hook's bindings, agent id → pin.
      pins: Record<string, OrcaPin>
    }
  }
}
