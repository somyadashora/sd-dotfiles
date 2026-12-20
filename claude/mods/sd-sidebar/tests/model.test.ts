import { expect, test } from 'claude-code/testing'

import type { AgentRow, TaskRow } from '../types'
import {
  agentCounts,
  agentTree,
  ago,
  currentTasks,
  cutLeft,
  gitMarks,
  listStart,
  modelName,
  needsFullWidth,
  parseGitStatus,
  parseNumstat,
  parseTask,
  relPath,
  stopwatch,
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

test('a task file parses, anything else does not', async () => {
  expect(
    parseTask(
      JSON.stringify({
        id: '3',
        subject: 'Write it',
        activeForm: 'Writing it',
        status: 'in_progress',
        blockedBy: ['1'],
      }),
    ),
  ).toEqual({
    id: '3',
    subject: 'Write it',
    status: 'in_progress',
    activeForm: 'Writing it',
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
  expect(cutLeft('claude/mods/sd-sidebar/hooks/register.tsx', 16)).toBe('…ks/register.tsx')
  expect(relPath('/repo/src/a.ts', '/repo')).toBe('src/a.ts')
  expect(relPath('/home/me/notes.md', '/repo', '/home/me')).toBe('~/notes.md')
  expect(relPath('/etc/hosts', '/repo', '/home/me')).toBe('/etc/hosts')
})

test('a reply keeps the full width only for a long code line or table row', async () => {
  const long = 'x'.repeat(130)
  expect(needsFullWidth(`Some prose ${long}`, 110)).toBe(false)
  expect(needsFullWidth(`Text\n\`\`\`ts\nconst a = '${long}'\n\`\`\`\nmore`, 110)).toBe(true)
  expect(needsFullWidth(`| a | ${long} |`, 110)).toBe(true)
  expect(needsFullWidth('```\nshort\n```', 110)).toBe(false)
})
