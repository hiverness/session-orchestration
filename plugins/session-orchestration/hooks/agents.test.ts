import { expect, mock, test } from 'claude-code/testing'

import { elsewhereOf, parseActivity } from './register'

const PANE = { plugin: 'session-orchestration', component: 'Pane', requestId: 'coordinator' } as const
const PROPS = { title: 'Coordinator', isFocused: false, bodyColumns: 160, placement: 'dock', scroll: { offset: 0, bodyRows: 60 }, view: {} } as const

const NOW = Date.UTC(2026, 9, 18, 12, 0) // ms
const S = (minAgo: number) => String(NOW / 1000 - minAgo * 60) // epoch seconds, minutes ago

test('the 13-field activity and other projects', () => {
  const acts = parseActivity([
    `aaaa1111-1\there\tworking\t${S(1)}\tEditing\t${S(2)}\tGo\t1000\t200000\tbusy\tbackground\t/p/here\tclaude`,
    `bbbb2222-2\tthere\tidle\t${S(9)}\t\t0\tDone\t0\t0\tidle\tinteractive\t/p/there\tCLAUDE_CONFIG_DIR=~/.claude-work claude`,
    `cccc3333-3\tnew here\tidle\t${S(1)}\t\t0\t\t0\t0\tidle\tbackground\t/p/here/.claude/worktrees/w\tclaude`,
    `dddd4444-4\tbusy there\tworking\t${S(1)}\tRunning\t${S(1)}\t\t0\t0\tbusy\tbackground\t/p/zz\tclaude`,
  ].join('\n'))
  expect(acts[1]).toMatchObject({ cwd: '/p/there', pre: 'CLAUDE_CONFIG_DIR=~/.claude-work claude', kind: 'interactive' })
  // The sweep saw aaaa; cccc started under the root since: both are this project's. Busy first.
  expect(elsewhereOf(acts, 'aaaa1111-1\there\tworking\tclaude', '/p/here').map(a => a.id)).toEqual(['dddd4444-4', 'bbbb2222-2'])
  // No sweep and no root yet: nothing is known to be elsewhere.
  expect(elsewhereOf(acts, '', undefined)).toEqual([])
})

const STATUS = `PROJ-4157  Code Review    app#76 OPEN no-human-approval  | no-wt | sess:"fix it" working | Race to settle`

test('a card peeks; all projects lists the others', async ($, on) => {
  mock.clock(on, { now: NOW })
  const calls: string[][] = []
  const here = `1111aaaa-1\tfix it\tworking\t${S(1)}\tRunning the tests\t${S(5)}\tStarting.\t0\t0\tbusy\tbackground\t/p/here\tclaude`
  const there = `9999bbbb-2\tdocs pass\tidle\t${S(30)}\t\t0\tSent the report\t0\t0\tidle\tinteractive\t/p/other-repo\tCLAUDE_CONFIG_DIR=~/.claude-work claude`
  on('process.run', async (_, e) => {
    calls.push([...e.argv])
    const args = e.argv.slice(2)
    const out = (stdout: string) => ({ value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } })
    switch (args.slice(0, 2).join(' ')) {
      case 'status': return out(STATUS)
      case 'status activity': return out(args[2] === '--all-projects' ? `${here}\n${there}` : here)
      case 'status agents': return out('1111aaaa-1\tfix it\tworking\tclaude')

      case 'session peek': return out('**claude** · 11:55\n\nRan the tests: 3 failed.\n→ Bash: npm test  \n\n_Now: Running the tests_')
      default: return out('')
    }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })

  await ui.press({ key: 'task-PROJ-4157' })
  await ui.press({ key: 'act-p' })
  expect(calls).toContainEqual(expect.arrayContaining(['session', 'peek', '1111aaaa-1']))
  expect(await ui.find({ type: 'Markdown', text: /Ran the tests: 3 failed/ })).toBeDefined()
  expect((await ui.find({ type: 'Button', key: 'act-p' }))?.text).toBe('Hide peek')

  expect(await ui.find({ type: 'Button', key: 'act-e' })).toBeUndefined() // no editor button
  for (const key of ['act-d', 'act-l', 'act-u']) expect(await ui.find({ type: 'Button', key })).toBeUndefined() // no Diff, Logs, row Refresh

  // A second press hides it.
  await ui.press({ key: 'act-p' })
  expect(await ui.find({ type: 'Markdown', text: /Ran the tests/ })).toBeUndefined()

  // Closing the card closes its view.
  await ui.press({ key: 'act-p' })
  await ui.press({ key: 'task-PROJ-4157' })
  await ui.press({ key: 'task-PROJ-4157' })
  expect(await ui.find({ type: 'Markdown', text: /Ran the tests/ })).toBeUndefined()

  // All projects: the other project's session gets a section of its own, attached through its account.
  expect(await ui.find({ type: 'Button', key: 'sec-Other projects' })).toBeUndefined()
  await ui.press({ key: 'allprojects' })
  expect((await ui.find({ type: 'Button', key: 'allprojects' }))?.text).toBe('all projects ●')
  expect((await ui.find({ type: 'Button', key: 'sec-Other projects' }))?.text).toMatch(/OTHER PROJECTS 1 /)
  expect((await ui.find({ type: 'Button', key: 'all-9999bbbb-2' }))?.text).toBe('docs pass other-repo Sent the report 30m')
  // This project's session still shows its activity on its task row.
  expect((await ui.find({ type: 'Button', key: 'task-PROJ-4157' }))?.text).toMatch(/^PROJ-4157 Race to settle Running the tests · 5m/)
  await ui.press({ key: 'all-9999bbbb-2' })
  await ui.press({ key: 'details' })
  expect(await ui.find({ type: 'Text', text: 'CLAUDE_CONFIG_DIR=~/.claude-work claude attach 9999bbbb' })).toBeDefined()
  await ui.press({ key: 'act-p' })
  expect(calls).toContainEqual(expect.arrayContaining(['session', 'peek', '9999bbbb-2']))
  await ui.unmount()
})
