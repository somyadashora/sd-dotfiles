// sd-sidebar: a pane beside (or, on the main screen, above) the
// conversation with what the status line has no room for: the agent tree,
// the task list, context and plan limits, git, the files touched. Toggled
// by a chord (ctrl+x s) or /side; ctrl+x tab gives it the keyboard, where
// j/k, g/G and a/t/f move and ? shows the keys. Each section is a round
// frame in its own neon (or /theme) colour. Also: replies kept to a
// readable width, a one-row status line while the pane is open, and a band
// when the context or the 5-hour limit passes 80%.

import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register, RenderChildren, Timer } from 'claude-code'

import type {
  AgentRow,
  AgentStatus,
  Gauges,
  GitState,
  Header,
  TaskList,
  TaskRow,
  Touched,
  Turn,
} from '../types'
import {
  ART,
  ART_COLORS,
  helpKeys,
  HELP_ROWS,
  MARK,
  REPORTED,
  agentCounts,
  agentTree,
  ago,
  bar,
  byId,
  currentTasks,
  cut,
  frameColors,
  frameTitle,
  cutLeft,
  gitMarks,
  isActive,
  level,
  limitLabel,
  listStart,
  mergeAgents,
  modelName,
  needsFullWidth,
  modNeedsFullWidth,
  drawnByMod,
  paneKey,
  parseGitStatus,
  parseNumstat,
  parseTask,
  relPath,
  stopwatch,
  taskLine,
  taskProgress,
  toGauges,
  toLook,
  tokens,
  untilReset,
  usd,
  waitsOn,
} from './model'
import type { Look, Section } from './model'

type $ = EngineInterface

const PANE = 'sd-sidebar'
/** The bullet and space before a reply's text. */
const GUTTER = 2
const EDITS: ReadonlySet<string> = new Set(['Edit', 'Write', 'NotebookEdit', 'MultiEdit'])

const isOpen = atom({ plugin: 'sd-sidebar', key: 'isOpen' } as const, false)
const header = atom(
  { plugin: 'sd-sidebar', key: 'header' } as const,
  { model: '', status: 'idle' } as Header,
  { shape: 'header-1' },
)
const agents = atom({ plugin: 'sd-sidebar', key: 'agents' } as const, [] as AgentRow[], {
  shape: 'agents-1',
})
const expanded = atom({ plugin: 'sd-sidebar', key: 'expanded' } as const, [] as string[], {
  shape: 'expanded-1',
})
const tasks = atom({ plugin: 'sd-sidebar', key: 'tasks' } as const, { tasks: [] } as TaskList, {
  shape: 'tasks-1',
})
const gauges = atom({ plugin: 'sd-sidebar', key: 'gauges' } as const, null as Gauges | null, {
  shape: 'gauges-1',
})
const git = atom({ plugin: 'sd-sidebar', key: 'git' } as const, null as GitState | null, {
  shape: 'git-1',
})
const files = atom({ plugin: 'sd-sidebar', key: 'files' } as const, [] as Touched[], {
  shape: 'files-1',
})
const turn = atom({ plugin: 'sd-sidebar', key: 'turn' } as const, {} as Turn, {
  shape: 'turn-1',
})
const help = atom({ plugin: 'sd-sidebar', key: 'help' } as const, false)
const tick = atom({ plugin: 'sd-sidebar', key: 'tick' } as const, 0)
const hiddenAt = atom({ plugin: 'sd-sidebar', key: 'hiddenAt' } as const, 0)

const pick = <T extends string | number | boolean>(value: unknown, fallback: T): T =>
  typeof value === typeof fallback ? (value as T) : fallback

// What the timer needs between ticks; the atoms hold what is drawn.
const live = {
  isShown: false,
  isTurnRunning: false,
  hasActiveAgents: false,
  isGitBusy: false,
  isTasksBusy: false,
  gitAt: 0,
  ticks: 0,
  lastCost: undefined as number | undefined,
  timer: undefined as Timer | undefined,
  /** The auto-compact window, when the session says (the status line's 100%). */
  compactWindow: undefined as number | undefined,
  /** The rows j/k, g/G walk, in the order drawn, and where each section starts. */
  ring: [] as string[],
  sections: {} as Partial<Record<'agents' | 'tasks' | 'files', string>>,
}
const dirty = { agents: true, tasks: true, git: true }
const warned = { context: 0, limit: 0 }
const taskCache = new Map<string, { mtime: number; task: TaskRow | null }>()
/** How each reported agent's run ended: the engine drops finished ones from its list. */
const ended = new Map<string, AgentStatus>()

/** The person's choices (userConfig), set as the module registers. */
const config = {
  toggleKey: 'ctrl+x s',
  proseWidth: 110,
  autoOpen: true,
  dockWidth: 44,
  look: 'neon' as Look,
}

// ------------------------------------------------------------ readers

const same = (a: unknown, b: unknown): boolean => JSON.stringify(a) === JSON.stringify(b)

async function refreshAgents($: $): Promise<void> {
  dirty.agents = false
  let list: Awaited<ReturnType<$['agent']['list']>>
  try {
    list = await $.agent.list()
  } catch {
    return
  }
  const rows: AgentRow[] = list.map(a => ({
    id: a.id,
    ...(a.parentId !== undefined ? { parentId: a.parentId } : {}),
    name: a.name ?? a.type,
    description: a.description,
    status: a.status,
    label: a.label,
    startTime: a.startTime,
    tokens: a.tokenCount,
    ...(a.model !== undefined ? { model: a.model } : {}),
  }))
  live.hasActiveAgents = rows.some(row => isActive(row.status))
  await update($, agents, old => {
    const next = mergeAgents(old, rows, ended)
    return same(old, next) ? old : next
  })
}

/** The auto-compact window, which the status line's percentage is of. */
async function readCompactWindow($: $): Promise<void> {
  try {
    const u = await $.session.usage({ breakdown: 'summary' })
    const raw = u.context.breakdown?.rawMaxTokens
    live.compactWindow = raw !== undefined && raw > 0 ? raw : undefined
  } catch {
    live.compactWindow = undefined
  }
}

async function taskDir($: $): Promise<string | undefined> {
  const [id, config, home] = await Promise.all([
    $.session.id(),
    $.env.get('CLAUDE_CONFIG_DIR'),
    $.env.get('HOME'),
  ])
  const root = config !== undefined && config !== '' ? config : home ? `${home}/.claude` : ''
  return root === '' || id === '' ? undefined : `${root}/tasks/${id}`
}

async function refreshTasks($: $): Promise<void> {
  dirty.tasks = false
  if (live.isTasksBusy) return
  live.isTasksBusy = true
  try {
    const dir = await taskDir($)
    if (dir === undefined) return
    let entries: Awaited<ReturnType<$['fs']['list']>> = []
    try {
      entries = await $.fs.list(dir)
    } catch {
      entries = []
    }
    // Read from files before: an empty folder now means Claude Code deleted
    // a finished list. Never read: the folder may simply be elsewhere, so
    // the list the tool calls built stands.
    const hadFiles = taskCache.size > 0
    const names = new Set<string>()
    for (const entry of entries) {
      if (entry.kind !== 'file' || !/^\d+\.json$/.test(entry.name)) continue
      const path = `${dir}/${entry.name}`
      names.add(path)
      if (taskCache.get(path)?.mtime === entry.mtimeMs) continue
      let task: TaskRow | null = null
      try {
        task = parseTask(await $.fs.read(path))
      } catch {
        task = null
      }
      taskCache.set(path, { mtime: entry.mtimeMs, task: task && { ...task, mtime: entry.mtimeMs } })
    }
    for (const path of [...taskCache.keys()]) if (!names.has(path)) taskCache.delete(path)
    const rows = [...taskCache.values()]
      .map(entry => entry.task)
      .filter((task): task is TaskRow => task !== null)
      .sort(byId)
    if (rows.length === 0 && !hadFiles) return
    await update($, tasks, list => {
      // Claude Code may delete the files once every task is done: keep
      // the list, done.
      if (rows.length === 0) {
        const done = {
          ...list,
          tasks: list.tasks.map(t => ({ ...t, status: 'completed' as const })),
        }
        return same(list, done) ? list : done
      }
      // The start recorded when the list was made holds while its task does;
      // the files may show a later one (a list made before a reload).
      const kept =
        rows.find(t => t.id === list.start)?.subject === list.startSubject ? list.start : undefined
      const found = listStart(rows)
      const start =
        found !== null && (kept === undefined || Number(found) > Number(kept)) ? found : kept
      const next: TaskList = {
        tasks: rows,
        ...(start !== undefined
          ? { start, startSubject: rows.find(t => t.id === start)?.subject ?? '' }
          : {}),
      }
      return same(list, next) ? list : next
    })
  } finally {
    live.isTasksBusy = false
  }
}

async function refreshGit($: $): Promise<void> {
  dirty.git = false
  if (live.isGitBusy) return
  live.isGitBusy = true
  live.gitAt = await $.clock.now()
  try {
    const cwd = await $.session.cwd()
    const env = { GIT_OPTIONAL_LOCKS: '0' }
    const base = ['git', '--no-optional-locks', '-c', 'core.fsmonitor=false']
    const status = await $.process.run([...base, 'status', '--porcelain=2', '--branch'], {
      cwd,
      env,
      timeoutMs: 4000,
    })
    if (status.exitCode !== 0) {
      await update($, git, () => null)
      return
    }
    const { isUnborn, ...counts } = parseGitStatus(status.stdout)
    const diff = await $.process.run(
      [...base, 'diff', ...(isUnborn ? ['--cached'] : ['HEAD']), '--numstat'],
      { cwd, env, timeoutMs: 4000 },
    )
    const lines = diff.exitCode === 0 ? parseNumstat(diff.stdout) : { added: 0, deleted: 0 }
    const next: GitState = { ...counts, ...lines }
    await update($, git, old => (same(old, next) ? old : next))
  } catch {
    // No git, or it timed out: keep what is drawn.
  } finally {
    live.isGitBusy = false
  }
}

async function onTick($: $): Promise<void> {
  live.ticks += 1
  if (!live.isShown) return
  if (live.isTurnRunning || live.ticks % 15 === 0) await update($, tick, n => n + 1)
  if (dirty.agents || (live.hasActiveAgents && live.ticks % 2 === 0)) await refreshAgents($)
  if (dirty.tasks || (live.hasActiveAgents && live.ticks % 5 === 0)) await refreshTasks($)
  const now = await $.clock.now()
  if ((dirty.git && now - live.gitAt > 3000) || live.ticks % 20 === 0) await refreshGit($)
}

// --------------------------------------------------------------- pane

async function openPane($: $, isAsked: boolean): Promise<string | undefined> {
  const placed = await $.ui.open({ id: PANE, title: 'SD', columns: config.dockWidth, rows: 12 })
  if (!placed.isPlaced) return placed.reason
  live.isShown = true
  dirty.agents = dirty.tasks = dirty.git = true
  await update($, isOpen, () => true)
  await update($, help, () => false)
  if (isAsked) await $.store.set('open', true)
  void onTick($).catch(() => undefined)
  return undefined
}

async function closePane($: $): Promise<void> {
  live.isShown = false
  await update($, isOpen, () => false)
  await $.store.set('open', false)
  await $.ui.close({ id: PANE })
}

async function toggle($: $, how: 'open' | 'close' | 'toggle'): Promise<string> {
  const pane = (await $.ui.panes()).find(p => p.id === PANE)
  const isUp = pane !== undefined && pane.isPlaced && pane.isShown
  if (how === 'close' || (how === 'toggle' && isUp)) {
    if (pane !== undefined) await closePane($)
    return 'Sidebar closed.'
  }
  const reason = await openPane($, true)
  return reason === undefined ? 'Sidebar open.' : `Sidebar not placed: ${reason}`
}

/**
 * Moves the pane's focus ring to the first or last row, or to the first
 * row of a section; false when there is no such row.
 */
async function jump($: $, to: 'first' | 'last' | 'agents' | 'tasks' | 'files'): Promise<boolean> {
  const key = to === 'first' ? live.ring[0] : to === 'last' ? live.ring.at(-1) : live.sections[to]
  if (key === undefined) return false
  await $.ui.focus({ requestId: PANE, key })
  return true
}

const EMPTY = {
  agents: 'No agents this session',
  tasks: 'No task list',
  files: 'No files edited yet',
}

async function compact($: $): Promise<void> {
  try {
    await $.session.compact()
  } catch (error) {
    $.ui.toast(`Compact failed: ${error instanceof Error ? error.message : String(error)}`)
  }
}

export const register: Register = (on, options) => {
  config.toggleKey = pick(options.toggleKey, 'ctrl+x s').trim() || 'ctrl+x s'
  config.proseWidth = Math.max(0, Math.floor(pick(options.proseWidth, 110)))
  config.autoOpen = pick(options.autoOpen, true)
  config.dockWidth = Math.max(24, Math.floor(pick(options.width, 44)))
  config.look = toLook(typeof options.look === 'string' ? options.look.trim().toLowerCase() : '')

  const { toggleKey, proseWidth } = config

  // ------------------------------------------------------------- events

  on('session.start', async ($, e, next) => {
    const started = await next(e)
    await $.command.register({
      name: 'side',
      description: 'SD sidebar: agents, tasks, context, limits, git, files',
      argumentHint: '[open|close]',
      immediate: true,
    })
    const [model, usage] = await Promise.all([$.session.model(), $.session.usage()])
    await readCompactWindow($)
    await update($, header, h => ({ ...h, model, startedAt: usage.startedAt }))
    await update($, gauges, () => toGauges(usage, live.compactWindow))
    live.lastCost = usage.cost?.usd
    live.timer?.cancel()
    live.timer = $.clock.every(1000, () => void onTick($).catch(() => undefined))
    const remembered = await $.store.get('open')
    if (remembered === true || (remembered === undefined && config.autoOpen))
      await openPane($, false)
    return started
  })

  on('session.end', async ($, e, next) => {
    if (e.reason === 'clear') {
      taskCache.clear()
      ended.clear()
      await update($, agents, () => [])
      await update($, tasks, () => ({ tasks: [] }))
      await update($, files, () => [])
      await update($, turn, () => ({}))
      dirty.agents = dirty.tasks = dirty.git = true
    }
    return next(e)
  }).catch((_$, e, next) => next(e))

  on('session.state', async ($, e, next) => {
    await update($, header, h => {
      const { waitingFor: _, ...rest } = h
      return {
        ...rest,
        status: e.status,
        ...(e.waitingFor !== undefined ? { waitingFor: e.waitingFor } : {}),
      }
    })
    return next(e)
  }).catch((_$, e, next) => next(e))

  on('session.measure', async ($, e, next) => {
    const measured = toGauges(e, live.compactWindow)
    await update($, gauges, () => measured)
    live.lastCost = e.cost?.usd
    const context = measured.context ?? 0
    const limit = e.rateLimits.find(l => l.kind === 'five_hour')?.percentUsed ?? 0
    if (context >= 80 && warned.context < 80) {
      $.ui.toast(`Context ${Math.round(context)}% full: Compact now in the sidebar, or /compact`)
    }
    if (limit >= 80 && warned.limit < 80) {
      $.ui.toast(`5-hour limit at ${Math.round(limit)}%`)
    }
    warned.context = context
    warned.limit = limit
    return next(e)
  }).catch((_$, e, next) => next(e))

  on('turn.start', async ($, e, next) => {
    if (e.agentId === undefined) {
      live.isTurnRunning = true
      const now = await $.clock.now()
      await update($, turn, t => ({
        ...t,
        startedAt: now,
        ...(live.lastCost !== undefined ? { costAtStart: live.lastCost } : {}),
      }))
    } else {
      dirty.agents = true
    }
    return next(e)
  }).catch((_$, e, next) => next(e))

  on('turn.complete', async ($, e, next) => {
    if (e.agentId !== undefined) {
      dirty.agents = true
      return next(e)
    }
    live.isTurnRunning = false
    const [usage, model, hd] = await Promise.all([
      $.session.usage(),
      $.session.model(),
      read($, header),
    ])
    // Another model may compact at another size.
    if (hd.model !== model) await readCompactWindow($)
    live.lastCost = usage.cost?.usd
    await update($, gauges, () => toGauges(usage, live.compactWindow))
    await update($, header, h => (h.model === model ? h : { ...h, model }))
    await update($, turn, t => ({
      lastMs: e.durationMs,
      ...(t.costAtStart !== undefined && usage.cost !== undefined
        ? { lastCost: Math.max(0, usage.cost.usd - t.costAtStart) }
        : {}),
    }))
    dirty.git = dirty.tasks = dirty.agents = true
    return next(e)
  }).catch((_$, e, next) => next(e))

  on('classic.Stop', async ($, e, next) => {
    const effort = e.effort?.level
    if (effort !== undefined)
      await update($, header, h => (h.effort === effort ? h : { ...h, effort }))
    return next(e)
  }).catch((_$, e, next) => next(e))

  on('agent.spawn', (_$, e, next) => {
    dirty.agents = true
    return next(e)
  }).catch((_$, e, next) => next(e))

  on('agent.report', (_$, e, next) => {
    ended.set(e.agentId, REPORTED[e.status])
    dirty.agents = true
    return next(e)
  }).catch((_$, e, next) => next(e))

  // A new list starts at a task made once every earlier one is done.
  on('tool.call', { tool: 'TaskCreate' }, async ($, e, next) => {
    const ran = await next(e)
    const made = (ran.result as { task?: { id?: unknown; subject?: unknown } } | undefined)?.task
    if (ran.isError !== true && made?.id !== undefined) {
      const id = String(made.id)
      const subject = typeof made.subject === 'string' ? made.subject : e.subject
      const row: TaskRow = {
        id,
        subject,
        status: 'pending',
        ...(e.activeForm !== undefined ? { activeForm: e.activeForm } : {}),
        ...(e.description !== '' ? { description: e.description } : {}),
        blockedBy: [],
      }
      await update($, tasks, list => {
        const others = list.tasks.filter(t => t.id !== id)
        const rows = [...others, row].sort(byId)
        return others.every(t => t.status === 'completed')
          ? { tasks: rows, start: id, startSubject: subject }
          : { ...list, tasks: rows }
      })
    }
    dirty.tasks = true
    return ran
  }).catch((_$, e, next) => next(e))

  on('tool.call', { tool: 'TaskUpdate' }, async ($, e, next) => {
    const ran = await next(e)
    const status = e.status
    if (ran.isError !== true) {
      await update($, tasks, list => ({
        ...list,
        tasks:
          status === 'deleted'
            ? list.tasks.filter(t => t.id !== e.taskId)
            : list.tasks.map(t =>
                t.id !== e.taskId
                  ? t
                  : {
                      ...t,
                      ...(status !== undefined ? { status } : {}),
                      ...(e.subject !== undefined ? { subject: e.subject } : {}),
                      ...(e.activeForm !== undefined ? { activeForm: e.activeForm } : {}),
                      ...(e.description !== undefined ? { description: e.description } : {}),
                    },
              ),
      }))
    }
    dirty.tasks = true
    return ran
  }).catch((_$, e, next) => next(e))

  on('tool.call', async ($, e, next) => {
    const ran = await next(e)
    if (EDITS.has(e.tool) && ran.isError !== true && ran.deny === undefined) {
      const input = e as unknown as { file_path?: unknown; notebook_path?: unknown }
      const path =
        typeof input.file_path === 'string'
          ? input.file_path
          : typeof input.notebook_path === 'string'
            ? input.notebook_path
            : undefined
      if (path !== undefined) {
        const at = await $.clock.now()
        await update($, files, list => {
          const edits = (list.find(f => f.path === path)?.edits ?? 0) + 1
          return [{ path, edits, at }, ...list.filter(f => f.path !== path)].slice(0, 40)
        })
      }
      dirty.git = true
    } else if (e.tool === 'Bash') {
      dirty.git = true
    }
    return ran
  }).catch((_$, e, next) => next(e))

  on('ui.close', async ($, e, next) => {
    const closed = await next(e)
    if (e.id === PANE) {
      live.isShown = false
      await update($, isOpen, () => false)
      if (e.origin.kind === 'person') await $.store.set('open', false)
    }
    return closed
  }).catch((_$, e, next) => next(e))

  on('ui.key', { key: toggleKey }, async $ => {
    await toggle($, 'toggle')
    return {}
  })

  // While the pane holds the keyboard: j/k walk the rows as the arrows do,
  // g/G and a/t/f jump, ? shows the key card. Any other key is the engine's
  // (a letter leaves for the prompt).
  on('ui.key', { component: 'Pane', requestId: PANE }, async ($, e, next) => {
    const mods = { ctrl: e.ctrl === true, meta: e.meta === true }
    const what = paneKey(e.key, mods, await read($, help))
    switch (what) {
      case undefined:
        return next(e)
      case 'next':
        return next({ ...e, action: 'pane:scrollDown' })
      case 'previous':
        return next({ ...e, action: 'pane:scrollUp' })
      case 'help':
        await update($, help, () => true)
        return {}
      case 'close-help':
        await update($, help, () => false)
        return {}
      case 'stay':
        return {}
      case 'first':
      case 'last':
        if (await jump($, what)) return {}
        return next({ ...e, action: what === 'first' ? 'pane:top' : 'pane:bottom' })
      default:
        if (!(await jump($, what))) $.ui.toast(EMPTY[what])
        return {}
    }
  })

  on('command.run', { command: 'side' }, async ($, e) => {
    const word = e.args.trim().toLowerCase()
    const how = word === 'open' || word === 'close' ? word : 'toggle'
    const said = await toggle($, how)
    const hint =
      e.presentation?.isFullscreen === false && how !== 'close' && said.endsWith('open.')
        ? ' Claude Code docks panes beside the transcript only in its fullscreen layout (CLAUDE_CODE_NO_FLICKER=1 turns it on); here it sits above the prompt.'
        : ''
    return { text: `${said}${hint}` }
  })

  // ------------------------------------------------------------ drawing

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Text, Button } = $.ui.resolve(e)
    const [hd, rows, open, list, g, gs, touched, tr, isHelp] = await Promise.all([
      read($, header),
      read($, agents),
      read($, expanded),
      read($, tasks),
      read($, gauges),
      read($, git),
      read($, files),
      read($, turn),
      read($, help),
    ])
    await read($, tick)
    const [now, cwd, home] = await Promise.all([$.clock.now(), $.session.cwd(), $.env.get('HOME')])
    const width = Math.max(12, e.props.bodyColumns)
    const isNarrow = width < 30
    const isInline = e.props.placement === 'inline'
    const openIds = new Set(open)
    const toggleOpen = (id: string) =>
      update($, expanded, ids => (ids.includes(id) ? ids.filter(x => x !== id) : [...ids, id]))
    // The keys of the rows drawn, in order, for j/k, g/G and a/t/f.
    const ring = { top: [] as string[], agents: [] as string[], tasks: [] as string[] }
    const fileKeys: string[] = []

    // "SD", coloured top to bottom like the dashboard's art.
    const art = !isNarrow && !isInline && (
      <Box flexDirection="column">
        {ART.map((line, i) => (
          <Text color={ART_COLORS[i]} wrap="truncate">
            {line}
          </Text>
        ))}
      </Box>
    )

    const heading = (title: string, extra?: string) => (
      <Text>
        <Text bold color="claude">
          {title}
        </Text>
        {extra !== undefined && extra !== '' && <Text dimColor> {extra}</Text>}
      </Text>
    )

    // Each section in a round frame of its own colour, its title a filled
    // pill on the top border (prismantis's bubbles, nvim's neon popups); a
    // narrow pane has no room for frames.
    const look: Look = isNarrow ? 'plain' : config.look
    const isFramed = look !== 'plain'
    /** The columns a section's rows have inside its frame. */
    const inner = (w: number) => (isFramed ? Math.max(8, w - 4) : w)
    const frame = (
      section: Section,
      w: number,
      title: string,
      extra: string | undefined,
      body: RenderChildren,
    ) => {
      const colors = frameColors(look, section)
      if (colors === null) {
        return (
          <Box flexDirection="column">
            {heading(title, extra)}
            {body}
          </Box>
        )
      }
      const t = frameTitle(title, extra, w)
      return (
        <Box flexDirection="column">
          <Box flexDirection="column" borderStyle="round" borderColor={colors.color} paddingX={1}>
            {body}
          </Box>
          <Box position="absolute" top={0} left={2}>
            <Text wrap="truncate">
              <Text bold color={colors.ink} backgroundColor={colors.color}>
                {` ${t.title} `}
              </Text>
              {t.extra !== '' && <Text color={colors.color}>{` ${t.extra} `}</Text>}
            </Text>
          </Box>
        </Box>
      )
    }

    // Model, effort, what the session is doing, this turn's clock and cost.
    const headerRows = (w: number) => {
      const name = modelName(hd.model)
      const state =
        hd.status === 'busy'
          ? {
              mark: '◐',
              words: tr.startedAt !== undefined ? stopwatch(now - tr.startedAt) : 'working',
              color: 'suggestion' as const,
            }
          : hd.status === 'waiting'
            ? { mark: '■', words: hd.waitingFor ?? 'waiting', color: 'warning' as const }
            : { mark: '○', words: 'idle', color: 'inactive' as const }
      const turnCost =
        hd.status === 'busy' && tr.costAtStart !== undefined && g?.cost !== undefined
          ? `${usd(Math.max(0, g.cost - tr.costAtStart))} this turn`
          : tr.lastMs !== undefined
            ? `last ${stopwatch(tr.lastMs)}${tr.lastCost !== undefined ? ` ${usd(tr.lastCost)}` : ''}`
            : hd.startedAt !== undefined
              ? `session ${ago(now - hd.startedAt)}`
              : ''
      // Framed, the model and effort are the frame's title: one line left.
      if (isFramed) {
        return (
          <Text wrap="truncate">
            <Text color={state.color}>
              {state.mark} {cut(state.words, 18)}
            </Text>
            {turnCost !== '' && <Text dimColor>{`  ${turnCost}`}</Text>}
          </Text>
        )
      }
      return (
        <Box flexDirection="column">
          <Text wrap="truncate">
            <Text bold>{cut(name, Math.max(6, w - 14))}</Text>
            {hd.effort !== undefined && !isNarrow && <Text dimColor> · {hd.effort}</Text>}
            <Text color={state.color}>
              {'  '}
              {state.mark} {isNarrow ? '' : cut(state.words, 18)}
            </Text>
          </Text>
          {!isNarrow && turnCost !== '' && (
            <Text dimColor wrap="truncate">
              {turnCost}
            </Text>
          )}
        </Box>
      )
    }

    // Model, gauges and (unframed) git together: one frame, the model its title.
    const sessionRows = (w: number) => {
      if (!isFramed) {
        return (
          <Box flexDirection="column">
            {headerRows(w)}
            {gaugeRows(w)}
            {gitRows(w)}
          </Box>
        )
      }
      const name = hd.model === '' ? 'SESSION' : modelName(hd.model)
      return frame(
        'session',
        w,
        name,
        hd.effort,
        <Box flexDirection="column">
          {headerRows(inner(w))}
          {gaugeRows(inner(w))}
        </Box>,
      )
    }

    // Context, plan limits and cost, as bars.
    const gaugeRows = (w: number) => {
      if (g === null) return null
      const barWidth = Math.max(4, Math.min(20, w - 20))
      const context = g.context
      if (isNarrow) {
        const five = g.limits.find(l => l.kind === 'five_hour')
        return (
          <Text wrap="truncate">
            <Text color={level(context ?? 0)}>ctx {Math.round(context ?? 0)}%</Text>
            {five !== undefined && (
              <Text color={level(five.percent)}> 5h {Math.round(five.percent)}%</Text>
            )}
          </Text>
        )
      }
      if ((context ?? 0) >= 80) ring.top.push('compact')
      return (
        <Box flexDirection="column">
          <Text wrap="truncate">
            <Text dimColor>{'ctx   '}</Text>
            <Text color={level(context ?? 0)}>{bar(context ?? 0, barWidth)}</Text>
            <Text> {context !== undefined ? `${Math.round(context)}%` : '-'}</Text>
            {g.tokens !== undefined && (
              <Text dimColor>
                {' '}
                {tokens(g.tokens)}/{tokens(g.window)}
              </Text>
            )}
          </Text>
          {g.limits.map(l => {
            const left = untilReset(l.resetsAt, now)
            return (
              <Text wrap="truncate">
                <Text dimColor>{limitLabel(l.kind).padEnd(6).slice(0, 6)}</Text>
                <Text color={level(l.percent)}>{bar(l.percent, barWidth)}</Text>
                <Text> {Math.round(l.percent)}%</Text>
                {l.percent >= 70 && left !== undefined && <Text dimColor> ⟳{ago(left)}</Text>}
              </Text>
            )
          })}
          {g.cost !== undefined && (
            <Text wrap="truncate">
              <Text dimColor>{'cost  '}</Text>
              <Text>{usd(g.cost)}</Text>
            </Text>
          )}
          {(context ?? 0) >= 80 && (
            <Button
              key="compact"
              label="Compact now"
              variant="primary"
              onPress={() => compact($)}
            />
          )}
        </Box>
      )
    }

    // The agent tree: parents above children, the busy ones first.
    const agentRows = (outer: number) => {
      const w = inner(outer)
      const counts = agentCounts(rows)
      const summary = [
        counts.active ? `${counts.active} working` : '',
        counts.waiting ? `${counts.waiting} waiting` : '',
        counts.done ? `${counts.done} done` : '',
        counts.failed ? `${counts.failed} failed` : '',
      ]
        .filter(Boolean)
        .join(' · ')
      if (isNarrow) {
        return (
          <Text wrap="truncate">
            <Text bold color="claude">
              agents{' '}
            </Text>
            <Text color="suggestion">◐{counts.active} </Text>
            <Text color="warning">■{counts.waiting} </Text>
            <Text color="success">✓{counts.done}</Text>
            {counts.failed > 0 && <Text color="error"> ✗{counts.failed}</Text>}
          </Text>
        )
      }
      const { lines, hidden } = agentTree(rows)
      for (const { row } of lines) {
        ring.agents.push(`agent-${row.id}`)
        if (openIds.has(row.id)) ring.agents.push(`view-${row.id}`)
      }
      // Framed, an empty list is the frame alone, "none yet" on its border.
      const isEmpty = lines.length === 0
      return frame(
        'agents',
        outer,
        'AGENTS',
        isEmpty && isFramed ? 'none yet' : summary,
        <Box flexDirection="column">
          {isEmpty && !isFramed && <Text dimColor>No agents yet.</Text>}
          {lines.map(({ row, depth, isLast }) => {
            const indent = depth === 0 ? '' : `${'  '.repeat(depth - 1)}${isLast ? '└ ' : '├ '}`
            const color =
              row.status === 'waiting'
                ? 'warning'
                : row.status === 'running'
                  ? 'suggestion'
                  : row.status === 'completed'
                    ? 'success'
                    : row.status === 'failed' || row.status === 'killed'
                      ? 'error'
                      : 'inactive'
            const age = isActive(row.status) ? ago(now - row.startTime) : ''
            const room = Math.max(4, w - indent.length - 2 - age.length - 1)
            const name = cut(row.name, Math.min(16, room))
            const rest = Math.max(0, room - [...name].length - 1)
            const isOpenRow = openIds.has(row.id)
            const progress =
              row.label !== '' && row.label !== row.description
                ? (row.label.split('\n')[0] ?? '')
                : ''
            return (
              <Box flexDirection="column">
                <Button key={`agent-${row.id}`} plain onPress={() => toggleOpen(row.id)}>
                  <Text wrap="truncate">
                    <Text dimColor>{indent}</Text>
                    <Text color={color}>{MARK[row.status]} </Text>
                    <Text bold={isActive(row.status)} dimColor={!isActive(row.status)}>
                      {name}
                    </Text>
                    {rest > 2 && <Text dimColor> {cut(row.description, rest)}</Text>}
                    {age !== '' && <Text dimColor> {age}</Text>}
                  </Text>
                </Button>
                {isActive(row.status) && progress !== '' && !isOpenRow && (
                  <Text dimColor wrap="truncate">
                    {' '.repeat(indent.length)}│ {cut(progress, Math.max(4, w - indent.length - 2))}
                  </Text>
                )}
                {isOpenRow && (
                  <Box flexDirection="column" paddingLeft={indent.length + 2}>
                    <Text wrap="wrap">{row.description}</Text>
                    {progress !== '' && (
                      <Text dimColor wrap="wrap">
                        {row.label}
                      </Text>
                    )}
                    <Text dimColor wrap="truncate">
                      {[
                        row.model !== undefined ? modelName(row.model) : '',
                        row.tokens > 0 ? `${tokens(row.tokens)} tokens` : '',
                        `started ${ago(now - row.startTime)} ago`,
                      ]
                        .filter(Boolean)
                        .join(' · ')}
                    </Text>
                    <Button
                      key={`view-${row.id}`}
                      label="View transcript"
                      onPress={async () => {
                        const viewed = await $.ui.view({ agentId: row.id })
                        if ('deny' in viewed && viewed.deny !== undefined)
                          $.ui.toast(`Not shown: ${viewed.deny}`)
                      }}
                    />
                  </Box>
                )}
              </Box>
            )
          })}
          {hidden > 0 && <Text dimColor>+{hidden} earlier</Text>}
        </Box>,
      )
    }

    // The task list being worked on.
    const taskRows = (outer: number) => {
      const w = inner(outer)
      const current = currentTasks(list)
      if (current.length === 0)
        return isNarrow ? null : frame('tasks', outer, 'TASKS', 'none', null)
      const { done, total, current: doing } = taskProgress(current)
      if (isNarrow) {
        return (
          <Text wrap="truncate">
            <Text bold color="claude">
              tasks{' '}
            </Text>
            <Text>
              {done}/{total}
            </Text>
            {doing !== undefined && <Text color="suggestion"> ◐ #{doing.id}</Text>}
          </Text>
        )
      }
      // Past 8, fold the finished head of the list into one line.
      const firstOpen = current.findIndex(t => t.status !== 'completed')
      const skip = current.length > 8 && firstOpen > 1 ? Math.min(firstOpen, current.length - 8) : 0
      return frame(
        'tasks',
        outer,
        'TASKS',
        `${done}/${total}`,
        <Box flexDirection="column">
          <Text color="success" wrap="truncate">
            {bar(total === 0 ? 0 : (done / total) * 100, Math.max(4, Math.min(24, w)))}
          </Text>
          {skip > 0 && <Text dimColor>✓ {skip} done</Text>}
          {current.slice(skip).map(task => {
            ring.tasks.push(`task-${task.id}`)
            const isOpenTask = openIds.has(`task:${task.id}`)
            const after = task.status === 'pending' ? waitsOn(task, current) : []
            const mark =
              task.status === 'completed' ? '✓' : task.status === 'in_progress' ? '◐' : '○'
            const color =
              task.status === 'completed'
                ? 'success'
                : task.status === 'in_progress'
                  ? 'suggestion'
                  : 'inactive'
            const words =
              task.status === 'in_progress' && task.activeForm !== undefined
                ? task.activeForm
                : task.subject
            const fit = taskLine(task.id, words, after, w)
            return (
              <Box flexDirection="column">
                <Button key={`task-${task.id}`} plain onPress={() => toggleOpen(`task:${task.id}`)}>
                  <Text wrap="truncate">
                    <Text color={color}>{mark} </Text>
                    <Text dimColor>#{task.id} </Text>
                    <Text
                      dimColor={task.status === 'completed'}
                      bold={task.status === 'in_progress'}
                    >
                      {fit.words}
                    </Text>
                    {fit.after !== '' && <Text dimColor>{fit.after}</Text>}
                  </Text>
                </Button>
                {isOpenTask && (
                  <Box flexDirection="column" paddingLeft={2}>
                    {words !== task.subject && <Text wrap="wrap">{task.subject}</Text>}
                    <Text dimColor={task.description === undefined} wrap="wrap">
                      {task.description ?? 'No description.'}
                    </Text>
                  </Box>
                )}
              </Box>
            )
          })}
        </Box>,
      )
    }

    // Branch, the prompts' marks, lines changed against HEAD.
    const gitRows = (outer: number) => {
      if (gs === null) return null
      const marks = gitMarks(gs)
      // Framed, the branch is on the border and the rest under it.
      if (isFramed) {
        const isClean = marks === '' && gs.added + gs.deleted === 0
        return frame(
          'git',
          outer,
          'GIT',
          gs.branch,
          <Text wrap="truncate">
            {isClean && <Text dimColor>clean</Text>}
            {marks !== '' && <Text color="warning">{marks}</Text>}
            {gs.added + gs.deleted > 0 && (
              <Text>
                <Text color="diffAdded">
                  {marks !== '' ? ' ' : ''}+{gs.added}
                </Text>
                <Text color="diffRemoved"> -{gs.deleted}</Text>
              </Text>
            )}
          </Text>,
        )
      }
      return (
        <Text wrap="truncate">
          <Text bold color="claude">
            {isNarrow ? '' : 'GIT '}
          </Text>
          <Text color="permission">{cut(gs.branch, isNarrow ? 12 : 24)}</Text>
          {marks !== '' && <Text color="warning"> {marks}</Text>}
          {!isNarrow && gs.added + gs.deleted > 0 && (
            <Text>
              <Text color="diffAdded"> +{gs.added}</Text>
              <Text color="diffRemoved"> -{gs.deleted}</Text>
            </Text>
          )}
        </Text>
      )
    }

    // Files touched this session, newest first; a click adds @path.
    const fileRows = (outer: number) => {
      if (isNarrow || touched.length === 0) return null
      const w = inner(outer)
      const shown = touched.slice(0, isInline ? 5 : 10)
      return frame(
        'files',
        outer,
        'FILES',
        String(touched.length),
        <Box flexDirection="column">
          {shown.map(file => {
            fileKeys.push(`file-${file.path}`)
            const rel = relPath(file.path, cwd, home)
            const count = file.edits > 1 ? ` ×${file.edits}` : ''
            return (
              <Button
                key={`file-${file.path}`}
                plain
                onPress={() => $.prompt.fill({ text: `@${rel} `, mode: 'insert' })}
              >
                <Text wrap="truncate">
                  <Text>{cutLeft(rel, Math.max(6, w - count.length))}</Text>
                  <Text dimColor>{count}</Text>
                </Text>
              </Button>
            )
          })}
        </Box>,
      )
    }

    // The key card's button, then what to press next: how to get in, or,
    // once in, how to move.
    const helpButton = (words: string) => (
      <Button key="help" plain onPress={() => update($, help, shown => !shown)}>
        <Text color="suggestion">?</Text>
        <Text dimColor> {words}</Text>
      </Button>
    )
    const hint = !isNarrow && (
      <Box flexDirection="row">
        {helpButton('keys')}
        <Text dimColor wrap="truncate">
          {e.props.isFocused
            ? ' · j k move · enter open · esc back'
            : ` · ctrl+x tab focus · ${toggleKey} hide`}
        </Text>
      </Box>
    )

    // The rows drawn, for the key hook: call once the tree is built.
    const publish = () => {
      live.ring = [...ring.top, ...ring.agents, ...ring.tasks, ...fileKeys]
      live.sections = {
        ...(ring.agents[0] !== undefined ? { agents: ring.agents[0] } : {}),
        ...(ring.tasks[0] !== undefined ? { tasks: ring.tasks[0] } : {}),
        ...(fileKeys[0] !== undefined ? { files: fileKeys[0] } : {}),
      }
    }

    // The key card, in place of the sections until ?, q or esc.
    if (isHelp) {
      publish()
      const keys = helpKeys(toggleKey)
      const pad = Math.min(14, Math.max(...keys.map(([k]) => [...k].length)) + 2)
      const line = ([k, words]: readonly [string, string], color: 'suggestion' | 'permission') => (
        <Text wrap="truncate">
          <Text color={color}>{k.padEnd(pad)}</Text>
          <Text>{words}</Text>
        </Text>
      )
      return (
        <Box flexDirection="column" gap={1}>
          {art}
          {frame(
            'keys',
            width,
            'KEYS',
            'in the sidebar',
            <Box flexDirection="column">{keys.map(k => line(k, 'suggestion'))}</Box>,
          )}
          {frame(
            'enter',
            width,
            'ENTER',
            'on a row',
            <Box flexDirection="column">{HELP_ROWS.map(k => line(k, 'permission'))}</Box>,
          )}
          <Box flexDirection="row">
            {helpButton('close')}
            <Text dimColor wrap="truncate">
              {' '}
              (q, esc)
            </Text>
          </Box>
        </Box>
      )
    }

    if (isInline && width >= 90) {
      const col = Math.floor((width - 4) / 3)
      const tree = (
        <Box flexDirection="row" gap={2}>
          <Box flexDirection="column" width={col}>
            {sessionRows(col)}
            {isFramed && gitRows(col)}
          </Box>
          <Box flexDirection="column" width={col}>
            {agentRows(col)}
          </Box>
          <Box flexDirection="column" width={col}>
            {taskRows(col)}
            {fileRows(col)}
          </Box>
        </Box>
      )
      publish()
      return tree
    }

    const tree = (
      <Box flexDirection="column" gap={isNarrow ? 0 : 1}>
        {art}
        {sessionRows(width)}
        {isFramed && gitRows(width)}
        {agentRows(width)}
        {taskRows(width)}
        {fileRows(width)}
        {hint}
      </Box>
    )
    publish()
    return tree
  })

  // A row above the prompt once the context or the 5-hour limit passes 80%,
  // while the sidebar is not showing them.
  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const [g, shown, hidden] = await Promise.all([
      read($, gauges),
      read($, isOpen),
      read($, hiddenAt),
    ])
    if (e.props.hasSurvey || g === null || shown) return next(e)
    const context = g.context ?? 0
    const five = g.limits.find(l => l.kind === 'five_hour')
    const worst = Math.max(context, five?.percent ?? 0)
    const step = Math.floor(worst / 5) * 5
    if (worst < 80 || hidden >= step) return next(e)
    const { Box, Button, Text } = $.ui.resolve(e)
    const left = untilReset(five?.resetsAt, await $.clock.now())
    return (
      <Box gap="sm">
        <Text color="warning">⚠</Text>
        {context >= 80 && <Text>Context {Math.round(context)}% full</Text>}
        {five !== undefined && five.percent >= 80 && (
          <Text>
            5h limit {Math.round(five.percent)}%
            {left !== undefined ? `, resets in ${ago(left)}` : ''}
          </Text>
        )}
        {context >= 80 && <Button key="compact" label="Compact now" onPress={() => compact($)} />}
        <Button key="hide" label="Hide" onPress={() => update($, hiddenAt, () => step)} />
      </Box>
    )
  })

  // While the sidebar is open it carries what the status line's second row
  // says: keep the first.
  on('ui.render', { component: 'StatusLine' }, async ($, e, next) => {
    const text = e.props.text
    if (text === null || !text.includes('\n') || !(await read($, isOpen))) return next(e)
    return next({ ...e, props: { ...e.props, text: text.split('\n')[0] ?? '' } })
  })

  // Replies at a readable width on a wide terminal, by padding on the right
  // (a Box around the engine's own node takes no width); one with a long
  // code line or a wide table keeps the full width. A mod beneath that draws
  // the reply itself (prismantis) lays it out for the viewport it was handed,
  // which no hook may narrow: its tables and diagrams would be squeezed into
  // the padding, so such a reply is measured again inside its frame.
  on('ui.render', { component: 'AssistantMessage' }, async ($, e, next) => {
    const columns = e.viewport?.columns ?? 0
    const width = proseWidth + GUTTER
    const keepsWidth =
      proseWidth === 0 ||
      e.surface !== 'terminal' ||
      e.viewport === undefined ||
      columns <= width ||
      needsFullWidth(e.props.text, proseWidth)
    if (keepsWidth) return next(e)
    const drawn = await next(e)
    if (drawnByMod(next.trace) && modNeedsFullWidth(e.props.text, proseWidth)) return drawn
    const { Box } = $.ui.resolve(e)
    return <Box paddingRight={columns - width}>{drawn}</Box>
  })
}
