import { expect, mock, test } from 'claude-code/testing'
import type { On } from 'claude-code'
import { NEON, NEON_INK } from '../hooks/model'

const SURFACES = ['terminal', 'desktop'] as const

const PANE = {
  plugin: 'sd-sidebar',
  component: 'Pane',
  requestId: 'sd-sidebar',
  props: {
    title: 'SD',
    isFocused: false,
    bodyColumns: 48,
    placement: 'dock',
    scroll: { offset: 0, bodyRows: 40 },
    view: {},
  },
} as const

const TASK_DIR = '/home/me/.claude/tasks/s1'

const AGENTS: object[] = [
  {
    id: 'a1',
    description: 'Find the cache code',
    type: 'Explore',
    status: 'running',
    kind: 'local_agent',
    taskStatus: 'running',
    label: 'Reading src/cache.ts',
    startTime: 1_000_000 - 72_000,
    cwd: '/repo',
    tokenCount: 34_000,
    tokenSamples: [],
    hasRow: true,
  },
  {
    id: 'a2',
    parentId: 'a1',
    description: 'Check the tests',
    type: 'general-purpose',
    status: 'completed',
    kind: 'local_agent',
    taskStatus: 'completed',
    label: 'Check the tests',
    startTime: 1_000_000 - 30_000,
    cwd: '/repo',
    tokenCount: 5_000,
    tokenSamples: [],
    hasRow: true,
  },
]

/** What the engine would answer beneath the mod; `calls` records the asks. */
function engine(
  on: On,
  options: {
    isShown?: boolean
    taskFiles?: Record<string, object>
    store?: Record<string, unknown>
    toolCall?: (e: { tool: string; subject?: unknown }) => { result: unknown }
    /** The auto-compact window a breakdown reports. */
    compactWindow?: number
    /** The engine's agent list, read at each call; the two below by default. */
    agents?: { list: object[] }
  } = {},
) {
  const calls = { open: 0, close: 0, fill: [] as string[], compact: 0, view: [] as string[] }
  const clock = mock.clock(on, { now: 1_000_000 })
  mock.store(on, options.store ?? {})
  mock.env(on, { HOME: '/home/me' })
  on('command.register', () => ({ value: { command: 'side' } }))
  on('ui.open', () => {
    calls.open += 1
    return { value: { isPlaced: true } }
  })
  on('ui.close', () => {
    calls.close += 1
    return { value: undefined }
  })
  on('ui.panes', () => ({
    value:
      options.isShown === true
        ? [{ id: 'sd-sidebar', title: 'SD', isShown: true, isFocused: false, isPlaced: true }]
        : [],
  }))
  on('ui.view', (_, e) => {
    calls.view.push(String((e as { agentId?: string }).agentId))
    return { value: {} }
  })
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('session.measure', (_, e) => ({ changed: e.changed }))
  on('ui.toast', () => ({ value: undefined }))
  on('session.model', () => ({ value: 'claude-opus-5-5' }))
  on('session.cwd', () => ({ value: '/repo' }))
  on('session.id', () => ({ value: 's1' }))
  on('session.compact', () => {
    calls.compact += 1
    return { skip: 'test' }
  })
  on('session.usage', (_, e) => ({
    value: {
      startedAt: 1_000_000 - 3_600_000,
      context: {
        percent: 42,
        tokens: 84_000,
        window: 200_000,
        ...((e as { breakdown?: string }).breakdown !== undefined &&
        options.compactWindow !== undefined
          ? { breakdown: { rawMaxTokens: options.compactWindow } as never }
          : {}),
      },
      rateLimits: [
        {
          kind: 'five_hour',
          percentUsed: 75,
          resetsAt: new Date(1_000_000 + 5_400_000).toISOString(),
        },
        { kind: 'seven_day', percentUsed: 12 },
      ],
      cost: { usd: 1.25 },
    },
  }))
  const agents = options.agents ?? { list: AGENTS }
  on('agent.list', () => ({ value: agents.list as never }))
  const files = options.taskFiles ?? {}
  on('fs.list', (_, e) => ({
    value:
      (e as { path?: string }).path === TASK_DIR
        ? Object.keys(files).map(name => ({
            name,
            kind: 'file',
            size: 10,
            mtimeMs: 5,
            isLink: false,
          }))
        : [],
  }))
  on('fs.read', (_, e) => {
    const name =
      String((e as { path?: string }).path)
        .split('/')
        .pop() ?? ''
    return { value: JSON.stringify(files[name] ?? {}) }
  })
  on('process.run', (_, e) => {
    const argv = (e as { argv: string[] }).argv
    const stdout = argv.includes('status')
      ? '# branch.oid abc\n# branch.head main\n# branch.ab +1 -0\n1 .M N... 1 1 1 a b x.ts\n? y.ts\n'
      : '4\t2\tx.ts\n'
    return {
      value: {
        exitCode: 0,
        stdout,
        stderr: '',
        isStdoutTruncated: false,
        isStderrTruncated: false,
      },
    }
  })
  on('prompt.fill', (_, e) => {
    calls.fill.push(e.text)
    return { isFilled: true, text: e.text, cursor: e.text.length }
  })
  on('tool.call', (_, e) => (options.toolCall ? options.toolCall(e) : { result: {} }))
  return { calls, clock }
}

test('the pane opens at start and draws the session', async ($, on) => {
  const { calls, clock } = engine(on, {
    taskFiles: {
      '1.json': { id: '1', subject: 'Write the mod', status: 'completed', blockedBy: [] },
      '2.json': {
        id: '2',
        subject: 'Test it',
        activeForm: 'Testing it',
        status: 'in_progress',
        blockedBy: [],
      },
      '3.json': { id: '3', subject: 'Ship it', status: 'pending', blockedBy: ['2'] },
    },
  })
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  expect(calls.open).toBe(1)
  await clock.advance(1000)

  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await ui.find({ type: 'Text', text: /Opus 5\.5/ })).toBeDefined()
    expect(await ui.find({ type: 'Text', text: /42%/ })).toBeDefined()
    // 5h past 70%: the reset countdown shows.
    expect(await ui.find({ type: 'Text', text: /⟳1h29m/ })).toBeDefined()
    expect(await ui.find({ type: 'Text', text: /1 working · 1 done/ })).toBeDefined()
    expect(await ui.find({ type: 'Text', text: /Reading src\/cache\.ts/ })).toBeDefined()
    expect(await ui.find({ type: 'Text', text: /1\/3/ })).toBeDefined()
    expect(await ui.find({ type: 'Text', text: /Testing it/ })).toBeDefined()
    expect(await ui.find({ type: 'Text', text: /after #2/ })).toBeDefined()
    expect(await ui.find({ type: 'Text', text: /\^1 \*1 \?1/ })).toBeDefined()

    // A row opens to the agent's whole story and its transcript.
    await ui.press({ key: 'agent-a1' })
    expect(await ui.find({ type: 'Text', text: /34k tokens/ })).toBeDefined()
    await ui.press({ key: 'view-a1' })
    await ui.press({ key: 'agent-a1' })
    expect(await ui.find({ type: 'Text', text: /34k tokens/ })).toBeUndefined()
    await ui.unmount()
  }
  expect(calls.view).toEqual(['a1', 'a1'])
})

test('a narrow pane shrinks every section to a line', async ($, on) => {
  const { clock } = engine(on)
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  await clock.advance(1000)
  const ui = await $.ui.mount({
    ...PANE,
    surface: 'terminal',
    props: { ...PANE.props, bodyColumns: 26 },
  })
  expect(await ui.find({ type: 'Text', text: /◐1/ })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: /ctx 42%/ })).toBeDefined()
  expect(await ui.find({ type: 'Button', key: 'agent-a1' })).toBeUndefined()
  await ui.unmount()
})

type Drawn = { props: Record<string, unknown> }
type Found = { findAll(q: { type: string; text?: string }): Promise<unknown[]> }
const frames = async (ui: Found) =>
  ((await ui.findAll({ type: 'Box' })) as Drawn[]).filter(b => b.props.borderStyle === 'round')
/** A frame's title pill: the run on a background. */
const pill = async (ui: Found, text: string) =>
  ((await ui.findAll({ type: 'Text', text })) as Drawn[]).find(
    t => t.props.backgroundColor !== undefined,
  )

test('each section is framed in its own neon, its title a pill on the border', async ($, on) => {
  const { clock } = engine(on)
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  await clock.advance(1000)
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
  const colors = (await frames(ui)).map(b => b.props.borderColor)
  expect(colors).toEqual([NEON.session, NEON.git, NEON.agents, NEON.tasks])
  expect((await pill(ui, ' AGENTS '))?.props).toMatchObject({
    backgroundColor: NEON.agents,
    color: NEON_INK,
  })
  // The model is the session's title; its state is the first row.
  expect(await ui.find({ type: 'Text', text: ' Opus 5.5 ' })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: ' main ' })).toBeDefined()
  await ui.unmount()
  // A narrow pane has no room for frames.
  const narrow = await $.ui.mount({
    ...PANE,
    surface: 'terminal',
    props: { ...PANE.props, bodyColumns: 26 },
  })
  expect(await frames(narrow)).toEqual([])
  await narrow.unmount()
})

test('look: theme frames in the /theme colours', { options: { look: 'theme' } }, async ($, on) => {
  const { clock } = engine(on)
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  await clock.advance(1000)
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect((await frames(ui)).map(b => b.props.borderColor)).toEqual([
    'remember',
    'bashBorder',
    'autoAccept',
    'success',
  ])
  expect((await pill(ui, ' TASKS '))?.props.color).toBe('inverseText')
  await ui.unmount()
})

test('look: plain draws no frames', { options: { look: 'plain' } }, async ($, on) => {
  const { clock } = engine(on)
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  await clock.advance(1000)
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect(await frames(ui)).toEqual([])
  expect(await ui.find({ type: 'Text', text: 'AGENTS' })).toBeDefined()
  await ui.unmount()
})

test('tasks follow the tool calls, and a new list starts after a finished one', async ($, on) => {
  let next = 1
  const { clock } = engine(on, {
    toolCall: e =>
      e.tool === 'TaskCreate'
        ? { result: { task: { id: String(next++), subject: e.subject } } }
        : { result: {} },
  })
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  await $.tool.call({ tool: 'TaskCreate', subject: 'Old one', description: 'x' })
  await $.tool.call({ tool: 'TaskUpdate', taskId: '1', status: 'completed' })
  await $.tool.call({ tool: 'TaskCreate', subject: 'New one', description: 'x' })
  await $.tool.call({ tool: 'TaskCreate', subject: 'And two', description: 'x' })
  await $.tool.call({
    tool: 'TaskUpdate',
    taskId: '2',
    status: 'in_progress',
    activeForm: 'Doing new',
  })
  await clock.advance(1000)

  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await ui.find({ type: 'Text', text: /0\/2/ })).toBeDefined()
    expect(await ui.find({ type: 'Text', text: /Doing new/ })).toBeDefined()
    expect(await ui.find({ type: 'Text', text: /Old one/ })).toBeUndefined()
    await ui.unmount()
  }
})

test('an edited file is listed, and a press puts @path in the prompt', async ($, on) => {
  const { calls } = engine(on)
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  await $.tool.call({ tool: 'Edit', file_path: '/repo/src/a.ts', old_string: 'a', new_string: 'b' })
  await $.tool.call({ tool: 'Edit', file_path: '/repo/src/a.ts', old_string: 'b', new_string: 'c' })
  await $.tool.call({ tool: 'Write', file_path: '/home/me/notes.md', content: 'x' })

  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await ui.find({ type: 'Text', text: /×2/ })).toBeDefined()
    await ui.press({ key: 'file-/repo/src/a.ts' })
    await ui.press({ key: 'file-/home/me/notes.md' })
    await ui.unmount()
  }
  expect(calls.fill).toEqual(['@src/a.ts ', '@~/notes.md ', '@src/a.ts ', '@~/notes.md '])
})

test('/side toggles the pane', async ($, on) => {
  const { calls } = engine(on, { isShown: true })
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  await $.command.run({
    command: 'side',
    args: '',
    origin: { kind: 'composer' },
    presentation: { isFullscreen: true, columns: 200 },
  })
  expect(calls.close).toBe(1)
  const said = await $.command.run({
    command: 'side',
    args: 'open',
    origin: { kind: 'composer' },
    presentation: { isFullscreen: false, columns: 120 },
  })
  expect(calls.open).toBe(2)
  expect(String((said as { text?: string }).text)).toMatch(/fullscreen layout/)
})

test('a closed sidebar stays closed at the next start', async ($, on) => {
  const { calls } = engine(on, { store: { open: false } })
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  expect(calls.open).toBe(0)
})

test('the band warns past 80% while the sidebar is closed', async ($, on) => {
  const { calls } = engine(on, { isShown: true, store: { open: false } })
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  await $.session.measure({
    context: { percent: 86, tokens: 172_000, window: 200_000 },
    rateLimits: [{ kind: 'five_hour', percentUsed: 20 }],
    changed: ['context'],
  })
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({
      plugin: 'sd-sidebar',
      surface,
      component: 'AbovePrompt',
      props: BAND,
    })
    expect(await ui.find({ type: 'Text', text: /Context 86% full/ })).toBeDefined()
    await ui.press({ key: 'compact' })
    await ui.unmount()
  }
  expect(calls.compact).toBe(2)
  const ui = await $.ui.mount({
    plugin: 'sd-sidebar',
    surface: 'terminal',
    component: 'AbovePrompt',
    props: BAND,
  })
  await ui.press({ key: 'hide' })
  expect(await ui.find({ type: 'Text', text: /Context/ })).toBeUndefined()
  await ui.unmount()
})

test('while the sidebar is open the status line keeps its first row', async ($, on) => {
  engine(on)
  on('ui.render', ($, e) => {
    const { Text } = $.ui.resolve(e)
    return <Text>{String((e.props as { text?: string | null }).text)}</Text>
  })
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  const ui = await $.ui.mount({
    plugin: 'sd-sidebar',
    surface: 'terminal',
    component: 'StatusLine',
    props: {
      text: 'row one\nrow two',
      isManaged: false,
      isWorking: false,
      maxRows: 5,
      columns: 120,
    },
  })
  expect((await ui.find({ type: 'Text' }))?.text).toBe('row one')
  await ui.unmount()
})

const BAND = {
  hasSurvey: false,
  isCollapsed: false,
  isWorking: false,
  maxRows: 3,
  bodyColumns: 120,
  scroll: { offset: 0, bodyRows: 3 },
  view: {},
} as const

const REPLY = {
  plugin: 'sd-sidebar',
  surface: 'terminal',
  component: 'AssistantMessage',
  viewport: { columns: 200, rows: 50, isFullscreen: true },
} as const

test('a reply wraps at the prose width on a wide terminal', async ($, on) => {
  engine(on)
  const ui = await $.ui.mount({ ...REPLY, props: { text: 'Plain prose.', isFirstOfReply: true } })
  const drawn = (await ui.drawn()) as { props?: { paddingRight?: unknown } }
  expect(drawn.props?.paddingRight).toBe(88)
  await ui.unmount()

  const code = await $.ui.mount({
    ...REPLY,
    props: { text: `\`\`\`\n${'x'.repeat(140)}\n\`\`\``, isFirstOfReply: true },
  })
  expect(
    ((await code.drawn()) as { props?: { paddingRight?: unknown } }).props?.paddingRight,
  ).toBeUndefined()
  await code.unmount()
})

test(
  'a prose width of 0 keeps replies as they are',
  { options: { proseWidth: 0 } },
  async ($, on) => {
    engine(on)
    const ui = await $.ui.mount({ ...REPLY, props: { text: 'Plain prose.', isFirstOfReply: true } })
    expect(
      ((await ui.drawn()) as { props?: { paddingRight?: unknown } }).props?.paddingRight,
    ).toBeUndefined()
    await ui.unmount()
  },
)

test('the context is of the auto-compact window, as the status line has it', async ($, on) => {
  const { clock } = engine(on, { compactWindow: 120_000 })
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  await clock.advance(1000)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    // 84k of 120k, not of the model's 200k.
    expect(await ui.find({ type: 'Text', text: /70%/ })).toBeDefined()
    expect(await ui.find({ type: 'Text', text: /84k\/120k/ })).toBeDefined()
    await ui.unmount()
  }
})

test('the SD art heads the pane, and the footer says how to get in', async ($, on) => {
  const { clock } = engine(on)
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  await clock.advance(1000)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await ui.find({ type: 'Text', text: /^███████╗██████╗/ })).toBeDefined()
    expect(
      await ui.find({ type: 'Text', text: /ctrl\+x tab focus · ctrl\+x s hide/ }),
    ).toBeDefined()
    await ui.unmount()
    const focused = await $.ui.mount({
      ...PANE,
      surface,
      props: { ...PANE.props, isFocused: true },
    })
    expect(
      await focused.find({ type: 'Text', text: /j k move · enter open · esc back/ }),
    ).toBeDefined()
    await focused.unmount()
  }
})

test('agents the engine drops stay in the tree, finished', async ($, on) => {
  const agents = { list: AGENTS }
  const { clock } = engine(on, { agents })
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  await clock.advance(1000)
  // The engine lets go of both; a1 was still running when last seen.
  agents.list = []
  await clock.advance(2000)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await ui.find({ type: 'Text', text: /No agents yet/ })).toBeUndefined()
    expect(await ui.find({ type: 'Text', text: /2 done/ })).toBeDefined()
    expect(await ui.find({ type: 'Button', key: 'agent-a1' })).toBeDefined()
    await ui.unmount()
  }
})

test('a task row opens to its description', async ($, on) => {
  const { clock } = engine(on, {
    taskFiles: {
      '1.json': {
        id: '1',
        subject: 'Write the mod',
        description: 'Hooks, pane and tests',
        status: 'pending',
        blockedBy: [],
      },
    },
  })
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  await clock.advance(1000)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await ui.find({ type: 'Text', text: /Hooks, pane and tests/ })).toBeUndefined()
    await ui.press({ key: 'task-1' })
    expect(await ui.find({ type: 'Text', text: /Hooks, pane and tests/ })).toBeDefined()
    await ui.press({ key: 'task-1' })
    await ui.unmount()
  }
})

test('? keys shows the key card in place of the sections, and closes it', async ($, on) => {
  const { clock } = engine(on)
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  await clock.advance(1000)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    await ui.press({ key: 'help' })
    expect(await ui.find({ type: 'Text', text: /next \/ previous row/ })).toBeDefined()
    expect(await ui.find({ type: 'Text', text: /agents · tasks · files/ })).toBeDefined()
    // The toggle key as configured, beside what it does.
    expect(await ui.find({ type: 'Text', text: /^ctrl\+x s +$/ })).toBeDefined()
    expect(await ui.find({ type: 'Text', text: /hide \/ show the sidebar/ })).toBeDefined()
    expect(await ui.find({ type: 'Button', key: 'agent-a1' })).toBeUndefined()
    await ui.press({ key: 'help' })
    expect(await ui.find({ type: 'Text', text: /next \/ previous row/ })).toBeUndefined()
    expect(await ui.find({ type: 'Button', key: 'agent-a1' })).toBeDefined()
    await ui.unmount()
  }
})
