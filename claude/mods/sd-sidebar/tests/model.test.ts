import { expect, test } from 'claude-code/testing'

import type { AgentRow, TaskRow } from '../types'
import {
  ART,
  ART_COLORS,
  agentCounts,
  agentTree,
  ago,
  currentTasks,
  cutLeft,
  gitMarks,
  helpKeys,
  listStart,
  mergeAgents,
  modelName,
  needsFullWidth,
  modNeedsFullWidth,
  drawnByMod,
  tableWidth,
  frameColors,
  frameTitle,
  NEON,
  NEON_INK,
  taskLine,
  toLook,
  paneKey,
  parseGitStatus,
  parseNumstat,
  parseTask,
  relPath,
  stopwatch,
  toGauges,
  tokens,
  waitsOn,
} from '../hooks/model'

const agent = (
  id: string,
  status: AgentRow['status'],
  startTime: number,
  parentId?: string,
): AgentRow => ({
  id,
  ...(parentId !== undefined ? { parentId } : {}),
  name: id,
  description: `${id} work`,
  status,
  label: `${id} work`,
  startTime,
  tokens: 0,
})

const task = (id: string, status: TaskRow['status'], subject = `task ${id}`): TaskRow => ({
  id,
  subject,
  status,
  blockedBy: [],
})

test('the agent tree puts children under parents, busy ones first', async () => {
  const { lines, hidden } = agentTree([
    agent('done-old', 'completed', 1),
    agent('main', 'running', 5),
    agent('child-b', 'completed', 9, 'main'),
    agent('child-a', 'running', 7, 'main'),
    agent('orphan', 'waiting', 8, 'gone'),
  ])
  expect(lines.map(l => `${'.'.repeat(l.depth)}${l.row.id}`)).toEqual([
    'main',
    '.child-a',
    '.child-b',
    'orphan',
    'done-old',
  ])
  expect(lines.find(l => l.row.id === 'child-b')?.isLast).toBe(true)
  expect(hidden).toBe(0)
})

test('the agent tree keeps the latest finished ones', async () => {
  const rows = [1, 2, 3, 4, 5, 6, 7].map(n => agent(`a${n}`, 'completed', n))
  const { lines, hidden } = agentTree(rows, 3)
  expect(lines.map(l => l.row.id)).toEqual(['a7', 'a6', 'a5'])
  expect(hidden).toBe(4)
  expect(agentCounts([...rows, agent('w', 'waiting', 1), agent('r', 'running', 1)])).toEqual({
    active: 1,
    waiting: 1,
    done: 7,
    failed: 0,
  })
})

test('agents the engine drops stay, finished as their report said', async () => {
  const seen = [agent('a', 'running', 1), agent('b', 'running', 2), agent('c', 'completed', 3)]
  // b and c dropped from the list, a still there; b's report said failed.
  const merged = mergeAgents(seen, [agent('a', 'running', 1)], new Map([['b', 'failed']]))
  expect(merged.map(r => `${r.id}:${r.status}`)).toEqual(['a:running', 'b:failed', 'c:completed'])
  // A dropped one with no report counts as completed.
  expect(mergeAgents([agent('x', 'running', 1)], [], new Map())[0]?.status).toBe('completed')
  // Past the cap the oldest finished ones go first, never a working one.
  const many = [1, 2, 3, 4].map(n => agent(`d${n}`, 'completed', n))
  const kept = mergeAgents(many, [agent('w', 'running', 0)], new Map(), 3)
  expect(kept.map(r => r.id)).toEqual(['w', 'd3', 'd4'])
})

test('the sidebar takes its own keys and leaves the rest to the engine', async () => {
  expect(paneKey('j', {}, false)).toBe('next')
  expect(paneKey('k', {}, false)).toBe('previous')
  expect(paneKey('g', {}, false)).toBe('first')
  expect(paneKey('G', {}, false)).toBe('last')
  expect([paneKey('a', {}, false), paneKey('t', {}, false), paneKey('f', {}, false)]).toEqual([
    'agents',
    'tasks',
    'files',
  ])
  expect(paneKey('?', {}, false)).toBe('help')
  // Esc, Enter, a modified key, a letter it does not use: the engine's.
  expect(paneKey('escape', {}, false)).toBeUndefined()
  expect(paneKey('return', {}, false)).toBeUndefined()
  expect(paneKey('j', { ctrl: true }, false)).toBeUndefined()
  expect(paneKey('z', {}, false)).toBeUndefined()
  // With the card up: ?, q and Esc close it, and nothing moves.
  expect([paneKey('?', {}, true), paneKey('q', {}, true), paneKey('escape', {}, true)]).toEqual([
    'close-help',
    'close-help',
    'close-help',
  ])
  expect(paneKey('j', {}, true)).toBe('stay')
  expect(paneKey('down', {}, true)).toBeUndefined()
})

test('the key card names the toggle key as configured', () => {
  expect(helpKeys('ctrl+x e')).toContainEqual(['ctrl+x e', 'hide / show the sidebar'])
  expect(helpKeys('ctrl+x e').map(([k]) => k)).not.toContain('ctrl+x s')
})

test('the context is of the auto-compact window when the session says', async () => {
  const usage = {
    context: { percent: 13, tokens: 132_000, window: 1_000_000 },
    rateLimits: [],
  }
  const compact = toGauges(usage, 400_000)
  expect(compact.context).toBe(33)
  expect(compact.window).toBe(400_000)
  expect(Math.round(toGauges(usage).context ?? 0)).toBe(13)
  expect(toGauges(usage).window).toBe(1_000_000)
  // Before the first reply there are no tokens: no figure at all.
  expect(toGauges({ context: { window: 1_000_000 }, rateLimits: [] }).context).toBeUndefined()
})

test('the SD art is six rows of one width, a colour each', async () => {
  expect(ART.length).toBe(ART_COLORS.length)
  expect(new Set(ART.map(line => [...line].length)).size).toBe(1)
})

test('a task file parses, anything else does not', async () => {
  expect(
    parseTask(
      JSON.stringify({
        id: '3',
        subject: 'Write it',
        activeForm: 'Writing it',
        description: 'The whole of it',
        status: 'in_progress',
        blockedBy: ['1'],
      }),
    ),
  ).toEqual({
    id: '3',
    subject: 'Write it',
    status: 'in_progress',
    activeForm: 'Writing it',
    description: 'The whole of it',
    blockedBy: ['1'],
  })
  expect(parseTask('{"id":"4","status":"deleted"}')).toBeNull()
  expect(parseTask('not json')).toBeNull()
})

test('the current list starts where it was made, else after the done ones', async () => {
  const tasks = [
    task('1', 'completed'),
    task('2', 'completed'),
    task('3', 'completed', 'new list'),
    task('4', 'in_progress'),
    task('5', 'pending'),
  ]
  expect(currentTasks({ tasks, start: '3', startSubject: 'new list' }).map(t => t.id)).toEqual([
    '3',
    '4',
    '5',
  ])
  // No start recorded (a resumed session): the whole file.
  expect(currentTasks({ tasks })).toHaveLength(5)
  // A start whose task now has another subject is a new list numbered from 1.
  const renumbered = [task('1', 'completed', 'fresh'), task('2', 'pending', 'second')]
  expect(currentTasks({ tasks: renumbered, start: '1', startSubject: 'old' })).toHaveLength(2)
  const blocked = { ...task('6', 'pending'), blockedBy: ['4', '1'] }
  expect(waitsOn(blocked, [...tasks, blocked])).toEqual(['4'])
})

test('the files show where a list started', async () => {
  const at = (id: string, status: TaskRow['status'], mtime: number): TaskRow => ({
    ...task(id, status),
    mtime,
  })
  // 1 and 2 done by 100; 3 made at 200 (pending 4 bounds it), so a new list.
  expect(
    listStart([
      at('1', 'completed', 90),
      at('2', 'completed', 100),
      at('3', 'in_progress', 300),
      at('4', 'pending', 200),
    ]),
  ).toBe('3')
  // 2 made at 150, before 1 was done at 300: one list.
  expect(listStart([at('1', 'completed', 300), at('2', 'pending', 150)])).toBeNull()
  // Nothing pending: nothing shows when the later ones were made.
  expect(listStart([at('1', 'completed', 100), at('2', 'in_progress', 300)])).toBeNull()
})

test('git status and numstat are counted as the prompts count them', async () => {
  const status = parseGitStatus(
    [
      '# branch.oid 0123456789abcdef',
      '# branch.head main',
      '# branch.upstream origin/main',
      '# branch.ab +2 -1',
      '1 M. N... 100644 100644 100644 aaa bbb staged.ts',
      '1 .M N... 100644 100644 100644 aaa bbb modified.ts',
      '1 MM N... 100644 100644 100644 aaa bbb both.ts',
      '2 R. N... 100644 100644 100644 aaa bbb R100 new.ts\told.ts',
      'u UU N... 100644 100644 100644 100644 aaa bbb ccc conflict.ts',
      '? untracked.ts',
      '! ignored.ts',
    ].join('\n'),
  )
  expect(status).toEqual({
    branch: 'main',
    ahead: 2,
    behind: 1,
    staged: 3,
    modified: 2,
    untracked: 1,
    conflicted: 1,
    isUnborn: false,
  })
  expect(parseGitStatus('# branch.oid (initial)\n# branch.head main\n').isUnborn).toBe(true)
  expect(parseGitStatus('# branch.oid abcdef1234\n# branch.head (detached)\n').branch).toBe(
    'abcdef1',
  )
  expect(parseNumstat('3\t1\ta.ts\n-\t-\timage.png\n10\t0\tb.ts\n')).toEqual({
    added: 13,
    deleted: 1,
  })
  const { isUnborn: _, ...counts } = status
  expect(gitMarks({ ...counts, added: 0, deleted: 0 })).toBe('^2 v1 +3 *2 ?1 !1')
})

test('formatters', async () => {
  expect(modelName('claude-opus-5-5')).toBe('Opus 5.5')
  expect(modelName('claude-sonnet-5-5[1m]')).toBe('Sonnet 5.5')
  expect(modelName('Opus 5.5')).toBe('Opus 5.5')
  expect(ago(42_000)).toBe('42s')
  expect(ago(65 * 60_000)).toBe('1h05m')
  expect(ago(50 * 3_600_000)).toBe('2d2h')
  expect(stopwatch(65_000)).toBe('1:05')
  expect(stopwatch(3_725_000)).toBe('1:02:05')
  expect(tokens(950)).toBe('950')
  expect(tokens(12_400)).toBe('12k')
  expect(tokens(1_250_000)).toBe('1.3M')
  expect(tokens(1_000_000)).toBe('1M')
  expect(tokens(999_700)).toBe('1M')
  expect(cutLeft('claude/mods/sd-sidebar/hooks/register.tsx', 16)).toBe('…ks/register.tsx')
  expect(relPath('/repo/src/a.ts', '/repo')).toBe('src/a.ts')
  expect(relPath('/home/me/notes.md', '/repo', '/home/me')).toBe('~/notes.md')
  expect(relPath('/etc/hosts', '/repo', '/home/me')).toBe('/etc/hosts')
})

test('a reply keeps the full width only for a long code line or a wide table', async () => {
  const long = 'x'.repeat(130)
  expect(needsFullWidth(`Some prose ${long}`, 110)).toBe(false)
  expect(needsFullWidth(`Text\n\`\`\`ts\nconst a = '${long}'\n\`\`\`\nmore`, 110)).toBe(true)
  expect(needsFullWidth(`| a | ${long} |`, 110)).toBe(true)
  expect(needsFullWidth('```\nshort\n```', 110)).toBe(false)
  // Under 110 as typed, 117 as drawn: each column at its widest cell.
  const wide = [
    '| Cache | Hit rate | Miss latency (ns) | Area (um^2) | Power (mW) | Notes on the policy used |',
    '|---|---:|---:|---:|---:|---|',
    '| Random 4-way | 91.0% | 35 | 1520 | 10.7 | true LRU with a 6-bit age matrix per set |',
  ]
  expect(Math.max(...wide.map(line => line.length))).toBeLessThan(110)
  expect(tableWidth(wide)).toBe(117)
  expect(needsFullWidth(`Text\n\n${wide.join('\n')}\n\nmore`, 110)).toBe(true)
  expect(needsFullWidth('| `a` | **b** |\n|---|---|\n| c | d |', 110)).toBe(false)
  expect(tableWidth(['| `a` | **b** |', '|:--|--:|'])).toBe(9)
})

test('a reply a mod drew keeps the full width for a diagram, else as measured in its frame', async () => {
  const table = '| Cache | Hit rate |\n|---|---|\n| LRU 4-way | 94.2% |'
  expect(modNeedsFullWidth(`Prose\n\n${table}`, 110)).toBe(false)
  expect(modNeedsFullWidth('Prose\n\n```mermaid\nflowchart LR\n  a --> b\n```', 110)).toBe(true)
  expect(modNeedsFullWidth(`\`\`\`\n${'x'.repeat(109)}\n\`\`\``, 110)).toBe(true)
  expect(needsFullWidth(`\`\`\`\n${'x'.repeat(109)}\n\`\`\``, 110)).toBe(false)
  expect(drawnByMod([{ plugin: 'prismantis' }])).toBe(true)
  expect(drawnByMod([{ plugin: 'other' }, { plugin: 'engine' }])).toBe(false)
  expect(drawnByMod([])).toBe(false)
})

test('a look is neon unless theme or plain; each section has its own colour', async () => {
  expect(toLook('theme')).toBe('theme')
  expect(toLook('plain')).toBe('plain')
  expect(toLook('')).toBe('neon')
  expect(toLook('Neon!')).toBe('neon')
  expect(new Set(Object.values(NEON)).size).toBe(Object.keys(NEON).length)
  expect(frameColors('neon', 'tasks')).toEqual({ color: NEON.tasks, ink: NEON_INK })
  expect(frameColors('theme', 'agents')).toEqual({ color: 'autoAccept', ink: 'inverseText' })
  expect(frameColors('plain', 'agents')).toBeNull()
})

test('a frame title fits its top border, the extra going first', async () => {
  // ╭─ AGENTS  2 working ─…╮: 4 columns of corner and rule, a space either side of each part.
  expect(frameTitle('AGENTS', '2 working', 44)).toEqual({ title: 'AGENTS', extra: '2 working' })
  const long = frameTitle('AGENTS', '3 working · 2 waiting · 9 done · 1 failed', 30)
  expect(long.title).toBe('AGENTS')
  expect([...long.extra].length).toBe(30 - 6 - 8)
  expect(long.extra.endsWith('…')).toBe(true)
  expect(frameTitle('TASKS', '2/4', 13)).toEqual({ title: 'TASKS', extra: '' })
  expect(frameTitle('Opus 5.5', undefined, 44).extra).toBe('')
  expect(frameTitle('A very long model name indeed', 'high', 16).title).toBe('A very lo…')
})

test('a task row is cut to its room: the words first, then the after', async () => {
  // 40 columns, less "○ " and "#4 ": 35 for the words and " after #3".
  expect(taskLine('4', 'Run the lint', ['3'], 40)).toEqual({
    words: 'Run the lint',
    after: ' after #3',
  })
  const cut = taskLine('4', 'Run the lint on the new files', ['3'], 40)
  expect(cut).toEqual({ words: 'Run the lint on the new f…', after: ' after #3' })
  expect([...cut.words].length + cut.after.length).toBe(35)
  expect(taskLine('4', 'Run the lint on the new files', ['1', '2', '3'], 24)).toEqual({
    words: 'Run the lint on th…',
    after: '',
  })
})
