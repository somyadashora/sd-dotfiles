// sd-sidebar's pure half: no `$`, so the tests can call it directly.
// Agent tree, task lists, git output, and the small formatters the pane
// draws with.

import type {
  AgentRow,
  AgentStatus,
  Gauges,
  GitState,
  TaskList,
  TaskRow,
  TaskStatus,
} from '../types'

// ------------------------------------------------------------------ art

/** "SD" in the dashboard's ANSI-shadow letters (nvim's SD-NVIM). */
export const ART: readonly string[] = [
  '███████╗██████╗ ',
  '██╔════╝██╔══██╗',
  '███████╗██║  ██║',
  '╚════██║██║  ██║',
  '███████║██████╔╝',
  '╚══════╝╚═════╝ ',
]

/**
 * Its rows top to bottom, as theme keys: in the SD themes pink, mauve,
 * lavender, blue, sky, teal.
 */
export const ART_COLORS = [
  'autoAccept',
  'claude',
  'permission',
  'suggestion',
  'remember',
  'planMode',
] as const

// --------------------------------------------------------------- frames

/** What a section is framed in: `neon`, the /theme's own colours, or none. */
export type Look = 'neon' | 'theme' | 'plain'

/** The parts of the pane that get a frame of their own. */
export type Section = 'session' | 'git' | 'agents' | 'tasks' | 'files' | 'keys' | 'enter'

export const toLook = (value: unknown): Look =>
  value === 'theme' || value === 'plain' ? value : 'neon'

/**
 * Cyberdream's neon (the repo's cyberdream scheme), a colour a section:
 * sky, orange, magenta, green, yellow, blue, purple.
 */
export const NEON: Record<Section, string> = {
  session: '#5ef1ff',
  git: '#ffbd5e',
  agents: '#ff5ef1',
  tasks: '#5eff6c',
  files: '#f1ff5e',
  keys: '#5ea1ff',
  enter: '#bd5eff',
}

/** The dark a neon title pill is written in: cyberdream's background. */
export const NEON_INK = '#16181a'

/** The same sections in the person's /theme (in the SD themes sky, peach, pink, green, yellow, blue, mauve). */
export const THEMED: Record<Section, string> = {
  session: 'remember',
  git: 'bashBorder',
  agents: 'autoAccept',
  tasks: 'success',
  files: 'warning',
  keys: 'suggestion',
  enter: 'claude',
}

/** A section's frame colour and its title's ink, or null where nothing is framed. */
export function frameColors(look: Look, section: Section): { color: string; ink: string } | null {
  if (look === 'plain') return null
  return look === 'neon'
    ? { color: NEON[section], ink: NEON_INK }
    : { color: THEMED[section], ink: 'inverseText' }
}

/**
 * A frame's title as drawn on its top border, `╭─ TITLE  extra ─…╮`, for a
 * frame `width` columns wide: the corner and one rule before it, at least
 * one rule and the corner after, so the title keeps 4 columns off the
 * width and its extra what is left past the pill and a space either side.
 */
export function frameTitle(
  title: string,
  extra: string | undefined,
  width: number,
): { title: string; extra: string } {
  const room = Math.max(1, width - 4)
  const pill = cut(title, Math.max(1, room - 2))
  const left = room - [...pill].length - 2 - 2
  return {
    title: pill,
    extra: extra === undefined || extra === '' || left < 3 ? '' : cut(extra, left),
  }
}

// ------------------------------------------------------------------ keys

/** What a key does while the pane holds the keyboard. */
export type PaneKey =
  | 'next'
  | 'previous'
  | 'first'
  | 'last'
  | 'agents'
  | 'tasks'
  | 'files'
  | 'help'
  | 'close-help'
  | 'stay'

/**
 * A key the pane takes, else undefined (the engine's: arrows, Enter, Esc,
 * or a letter, which goes to the prompt). While the card shows, ?, Esc and
 * q close it and any other typed character is held (`stay`), so a stray
 * letter neither moves nor leaves for the prompt.
 */
export function paneKey(
  key: string,
  mods: { ctrl?: boolean; meta?: boolean },
  isHelp: boolean,
): PaneKey | undefined {
  if (mods.ctrl === true || mods.meta === true) return undefined
  if (isHelp) {
    if (key === '?' || key === 'escape' || key === 'q') return 'close-help'
    return [...key].length === 1 ? 'stay' : undefined
  }
  switch (key) {
    case 'j':
      return 'next'
    case 'k':
      return 'previous'
    case 'g':
      return 'first'
    case 'G':
      return 'last'
    case 'a':
      return 'agents'
    case 't':
      return 'tasks'
    case 'f':
      return 'files'
    case '?':
      return 'help'
    default:
      return undefined
  }
}

/** The key card: the keys (the toggle key as configured), then what Enter
 * does on each kind of row. */
export const helpKeys = (toggleKey: string): readonly (readonly [string, string])[] => [
  ['ctrl+x tab', 'into the sidebar'],
  ['esc', 'back to the prompt'],
  ['j k  ↓ ↑', 'next / previous row'],
  ['g G', 'first / last row'],
  ['a t f', 'agents · tasks · files'],
  ['enter', 'open the row'],
  ['pgup pgdn', 'scroll'],
  ['ctrl+x ← →', 'wider / narrower'],
  [toggleKey, 'hide / show the sidebar'],
  ['?', 'this card (esc, q)'],
]

export const HELP_ROWS: readonly (readonly [string, string])[] = [
  ['agent', 'details, View transcript'],
  ['task', 'its description'],
  ['file', '@path into the prompt'],
  ['compact', 'compacts (at 80%)'],
]

// ---------------------------------------------------------------- agents

export const MARK: Record<AgentStatus, string> = {
  running: '◐',
  waiting: '■',
  pending: '○',
  idle: '○',
  completed: '✓',
  failed: '✗',
  killed: '✗',
}

const ACTIVE: ReadonlySet<AgentStatus> = new Set<AgentStatus>([
  'running',
  'waiting',
  'pending',
  'idle',
])

export const isActive = (status: AgentStatus): boolean => ACTIVE.has(status)

export type TreeLine = { row: AgentRow; depth: number; isLast: boolean }

/**
 * The agents as a tree, parents before their children: the ones still at
 * work first at every level (oldest first), then the `keepDone` latest
 * finished ones; `hidden` counts the finished ones left out. An agent whose
 * parent is not in the list is a root.
 */
export function agentTree(
  rows: readonly AgentRow[],
  keepDone = 5,
): { lines: TreeLine[]; hidden: number } {
  const ids = new Set(rows.map(row => row.id))
  const children = new Map<string, AgentRow[]>()
  const roots: AgentRow[] = []
  for (const row of rows) {
    if (row.parentId !== undefined && row.parentId !== row.id && ids.has(row.parentId)) {
      const list = children.get(row.parentId) ?? []
      list.push(row)
      children.set(row.parentId, list)
    } else {
      roots.push(row)
    }
  }
  const lines: TreeLine[] = []
  let hidden = 0
  const seen = new Set<string>()
  const walk = (level: readonly AgentRow[], depth: number): void => {
    const active = level.filter(row => isActive(row.status))
    const done = level.filter(row => !isActive(row.status))
    active.sort((a, b) => a.startTime - b.startTime)
    done.sort((a, b) => b.startTime - a.startTime)
    hidden += Math.max(0, done.length - keepDone)
    const shown = [...active, ...done.slice(0, keepDone)]
    shown.forEach((row, index) => {
      if (seen.has(row.id)) return
      seen.add(row.id)
      lines.push({ row, depth, isLast: index === shown.length - 1 })
      walk(children.get(row.id) ?? [], depth + 1)
    })
  }
  walk(roots, 0)
  return { lines, hidden }
}

export type AgentCounts = { active: number; waiting: number; done: number; failed: number }

export function agentCounts(rows: readonly AgentRow[]): AgentCounts {
  const counts = { active: 0, waiting: 0, done: 0, failed: 0 }
  for (const row of rows) {
    if (row.status === 'waiting') counts.waiting += 1
    else if (isActive(row.status)) counts.active += 1
    else if (row.status === 'completed') counts.done += 1
    else counts.failed += 1
  }
  return counts
}

/** How an `agent.report` ends a run, in the list's words. */
export const REPORTED: Record<'completed' | 'failed' | 'stopped', AgentStatus> = {
  completed: 'completed',
  failed: 'failed',
  stopped: 'killed',
}

/**
 * The agents to draw: the engine's list, then the ones it has dropped since
 * (it keeps a finished subagent only a while), as they last were, finished
 * by their report, else as completed. At most `keep` rows, the oldest
 * finished ones going first.
 */
export function mergeAgents(
  old: readonly AgentRow[],
  rows: readonly AgentRow[],
  ended: ReadonlyMap<string, AgentStatus>,
  keep = 100,
): AgentRow[] {
  const ids = new Set(rows.map(row => row.id))
  const gone = old
    .filter(row => !ids.has(row.id))
    .map(row => (isActive(row.status) ? { ...row, status: ended.get(row.id) ?? 'completed' } : row))
  const all = [...rows, ...gone]
  if (all.length <= keep) return all
  const drop = new Set(
    all
      .filter(row => !isActive(row.status))
      .sort((a, b) => a.startTime - b.startTime)
      .slice(0, all.length - keep)
      .map(row => row.id),
  )
  return all.filter(row => !drop.has(row.id))
}

// ----------------------------------------------------------------- tasks

const STATUSES: ReadonlySet<string> = new Set(['pending', 'in_progress', 'completed'])

/** One task file (`tasks/<session>/<n>.json`), or null for anything else. */
export function parseTask(text: string): TaskRow | null {
  let raw: unknown
  try {
    raw = JSON.parse(text)
  } catch {
    return null
  }
  if (raw === null || typeof raw !== 'object') return null
  const task = raw as Record<string, unknown>
  const id = typeof task.id === 'string' || typeof task.id === 'number' ? String(task.id) : ''
  const status = typeof task.status === 'string' ? task.status : ''
  if (id === '' || !STATUSES.has(status)) return null
  const blockedBy = Array.isArray(task.blockedBy) ? task.blockedBy.map(String) : []
  return {
    id,
    subject: typeof task.subject === 'string' ? task.subject : `#${id}`,
    status: status as TaskStatus,
    ...(typeof task.activeForm === 'string' && task.activeForm !== ''
      ? { activeForm: task.activeForm }
      : {}),
    ...(typeof task.description === 'string' && task.description !== ''
      ? { description: task.description }
      : {}),
    blockedBy,
  }
}

export const byId = (a: TaskRow, b: TaskRow): number =>
  Number(a.id) - Number(b.id) || a.id.localeCompare(b.id)

/**
 * The tasks of the list being worked on: from the start recorded when its
 * first task was made, while the task at that id still has that subject;
 * else the whole file (the pane folds its finished head).
 */
export function currentTasks(list: TaskList): TaskRow[] {
  const tasks = [...list.tasks].sort(byId)
  const at = tasks.findIndex(task => task.id === list.start)
  return at >= 0 && tasks[at]?.subject === list.startSubject ? tasks.slice(at) : tasks
}

/**
 * Where the files show a new list starting (sd-side's rule, for a list this
 * session did not see made): at a task made once every one before it was
 * done. The files keep no creation time, but a pending task is never
 * rewritten, so its mtime is when it was made, and tasks are made in id
 * order: a task not pending was made no later than the first pending one
 * after it. Null when no task shows it.
 */
export function listStart(tasks: readonly TaskRow[]): string | null {
  const sorted = [...tasks].sort(byId)
  const n = sorted.length
  const bound: number[] = new Array<number>(n)
  for (let i = n - 1, p = Infinity; i >= 0; i--) {
    bound[i] = p
    const t = sorted[i]
    if (t !== undefined && t.status === 'pending' && t.mtime !== undefined) p = Math.min(p, t.mtime)
  }
  let start: string | null = null
  let doneAt = -Infinity
  let isAllDone = true
  sorted.forEach((t, i) => {
    const mtime = t.mtime ?? 0
    const b = bound[i] ?? Infinity
    const made = t.status === 'pending' && t.mtime !== undefined ? t.mtime : b < mtime ? b : null
    if (i > 0 && isAllDone && made !== null && made >= doneAt) start = t.id
    if (t.status !== 'completed') isAllDone = false
    doneAt = Math.max(doneAt, mtime)
  })
  return start
}

/** done / total of a list, and the task being worked on. */
export function taskProgress(tasks: readonly TaskRow[]): {
  done: number
  total: number
  current?: TaskRow
} {
  const done = tasks.filter(task => task.status === 'completed').length
  const current = tasks.find(task => task.status === 'in_progress')
  return { done, total: tasks.length, ...(current ? { current } : {}) }
}

/**
 * The ids a task still waits on: those of its `blockedBy` that are not done.
 */
export function waitsOn(task: TaskRow, tasks: readonly TaskRow[]): string[] {
  const done = new Set(tasks.filter(t => t.status === 'completed').map(t => t.id))
  return task.blockedBy.filter(id => !done.has(id))
}

// ------------------------------------------------------------------- git

/** `git status --porcelain=2 --branch`, counted as the prompts count it. */
export function parseGitStatus(out: string): Omit<GitState, 'added' | 'deleted'> & {
  isUnborn: boolean
} {
  const state = {
    branch: '',
    ahead: 0,
    behind: 0,
    staged: 0,
    modified: 0,
    untracked: 0,
    conflicted: 0,
    isUnborn: false,
  }
  let oid = ''
  for (const line of out.split('\n')) {
    if (line.startsWith('# branch.oid ')) {
      oid = line.slice(13)
      state.isUnborn = oid === '(initial)'
    } else if (line.startsWith('# branch.head ')) {
      state.branch = line.slice(14)
    } else if (line.startsWith('# branch.ab ')) {
      const [ahead, behind] = line.slice(12).split(' ')
      state.ahead = Math.abs(Number(ahead) || 0)
      state.behind = Math.abs(Number(behind) || 0)
    } else if (line.startsWith('1 ') || line.startsWith('2 ')) {
      const xy = line.slice(2, 4)
      if (xy[0] !== '.') state.staged += 1
      if (xy[1] !== '.') state.modified += 1
    } else if (line.startsWith('u ')) {
      state.conflicted += 1
    } else if (line.startsWith('? ')) {
      state.untracked += 1
    }
  }
  if (state.branch === '(detached)') state.branch = oid.slice(0, 7) || 'detached'
  return state
}

/** `git diff --numstat`: lines added and deleted, binary files left out. */
export function parseNumstat(out: string): { added: number; deleted: number } {
  let added = 0
  let deleted = 0
  for (const line of out.split('\n')) {
    const [plus, minus] = line.split('\t')
    if (plus === undefined || minus === undefined || plus === '-') continue
    added += Number(plus) || 0
    deleted += Number(minus) || 0
  }
  return { added, deleted }
}

/** The prompts' marks: `^1 v2 +3 *4 ?5 !1`, the zero ones left out. */
export function gitMarks(git: GitState): string {
  const marks: string[] = []
  if (git.ahead) marks.push(`^${git.ahead}`)
  if (git.behind) marks.push(`v${git.behind}`)
  if (git.staged) marks.push(`+${git.staged}`)
  if (git.modified) marks.push(`*${git.modified}`)
  if (git.untracked) marks.push(`?${git.untracked}`)
  if (git.conflicted) marks.push(`!${git.conflicted}`)
  return marks.join(' ')
}

// ---------------------------------------------------------------- gauges

/**
 * What `$.session.usage()` and `session.measure` say, as the pane draws it.
 * The context is of `compactWindow` (the auto-compact window, which the
 * status line counts against) when known, else of the model's window.
 */
export function toGauges(
  u: {
    context: { percent?: number; tokens?: number; window: number }
    rateLimits: readonly { kind: string; percentUsed: number; resetsAt?: string }[]
    cost?: { usd: number }
  },
  compactWindow?: number,
): Gauges {
  const window = compactWindow !== undefined && compactWindow > 0 ? compactWindow : u.context.window
  const t = u.context.tokens
  const context = t !== undefined && window > 0 ? (t / window) * 100 : u.context.percent
  return {
    ...(context !== undefined ? { context } : {}),
    ...(t !== undefined ? { tokens: t } : {}),
    window,
    limits: u.rateLimits.map(l => ({
      kind: l.kind,
      percent: l.percentUsed,
      ...(l.resetsAt !== undefined ? { resetsAt: l.resetsAt } : {}),
    })),
    ...(u.cost !== undefined ? { cost: u.cost.usd } : {}),
  }
}

// ------------------------------------------------------------ formatting

/** 42s, 3m, 1h05m, 2d4h. */
export function ago(ms: number): string {
  const s = Math.max(0, Math.floor(ms / 1000))
  if (s < 60) return `${s}s`
  const m = Math.floor(s / 60)
  if (m < 60) return `${m}m`
  const h = Math.floor(m / 60)
  if (h < 24) return `${h}h${String(m % 60).padStart(2, '0')}m`
  return `${Math.floor(h / 24)}d${h % 24}h`
}

/** A running clock: 0:42, 12:05, 1:02:09. */
export function stopwatch(ms: number): string {
  const s = Math.max(0, Math.floor(ms / 1000))
  const h = Math.floor(s / 3600)
  const m = Math.floor((s % 3600) / 60)
  const sec = String(s % 60).padStart(2, '0')
  return h > 0 ? `${h}:${String(m).padStart(2, '0')}:${sec}` : `${m}:${sec}`
}

/** 950, 12k, 1.2M, 1M. */
export function tokens(n: number): string {
  if (n < 1000) return String(n)
  if (n < 999_500) return `${Math.round(n / 1000)}k`
  return `${(n / 1_000_000).toFixed(1).replace(/\.0$/, '')}M`
}

export const usd = (n: number): string => `$${n < 10 ? n.toFixed(2) : n.toFixed(1)}`

/** `claude-opus-5-5[1m]` → `Opus 5.5`; a name /model already spells stays. */
export function modelName(id: string): string {
  const m = /^claude-([a-z]+)-(\d+)(?:-(\d+))?/i.exec(id)
  if (!m || m[1] === undefined) return id
  const family = m[1].charAt(0).toUpperCase() + m[1].slice(1)
  return `${family} ${m[2]}${m[3] !== undefined && m[3].length <= 2 ? `.${m[3]}` : ''}`
}

/** A bar of `width` cells, `percent` of them full. */
export function bar(percent: number, width: number): string {
  const w = Math.max(1, width)
  const full = Math.min(w, Math.max(0, Math.round((percent / 100) * w)))
  return '█'.repeat(full) + '░'.repeat(w - full)
}

export type Level = 'success' | 'warning' | 'error'

export const level = (percent: number): Level =>
  percent >= 80 ? 'error' : percent >= 60 ? 'warning' : 'success'

/** Cut to `width` columns from the end: `long text…`. */
export function cut(text: string, width: number): string {
  const chars = [...text]
  if (chars.length <= width) return text
  return width <= 1 ? '…' : `${chars.slice(0, width - 1).join('')}…`
}

/** Cut to `width` columns from the start, keeping the tail: `…/hooks/x.ts`. */
/**
 * A task row's words and its "after #n" cut to `width` columns, past the
 * mark and `#id `: the words go short first, down to 10 columns, then the
 * "after" goes. A row in a button is not cut by the engine.
 */
export function taskLine(
  id: string,
  words: string,
  after: readonly string[],
  width: number,
): { words: string; after: string } {
  const room = Math.max(4, width - 2 - (id.length + 2))
  const tail = after.length > 0 ? ` after #${after.join(' #')}` : ''
  const length = [...words].length
  if (length + tail.length <= room) return { words, after: tail }
  if (tail !== '' && room - tail.length >= 10)
    return { words: cut(words, room - tail.length), after: tail }
  return { words: cut(words, room), after: '' }
}

export function cutLeft(text: string, width: number): string {
  const chars = [...text]
  if (chars.length <= width) return text
  return width <= 1 ? '…' : `…${chars.slice(chars.length - width + 1).join('')}`
}

/** A path under `cwd` relative to it, one under `home` with `~`. */
export function relPath(path: string, cwd: string, home?: string): string {
  const dir = cwd.endsWith('/') ? cwd : `${cwd}/`
  if (path.startsWith(dir)) return path.slice(dir.length)
  if (home !== undefined && home !== '' && path.startsWith(`${home}/`)) {
    return `~${path.slice(home.length)}`
  }
  return path
}

/** Seconds to a reset given as an ISO time; undefined when unknown. */
export function untilReset(resetsAt: string | undefined, now: number): number | undefined {
  if (resetsAt === undefined) return undefined
  const at = Date.parse(resetsAt)
  return Number.isNaN(at) ? undefined : Math.max(0, at - now)
}

export const LIMIT_LABEL: Record<string, string> = {
  five_hour: '5h',
  seven_day: '7d',
  seven_day_opus: '7d op',
  seven_day_sonnet: '7d so',
  spend_limit: 'spend',
}

export const limitLabel = (kind: string): string => LIMIT_LABEL[kind] ?? kind.replace(/_/g, ' ')

// ----------------------------------------------------------------- prose

const tableCells = (line: string): string[] =>
  line
    .trim()
    .replace(/^\|/, '')
    .replace(/(?<!\\)\|$/, '')
    .split(/(?<!\\)\|/)
    .map(cell => cell.replace(/\*\*|`/g, '').trim())

/**
 * Columns a markdown table takes drawn in a box, as the engine and
 * prismantis draw one: each column as wide as its widest cell, with a space
 * either side and a rule between. The separator row (`|---|:--:|`) is not
 * drawn as typed, so it is not measured.
 */
export function tableWidth(rows: readonly string[]): number {
  const widths: number[] = []
  for (const row of rows) {
    const cells = tableCells(row)
    if (cells.every(cell => /^:?-+:?$/.test(cell))) continue
    cells.forEach((cell, i) => {
      widths[i] = Math.max(widths[i] ?? 0, [...cell].length)
    })
  }
  return widths.length === 0 ? 0 : widths.reduce((sum, w) => sum + w + 3, 1)
}

/**
 * Whether a reply has to keep the transcript's full width: a fenced code
 * line or a table wider than `width` would wrap inside a narrower box. A
 * table is measured as drawn, rules and padding included, so one whose
 * markdown fits can still be too wide.
 */
export function needsFullWidth(text: string, width: number): boolean {
  let isFenced = false
  let table: string[] = []
  const isWideTable = (): boolean => {
    const isWide = tableWidth(table) > width
    table = []
    return isWide
  }
  for (const line of text.split('\n')) {
    if (!isFenced && /^\s*\|/.test(line)) {
      table.push(line)
      continue
    }
    if (isWideTable()) return true
    if (/^\s*(```|~~~)/.test(line)) {
      isFenced = !isFenced
      continue
    }
    if (isFenced && [...line].length > width) return true
  }
  return isWideTable()
}

/** Columns a mod's reply frame takes beyond the engine's `● ` gutter. */
export const MOD_FRAME = 2

/**
 * Whether a reply that a mod drew itself has to keep the full width. Such a
 * mod (prismantis) lays its tables and diagrams out for the whole viewport,
 * which the engine lets no mod above it narrow, and its own frame takes a
 * little more: so a mermaid diagram always keeps the width, and the rest is
 * measured as `needsFullWidth` measures it, in the room inside that frame.
 */
export function modNeedsFullWidth(text: string, width: number): boolean {
  return /^\s*(```|~~~)\s*mermaid\b/im.test(text) || needsFullWidth(text, width - MOD_FRAME)
}

/**
 * Whether the reply under a render hook was drawn by another mod rather than
 * the engine: `next.trace` ends short of the engine at a link that answered
 * itself.
 */
export const drawnByMod = (trace: readonly { plugin: string }[]): boolean =>
  trace.length > 0 && trace[trace.length - 1]?.plugin !== 'engine'
