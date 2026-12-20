// sd-sidebar's state: what its hooks gather from the session's events and
// what the pane, the band and the status line draw from.

export type AgentStatus =
  | 'pending'
  | 'running'
  | 'waiting'
  | 'idle'
  | 'completed'
  | 'failed'
  | 'killed'

/** One subagent or teammate, as `$.agent.list()` gives it, cut down. */
export type AgentRow = {
  id: string
  parentId?: string
  name: string
  description: string
  status: AgentStatus
  /** Its latest progress line, else its description. */
  label: string
  startTime: number
  tokens: number
  model?: string
}

export type TaskStatus = 'pending' | 'in_progress' | 'completed'

/** One task of the session's list (TaskCreate / TaskUpdate). */
export type TaskRow = {
  id: string
  subject: string
  status: TaskStatus
  activeForm?: string
  blockedBy: string[]
  /** When its file last changed: a pending task's is when it was made. */
  mtime?: number
}

/**
 * The session's tasks, every batch of them: the files keep ids running on
 * across lists, so `start` is the first task of the list being worked on,
 * and `startSubject` its subject, which tells a new list numbered from 1
 * again from the old one.
 */
export type TaskList = {
  tasks: TaskRow[]
  start?: string
  startSubject?: string
}

export type Limit = { kind: string; percent: number; resetsAt?: string }

export type Gauges = {
  /** Context window used, 0-100, when known. */
  context?: number
  tokens?: number
  window: number
  limits: Limit[]
  cost?: number
}

export type GitState = {
  branch: string
  ahead: number
  behind: number
  staged: number
  modified: number
  untracked: number
  conflicted: number
  added: number
  deleted: number
}

/** A file an Edit / Write / NotebookEdit touched this session. */
export type Touched = { path: string; edits: number; at: number }

export type Header = {
  model: string
  effort?: string
  status: 'busy' | 'waiting' | 'idle'
  waitingFor?: string
  startedAt?: number
}

/** The main conversation's turns: the one running and the last one. */
export type Turn = {
  startedAt?: number
  costAtStart?: number
  lastMs?: number
  lastCost?: number
}

declare module 'claude-code' {
  interface PluginState {
    'sd-sidebar': {
      isOpen: boolean
      header: Shaped<Header>
      agents: Shaped<AgentRow[]>
      expanded: Shaped<string[]>
      tasks: Shaped<TaskList>
      gauges: Shaped<Gauges | null>
      git: Shaped<GitState | null>
      files: Shaped<Touched[]>
      turn: Shaped<Turn>
      tick: number
      /** The level (80, 85, 90, ...) the warning band was hidden at. */
      hiddenAt: number
    }
  }
}
