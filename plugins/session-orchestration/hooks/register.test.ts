import type { On, ToolCallResult } from 'claude-code'
import type { Ask, Snooze } from '../types'
import { expect, mock, test } from 'claude-code/testing'

import { HIDDEN_BY_MARKDOWN, answerText, overdueAsks, parseAsks, queuedText, byKind, kindCounts, attachFor, clip, fixesOf, groupOf, keyIn, leftoverCommand, notice, wrapText, facts, orderTasks, parsePending, parseStatus, parseTask, pendingOf, prsOf, BUILTIN_KEYS, USAGE_EXTRA, USAGE_SECTIONS, usageName, GROUPS, RESOLVED, STALE, STALE_ITEMS, OTHER_PROJECTS, SENT, REPORT_PAGES, staleOf, staleWhy, weakStale, pendingLabel, foldOf, LEFTOVERS, OTHER, cancelText, onYouOf, sectionSlug, sectionState, parseSections, nativePath, permOf, parseAnswer, explainText, HOLD_MS, NAME_OK_MS, RENAME_SETTLE_MS, claimAndSubmit, sendHeld, snoozeBack, snoozeText, parseActivity, LINK_FREE, hex16, nowSteps, shortKey, entryRow, reminders, tr, replyText, featureTail, featureUntil, isFeature, parseFeatureTail, withdrawText, parseFeatureGrant, sha32, featureRowArgs } from './register'

test('status rows parse whatever the columns hold', async () => {
  const pad = (k: string, st: string) => `${k.padEnd(9)} ${st.padEnd(14)} `
  expect(parseTask(`${pad('A-1', 'Selected for Development')}| no-wt | sess:—`)).toMatchObject({ status: 'Selected for Development', extra: '' })
  expect(parseTask(`${pad('A-2', '')}app#1 OPEN  | no-wt | sess:—`)).toMatchObject({ status: '', extra: 'app#1 OPEN' })
  expect(parseTask(`${pad('A-3', '-')}no-wt | sess:—`)).toMatchObject({ status: '' })
  expect(parseTask(`${pad('A-4', 'Open')}no-wt | sess:"fix it" idle | Fix "foo" bar`))
    .toMatchObject({ sess: { name: 'fix it', state: 'idle' }, title: 'Fix "foo" bar' })
  // A live sub-coordinator's segment comes before the title, and the pane shows it as part of it.
  expect(parseTask(`${pad('A-7', 'Open')}no-wt | sess:"A-7-coordinator" idle | sub: coding; plan 2/5 landed, c3 running | Big task`))
    .toMatchObject({ sess: { name: 'A-7-coordinator', state: 'idle' }, title: 'sub: coding; plan 2/5 landed, c3 running | Big task' })
  // A guess isn't an owner: the row has no session, the guess kept aside.
  expect(parseTask(`${pad('A-6', 'Open')}no-wt | sess:— (maybe 61c8fb76: 12 mentions) | Spike`))
    .toMatchObject({ sess: { name: '', state: 'none', maybe: '61c8fb76: 12 mentions' }, title: 'Spike' })
  const st = parseStatus(`${pad('A-5', 'Open')}no-wt | sess:"s" idle | Spike: options:`)
  expect(st.tasks.map(t => t.key)).toEqual(['A-5'])
  expect(st.sections).toEqual([])
  expect(orderTasks(st.tasks).map(t => t.key)).toEqual(['A-5'])
  expect(parsePending('- one\n\n## Log\n- 2026-01-01 carried 1')?.map(p => p.text)).toEqual(['one'])
  expect(parsePending('# Pending\n\n## Log\n- 2026-01-01 carried 1')).toBeUndefined()
  expect(parsePending('# Pending\n\n## Handoff log\n- one')?.map(p => p.text)).toEqual(['one'])
  expect(parsePending('# Log in and history work\n\n- one')?.map(p => p.text)).toEqual(['one'])
  expect(parsePending('# Pending\n\n## Done when ops confirm\n- one')?.map(p => p.text)).toEqual(['one'])
  expect(parsePending('-\t2026-01-01 tab: item')?.map(p => p.text)).toEqual(['tab: item'])
})

const PANE = { plugin: 'session-orchestration', component: 'Pane', requestId: 'coordinator' } as const
const PROPS = { title: 'Coordinator', isFocused: false, bodyColumns: 120, placement: 'dock', scroll: { offset: 0, bodyRows: 40 }, view: {} } as const

test('open_pane says when the folder is not set up for coordination', async ($, on) => {
  mock.clock(on)
  const renamed: string[] = []
  on('command.run', { command: 'rename' }, async (_, e) => {
    renamed.push(e.args)
    return { text: 'renamed' }
  })
  on('turn.complete', async () => ({ text: '' }))
  // under /work's adapter: --root is the parent until this folder gets its own
  let check = { exitCode: 3, stdout: 'covered by a parent: /work (work-coordinator) covers this folder\n' }
  let rootDir = '/work'
  on('session.id', async () => ({ value: 'sess-c' }))
  on('process.run', async (_, e) => ({ value: {
    ...(e.argv.includes('--check') ? check : { exitCode: 0, stdout: e.argv.includes('root') ? rootDir : e.argv.includes('name-check') ? 'free other\n' : '' }),
    stderr: '', isStdoutTruncated: false, isStderrTruncated: false },
  }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const kept = 'This session keeps its name until the folder is set up; open_pane names it then.'
  const c = await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  expect(c.result).toBe(`Coordinator pane open. ${kept} This folder is covered by a parent: /work (work-coordinator) covers this folder. Tell the user, and ask whether this folder gets a coordinator of its own; if they meant the parent's project, its coordinator runs from there (skill setting-up-coordination).`)
  check = { exitCode: 1, stdout: 'unconfigured: /work/scratch has no adapter and no replies folder line\n' }
  const r = await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  expect(r.result).toBe(`Coordinator pane open. ${kept} Not set up for coordination (unconfigured: /work/scratch has no adapter and no replies folder line): run swarm init and propose the setup (skill setting-up-coordination).`)
  // set up (--write --own): the root moved to the folder, and open_pane names it after the folder, not the parent
  check = { exitCode: 0, stdout: 'configured: /work/scratch (scratch-coordinator)\nactive: tracker=none host=github delegate=off\n' }
  rootDir = '/work/scratch'
  const d = await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  expect(d.result).toBe('Coordinator pane open. This session becomes "scratch-coordinator" when this turn ends: put that name in briefs. Coordination config: active: tracker=none host=github delegate=off.')
  await $.turn.complete({ answer: '', durationMs: 1, isAborted: false, turnId: 't1', reason: 'answer' })
  expect(renamed).toEqual(['scratch-coordinator'])
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' }) // joins the sweep the open started
  await ui.unmount()
})

test('open_pane names the coordinator <project>-coordinator', async ($, on) => {
  mock.clock(on)
  const renamed: string[] = []
  on('command.run', { command: 'rename' }, async (_, e) => {
    renamed.push(e.args)
    return { text: 'renamed' }
  })
  on('session.id', async () => ({ value: 'sess-c' }))
  let entry: string | undefined // CLAUDE_CODE_ENTRYPOINT
  on('env.get', async (_, e) => ({ value: e.name === 'CLAUDE_CODE_ENTRYPOINT' ? entry : undefined }))
  // the name check runs from the project root as this session
  let held = 'held other 0c0c0c0c-0000\n'
  const checked: unknown[] = []
  on('process.run', async (_, e) => {
    if (e.argv.includes('name-check')) checked.push([e.argv.slice(2), e.init?.cwd, e.init?.env?.CLAUDE_CODE_SESSION_ID])
    return { value: {
      exitCode: 0, stdout: e.argv.includes('root') ? '/work/myproj' : e.argv.includes('name-check') ? held : '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false },
    }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  on('turn.complete', async () => ({ text: '' }))
  const open = async () => (await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })).result
  const end = { answer: '', durationMs: 1, isAborted: false, turnId: 't0', reason: 'answer' } as const
  // another coordinator runs: keep the name and ask
  expect(await open()).toBe('Coordinator pane open. Another live session (0c0c0c0c) holds "myproj-coordinator": a coordinator already runs. Stop here and ask the user which session coordinates; don\'t coordinate beside it.')
  expect(checked).toEqual([[['coord', 'name-check', 'myproj-coordinator', '--named'], '/work/myproj', 'sess-c']])
  // a successor: the old one still holds it
  held = 'held next 0a0a0a0a-0000\n'
  expect(await open()).toBe('Coordinator pane open. "myproj-coordinator" is still held by 0a0a0a0a, the coordinator you succeed: keep your name until it renames itself (successor.md next to the coordinator skill).')
  held = ''
  expect(await open()).toBe('Coordinator pane open. Couldn\'t check whether another session holds "myproj-coordinator" (no answer), so this session keeps its name: call open_pane again.')
  await $.turn.complete(end)
  expect(renamed).toEqual([])
  held = 'free other\n'
  const r = await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  expect([renamed, r.result]).toEqual([[], 'Coordinator pane open. This session becomes "myproj-coordinator" when this turn ends: put that name in briefs.'])
  await $.turn.complete({ ...end, turnId: 't1' })
  await $.turn.complete({ ...end, turnId: 't2' })
  expect(renamed).toEqual(['myproj-coordinator']) // once
  // Desktop: the sidebar keeps its title through /rename, so the result names the app's retitle as name_session's does
  entry = 'claude-desktop'
  expect(await open()).toContain('put that name in briefs. That leaves its Claude Code Desktop sidebar title as it is: also call mcp__ccd_session_mgmt__set_session_title (ToolSearch it) with session_id "self" and title "myproj-coordinator".')
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' }) // joins the sweep the open started
  await ui.unmount()
})

const UNPINNED = ' It isn\'t pinned in the Claude Code Desktop sidebar: also call mcp__ccd_sidebar__set_pinned (ToolSearch it) with session_id "self" and pinned true; if that fails too, go on without it.'
for (const [via, how, answer, tail] of [
  ['open_pane', 'pinned', { result: 'ok' }, ''],
  ['name_session', 'pinned', { result: 'ok' }, ''],
  ['open_pane', 'the app threw', undefined, UNPINNED],
  ['name_session', 'an error', { result: 'no such tool', isError: true }, UNPINNED],
  ['name_session', 'refused', { deny: 'the user said no' }, ' It stays unpinned in the Claude Code Desktop sidebar: the pin was refused (the user said no), so don\'t pin it yourself, at `swarm coord await done` either.'],
] as const) test(`a Desktop coordinator pins itself once as it takes its name, unless start.pin is off (${via}, ${how})`, async ($, on) => {
  mock.clock(on)
  on('command.run', { command: 'rename' }, async () => ({ text: 'renamed' }))
  on('session.id', async () => ({ value: 'sess-c' }))
  let entry = 'cli'
  on('env.get', async (_, e) => ({ value: e.name === 'CLAUDE_CODE_ENTRYPOINT' ? entry : undefined }))
  let pin = 'true\n' // what `swarm config get start.pin` prints, unset or on
  let reads = 0
  on('process.run', async (_, e) => {
    if (e.argv.includes('start.pin')) reads++
    return { value: { exitCode: 0, stdout: e.argv.includes('start.pin') ? pin : e.argv.includes('root') ? '/work/myproj' : e.argv.includes('name-check') ? 'free next\n' : '',
      stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  on('turn.complete', async () => ({ text: '' }))
  on('tool.call', { tool: 'mcp__ccd_session_mgmt__set_session_title' }, async () => ({ result: 'ok' }))
  const pins: unknown[] = []
  on('tool.call', { tool: 'mcp__ccd_sidebar__set_pinned' }, async (_, e) => {
    pins.push([e.session_id, e.pinned])
    if (!answer) throw new Error('app gone')
    return answer
  })
  const name = async (n: string) => (await $.tool.call({ tool: 'mcp__session-orchestration__name_session', name: n })).result
  const take = async () => via === 'name_session' ? name('myproj-coordinator') : (await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })).result
  const named = via === 'name_session' ? 'This session becomes "myproj-coordinator" when this turn ends.'
    : 'Coordinator pane open. This session becomes "myproj-coordinator" when this turn ends: put that name in briefs.'
  expect(await take()).toBe(named)
  expect([pins, reads]).toEqual([[], 0]) // another host: nothing new
  entry = 'claude-desktop'
  for (const off of ['false\n', '']) { // turned off, or no answer
    pin = off
    expect(await take()).toBe(named)
  }
  expect(pins).toEqual([])
  pin = 'true\n'
  await name('myproj-coordinator-prev-2')
  await name('PROJ-1-fix')
  expect(pins).toEqual([]) // only the coordinator's own name
  expect(await take()).toBe(`${named}${tail}`)
  expect(await take()).toBe(named) // asked once, whatever came of it
  expect(pins).toEqual([['self', true]])
  if (via === 'name_session') return
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' }) // joins the sweep the open started
  await ui.unmount()
})

test('open_pane watches the review inbox once and says whether its decisions wake the session', async ($, on) => {
  mock.clock(on)
  let url = 'https://claude.ai/artifact/Inbox_1'
  const check = () => `configured: /work/p (p-coordinator)\nactive: tracker=none host=github delegate=off\n  review_inbox: start step\n  review_inbox url: ${url}\n`
  on('session.id', async () => ({ value: 'sess-c' }))
  on('process.run', async (_, e) => ({ value: {
    exitCode: 0, stdout: e.argv.includes('--check') ? check() : e.argv.includes('root') ? '/work/p' : e.argv.includes('name-check') ? 'free other\n' : '',
    stderr: '', isStdoutTruncated: false, isStderrTruncated: false },
  }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  on('turn.complete', async () => ({ text: '' }))
  const calls: unknown[] = []
  let answer: ToolCallResult<'ArtifactComments'> = { result: { watch: { url, watching: true, outcome: 'armed', auto_reply: 'armed' } } }
  on('tool.call', { tool: 'ArtifactComments' }, async (_, e) => {
    calls.push([e.action, e.url])
    return answer
  })
  const open = async () => (await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })).result
  const head = 'Coordinator pane open. This session becomes "p-coordinator" when this turn ends: put that name in briefs. Coordination config: active: tracker=none host=github delegate=off.'
  expect(await open()).toBe(`${head} Review inbox watched: its decisions wake you.`)
  expect(await open()).toBe(head) // a reopen: watched already
  expect(calls).toEqual([['watch', url]])
  url = 'https://claude.ai/artifact/Inbox_2'
  answer = { result: { watch: { url, watching: true, outcome: 'watching' } } } // a link the user didn't give: not armed
  expect(await open()).toBe(`${head} Review inbox watched but not armed, so its comments don't wake you: ask the user to paste ${url} once, then ArtifactComments watch it.`)
  url = 'https://claude.ai/artifact/Inbox_3'
  answer = { deny: 'refused' }
  expect(await open()).toBe(`${head} Review inbox not watched (refused): ArtifactComments watch ${url} yourself.`)
  expect(await open()).toBe(`${head} Review inbox not watched (refused): ArtifactComments watch ${url} yourself.`) // tried again
  expect(calls.slice(2)).toEqual([['watch', url], ['watch', url]])
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' }) // joins the sweep the open started
  await ui.unmount()
})

test('name_session renames any session at turn end and refuses a bad name', async ($, on) => {
  const renamed: string[] = []
  on('command.run', { command: 'rename' }, async (_, e) => {
    renamed.push(e.args)
    return { text: 'renamed' }
  })
  on('turn.complete', async () => ({ text: '' }))
  on('session.id', async () => ({ value: 'sess-c' }))
  let entry: string | undefined // CLAUDE_CODE_ENTRYPOINT
  on('env.get', async (_, e) => ({ value: e.name === 'CLAUDE_CODE_ENTRYPOINT' ? entry : undefined }))
  let check = 'free other\n' // a "-coordinator" name only for a successor (named NAME-next) once it is free
  on('process.run', async () => ({ value: { exitCode: 0, stdout: check, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  const titled: unknown[] = [] // the app's set_session_title calls; it fails until the Desktop part below
  let title: ToolCallResult = { result: 'no such tool', isError: true }
  on('tool.call', { tool: 'mcp__ccd_session_mgmt__set_session_title' }, async (_, e) => {
    titled.push([e.session_id, e.title])
    return title
  })
  const call = (name: unknown) => $.tool.call({ tool: 'mcp__session-orchestration__name_session', name })
  const bad = await Promise.all(['PROJ-1 fix', '', 'x'.repeat(65), 'a/b', 42, '-n', 'myproj-coordinator'].map(call))
  expect(bad.map(r => r.deny !== undefined)).toEqual([true, true, true, true, true, true, true])
  const sub = await $.tool.call({ tool: 'mcp__session-orchestration__name_session', name: 'PROJ-9-x', agentId: 'a1' })
  expect(sub.deny).toBeDefined()
  const r = await call('PROJ-1234-fix-settler')
  expect([renamed, r.result]).toEqual([[], 'This session becomes "PROJ-1234-fix-settler" when this turn ends.'])
  const end = { answer: '', durationMs: 1, isAborted: false, turnId: 't1', reason: 'answer' } as const
  await $.turn.complete(end)
  await $.turn.complete({ ...end, turnId: 't2' })
  expect(renamed).toEqual(['PROJ-1234-fix-settler']) // once
  check = 'held next 0a0a0a0a\n'
  expect((await call('myproj-coordinator')).deny).toContain('"myproj-coordinator-next" once no other live session holds it')
  check = 'free next\n'
  expect((await call('myproj-coordinator')).result).toBe('This session becomes "myproj-coordinator" when this turn ends.')
  // Desktop: /rename leaves the sidebar title, so the result names the app's own retitle
  entry = 'claude-desktop'
  expect((await call('myproj-coordinator')).result).toContain('set_session_title (ToolSearch it) with session_id "self" and title "myproj-coordinator"')
  expect((await call('myproj-coordinator-prev-2')).result).toContain('and title "myproj-coordinator-prev-2"')
  expect((await call('PROJ-1234-fix-settler')).result).toBe('This session becomes "PROJ-1234-fix-settler" when this turn ends.') // no sidebar row
  // the app's tool there: name_session sets the title itself; an error names the call; a refusal says so, asking no retry
  titled.length = 0
  title = { result: 'ok' }
  expect((await call('myproj-coordinator')).result).toBe('This session becomes "myproj-coordinator" when this turn ends.')
  expect(titled).toEqual([['self', 'myproj-coordinator']])
  title = { result: 'no such session', isError: true }
  expect((await call('myproj-coordinator')).result).toContain('also call mcp__ccd_session_mgmt__set_session_title (ToolSearch it)')
  title = { deny: 'the user said no' }
  expect((await call('myproj-coordinator')).result).toBe('This session becomes "myproj-coordinator" when this turn ends. Its Claude Code Desktop sidebar title stays as it is: setting it to "myproj-coordinator" was refused (the user said no).')
  expect((await call('PROJ-1234-fix-settler')).result).toBe('This session becomes "PROJ-1234-fix-settler" when this turn ends.')
  expect(titled.length).toBe(3) // a task's name calls nothing
})

test('a queued approval becomes buttons; a click submits the answer once and clears it', async ($, on) => {
  const clock = mock.clock(on)
  const submitted: string[] = []
  on('prompt.submit', async (_, e) => {
    submitted.push(e.text)
    return { text: e.text }
  })
  on('process.run', async (_, e) => ({ value: {
    exitCode: 0, stdout: e.argv.includes('show') ? 'PENDING TEXT' : 'STATUS TEXT', stderr: '',
    isStdoutTruncated: false, isStderrTruncated: false },
  }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))

  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const bad = await $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'ABC-1', question: 'q', options: ['only one'] })
  expect(bad.deny).toBeDefined()
  await $.tool.call({
    tool: 'mcp__session-orchestration__ask_approval', key: 'ABC-1', question: 'Merge ABC-1\n(PR #5)?',
    options: ['Yes, merge ABC-1', "No, don't merge ABC-1"],
  })

  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  expect(await ui.find({ type: 'Button', text: 'Yes, merge ABC-1' })).toBeDefined()
  await ui.press({ key: 'ask-1-0' })
  await clock.advance(0)
  // The last ask answered: nothing left to batch with, so it goes at once, not in HOLD_MS.
  expect(submitted).toEqual(['Approval pane answer for ABC-1: Yes, merge ABC-1. Asked: Merge ABC-1 (PR #5)?'])
  expect(await ui.find({ type: 'Text', text: /answer batched/ })).toBeUndefined()
  await ui.unmount()

  const again = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  expect(await again.find({ type: 'Button', text: 'Yes, merge ABC-1' })).toBeUndefined()
  expect(await again.find({ type: 'Text', text: 'STATUS TEXT' })).toBeDefined()
  expect(await again.find({ type: 'Text', text: 'PENDING TEXT' })).toBeDefined()
})

test('clicks within the hold go out as one prompt, one answer line each; Send now sends them at once', async ($, on) => {
  const clock = mock.clock(on)
  const submitted: string[] = []
  on('prompt.submit', async (_, e) => {
    submitted.push(e.text)
    return { text: e.text }
  })
  on('process.run', async () => ({ value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  for (const k of ['A-1', 'B-2', 'C-3']) await $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: k, question: `Merge ${k}?`, options: ['Yes', 'No'] })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'askgrp-A-1' })
  await ui.press({ key: 'ask-1-0' })
  await clock.advance(HOLD_MS - 1000)
  await ui.press({ key: 'askgrp-B-2' })
  await ui.press({ key: 'ask-2-1' })
  await clock.advance(HOLD_MS - 1000) // the second click started the wait over
  expect(submitted).toEqual([])
  await clock.advance(1000)
  expect(submitted).toEqual(['Approval pane answer for A-1: Yes. Asked: Merge A-1?\nApproval pane answer for B-2: No. Asked: Merge B-2?'])
  // More asks waiting, so a click is held until Send now.
  for (const k of ['D-4', 'E-5']) await $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: k, question: `Merge ${k}?`, options: ['Yes', 'No'] })
  await ui.press({ key: 'askgrp-C-3' })
  await ui.press({ key: 'ask-3-0' })
  expect((await ui.find({ type: 'Text', text: /answer batched/ }))?.text).toBe(`1 answer batched, sent together ${HOLD_MS / 1000} s after the last answer `)
  await ui.press({ key: 'held-send' })
  expect(submitted.slice(1)).toEqual(['Approval pane answer for C-3: Yes. Asked: Merge C-3?'])
  // Withdrawn while held: the answer is taken back, never sent.
  await ui.press({ key: 'askgrp-D-4' })
  await ui.press({ key: 'ask-4-0' })
  expect((await ui.find({ type: 'Text', text: /answer batched/ }))).toBeDefined()
  expect((await $.tool.call({ tool: 'mcp__session-orchestration__cancel_approval', key: 'D-4' })).result)
    .toBe("No queued ask matched D-4. (id 4) was answered but still held: its answer won't be sent.")
  await clock.advance(HOLD_MS)
  expect(submitted).toHaveLength(2)
  await ui.unmount()
})

test('a pane in a session not holding the coordinator name sends no answer: the ask stays', async ($, on) => {
  const clock = mock.clock(on)
  const submitted: string[] = []
  on('prompt.submit', async (_, e) => {
    submitted.push(e.text)
    return { text: e.text }
  })
  on('session.id', async () => ({ value: 'sess-t' }))
  let held = 'held other 0c0c0c0c-0000\n' // /coordinator run in a task session, its coordinator live elsewhere
  on('process.run', async (_, e) => ({ value: {
    exitCode: 0, stdout: e.argv.includes('root') ? '/work/myproj' : e.argv.includes('name-check') ? held : '', stderr: '',
    isStdoutTruncated: false, isStderrTruncated: false },
  }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const toasts: string[] = []
  on('ui.toast', async (_, e) => {
    toasts.push(e.text)
    return { value: undefined }
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'ABC-1', question: 'Merge ABC-1?', options: ['Yes, merge ABC-1', 'No'] })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'ask-1-0' })
  expect(submitted).toEqual([])
  expect(toasts).toContain('The answer wasn\'t sent (another session (0c0c0c0c) holds "myproj-coordinator": answer in its pane); the ask is back in the pane.')
  held = '' // a failed check sends nothing either
  await ui.press({ key: 'ask-1-0' })
  expect(submitted).toEqual([])
  held = 'free other\n' // no live session holds it
  await ui.press({ key: 'ask-1-0' })
  await clock.advance(HOLD_MS)
  expect(submitted).toEqual(['Approval pane answer for ABC-1: Yes, merge ABC-1. Asked: Merge ABC-1?'])
  await ui.unmount()
})

test('a click returns before the coordinator-name check ends; the answer is held at once and goes only once it passes', async ($, on) => {
  const clock = mock.clock(on)
  const submitted: string[] = []
  on('prompt.submit', async (_, e) => {
    submitted.push(e.text)
    return { text: e.text }
  })
  on('session.id', async () => ({ value: 'sess-c' }))
  let release = (_: string) => undefined as void
  let check = Promise.resolve('')
  const hold = () => { check = new Promise<string>(r => { release = r }) } // the name check waits until the test lets it answer
  hold()
  on('process.run', async (_, e) => ({ value: {
    exitCode: 0, stdout: e.argv.includes('root') ? '/work/myproj' : e.argv.includes('name-check') ? await check : '', stderr: '',
    isStdoutTruncated: false, isStderrTruncated: false },
  }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const toasts: string[] = []
  on('ui.toast', async (_, e) => {
    toasts.push(e.text)
    return { value: undefined }
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'ABC-1', question: 'Merge ABC-1?', options: ['Yes, merge ABC-1', 'No'] })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'ask-1-0' }) // returns with the check still running
  expect(submitted).toEqual([])
  // Send now during the check sends the answer once the check passes, not 30 s later
  const send = ui.press({ key: 'held-send' })
  release('free next\n') // this session holds the name
  await send
  await clock.settle()
  expect([toasts, submitted]).toEqual([[], ['Approval pane answer for ABC-1: Yes, merge ABC-1. Asked: Merge ABC-1?']])
  // The passing check is kept for NAME_OK_MS: the next last ask's answer goes at once, with no check run (issue 496)
  hold() // a new check would wait
  await $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'ABC-2', question: 'Merge ABC-2?', options: ['Yes, merge ABC-2', 'No'] })
  await ui.press({ key: 'ask-2-0' })
  await clock.settle()
  expect(submitted).toEqual(['Approval pane answer for ABC-1: Yes, merge ABC-1. Asked: Merge ABC-1?', 'Approval pane answer for ABC-2: Yes, merge ABC-2. Asked: Merge ABC-2?'])
  // Once it is older, a click checks again; cancel_approval during the check withdraws the held answer: nothing goes once the check passes
  await clock.advance(NAME_OK_MS)
  await $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'ABC-3', question: 'Merge ABC-3?', options: ['Yes, merge ABC-3', 'No'] })
  await ui.press({ key: 'ask-3-0' })
  await $.tool.call({ tool: 'mcp__session-orchestration__cancel_approval', key: 'ABC-3' })
  release('free other\n') // free, but this session isn't the name's holder (an old coordinator after its rename)
  await clock.advance(HOLD_MS)
  expect(submitted).toHaveLength(2)
  // ... so it isn't kept: the next click checks again and waits for it
  hold()
  await $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'ABC-4', question: 'Merge ABC-4?', options: ['Yes, merge ABC-4', 'No'] })
  await ui.press({ key: 'ask-4-0' })
  await clock.settle()
  expect(submitted).toHaveLength(2)
  release('held other 0c0c0c0c\n')
  await clock.settle()
  expect(submitted).toHaveLength(2)
  await ui.unmount()
})

test('the asks sweep keeps a passing coordinator-name check; a rename or any other answer drops it', async ($, on) => {
  const clock = mock.clock(on)
  const submitted: string[] = []
  on('prompt.submit', async (_, e) => {
    submitted.push(e.text)
    return { text: e.text }
  })
  on('session.id', async () => ({ value: 'sess-c' }))
  const renamed: string[] = []
  on('command.run', { command: 'rename' }, async (_, e) => {
    renamed.push(e.args)
    return { text: 'renamed' }
  })
  on('turn.complete', async () => ({ text: '' }))
  let answer = 'free other\n' // a fresh session: open_pane names it at turn end
  let checks = 0
  on('process.run', async (_, e) => ({ value: {
    exitCode: 0, stdout: e.argv.includes('root') ? '/work/myproj' : e.argv.includes('--check') ? 'configured: /work/myproj (myproj-coordinator)\n'
      : e.argv.includes('name-check') ? (checks++, answer) : '', stderr: '',
    isStdoutTruncated: false, isStderrTruncated: false },
  }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const toasts: string[] = []
  on('ui.toast', async (_, e) => {
    toasts.push(e.text)
    return { value: undefined }
  })
  const end = { answer: '', durationMs: 1, isAborted: false, reason: 'answer' } as const
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  await $.turn.complete({ ...end, turnId: 't1' })
  expect(renamed).toEqual(['myproj-coordinator'])
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  answer = 'free next\n' // this session holds the name now
  let n = 0
  const ask = async () => {
    n++
    await $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: `ABC-${n}`, question: `Merge ABC-${n}?`, options: [`Yes, merge ABC-${n}`, 'No'] })
    await clock.settle()
  }
  const click = async () => {
    const before = checks
    await ui.press({ key: `ask-${n}-0` })
    await clock.settle() // the clock doesn't move: the answer is sent at its hold's end, or the test's last advance
    return checks - before // name checks the click ran
  }
  // Within RENAME_SETTLE_MS of the rename the listing may still be stale: a passing check isn't kept
  await ask()
  expect(await click()).toBe(1)
  await ask()
  expect(await click()).toBe(1)
  // After it, the ask's warm-up keeps it: the click runs no check
  await clock.advance(RENAME_SETTLE_MS)
  await ask()
  expect(await click()).toBe(0)
  // The minute's sweep keeps it warm while an ask waits, past NAME_OK_MS
  await ask()
  await clock.advance(60_000)
  await clock.advance(60_000)
  expect(await click()).toBe(0)
  // This session's rename drops it at turn end
  await ask()
  await $.tool.call({ tool: 'mcp__session-orchestration__name_session', name: 'myproj-coordinator-prev-1' })
  await $.turn.complete({ ...end, turnId: 't2' })
  expect(renamed).toEqual(['myproj-coordinator', 'myproj-coordinator-prev-1'])
  expect(await click()).toBe(1)
  // ... and the listing may still show this session as the holder: a `free next` refuses until the rename settles
  expect(toasts.at(-1)).toBe('The answer wasn\'t sent (this session was just renamed to "myproj-coordinator-prev-1", which the session listing may not show yet: try again in 30 s); the ask is back in the pane.')
  await $.tool.call({ tool: 'mcp__session-orchestration__cancel_approval', key: `ABC-${n}` })
  // Kept again, an answer other than `free next` (a plain /rename, which skips name_session) drops it
  await clock.advance(RENAME_SETTLE_MS)
  await ask()
  expect(await click()).toBe(0)
  await ask()
  answer = 'free other\n'
  await clock.advance(60_000) // the sweep's check
  answer = 'free next\n'
  expect(await click()).toBe(1)
  await clock.advance(HOLD_MS)
  expect(submitted).toHaveLength(6) // every answer but the refused one went
  await ui.unmount()
})

// claimAndSubmit on a hand-made `$` (a test body's own has no clock and no state the plugin's helpers can use). The
// answer is held (holdAnswer): its `clock.after` timer never fires here, and each test sends the held answers itself
// (sendHeld), as the hold's end or the pane's Send now would. With no project root, the coordinator-name check passes.
test('claimAndSubmit resolves before delivery; sent settles when the turn starts', async () => {
  // An in-memory state store and a submit that stays pending until the test lets it go.
  const store = new Map<string, { value: unknown; version: number }>()
  const ask = { id: '1', key: 'ABC-9', question: 'Merge ABC-9?', options: ['Yes', 'No'], at: 0 }
  store.set('session-orchestration/asks', { value: [ask], version: 1 })
  let release: (r: { text: string }) => void = () => undefined
  let started: () => void = () => undefined
  const submitting = new Promise<void>(r => { started = r })
  const submits: string[] = []
  const $ = {
    state: {
      get: async (ref: { plugin: string; key: string }) => store.get(`${ref.plugin}/${ref.key}`) ?? { value: undefined, version: 0 },
      set: async (ref: { plugin: string; key: string }, value: unknown) => {
        const k = `${ref.plugin}/${ref.key}`
        const version = (store.get(k)?.version ?? 0) + 1
        store.set(k, { value, version })
        return { isSet: true, version }
      },
    },
    clock: { now: async () => 1000, after: () => ({ cancel: () => undefined }) },
    env: { get: async () => undefined },
    fs: { read: async () => '', write: async () => undefined, exists: async () => false, list: async () => [] },
    process: { run: async () => ({ exitCode: 0, stdout: '', stderr: '' }) },
    plugin: { root: '/plugin' },
    ui: { status: () => undefined, toast: () => undefined },
    prompt: { submit: (e: { text: string }) => new Promise<{ text: string }>(done => {
      submits.push(e.text)
      release = done
      started()
    }) },
  } as unknown as Parameters<typeof claimAndSubmit>[0]
  const sending = () => (store.get('session-orchestration/asks')?.value as { sending?: number }[]).map(a => a.sending)
  const claim = await claimAndSubmit($, ask, 'Yes', 'Approval answer') // resolves with the answer held, before any submit
  expect(claim).not.toBeNull()
  expect(submits).toEqual([])
  expect(sending()).toEqual([1000]) // claimed, being sent
  expect(await claimAndSubmit($, ask, 'No', 'Approval answer')).toBeNull() // a second claim finds it taken
  const flushed = sendHeld($) // the hold ends
  await submitting // the submit started, and stays pending until the turn starts
  expect(submits).toEqual(['Approval pane answer for ABC-9: Yes. Asked: Merge ABC-9?'])
  expect(sending()).toEqual([1000])
  release({ text: submits[0]! })
  await flushed
  expect(await claim!.sent).toBeUndefined()
  expect(sending()).toEqual([]) // dropped on delivery
  expect(submits).toHaveLength(1)
})

test('claimAndSubmit writes a Yes\'s grant only for a pane click: a phone answer writes none', async () => {
  // The same hand-made `$`, recording file writes; the ask names a session and an action (a grant-bearing Yes).
  const ask = { id: '2', key: 'ABC-10', question: 'Merge ABC-10?', options: ['Yes', 'No'], at: 0, session: 'w1', action: 'gh pr merge 10' }
  const run = async (grant: boolean | undefined) => {
    const store = new Map<string, { value: unknown; version: number }>([['session-orchestration/asks', { value: [ask], version: 1 }]])
    const writes: string[] = []
    const $ = {
      state: {
        get: async (ref: { plugin: string; key: string }) => store.get(`${ref.plugin}/${ref.key}`) ?? { value: undefined, version: 0 },
        set: async (ref: { plugin: string; key: string }, value: unknown) => {
          const k = `${ref.plugin}/${ref.key}`
          const version = (store.get(k)?.version ?? 0) + 1
          store.set(k, { value, version })
          return { isSet: true, version }
        },
      },
      clock: { now: async () => 1000, after: () => ({ cancel: () => undefined }) },
      env: { get: async () => '/home/u' },
      fs: { read: async () => '', write: async (path: string) => { writes.push(path) }, exists: async () => false, list: async () => [] },
      process: { run: async () => ({ exitCode: 0, stdout: '', stderr: '' }) },
      plugin: { root: '/plugin' },
      session: { id: async () => 'coord-1' },
      ui: { status: () => undefined, toast: () => undefined },
      prompt: { submit: async (e: { text: string }) => ({ text: e.text }) },
    } as unknown as Parameters<typeof claimAndSubmit>[0]
    const c = await claimAndSubmit($, ask, 'Yes', 'x', grant === undefined ? undefined : { grant })
    void sendHeld($)
    expect(await c!.sent).toBeUndefined()
    return writes.filter(w => w.includes('/.cache/session-status/grants/'))
  }
  expect(await run(true)).toEqual([expect.stringMatching(/\/grants\/act-2-1\.json$/)]) // the pane click's
  expect(await run(undefined)).toEqual([]) // a phone answer's (no opts)
})

test('an ask re-queued with another action, session or anything else drawn, or an id given to a later ask, is not claimed by an answer for the old one', async () => {
  const old = { id: '2', key: 'ABC-10', question: 'Merge ABC-10?', options: ['Yes', 'No'], at: 0, session: 'w1', action: 'gh pr merge 10' }
  const run = async (queued: Record<string, unknown>) => {
    const store = new Map<string, { value: unknown; version: number }>([['session-orchestration/asks', { value: [{ ...old, ...queued }], version: 1 }]])
    let submitted = 0
    const $ = {
      state: {
        get: async (ref: { plugin: string; key: string }) => store.get(`${ref.plugin}/${ref.key}`) ?? { value: undefined, version: 0 },
        set: async (ref: { plugin: string; key: string }, value: unknown) => {
          const k = `${ref.plugin}/${ref.key}`
          const version = (store.get(k)?.version ?? 0) + 1
          store.set(k, { value, version })
          return { isSet: true, version }
        },
      },
      clock: { now: async () => 1000, after: () => ({ cancel: () => undefined }) },
      env: { get: async () => '/home/u' },
      fs: { read: async () => '', write: async () => undefined, exists: async () => false, list: async () => [] },
      process: { run: async () => ({ exitCode: 0, stdout: '', stderr: '' }) },
      plugin: { root: '/plugin' },
      session: { id: async () => 'coord-1' },
      ui: { status: () => undefined, toast: () => undefined },
      prompt: { submit: async (e: { text: string }) => { submitted++; return { text: e.text } } },
    } as unknown as Parameters<typeof claimAndSubmit>[0]
    const c = await claimAndSubmit($, old, 'Yes', 'Phone answer')
    const left = (store.get('session-orchestration/asks')!.value as { action?: string; sending?: number }[]).map(a => ({ ...a }))
    if (c) {
      void sendHeld($) // nothing stays held for the next run
      await c.sent
    }
    return { c, submitted, left }
  }
  const same = await run({})
  expect(same.c).not.toBeNull()
  // A re-queue keeps the id and the time but may change what the pane and the phone draw; a later ask given the id has
  // another time.
  const drawn = [{ details: 'Force-pushed.' }, { target: 'app#10 src/a.ts:4' }, { options: ['Yes', 'No', 'Later'] }, { options: ['No', 'Yes'] }, { at: 5 }]
  for (const changed of [{ action: 'gh pr merge 11' }, { session: 'w2' }, { action: undefined }, ...drawn]) {
    const r = await run(changed)
    expect(r.c).toBeNull()
    expect(r.submitted).toBe(0)
    expect(r.left).toHaveLength(1) // the new ask stays, unclaimed
    expect(r.left[0]!.sending).toBeUndefined()
  }
})

// A Yes leaves a grant under the key for another action (voidGrants): only the one for the ask's own action goes.
test('a phone answer (no opts) voids an existing grant for the key and its action, and no other key\'s or action\'s', async () => {
  const ask = { id: '2', key: 'ABC-10', question: 'Merge ABC-10?', options: ['Yes', 'No'], at: 0, session: 'w1', action: 'gh pr merge 10' }
  const store = new Map<string, { value: unknown; version: number }>([['session-orchestration/asks', { value: [ask], version: 1 }]])
  const dir = '/home/u/.cache/session-status/grants'
  const files: Record<string, string> = {
    'act-1-5.json': JSON.stringify({ kind: 'action', key: 'ABC-10', action: 'gh pr merge 10' }),
    'act-2-5.json': JSON.stringify({ kind: 'action', key: 'ABC-10', action: 'delete tasks/old/ (ABC-10)' }),
    'act-9-5.json': JSON.stringify({ kind: 'action', key: 'OTHER-1' }),
  }
  const runs: string[][] = []
  const $ = {
    state: {
      get: async (ref: { plugin: string; key: string }) => store.get(`${ref.plugin}/${ref.key}`) ?? { value: undefined, version: 0 },
      set: async (ref: { plugin: string; key: string }, value: unknown) => {
        const k = `${ref.plugin}/${ref.key}`
        const version = (store.get(k)?.version ?? 0) + 1
        store.set(k, { value, version })
        return { isSet: true, version }
      },
    },
    clock: { now: async () => 1000, after: () => ({ cancel: () => undefined }) },
    env: { get: async () => '/home/u' },
    fs: {
      read: async (p: string) => files[p.slice(dir.length + 1)] ?? '',
      write: async () => undefined,
      exists: async (p: string) => p === dir,
      list: async () => Object.keys(files).map(name => ({ name, kind: 'file' })),
    },
    process: { run: async (argv: string[]) => { runs.push(argv); return { exitCode: 0, stdout: '', stderr: '' } } },
    plugin: { root: '/plugin' },
    session: { id: async () => 'coord-1' },
    ui: { status: () => undefined, toast: () => undefined },
    prompt: { submit: async (e: { text: string }) => ({ text: e.text }) },
  } as unknown as Parameters<typeof claimAndSubmit>[0]
  const c = await claimAndSubmit($, ask, 'Yes', 'Phone answer')
  void sendHeld($)
  expect(await c!.sent).toBeUndefined()
  const rm = runs.filter(a => a.join(' ').includes('rm -f'))
  expect(rm).toHaveLength(1)
  expect(rm[0]!.at(-1)).toBe(`${dir}/act-1-5.json`)
  expect(rm[0]!.join(' ')).not.toContain('act-9-5')
  expect(rm[0]!.join(' ')).not.toContain('act-2-5')
})

test('Approve all merges answers each waiting merge ask with its own answer line, after a confirm', async ($, on) => {
  mock.clock(on)
  const submitted: string[] = []
  let drop = ''
  on('prompt.submit', async (_, e) => {
    if (drop) return { drop }
    submitted.push(e.text)
    return { text: e.text }
  })
  on('process.run', async () => ({ value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const toasts: string[] = []
  on('ui.toast', async (_, e) => {
    toasts.push(e.text)
    return { value: undefined }
  })
  let said = ''
  const confirms: string[] = []
  const ask = (key: string, question: string, options: string[], details?: string) =>
    $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key, question, options, ...(details ? { details } : {}) })
  on('tool.call', { tool: 'AskUserQuestion' }, async (_, e) => {
    confirms.push(e.questions[0]?.question ?? '')
    // Withdrawn while the user reads the confirm: not sent.
    if (said) await $.tool.call({ tool: 'mcp__session-orchestration__cancel_approval', key: 'PROJ-7' })
    return said ? { result: { questions: e.questions, answers: Object.fromEntries(e.questions.map(q => [q.question, said])) } } : { deny: 'dismissed' }
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  await ask('PROJ-1', 'merge acme/app#1', ['Yes, merge acme/app#1 (PROJ-1)', 'No'])
  await ask('PROJ-2', 'merge acme/app#2 (PROJ-2)?', ['Yes', 'No, wait'])
  await ask('PROJ-3', 'Post the PROJ-3 comment?', ['Yes, post it', 'No']) // not a merge
  await ask('PROJ-4', 'merge acme/app#4', ['Yes, merge it', 'Yes, but rebase first']) // two yeses: its own click
  await ask('PROJ-5', 'merge acme/app#5 and deploy it', ['Yes', 'No']) // more than the merge
  await ask('PROJ-8', 'merge acme/app#8', ['Yes', 'No'], 'CI is red on lint') // details to read
  await ask('PROJ-6', 'merge acme/app#6', ['Yes', 'No'])
  await ask('PROJ-7', 'merge acme/app#7', ['Yes', 'No'])
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  expect((await ui.find({ type: 'Button', key: 'asks-merge-all' }))?.text).toBe('Approve all 4 merges…')
  await ui.press({ key: 'asks-merge-all' }) // dismissed: nothing sent
  expect(submitted).toEqual([])
  said = 'Yes, approve all 4 merges'
  await ui.press({ key: 'asks-merge-all' })
  expect(confirms[1]).toBe('Approve PROJ-1 (merge acme/app#1), PROJ-2 (merge acme/app#2 (PROJ-2)?), PROJ-6 (merge acme/app#6), PROJ-7 (merge acme/app#7)?')
  // One prompt, one answer line each.
  expect(submitted).toEqual([[
    'Approval pane answer for PROJ-1: Yes, merge acme/app#1 (PROJ-1). Asked: merge acme/app#1',
    'Approval pane answer for PROJ-2: Yes. Asked: merge acme/app#2 (PROJ-2)?',
    'Approval pane answer for PROJ-6: Yes. Asked: merge acme/app#6',
  ].join('\n')])
  expect(toasts).toEqual(['Sent 3 of 4 merge answers. 1 changed meanwhile (answered, withdrawn, OLD or stale): answer it on its own.'])
  await ui.unmount()
  // A dropped prompt puts every answer in it back.
  await ask('PROJ-9', 'merge acme/app#9', ['Yes', 'No'])
  await ask('PROJ-10', 'merge acme/app#10', ['Yes', 'No'])
  drop = 'busy'
  said = 'Yes, approve all 2 merges'
  const again = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await again.press({ key: 'asks-merge-all' })
  expect(toasts[1]).toBe('Sent 0 of 2 merge answers. Not sent, back in the pane: PROJ-9 (busy), PROJ-10 (busy).')
  expect((await again.find({ type: 'Button', key: 'asks-merge-all' }))?.text).toBe('Approve all 2 merges…')
  expect((await again.find({ type: 'Text', text: /APPROVE/ }))?.text).toMatch(/^ ⚑ APPROVE 6 /)
})

test('Approve all merges counts and answers a nested project\'s merge asks with this project\'s, each as its own click would', async ($, on) => {
  const clock = mock.clock(on)
  mock.env(on, { HOME: '/h' })
  on('session.id', async () => ({ value: '0e2b6c1a-1111-4222-8333-444455556666' }))
  on('session.cwd', async () => ({ value: '/w/proj' }))
  const nestedFile = `/h/.cache/session-status/asks/${await hex16('/w/hivemind')}.json`
  const files = new Map<string, string>([[nestedFile, JSON.stringify([
    { id: '3', key: 'fix-x', question: 'merge acme/hm#7', options: ['Yes', 'No'], at: 0, session: 'hivemind-fix-x', action: 'gh pr merge 7' },
    { id: '4', key: 'post-y', question: 'Post the y comment?', options: ['Yes', 'No'], at: 0, session: 'hivemind-y', action: 'gh pr comment 8' }, // not a merge
  ])]])
  on('fs.read', async (_, e) => {
    const t = files.get(e.path)
    if (t === undefined) throw new Error('ENOENT')
    return { value: t }
  })
  on('fs.write', async (_, e) => {
    files.set(e.path, e.text)
    return { value: undefined }
  })
  on('process.run', async (_, e) => ({ value: {
    exitCode: 0, stdout: e.argv.includes('nested') ? '/w/hivemind\thivemind-coordinator' : e.argv.includes('root') ? '/w/proj' : e.argv.includes('name-check') ? 'free other' : '', stderr: '',
    isStdoutTruncated: false, isStderrTruncated: false },
  }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const submitted: string[] = []
  on('prompt.submit', async (_, e) => {
    submitted.push(e.text)
    return { text: e.text }
  })
  const confirms: string[] = []
  on('tool.call', { tool: 'AskUserQuestion' }, async (_, e) => {
    confirms.push(e.questions[0]?.question ?? '')
    return { result: { questions: e.questions, answers: Object.fromEntries(e.questions.map(q => [q.question, 'Yes, approve all 2 merges'])) } }
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  await clock.advance(0)
  await $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'PROJ-1', question: 'merge acme/app#1', options: ['Yes', 'No'] })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  expect((await ui.find({ type: 'Button', key: 'asks-merge-all' }))?.text).toBe('Approve all 2 merges…')
  await ui.press({ key: 'asks-merge-all' })
  expect(confirms).toEqual(['Approve PROJ-1 (merge acme/app#1), hivemind-fix-x (merge acme/hm#7)?'])
  // One prompt: the nested answer under its full key with the line saying it went to its own pane, then this project's.
  expect(submitted).toHaveLength(1)
  const lines = submitted[0]?.split('\n') ?? []
  expect(lines[0]).toBe('Approval pane answer for hivemind-fix-x: Yes. Asked: merge acme/hm#7 Action: gh pr merge 7')
  expect(lines[1]).toBe('Coordinator pane: that answer went to hivemind-coordinator (ask #3 of /w/hivemind) as its own pane\'s answer; nothing for you to do.')
  expect(lines[2]).toBe('Approval pane answer for PROJ-1: Yes. Asked: merge acme/app#1')
  expect(lines).toHaveLength(3)
  // Kept in its own store with the answer, for its pane to take as a click there would leave it; no grant here.
  expect((JSON.parse(files.get(nestedFile) ?? '[]') as { id: string; answered?: { option: string; name: string } }[]).map(a => [a.id, a.answered?.option, a.answered?.name]))
    .toEqual([['3', 'Yes', 'proj-coordinator'], ['4', undefined, undefined]])
  expect([...files.keys()].filter(p => /\/act-n[0-9a-f]+-3-/.test(p))).toEqual([])
  expect(await ui.find({ type: 'Button', key: 'asks-merge-all' })).toBeUndefined()
  await ui.unmount()
})

test('Approve all merges does what each click would: answer times, full-key voids, a name recheck after a long confirm', async ($, on) => {
  const clock = mock.clock(on)
  mock.env(on, { HOME: '/h' })
  on('session.id', async () => ({ value: '0e2b6c1a-1111-4222-8333-444455556666' }))
  on('session.cwd', async () => ({ value: '/w/proj' }))
  const nestedFile = `/h/.cache/session-status/asks/${await hex16('/w/hivemind')}.json`
  const gdir = '/h/.cache/session-status/grants'
  const files = new Map<string, string>([
    [nestedFile, JSON.stringify([{ id: '3', key: 'fix-x', question: 'merge acme/hm#7', options: ['Yes', 'No'], at: 0, session: 'hivemind-fix-x', action: 'gh pr merge 7' }])],
    // An ancestor pane's earlier grant for this project's ask, under its full key.
    [`${gdir}/act-n1-5.json`, JSON.stringify({ kind: 'action', key: 'proj-fix-z', action: 'gh pr merge 1' })],
  ])
  on('fs.read', async (_, e) => {
    const t = files.get(e.path)
    if (t === undefined) throw new Error('ENOENT')
    return { value: t }
  })
  on('fs.write', async (_, e) => {
    files.set(e.path, e.text)
    return { value: undefined }
  })
  on('fs.exists', async (_, e) => ({ value: e.path === gdir }))
  on('fs.list', async (_, e) => ({ value: e.path !== gdir ? [] : [...files.keys()].filter(p => p.startsWith(`${gdir}/`)).map(p => ({ name: p.slice(gdir.length + 1), kind: 'file' as const, size: 1, mtimeMs: 0, isLink: false })) }))
  const kv = new Map<string, unknown>()
  on('store.get', async (_, e) => ({ value: kv.get(e.key) }))
  on('store.set', async (_, e) => { kv.set(e.key, e.value); return { value: undefined } })
  let held = 'free other'
  const removed: string[] = []
  on('process.run', async (_, e) => {
    if (e.argv.join(' ').includes('rm -f')) removed.push(...e.argv.slice(3))
    const out = e.argv.includes('nested') ? '/w/hivemind\thivemind-coordinator'
      : e.argv.includes('--check') ? 'configured: /w/proj (proj-coordinator)\nactive: tracker=none host=github delegate=off features=phone_inbox\n'
      : e.argv.includes('root') ? '/w/proj' : e.argv.includes('name-check') ? held : ''
    return { value: { exitCode: 0, stdout: out, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const toasts: string[] = []
  on('ui.toast', async (_, e) => {
    toasts.push(e.text)
    return { value: undefined }
  })
  const submitted: string[] = []
  on('prompt.submit', async (_, e) => {
    submitted.push(e.text)
    return { text: e.text }
  })
  let wait = 0
  on('tool.call', { tool: 'AskUserQuestion' }, async (_, e) => {
    // The user leaves the confirm open; another session takes the coordinator's name meanwhile.
    if (wait) { await clock.advance(wait); held = 'held other abcdef1234' }
    return { result: { questions: e.questions, answers: Object.fromEntries(e.questions.map(q => [q.question, 'Yes, approve all 2 merges'])) } }
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  await clock.advance(0)
  await $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'fix-z', question: 'merge acme/app#1', options: ['Yes', 'No'] })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  wait = NAME_OK_MS + 1
  await ui.press({ key: 'asks-merge-all' })
  // The press's check passed; the one after the confirm, which outlived NAME_OK_MS, refuses.
  expect(submitted).toEqual([])
  expect(toasts.at(-1)).toMatch(/^The answers weren't sent \(another session \(abcdef12\) holds "proj-coordinator"/)
  wait = 0
  held = 'free other'
  await ui.press({ key: 'asks-merge-all' })
  expect(submitted).toHaveLength(1)
  // Each answer's time, under its own project's id and its short key, for that project's phone sweep.
  const at = kv.get('answers.lastAt') as Record<string, number>
  expect(Object.keys(at).sort()).toEqual([`${await hex16('/w/hivemind')}:fix-x`, `${await hex16('/w/proj')}:fix-z`].sort())
  // This project's ask voids the grant its full key carries.
  expect(removed).toContain(`${gdir}/act-n1-5.json`)
  await ui.unmount()
})

test('an ask answered in the user\'s own words submits them as the answer', async ($, on) => {
  const clock = mock.clock(on)
  const submitted: string[] = []
  on('prompt.submit', async (_, e) => {
    submitted.push(e.text)
    return { text: e.text }
  })
  on('process.run', async () => ({ value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  let said = 'No, delete the old comment instead'
  on('tool.call', { tool: 'AskUserQuestion' }, async (_, e) => (said === 'chat'
    ? { deny: 'The user wants to clarify these questions.\n    This means they may have additional information' }
    : said
    ? { result: { questions: e.questions, answers: Object.fromEntries(e.questions.map(q => [q.question, said])) } }
    : { deny: 'dismissed' }))
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  await $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'ABC-2', question: 'Post the ABC-2 comment?', options: ['Yes, post it', 'No'] })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'ask-1-words' })
  await clock.advance(HOLD_MS)
  expect(submitted).toEqual(['Approval pane answer for ABC-2: No, delete the old comment instead. Asked: Post the ABC-2 comment?'])
  await ui.unmount()
  said = ''
  await $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'ABC-3', question: 'Merge ABC-3?', options: ['Yes', 'No'] })
  const again = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await again.press({ key: 'ask-2-words' })
  expect(submitted).toHaveLength(1) // dismissed or empty: nothing sent, the ask stays
  expect(await again.find({ type: 'Button', text: 'Yes' })).toBeDefined()
  said = 'chat'
  await again.press({ key: 'ask-2-words' })
  expect(submitted.slice(1)).toEqual(["Coordinator pane: the user wants to talk about the ask 2 for ABC-3 before answering. Asked: Merge ABC-3?. Ask them what they'd like to clarify; the ask stays in the pane."])
  expect(await again.find({ type: 'Button', text: 'Yes' })).toBeDefined()
})

test('a Yes click on an ask with action and session writes its grant before the answer; a No, typed words or a dropped answer leave none, and a later answer for the key voids it', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  mock.env(on, { HOME: '/h' })
  on('session.id', async () => ({ value: 'sess-c' }))
  const order: string[] = []
  const dir = '/h/.cache/session-status/grants'
  const grants = new Map<string, string>() // the grants folder: path to text
  let drop = ''
  on('prompt.submit', async (_, e) => {
    if (drop) return { drop }
    order.push(`submit ${e.text}`)
    return { text: e.text }
  })
  on('process.run', async (_, e) => {
    if (e.argv.includes('rm -f "$@"')) {
      const paths = e.argv.slice(e.argv.indexOf('_') + 1)
      paths.forEach(p => grants.delete(p))
      order.push(`rm ${paths.join(' ')}`)
    }
    return { value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('fs.write', async (_, e) => {
    if (e.path.includes('/grants/')) { grants.set(e.path, e.text); order.push(`grant ${e.path} ${e.text}`) }
    return { value: undefined }
  })
  on('fs.exists', async (_, e) => ({ value: e.path === dir }))
  on('fs.list', async (_, e) => ({ value: e.path !== dir ? [] : [...grants.keys()].map(p => ({ name: p.slice(dir.length + 1), kind: 'file' as const, size: 1, mtimeMs: 0, isLink: false })) }))
  on('fs.read', async (_, e) => {
    const t = grants.get(e.path)
    if (t === undefined) throw new Error('ENOENT')
    return { value: t }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  let said = ''
  on('tool.call', { tool: 'AskUserQuestion' }, async (_, e) => ({ result: { questions: e.questions, answers: Object.fromEntries(e.questions.map(q => [q.question, said])) } }))
  const ask = (key: string, extra = {}) => $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key, question: `Land ${key}?`, options: ['Yes, merge it', 'No'], action: `merge acme/app#2 (${key})`, ...extra })
  expect((await ask('PROJ-0', { session: 'a b' })).deny).toMatch(/session is the name/)
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  // one ask waiting at a time, as the single-ask test answers it
  const click = async (key: string, button: string, extra = {}) => {
    await ask(key, extra)
    const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
    await ui.press({ key: button })
    await clock.settle() // the last ask answered goes at once: the clock and so each grant's at stay put
    await ui.unmount()
  }
  await click('PROJ-1', 'ask-1-0', { session: 'PROJ-1-fix' })
  const quote = 'Approval pane answer for PROJ-1: Yes, merge it. Asked: Land PROJ-1? Action: merge acme/app#2 (PROJ-1)'
  expect(order).toEqual([
    `grant /h/.cache/session-status/grants/act-1-1000.json ${JSON.stringify({ kind: 'action', session: 'PROJ-1-fix', key: 'PROJ-1', action: 'merge acme/app#2 (PROJ-1)', quote, at: 1000, by: 'sess-c' })}`,
    `submit ${quote}`,
  ])
  order.length = 0
  await click('PROJ-2', 'ask-2-1', { session: 'PROJ-2-fix' }) // No
  said = 'yes, but only after CI' // typed words, though they start with yes
  await click('PROJ-3', 'ask-3-words', { session: 'PROJ-3-fix' })
  await click('PROJ-4', 'ask-4-0') // no session: no grant
  expect(order.filter(o => !o.startsWith('submit '))).toEqual([])
  expect(order).toHaveLength(3)
  // The newest answer stands: a No for the key after its Yes voids the Yes's grant (the other key's stays).
  await click('PROJ-6', 'ask-5-0', { session: 'PROJ-6-fix' })
  expect([...grants.keys()]).toEqual([`${dir}/act-1-1000.json`, `${dir}/act-5-1000.json`])
  await click('PROJ-6', 'ask-6-1', { session: 'PROJ-6-fix' })
  expect([...grants.keys()]).toEqual([`${dir}/act-1-1000.json`])
  order.length = 0
  drop = 'busy'
  await click('PROJ-5', 'ask-7-0', { session: '0a0a0a0a' })
  expect(order).toEqual([expect.stringMatching(/^grant \/h\/.cache\/session-status\/grants\/act-7-1000\.json /), 'rm /h/.cache/session-status/grants/act-7-1000.json'])
  // A start ask (session, no action): its Yes writes a land grant, which a later answer for the key leaves.
  drop = ''
  const start = { tool: 'mcp__session-orchestration__ask_approval' as const, key: 'PROJ-8', question: 'Start PROJ-8-fix?', options: ['Yes, start it', 'No'], session: 'PROJ-8-fix' }
  for (const button of ['ask-7-1', 'ask-8-0', 'ask-9-1']) { // the dropped ask's No first: one ask waits at a time
    if (button !== 'ask-7-1') await $.tool.call(start)
    const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
    await ui.press({ key: button })
    await clock.settle()
    await ui.unmount()
    if (button === 'ask-7-1') order.length = 0
  }
  const lq = 'Approval pane answer for PROJ-8: Yes, start it. Asked: Start PROJ-8-fix? Starts: PROJ-8-fix'
  expect(order[0]).toBe(`grant ${dir}/land-8-1000.json ${JSON.stringify({ kind: 'land', session: 'PROJ-8-fix', key: 'PROJ-8', quote: lq, at: 1000, by: 'sess-c' })}`)
  expect([...grants.keys()]).toEqual([`${dir}/act-1-1000.json`, `${dir}/land-8-1000.json`])
  // Two asks under one key with other actions (a merge, then a deletion) leave each other's grants on a Yes; a No
  // voids every grant under the key (a reworded re-ask of the same merge is "another action" too).
  const del = { session: 'PROJ-9-fix', action: 'delete tasks/old/ (PROJ-9)' }
  await click('PROJ-9', 'ask-10-0', { session: 'PROJ-9-fix' })
  await click('PROJ-9', 'ask-11-0', del)
  expect([...grants.keys()]).toEqual([`${dir}/act-1-1000.json`, `${dir}/land-8-1000.json`, `${dir}/act-10-1000.json`, `${dir}/act-11-1000.json`])
  await click('PROJ-9', 'ask-12-1', { session: 'PROJ-9-fix' })
  expect([...grants.keys()]).toEqual([`${dir}/act-1-1000.json`, `${dir}/land-8-1000.json`])
})

test('feature asks: the answer line\'s Feature tail, the until cut to the minute, the Withdraw line, a grant file read back', () => {
  const a = { id: '1', key: 'K', question: 'Q?', options: ['Yes', 'No'], at: 0, feature: { slices: ['K-c1', 'K-c2'], covers: ['start' as const, 'land' as const], days: 7 } }
  expect(featureUntil(1_000_000, 7)).toBe(605_760)
  expect(answerText(a, 'Yes', { root: '/w/p', at: 1_000_000 })).toBe('Approval pane answer for K: Yes. Asked: Q? Feature: start, land of K-c1, K-c2 in /w/p until 1970-01-08T00:16Z')
  expect(answerText(a, 'yes but only c1', { root: '/w/p', at: 0 })).toBe('Approval pane answer for K: yes but only c1. Asked: Q?') // typed words: no tail
  expect(answerText(a, 'Yes')).toBe('Approval pane answer for K: Yes. Asked: Q?') // no root: no tail
  expect(isFeature({ slices: ['a'], covers: ['release'], days: 14 })).toBe(true)
  for (const bad of [{ slices: [], covers: ['start'], days: 7 }, { slices: ['a b'], covers: ['start'], days: 7 }, { slices: ['a', 'a'], covers: ['start'], days: 7 },
    { slices: Array.from({ length: 13 }, (_, i) => `s${i}`), covers: ['start'], days: 7 }, { slices: ['a'], covers: ['deploy'], days: 7 },
    { slices: ['a'], covers: [], days: 7 }, { slices: ['a'], covers: ['start'], days: 15 }, { slices: ['a'], covers: ['start'], days: 1.5 }]) expect(isFeature(bad)).toBe(false)
  const quote = answerText(a, 'Yes', { root: '/w/p', at: 1_000_000 })
  expect(withdrawText({ key: 'K', quote, root: '/w/p' }).split('\n')[0]).toBe('Approval pane answer for K: Withdraw. Asked: Q? Feature: start, land of K-c1, K-c2 in /w/p until 1970-01-08T00:16Z')
  expect(withdrawText({ key: 'k1', quote, root: '/w/c' }, 'c-coordinator').split('\n')[0]).toMatch(/^Approval pane answer for c-k1: Withdraw\. Asked: Q\?/)
  expect(withdrawText({ key: 'K', quote, root: '/w/c' }, 'c-coordinator')).toMatch(/\nCoordinator pane: the user withdrew feature approval K of c-coordinator \(\/w\/c\): tell c-coordinator to turn auto-merge off/)
  const by = 'c0ffee00-1111-4222-8333-444455556666'
  const g = { kind: 'feature', key: 'K', root: '/w/p', slices: ['K-c1'], covers: ['land'], until: 9, quote, at: 1, by }
  expect(parseFeatureGrant('/f', JSON.stringify(g))).toEqual({ file: '/f', key: 'K', root: '/w/p', slices: ['K-c1'], covers: ['land'], until: 9, quote, at: 1, by, landed: [] })
  for (const bad of [{ ...g, kind: 'land' }, { ...g, by: 'x' }, { ...g, root: 'rel' }, { ...g, covers: ['x'] }, { ...g, until: '9' }]) expect(parseFeatureGrant('/f', JSON.stringify(bad))).toBeUndefined()
  // The shared sample tail (fixtures/app-feature-answer.txt): exact grammar, covers in order, UTC cut to whole minutes.
  const sample = 'Answer to your ask proj-shop (id 7), clicked in the app: Yes, approve proj-shop. Asked: Approve the proj-shop feature? Feature: start, land of proj-shop-c1, proj-shop-c2 in /home/u/proj until 2026-10-20T12:00Z'
  const u = featureUntil(Date.parse('2026-10-13T12:00:45Z'), 7)
  const tail = featureTail({ covers: ['start', 'land'], slices: ['proj-shop-c1', 'proj-shop-c2'] }, '/home/u/proj', u)
  expect(sample.endsWith(tail)).toBe(true)
  expect(parseFeatureTail(sample)).toEqual({ raw: tail, covers: ['start', 'land'], slices: ['proj-shop-c1', 'proj-shop-c2'], root: '/home/u/proj', until: u })
  // An earlier ` Feature: ...` quoted in the question doesn't swallow the real trailing tail, and roots with spaces parse.
  expect(parseFeatureTail(`Asked: Replace Feature: start of old-c1 in /home/u/old?${tail}`)).toEqual({ raw: tail, covers: ['start', 'land'], slices: ['proj-shop-c1', 'proj-shop-c2'], root: '/home/u/proj', until: u })
  expect(parseFeatureTail('Q? Feature: land of a-1 in /home/u/my proj until 2026-10-20T12:00Z')?.root).toBe('/home/u/my proj')
  for (const bad of [
    'Q? Feature: land, start of a in /r until 2026-10-20T12:00Z',
    'Q? Feature: start, start of a in /r until 2026-10-20T12:00Z',
    'Q? Feature: start of a, a in /r until 2026-10-20T12:00Z',
    `Q? Feature: start of ${Array.from({ length: 13 }, (_, i) => `s${i}`).join(', ')} in /r until 2026-10-20T12:00Z`,
    'Q? Feature: start of a in rel/path until 2026-10-20T12:00Z',
    'Q? Feature: start of a in /r/\x1b[31m until 2026-10-20T12:00Z',
    'Q? Feature: start of a in /r/\u202ex until 2026-10-20T12:00Z',
    'Q? Feature: start of a in /r until 2026-10-20T12:00:00Z',
    'Q? Feature: start of a in /r until 2026-02-30T12:00Z',
  ]) expect(parseFeatureTail(bad)).toBeUndefined()
})

test('a feature ask: the card draws its scope from the fields; its Yes writes feat-*.json with the Feature tail, the pane line shows it with Withdraw; Withdraw stamps, deletes and submits; a No voids', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  mock.env(on, { HOME: '/h' })
  const by = 'c0ffee00-1111-4222-8333-444455556666'
  on('session.id', async () => ({ value: by }))
  const G = '/h/.cache/session-status/grants'
  const files = new Map<string, string>()
  const submits: string[] = []
  on('prompt.submit', async (_, e) => { submits.push(e.text); return { text: e.text } })
  const rowCalls: string[][] = []
  on('process.run', async (_, e) => {
    const out = (stdout: string) => ({ value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } })
    if (e.argv.includes('rm -f "$@"')) e.argv.slice(e.argv.indexOf('_') + 1).forEach(p => files.delete(p))
    if (e.argv.includes('mkdir -p "${1%/*}" && : > "$1"')) files.set(e.argv.at(-1) ?? '', '')
    // grants.sh's row lookup: the Yes row once it was submitted
    if (e.argv.some(x => x.endsWith('/hooks/grants.sh'))) {
      rowCalls.push(e.argv.map(String))
      return out(submits.includes(e.argv.at(-2) ?? '') ? 'row-1\n' : '')
    }
    return out(e.argv.includes('root') ? '/w/proj' : e.argv.includes('name-check') ? 'free other' : '')
  })
  on('fs.write', async (_, e) => { files.set(e.path, e.text); return { value: undefined } })
  on('fs.exists', async (_, e) => ({ value: files.has(e.path) || [...files.keys()].some(p => p.startsWith(`${e.path}/`)) }))
  on('fs.list', async (_, e) => ({ value: [...files.keys()].filter(p => p.startsWith(`${e.path}/`) && !p.slice(e.path.length + 1).includes('/')).map(p => ({ name: p.slice(e.path.length + 1), kind: 'file' as const, size: 1, mtimeMs: 0, isLink: false })) }))
  on('fs.read', async (_, e) => {
    const t = files.get(e.path)
    if (t === undefined) throw new Error('ENOENT')
    return { value: t }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const feature = { slices: ['proj-feat-c1', 'proj-feat-c2'], covers: ['release', 'start', 'land'] }
  const ask = (extra = {}) => $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'proj-feat', question: 'Approve the feat feature?', options: ['Yes, approve the feature', 'No'], feature, ...extra })
  expect((await ask({ action: 'merge acme/app#2' })).deny).toMatch(/a feature ask has no action, session or body_file/)
  expect((await ask({ session: 'proj-feat-c1' })).deny).toMatch(/a feature ask has no action/)
  expect((await ask({ feature: { ...feature, days: 15 } })).deny).toMatch(/feature is \{slices/)
  expect((await ask({ feature: { ...feature, covers: ['deploy'] } })).deny).toMatch(/feature is \{slices/)
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  expect((await ask()).result).toMatch(/^Queued proj-feat \(id 1\)/)
  let ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  expect((await ui.find({ type: 'Text', text: /^Covers: / }))?.text).toBe('Covers: start, land, release · Slices: proj-feat-c1, proj-feat-c2 · until 1970-01-08 (7 days from the Yes, or until every slice lands or you withdraw it)')
  await ui.press({ key: 'ask-1-0' })
  await clock.settle()
  await ui.unmount()
  const quote = 'Approval pane answer for proj-feat: Yes, approve the feature. Asked: Approve the feat feature? Feature: start, land, release of proj-feat-c1, proj-feat-c2 in /w/proj until 1970-01-08T00:16Z'
  expect(submits).toEqual([quote])
  const file = `${G}/feat-1-1000.json`
  expect(JSON.parse(files.get(file) ?? '{}')).toEqual({ kind: 'feature', key: 'proj-feat', root: '/w/proj', slices: feature.slices, covers: ['start', 'land', 'release'], until: 605_760, quote, at: 1000, by })
  // c1 landed (the hook's used stamp, keyed on the backing row): the line marks it; the days left count from now.
  files.set(`/h/.cache/session-status/approved/${await sha32(`${by}|proj-feat|proj-feat-c1|row-1`)}`, '')
  await clock.advance(60_000)
  await clock.settle()
  ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  expect((await ui.find({ type: 'Text', text: /✓ FEATURE/ }))?.text).toBe('✓ FEATURE proj-feat · start, land, release · c1 ✓ c2 · 6d left')
  // featureRow searches every account via lib.sh list_accounts --separate and grants.sh grant_transcript, not only CLAUDE_CONFIG_DIR.
  expect(rowCalls.length).toBeGreaterThan(0)
  expect(rowCalls[0]?.[2]).toContain('list_accounts --separate')
  expect(rowCalls[0]?.[2]).toContain('grant_transcript')
  expect(rowCalls[0]).toContain('/w/proj')
  expect(featureRowArgs('/p', { root: '/w/proj', by, key: 'proj-feat', quote, at: 1000 })[3]).toBe('/p/lib.sh')
  await ui.press({ key: 'feat-feat-1-1000.json-withdraw' })
  await clock.settle()
  expect(files.has(file)).toBe(false)
  expect(files.has(`${G}/revoked/${await sha32(`${by}|proj-feat|row-1`)}`)).toBe(true)
  expect(submits.at(-1)).toBe(`${quote.replace('Yes, approve the feature.', 'Withdraw.')}\nCoordinator pane: the user withdrew feature approval proj-feat: turn auto-merge off on its slices' open PRs (gh pr merge N -R OWNER/REPO --disable-auto) and tell their sessions to stop before landing.`)
  expect(await ui.find({ type: 'Text', text: /✓ FEATURE/ })).toBeUndefined()
  await ui.unmount()
  // A newer feature Yes replaces the grant; a No to a feature ask under the key voids it, its line with the tail too.
  for (const [id, button] of [['2', 'ask-2-0'], ['3', 'ask-3-0'], ['4', 'ask-4-1']] as const) {
    expect((await ask({ question: `Approve the feat feature (${id})?` })).result).toMatch(new RegExp(`^Queued proj-feat \\(id ${id}\\)`))
    ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
    await ui.press({ key: button })
    await clock.settle()
    await ui.unmount()
    const feats = [...files.keys()].filter(p => p.startsWith(`${G}/feat-`))
    expect(feats).toEqual(id === '4' ? [] : [expect.stringMatching(new RegExp(`/feat-${id}-\\d+\\.json$`))])
  }
  expect(submits.at(-1)).toMatch(/^Approval pane answer for proj-feat: No\. Asked: Approve the feat feature \(4\)\? Feature: start, land, release of proj-feat-c1, proj-feat-c2 in \/w\/proj until /)
})

const STATUS = `PROJ-4157  Code Review    app#76 OPEN no-human-approval  | wt dirty:0 unpushed:0 | sess:— | Race to settle
PROJ-4679  In Development app#236 OPEN CONFLICT  | wt dirty:2 unpushed:1 | sess:"pr review proj-4679" blocked | Decisive automap
PROJ-4842  Code Review    app#258 OPEN  | no-wt | sess:e9d81c83 closed 26h | Extend settler

Waiting on you:
  "pr review proj-4679" (CLAUDE_CONFIG_DIR=~/.claude-work claude attach 61c8fb76) — blocked: Bash \`touch x\`

Notices:
  * mail      Accountant: pay the levy`
const PENDING = `# Pending

Intro paragraph.

- 2026-10-05 PROJ-4679 (#236): waiting on
  a prod release.
- 2026-10-07 PROJ-4842 all done.

## Handoff log
2026-09-29 carried 2`

const URLS = 'ticket https://jira.example/browse/{key}\npr https://bb.example/repos/{repo}/pull-requests/{id}'
const AGENTS = '61c8fb76-aaaa\tpr review proj-4679\tblocked\tCLAUDE_CONFIG_DIR=~/.claude-work claude'
const ROW_4679 = 'PROJ-4679  In Development app#236 OPEN +Ann  | no-wt | sess:"pr review proj-4679" idle | Decisive automap'
const LEFTOVER = '\nLeftovers (task finished):\n  PROJ-4177 Done — session "old": claude stop 18a61163'

function sweep(on: On, status: string | (() => string) = STATUS, sections = '{}', lang = 'en', detail = '') {
  const runs: string[][] = []
  on('process.run', async (_, e) => {
    runs.push(e.argv.slice(2))
    const arg = e.argv.slice(2, 4).join(' ')
    const stdout = arg === 'notices dismiss' ? '' : arg === 'session stop' ? `stopped "probe" (${e.argv[4]})` : arg === 'pending show' ? PENDING : arg === 'pending detail' ? detail : arg === 'status urls' ? URLS : arg === 'status agents' ? AGENTS : e.argv[4] === 'pane.sections' ? sections : e.argv[4] === 'ui.language' ? lang : typeof status === 'string' ? status : status()
    return { value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  return runs
}

test('rows say what they wait on in plain words; a section title folds it', async ($, on) => {
  mock.clock(on)
  const runs = sweep(on, `${STATUS}\nPROJ-5131  Code Review    app#269 MERGED   | no-wt | sess:— | Tighten docs${LEFTOVER}`)
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })

  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' }) // joins the sweep the open started
  // PROJ-4679 is blocked, has a session waiting and a pending item: one thing on the user.
  expect(await ui.find({ type: 'Text', text: /^◆ +1 on you +4 tasks · 2 pending$/ })).toBeDefined()
  const row = async (key: string) => [
    (await ui.find({ type: 'Button', key: `${key}:lead` }))?.text, (await ui.find({ type: 'Button', key }))?.text,
  ]
  // the session row drew PROJ-4679's solid chip; its task row repeats it in words
  expect(await row('task-PROJ-4679')).toEqual([' NEEDS YOU    ', 'PROJ-4679 Decisive automap merge conflict, 1 unpushed commit (In Development)'])
  expect(await row('task-PROJ-4157')).toEqual([' '.repeat(15), 'PROJ-4157 Race to settle']) // the In review heading says it
  expect(await row('task-PROJ-5131')).toEqual([' MERGED       ', 'PROJ-5131 Tighten docs not yet Ready for Test (Code Review)'])
  expect(await row('task-PROJ-4842')).toEqual([' CODE REVIEW  ', 'PROJ-4842 Extend settler']) // nothing known: the status
  expect(await row('wait-61c8fb76')).toEqual(['● SESSION  ', 'PROJ-4679 Decisive automap pr review blocked: Bash `touch x`']) // the engine draws its hotkey, `1: `, before it
  expect(await row('Notices-mail      Accountant: pay the levy')).toEqual([' MAIL         ', 'Accountant: pay the levy'])
  expect((await row('pend-PROJ-4679 (#236): waiting on a prod release.'))[1]).toBe('PROJ-4679 waiting on a prod release.')
  expect(await ui.find({ type: 'Text', text: /carried/ })).toBeUndefined()
  // a plain entry (not stale, not on the user) archives too, in the user's words
  await ui.press({ key: 'pend-PROJ-4842 all done.' })
  await ui.press({ key: 'act-e' })
  expect(runs).toContainEqual(['pending', 'done', 'PROJ-4842 all done.', '--', 'archived from the pane'])
  await ui.press({ key: 'sec-Pending' })
  expect((await ui.find({ type: 'Button', key: 'sec-Pending' }))?.text).toMatch(/PENDING 2 ▸/)
  expect(await ui.find({ type: 'Button', key: 'pend-PROJ-4842 all done.' })).toBeUndefined()
  await ui.unmount()
})

test('a pressed handoff entry shows the context behind its line', async ($, on) => {
  mock.clock(on)
  const runs = sweep(on, STATUS, '{}', 'en', 'Option A or B. Take A.')
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  await ui.press({ key: 'pend-PROJ-4842 all done.' })
  expect(runs).toContainEqual(['pending', 'detail', 'PROJ-4842 all done.'])
  expect((await ui.find({ key: 'peek-pend-PROJ-4842 all done.' }))?.text).toMatch(/Option A or B\. Take A\./)
  await ui.press({ key: 'pend-PROJ-4842 all done.' }) // closed: read once, no box
  expect(runs.filter(a => a[1] === 'detail').length).toBe(1)
  expect(await ui.find({ key: 'peek-pend-PROJ-4842 all done.' })).toBeUndefined()
  await ui.unmount()
})

test('a pressed handoff entry with no context draws no box', async ($, on) => {
  mock.clock(on)
  sweep(on)
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  await ui.press({ key: 'pend-PROJ-4842 all done.' })
  expect(await ui.find({ key: 'act-e' })).toBeDefined()
  expect(await ui.find({ key: 'peek-pend-PROJ-4842 all done.' })).toBeUndefined()
  await ui.unmount()
})

test('pane.sections: a section open, one line or hidden; a title press writes it; the hidden line shows the rest', async ($, on) => {
  mock.clock(on)
  const runs = sweep(on, STATUS, '{"pending":"hidden","notices":"line","waiting-on-you":"hidden"}')
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  const notice = 'Notices-mail      Accountant: pay the levy'
  // line: the title alone
  expect((await ui.find({ type: 'Button', key: 'sec-Notices' }))?.text).toMatch(/NOTICES 1 ▸/)
  expect(await ui.find({ type: 'Button', key: notice })).toBeUndefined()
  // what needs the user is never hidden: one line
  expect((await ui.find({ type: 'Button', key: 'sec-Waiting on you' }))?.text).toMatch(/WAITING ON YOU 1 ▸/)
  // open (the default)
  expect((await ui.find({ type: 'Button', key: 'sec-In review' }))?.text).toMatch(/IN REVIEW \d+ ▾/)
  // hidden: named in the last line, which shows it
  expect(await ui.find({ type: 'Button', key: 'sec-Pending' })).toBeUndefined()
  expect((await ui.find({ type: 'Button', key: 'sec-hidden' }))?.text).toMatch(/hidden: pending 2/)
  await ui.press({ key: 'sec-hidden' })
  expect((await ui.find({ type: 'Button', key: 'sec-hidden' }))?.text).toMatch(/shown: pending 2 · hide/)
  expect(await ui.find({ type: 'Button', key: 'pend-PROJ-4842 all done.' })).toBeDefined()
  // the last line hides them again
  await ui.press({ key: 'sec-hidden' })
  expect(await ui.find({ type: 'Button', key: 'sec-Pending' })).toBeUndefined()
  expect((await ui.find({ type: 'Button', key: 'sec-hidden' }))?.text).toMatch(/hidden: pending 2/)
  // a title press opens it and writes it to the person's config
  await ui.press({ key: 'sec-Notices' })
  expect(await ui.find({ type: 'Button', key: notice })).toBeDefined()
  await ui.press({ key: 'sec-In review' })
  expect((await ui.find({ type: 'Button', key: 'sec-In review' }))?.text).toMatch(/IN REVIEW \d+ ▸/)
  expect(runs.filter(r => r[1] === 'pane-section')).toEqual([['config', 'pane-section', 'notices', 'open'], ['config', 'pane-section', 'in-review', 'line']])
  await ui.unmount()
})

test('section states: slugs, the plugin defaults and what a config run gives', () => {
  expect([RESOLVED, LEFTOVERS, OTHER, 'Waiting on you'].map(sectionSlug)).toEqual(['resolved', 'leftovers', 'other-sessions', 'waiting-on-you'])
  expect(sectionState({}, 'Idle')).toBe('open')
  expect(sectionState({}, RESOLVED)).toBe('line')
  expect(sectionState({ resolved: 'open', decisions: 'hidden', idle: 'hidden' }, RESOLVED)).toBe('open')
  expect(sectionState({ decisions: 'hidden' }, 'Decisions')).toBe('line')
  expect(sectionState({ idle: 'hidden' }, 'Idle')).toBe('hidden')
  expect(parseSections('{"idle":"line","x":"wide"}')).toEqual({ idle: 'line' })
  expect(parseSections('failed: timeout')).toBeUndefined()
  expect(parseSections('[]')).toBeUndefined()
})

test('Pending leaves out the on-you entries shown above; each title or row press logs one usage line', async ($, on) => {
  mock.clock(on)
  const used: string[] = []
  const pending = PENDING.replace('## Handoff', '- 2026-10-08 PROJ-9001: your call on the retry limit.\n\n## Handoff')
  on('process.run', async (_, e) => {
    if (e.argv[1] === '-c' && e.argv[2]?.includes('usage')) { // lib.sh usage NAME press (feedback.test.sh checks what it writes with telemetry=local)
      used.push(`${e.argv.at(-1)}`)
      return { value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
    }
    const arg = e.argv.slice(2, 4).join(' ')
    const stdout = arg === 'pending show' ? pending : arg === 'status urls' ? URLS : arg === 'status agents' ? AGENTS : STATUS
    return { value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  const on9001 = 'PROJ-9001: your call on the retry limit.'
  expect(await ui.find({ type: 'Button', key: `on-${on9001}` })).toBeDefined() // DECISIONS
  expect(await ui.find({ type: 'Button', key: `pend-${on9001}` })).toBeUndefined() // not again in PENDING
  expect(await ui.find({ type: 'Button', key: 'pend-PROJ-4842 all done.' })).toBeDefined()
  await ui.press({ key: 'pend-PROJ-4842 all done.' })
  await ui.press({ key: 'sec-Pending' })
  await ui.press({ key: 'sec-Pending' })
  await ui.unmount()
  expect(used).toEqual(['refresh', 'card-pending', 'fold-pending', 'unfold-pending'])
})

test('a selected task shows its details and actions: attach, links, ask; its row refreshes by itself', async ($, on) => {
  const clock = mock.clock(on)
  let status = STATUS
  sweep(on, () => status)
  const copied: string[] = []
  on('ui.copy', async (_, e) => {
    copied.push(e.text)
    return { value: { isCopied: true } }
  })
  const submitted: string[] = []
  const origins: unknown[] = []
  on('prompt.submit', async (_, e) => {
    submitted.push(e.text)
    origins.push(e.origin)
    return { text: e.text }
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })

  expect(await ui.find({ type: 'Button', key: 'act-k' })).toBeUndefined()
  await ui.press({ key: 'task-PROJ-4679' })
  expect(await ui.find({ type: 'Text', text: /In Development · app#236 OPEN CONFLICT/ })).toBeUndefined() // details off
  await ui.press({ key: 'details' })
  expect(await ui.find({ type: 'Text', text: /In Development · app#236 OPEN CONFLICT · wt 2 dirty 1 unpushed · pr review proj-4679 blocked/ })).toBeDefined()
  expect((await ui.find({ type: 'Link', text: 'PROJ-4679' }))?.props.href).toBe('https://jira.example/browse/PROJ-4679')
  expect((await ui.find({ type: 'Link', text: 'app#236' }))?.props.href).toBe('https://bb.example/repos/app/pull-requests/236')
  await ui.press({ key: 'act-a' })
  expect(copied).toEqual(['CLAUDE_CONFIG_DIR=~/.claude-work claude attach 61c8fb76'])
  await ui.press({ key: 'act-k' })
  expect(submitted).toEqual(['Coordinator pane: where does task PROJ-4679 (session blocked on you, merge conflict, 1 unpushed commit) stand, and what\'s next? Answer briefly.'])
  expect(submitted[0]?.startsWith('Approval pane answer for ')).toBe(false)
  expect(origins).toEqual([{ kind: 'plugin', name: 'session-orchestration' }]) // the plugin's prompt, not asUser

  // The 10-minute sweep brings the row's new state, with no press.
  status = STATUS.replace(/^PROJ-4679 .*$/m, ROW_4679).replace(/\nWaiting on you:\n.*\n/, '')
  await clock.advance(600_000)
  await clock.settle()
  expect((await ui.find({ type: 'Button', key: 'task-PROJ-4679' }))?.text).toBe('PROJ-4679 Decisive automap approved by Ann (In Development)')
  expect((await ui.find({ type: 'Button', key: 'task-PROJ-4157:lead' }))?.text).toBe(' '.repeat(15)) // other rows stay
  await ui.press({ key: 'task-PROJ-4679' }) // pressed again: deselected
  expect(await ui.find({ type: 'Button', key: 'act-k' })).toBeUndefined()
  await ui.unmount()
})

test('a waiting session\'s card offers Allow this call while blocked.sh waits; the press writes the grant for that call', async ($, on) => {
  const clock = mock.clock(on, { now: 1_000_000 })
  sweep(on)
  mock.env(on, { HOME: '/h' })
  const blocked = '/h/.cache/session-status/blocked'
  const hash = 'a1'.repeat(32)
  const rec = { tool: 'Bash', call: 'touch x', hash, until: 900 } // its wait ended at 900 s, before now
  const grant = `/h/.cache/session-status/grants/61c8fb76-aaaa.${hash}`
  on('fs.exists', async (_, e) => ({ value: e.path === blocked })) // the grant: gone, taken by the hook
  on('fs.list', async () => ({ value: [{ name: '61c8fb76-aaaa.json', kind: 'file' as const, size: 1, mtimeMs: 990_000, isLink: false }] }))
  on('fs.read', async (_, e) => {
    if (e.path !== `${blocked}/61c8fb76-aaaa.json`) throw new Error('ENOENT')
    return { value: JSON.stringify(rec) }
  })
  const wrote: { path: string; text: string }[] = []
  on('fs.write', async (_, e) => {
    wrote.push({ path: e.path, text: e.text })
    return { value: undefined }
  })
  const toasts: string[] = []
  on('ui.toast', async (_, e) => {
    toasts.push(e.text)
    return { value: undefined }
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  await ui.press({ key: 'wait-61c8fb76' })
  expect(await ui.find({ type: 'Button', key: 'act-a' })).toBeDefined()
  expect(await ui.find({ type: 'Button', key: 'act-h' })).toBeUndefined() // past its wait: the tab only
  rec.until = 2000
  await ui.press({ key: 'refresh' })
  expect((await ui.find({ type: 'Button', key: 'act-h' }))?.text).toMatch(/Allow this call/)
  expect(await ui.find({ type: 'Text', text: 'Allow this call runs exactly: Bash touch x' })).toBeDefined()
  const pressed = ui.press({ key: 'act-h' })
  for (let i = 0; i < 200 && !wrote.some(w => w.path === grant); i++) await clock.settle()
  expect(JSON.parse(wrote.find(w => w.path === grant)?.text ?? '{}')).toEqual({ kind: 'permission', session: '61c8fb76-aaaa', sha256: hash, at: 1000, tool: 'Bash', call: 'touch x' })
  await clock.advance(1000)
  await pressed
  expect(toasts).toEqual(['Allowed: Bash runs in "pr review proj-4679"'])
  expect(permOf('61c8fb76-aaaa', JSON.stringify({ ...rec, call: 'touch\u200bx' }))).toBeUndefined() // drawn as "touchx"
  await ui.unmount()
})

test('an answer file: its first line the question, the rest the answer', () => {
  expect(parseAnswer('a.md', '# Why X?\r\nBecause Y.\n\nEvidence: z\nDate: 2026-11-25\n', 5)).toEqual({ name: 'a.md', at: 5, question: 'Why X?', body: 'Because Y.\n\nEvidence: z\nDate: 2026-11-25' })
  expect(parseAnswer('b.md', 'Q: Is it on?\nYes.', 0).question).toBe('Is it on?')
  expect(parseAnswer('c.md', 'Plain question\nAnswer', 0)).toMatchObject({ question: 'Plain question', body: 'Answer' })
  expect(parseAnswer('d.md', '\n\n', 0)).toMatchObject({ question: 'd.md', body: '' })
  const t = explainText(parseAnswer('a.md', 'Why "X"?\nY', 0), '/h/answers/a.md')
  expect(t).toContain('Rewrite /h/answers/a.md in place')
  expect(t).toContain('"Why \\"X\\"?"')
})

test('the Answers section lists the folder\'s files; Mark as read archives one, Explain asks the coordinator', async ($, on) => {
  mock.clock(on)
  const runs: string[][] = []
  on('process.run', async (_, e) => {
    const args = e.argv.slice(2)
    runs.push(args)
    const stdout = args[1] !== 'answers' ? '' : args[2] === 'read' ? `archived ${args[3]}` : '/h/answers\n'
    return { value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  on('fs.exists', async (_, e) => ({ value: e.path === '/h/answers' }))
  on('fs.list', async () => ({ value: [
    { name: '2026-11-25-why.md', kind: 'file' as const, size: 1, mtimeMs: 0, isLink: false },
    { name: 'archive', kind: 'dir' as const, size: 0, mtimeMs: 0, isLink: false },
    { name: '.draft.md', kind: 'file' as const, size: 1, mtimeMs: 0, isLink: false },
    { name: 'gone.md', kind: 'file' as const, size: 1, mtimeMs: 0, isLink: false }, // its read fails: left out
  ] }))
  on('fs.read', async (_, e) => {
    if (e.path === '/h/answers/.draft.md') return { value: 'Draft?\nreadable, but a dotfile' }
    if (e.path !== '/h/answers/2026-11-25-why.md') throw new Error('ENOENT')
    return { value: 'Why is the build slow?\nThe cache is cold.\nEvidence: CI log\nDate: 2026-11-25' }
  })
  const submitted: string[] = []
  on('prompt.submit', async (_, e) => {
    submitted.push(e.text)
    return { text: e.text }
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  expect((await ui.find({ type: 'Button', key: 'answer-2026-11-25-why.md' }))?.text).toBe('Why is the build slow?')
  expect(await ui.find({ type: 'Button', key: 'answer-.draft.md' })).toBeUndefined()
  expect(await ui.find({ type: 'Button', key: 'answer-gone.md' })).toBeUndefined()
  await ui.press({ key: 'answer-2026-11-25-why.md' })
  expect((await ui.find({ type: 'Markdown', key: 'answermd-2026-11-25-why.md' }))?.props.text).toBe('The cache is cold.\nEvidence: CI log\nDate: 2026-11-25')
  await ui.press({ key: 'act-k' })
  expect(submitted).toEqual([explainText(parseAnswer('2026-11-25-why.md', 'Why is the build slow?', 0), '/h/answers/2026-11-25-why.md')])
  await ui.press({ key: 'act-e' })
  expect(runs).toContainEqual(['report', 'answers', 'read', '2026-11-25-why.md'])
  expect(await ui.find({ type: 'Button', key: 'answer-2026-11-25-why.md' })).toBeUndefined()
  await ui.unmount()
})

test('a notice can be dismissed; a leftover\'s command copied', async ($, on) => {
  mock.clock(on)
  const runs = sweep(on, `${STATUS}${LEFTOVER}`)
  const copied: string[] = []
  on('ui.copy', async (_, e) => {
    copied.push(e.text)
    return { value: { isCopied: true } }
  })
  const toasts: string[] = []
  on('ui.toast', async (_, e) => {
    toasts.push(e.text)
    return { value: undefined }
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  await ui.press({ key: 'Notices-mail      Accountant: pay the levy' })
  await ui.press({ key: 'act-x' })
  expect(runs).toContainEqual(['notices', 'dismiss', 'mail      Accountant: pay the levy']) // kept on disk, for every session
  expect(toasts).toEqual([]) // silent when it's kept
  expect(await ui.find({ type: 'Text', text: /pay the levy/ })).toBeUndefined()
  expect(await ui.find({ type: 'Button', key: 'sec-Notices' })).toBeUndefined()
  await ui.press({ key: 'Leftovers (task finished)-PROJ-4177 Done — session "old": claude stop 18a61163' })
  await ui.press({ key: 'act-c' })
  expect(copied).toEqual(['claude stop 18a61163'])
  await ui.unmount()
})

test('a full sweep gets 7 minutes; one that fails keeps the last good rows under its failure line', async ($, on) => {
  mock.clock(on)
  let fail = false
  const caps: (number | undefined)[] = []
  on('process.run', async (_, e) => {
    const arg = e.argv.slice(2, 4).join(' ')
    if (arg === 'status') {
      caps.push(e.init?.timeoutMs)
      if (fail) throw new Error('aborted: still running after 600000ms')
    }
    const stdout = arg === 'pending show' ? PENDING : arg === 'status urls' ? URLS : arg === 'status agents' ? AGENTS : STATUS
    return { value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  fail = true
  await ui.press({ key: 'refresh' })
  expect(caps.at(-1)).toBe(420_000)
  // the rows' age said plainly, and the first failure of a run retries in a minute; the next one waits for the tick
  expect(await ui.find({ type: 'Text', text: /failed: .*\(sweep at .*; the rows below are from \d\d:\d\d, (just now|\d+[mh] ago); trying again in a minute\)/ })).toBeDefined()
  await ui.press({ key: 'refresh' })
  expect(await ui.find({ type: 'Text', text: /the rows below are from \d\d:\d\d, (just now|\d+[mh] ago)\)/ })).toBeDefined()
  expect(await ui.find({ type: 'Button', key: 'task-PROJ-4679' })).toBeDefined()
  await ui.unmount()
})

test('a stale prompt is listed apart, not counted on you, with Stop', async ($, on) => {
  mock.clock(on)
  const stale = '\n\nStale prompts:\n  "probe" (claude attach 91d21a06) — blocked: Bash `curl x` · unanswered 7h; stop: claude stop 91d21a06'
  const runs = sweep(on, `${STATUS}${stale}`)
  const copied: string[] = [], toasts: string[] = []
  on('ui.copy', async (_, e) => {
    copied.push(e.text)
    return { value: { isCopied: true } }
  })
  on('ui.toast', async (_, e) => {
    toasts.push(e.text)
    return { value: undefined }
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  expect((await ui.find({ type: 'Button', key: 'sec-Stale prompts' }))?.text).toMatch(/STALE PROMPTS 1 /)
  expect((await ui.find({ type: 'Button', key: 'sec-Waiting on you' }))?.text).toMatch(/WAITING ON YOU 1 /)
  expect((await ui.find({ type: 'Button', key: 'wait-91d21a06:lead' }))?.text).toBe(' STALE        ')
  await ui.press({ key: 'wait-91d21a06' })
  const before = runs.length
  await ui.press({ key: 'act-s' })
  // it stops the session itself, then sweeps again
  const stop = runs.findIndex((r, i) => i >= before && r[1] === 'stop')
  expect(runs[stop]).toEqual(['session', 'stop', '91d21a06'])
  expect(runs.length).toBeGreaterThan(stop + 1)
  expect(toasts).toEqual(['stopped "probe" (91d21a06)'])
  expect(copied).toEqual([])
  await ui.unmount()
})

// 62 sweeps: past the default 5 s on a loaded machine.
test('Later puts a Waiting on you row off, dimmed and not on you, until its time; Back now and the sweep return it', { timeoutMs: 20_000 }, async ($, on) => {
  const clock = mock.clock(on)
  const kv = new Map<string, unknown>()
  on('store.get', async (_, e) => ({ value: kv.get(e.key) }))
  on('store.set', async (_, e) => { kv.set(e.key, e.value); return { value: undefined } })
  const stale = '\n\nStale prompts:\n  "probe" (claude attach 91d21a06) — blocked: Bash `curl x` · unanswered 7h; stop: claude stop 91d21a06'
  sweep(on, `${STATUS}${stale}`)
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  const lead = async (id: string) => (await ui.find({ type: 'Button', key: `wait-${id}:lead` }))?.text
  const later = async (id: string, label: RegExp) => {
    await ui.press({ key: `wait-${id}` })
    await ui.press({ key: `wait-${id}-later` })
    const b = await ui.find({ type: 'Button', text: label })
    expect(b).toBeDefined()
    await ui.press({ key: b!.key! })
  }
  await later('61c8fb76', /^for 1h$/)
  expect(await lead('61c8fb76')).toBe(' LATER        ')
  expect((await ui.find({ type: 'Button', key: 'wait-61c8fb76' }))?.text).toMatch(/· back in 1h$/)
  const sk = [...kv.keys()].find(k => k.startsWith('snoozes')) ?? ''
  const kept = kv.get(sk) as Snooze[]
  expect(kept.map(s => [s.id, s.key, s.until])).toEqual([['61c8fb76', 'PROJ-4679', 'time']])
  // a stale prompt put off moves back to Waiting on you, dimmed, and leaves Stale prompts
  await later('91d21a06', /^for 4h$/)
  expect(await lead('91d21a06')).toBe(' LATER        ')
  expect((await ui.find({ type: 'Button', key: 'sec-Waiting on you' }))?.text).toMatch(/WAITING ON YOU 2 /)
  expect(await ui.find({ type: 'Button', key: 'sec-Stale prompts' })).toBeUndefined()
  // Back now (its card is still open) returns it at once
  await ui.press({ key: 'wait-91d21a06-later' })
  expect(await lead('91d21a06')).toBe(' STALE        ')
  // the minute's sweep returns the other once its hour is up
  for (let i = 0; i < 62; i++) await clock.advance(60_000)
  expect(await lead('61c8fb76')).toBe('● SESSION  ')
  expect(kv.get(sk)).toEqual([])
  await ui.unmount()
})

test('a put-off row comes back when its condition holds; its ask is not notified', () => {
  const t0 = 1_000_000
  const s = (until: string, at = t0): Snooze => ({ id: 'aaaaaaaa', key: 'A-1', until, at })
  const act = (status: string, written: number, state = 'idle') =>
    parseActivity(`aaaaaaaa-1111\tw\t${state}\t${written}\t\t0\t\t0\t0\t${status}\tbackground\t/r\tclaude`)
  expect(snoozeBack(s('time', t0 + 60_000), t0, undefined, new Set())).toBe(false)
  expect(snoozeBack(s('reset', t0), t0, undefined, new Set())).toBe(true)
  expect(snoozeBack(s('ci:o/r#5'), t0, undefined, new Set(['o/r#6']))).toBe(false)
  expect(snoozeBack(s('ci:o/r#5'), t0, undefined, new Set(['o/r#5']))).toBe(true)
  // turn: a turn written after the press that has ended; the session gone; no activity read is not yet
  expect(snoozeBack(s('turn:aaaaaaaa'), t0, act('waiting', t0 / 1000 - 5), new Set())).toBe(false)
  expect(snoozeBack(s('turn:aaaaaaaa'), t0, act('busy', t0 / 1000 + 5, 'working'), new Set())).toBe(false)
  expect(snoozeBack(s('turn:aaaaaaaa'), t0, act('idle', t0 / 1000 + 5), new Set())).toBe(true)
  expect(snoozeBack(s('turn:aaaaaaaa'), t0, [], new Set())).toBe(true)
  expect(snoozeBack(s('turn:aaaaaaaa'), t0, undefined, new Set())).toBe(false)
  expect(snoozeText(s('ci:o/r#5'), t0)).toBe("until o/r#5's CI finishes")
  expect(snoozeText(s('reset', t0 + 90 * 60_000), t0)).toBe('until the limit resets, back in 1h30m')
  // notify and the count skip it
  const a: Ask = { id: '1', key: 'A-1', question: 'q', options: ['y'], at: 0 }
  expect(overdueAsks([a], t0, 1, [s('time')])).toEqual([])
  expect(overdueAsks([a], t0, 1, [{ ...s('time'), key: 'A-2' }])).toEqual([a])
  const st = parseStatus('A-1  Open  | no-wt | sess:"w A-1" idle | T\n\nWaiting on you:\n  "w A-1" (claude attach aaaaaaaa)')
  expect([...onYouOf([], st, undefined).set]).toEqual(['A-1'])
  expect([...onYouOf([], st, undefined, [], [s('time')]).set]).toEqual([])
  // a blocked task whose session's row is put off isn't counted either
  const bl = parseStatus('A-1  Open  | no-wt | sess:"w A-1" blocked | T\n\nWaiting on you:\n  "w A-1" (claude attach aaaaaaaa)')
  expect([...onYouOf([], bl, undefined).set]).toEqual(['A-1'])
  expect([...onYouOf([], bl, undefined, [], [s('time')]).set]).toEqual([])
})

test('facts read the adapter\'s words', async () => {
  const t = (extra: string, status = 'Code Review', wt = '') =>
    facts({ key: 'A-1', status, extra, wt, sess: { name: '', state: 'none', maybe: '' }, title: '' }).map(f => f.text)
  expect(t('app#1 OPEN !Bob,+ann.smith')).toEqual(['changes asked by Bob', 'approved by ann.smith'])
  expect(t('app#1 OPEN +1 no-conflict conflicting')).toEqual(['']) // no reviewer named 1, no conflict
  expect(t('app#12 OPEN · changes requested by 8bob · approved by ann · mergeable'))
    .toEqual(['changes asked by 8bob', 'approved by ann'])
  expect(t('app#1 OPEN CONFLICT')).toEqual(['merge conflict'])
  // a stalled session (its turn cut) is on the user like a blocked one, and sorts first
  const stalled = { key: 'A-2', status: 'In Progress', extra: '', wt: '', sess: { name: 'x', state: 'stalled', maybe: '' }, title: '' }
  expect(facts(stalled)[0]).toMatchObject({ text: 'session stalled: message it to continue', onYou: true })
  expect(orderTasks([{ ...stalled, key: 'A-3', sess: { ...stalled.sess, state: 'busy' } }, stalled]).map(x => x.key)).toEqual(['A-2', 'A-3'])
  expect(t('app#1 MERGED | ↩09-14 Nikolay→CR, since: #1 merged, 0 comment(s) → RfT if deployed |'))
    .toEqual(['sent back by Nikolay', 'not yet Ready for Test'])
  expect(t('app#1 MERGED', 'Ready for Test')).toEqual([''])
  expect(t('app#1 OPEN no-human-approval | (PRs as of 09:12) |')).toEqual(['needs human review', 'PR info from 09:12'])
  expect(prsOf({ key: 'A-1', status: '', extra: 'app#1 OPEN  web#22 MERGED', wt: '', sess: { name: '', state: 'none', maybe: '' }, title: '' }))
    .toEqual([{ repo: 'app', id: '1', state: 'OPEN' }, { repo: 'web', id: '22', state: 'MERGED' }])
  expect(pendingOf('PROJ-1 (#2): waiting on the user: a release')).toEqual({ key: 'PROJ-1', onYou: true })
  expect(pendingOf('all done, waiting on review')).toEqual({ key: undefined, onYou: false })
  expect(attachFor('aaaaaaaa-1\tdup\tidle\tclaude\nbbbbbbbb-2\tdup\tidle\tclaude', 'dup')).toBeUndefined() // ambiguous: none
  expect(attachFor('aaaaaaaa-1\tone\tidle\tclaude', 'one')).toBe('claude attach aaaaaaaa')
})

test('a cut row ends in an ellipsis and never overruns', () => {
  const text = (segs: [string, unknown?][]) => segs.map(([t]) => t).join('')
  expect(text(clip([['PROJ-1 '], ['merge conflict', {}], [' Title']], 13))).toBe('PROJ-1 merge…')
  expect(text(clip([['abc'], ['def']], 6))).toBe('abcdef')
  expect(text(clip([['abc '], ['def']], 4))).toBe('abc…')
  expect(text(clip([['abcdef']], 0))).toBe('')
})

test('detail text wraps at spaces within the width', () => {
  expect(wrapText('aa bb cc', 5)).toEqual(['aa bb', 'cc'])
  expect(wrapText('abcdefgh ij', 4)).toEqual(['abcd', 'efgh', 'ij']) // a long word is broken, nothing lost
  expect(wrapText('', 4)).toEqual([])
})

test('WAITING ON YOU lists what the header counts: sessions, pending items on you a live session is behind; DECISIONS the rest', async ($, on) => {
  mock.clock(on)
  const pending = '- 2026-10-05 PROJ-3849 (#224): on you: reply to a review.\n- 2026-10-05 PROJ-4679 your call: prod data.\n- 2026-10-06 docs-audit (61c8fb76): on you: pick findings.'
  on('process.run', async (_, e) => {
    const arg = e.argv.slice(2, 4).join(' ')
    const stdout = arg === 'pending show' ? pending : arg === 'status urls' ? URLS : arg === 'status agents' ? AGENTS : STATUS
    return { value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const statuses: (string | undefined)[] = []
  on('ui.status', async (_, e) => {
    statuses.push(e.text)
    return { value: undefined }
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  expect(await ui.find({ type: 'Text', text: /^◆ +3 on you / })).toBeDefined()
  expect(statuses.at(-1)).toBe('◆ 3 on you · /coordinator') // the header's count, under the prompt too
  expect((await ui.find({ type: 'Button', key: 'sec-Waiting on you' }))?.text).toMatch(/WAITING ON YOU 2 /)
  expect(await ui.find({ type: 'Text', text: /blocked: Bash `touch x`/ })).toBeDefined() // what it waits on (hooks/blocked.sh)
  // names a live session: under Waiting on you, numbered after the session
  expect((await ui.find({ type: 'Button', key: 'on-docs-audit (61c8fb76): on you: pick findings.:lead' }))?.props.hotkey).toBe('2')
  // no live session behind it (no row, no live id): DECISIONS, numbered on
  expect((await ui.find({ type: 'Button', key: 'sec-Decisions' }))?.text).toMatch(/DECISIONS 1 /)
  const top = await ui.find({ type: 'Button', key: 'on-PROJ-3849 (#224): on you: reply to a review.:lead' })
  expect([top?.text, top?.props.hotkey]).toEqual(['● PENDING  ', '3'])
  await ui.press({ key: 'on-PROJ-3849 (#224): on you: reply to a review.' })
  expect((await ui.find({ type: 'Button', key: 'on-PROJ-3849 (#224): on you: reply to a review.:lead' }))?.text).toBe('● PENDING  ') // the card marks it, the lead stays
  expect(await ui.find({ type: 'Button', key: 'pend-PROJ-3849 (#224): on you: reply to a review.' })).toBeUndefined() // shown above, not again in PENDING
  expect(await ui.find({ type: 'Button', key: 'on-PROJ-4679 your call: prod data.' })).toBeUndefined() // its session is listed
  await ui.unmount()
})

test('notices, leftovers and session names read only what they mean', () => {
  expect(notice('mail      Accountant: pay the levy')).toEqual({ label: 'mail', text: 'Accountant: pay the levy' })
  expect(notice('teams DM  Ann: hi')).toEqual({ label: 'DM', text: 'Ann: hi' })
  expect(notice('Accountant: pay the levy  by Friday').label).toBe('note') // no source column
  expect(leftoverCommand('PROJ-1 Done — session "fix: login": claude stop abcd1234')).toBe('claude stop abcd1234')
  expect(leftoverCommand('PROJ-2 Done — worktree clean+merged: git -C app worktree remove x')).toBe('git -C app worktree remove x')
  const keys = new Set(['PROJ-4679'])
  expect(keyIn('pr review proj-4679', keys)).toBe('PROJ-4679')
  expect(keyIn('try claude-3 prompt', keys)).toBeUndefined()
})

const RUN = { command: 'coordinator', origin: { kind: 'composer' }, presentation: { isFullscreen: true, columns: 110 } } as const
test('/coordinator opens the pane (at any width: the person asked); /coordinator close closes it', async ($, on) => {
  mock.clock(on)
  on('process.run', async () => ({ value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  const events: string[] = []
  on('ui.open', async (_, e) => {
    events.push(`open ${e.id}`)
    return { value: { isPlaced: true } }
  })
  on('ui.close', async (_, e) => {
    events.push(`close ${e.id}`)
    return { value: undefined }
  })
  expect((await $.command.run({ ...RUN, args: '' })).text).toBe('Coordinator pane open.')
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' }) // joins the sweep the open started
  await ui.unmount()
  expect((await $.command.run({ ...RUN, args: 'Close' })).text).toBe('Coordinator pane closed.')
  expect((await $.command.run({ ...RUN, args: 'clsoe' })).text).toMatch(/^Unknown argument "clsoe"/)
  expect(events).toEqual(['open coordinator', 'close coordinator'])
})

test('tasks group as Projects\' Overview does: needs action, in review, working, landing, idle', () => {
  const g = (extra: string, state = 'none') => groupOf({ key: 'A-1', status: 'Code Review', extra, wt: '', sess: { name: 's', state, maybe: '' }, title: '' })
  expect(g('app#1 OPEN +Ann')).toBe('Landing')
  expect(g('app#12 OPEN · changes requested by 8bob · mergeable')).toBe('Needs action')
  expect(g('app#12 OPEN · approved by 8bob · mergeable')).toBe('Landing')
  expect(g('app#1 OPEN +ci-bot no-human-approval')).toBe('In review') // a review still due
  expect(g('app#1 OPEN +Ann CONFLICT')).toBe('Needs action') // approved, but something to fix first
  expect(g('app#1 OPEN no-human-approval')).toBe('In review')
  expect(g('app#1 OPEN no-human-approval', 'working')).toBe('Working')
  expect(g('app#1 MERGED', 'idle')).toBe('Needs action') // merged, not yet Ready for Test
  expect(g('')).toBe('Idle')
  const fx = (extra: string) => fixesOf(facts({ key: 'A-1', status: 'Code Review', extra, wt: '', sess: { name: '', state: 'none', maybe: '' }, title: '' })).map(f => f.label)
  expect(fx('app#1 OPEN !Bob CONFLICT CI-FAILED | ↩09-14 Ann→CR |')).toEqual(['Resolve conflicts', 'Fix CI', 'Address comments'])
  expect(fx('app#1 MERGED | ↩09-14 Ann→CR |')).toEqual([]) // a send-back isn't PR comments
  expect(fx('app#1 OPEN +Ann')).toEqual([])
})

const RESOLVED_STATUS = `PROJ-4157  Code Review    app#76 OPEN +Ann CI-FAILED  | no-wt | sess:"fix 4157" idle | Race to settle
PROJ-4842  Code Review    app#258 OPEN +Ann  | no-wt | sess:— | Extend settler

Resolved (idle a week):
  PROJ-4177 Done — session "old": claude stop 18a61163`

test('a task card offers the fixes that apply and sends them through the coordinator; Resolved opens on press', async ($, on) => {
  mock.clock(on)
  sweep(on, RESOLVED_STATUS)
  const submitted: string[] = []
  on('prompt.submit', async (_, e) => {
    submitted.push(e.text)
    return { text: e.text }
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  expect((await ui.find({ type: 'Button', key: 'sec-Needs action' }))?.text).toMatch(/NEEDS ACTION 1 /)
  expect((await ui.find({ type: 'Button', key: 'sec-Landing' }))?.text).toMatch(/LANDING 1 /)
  expect(await ui.find({ type: 'Button', key: 'sec-Tasks' })).toBeUndefined()
  await ui.press({ key: 'task-PROJ-4157' })
  expect(await ui.find({ type: 'Button', key: 'act-o' })).toBeUndefined() // no conflict: no Resolve conflicts
  await ui.press({ key: 'act-f' })
  expect(submitted).toEqual(['Coordinator pane action for PROJ-4157: tell the session that owns it to fix the failing CI build (app#76). Relay it per pane.md (Card actions).'])
  // Resolved: its count, its items only once pressed.
  expect((await ui.find({ type: 'Button', key: 'sec-Resolved (idle a week)' }))?.text).toMatch(/RESOLVED \(IDLE A WEEK\) 1 ▸/)
  expect(await ui.find({ type: 'Text', text: /18a61163/ })).toBeUndefined()
  await ui.press({ key: 'sec-Resolved (idle a week)' })
  expect(await ui.find({ type: 'Text', text: /18a61163/ })).toBeDefined()
  await ui.unmount()
})

test('asks group per key, one line each until opened; an open ask shows its body file as markdown and its sha256', async ($, on) => {
  const clock = mock.clock(on)
  const submitted: string[] = []
  on('prompt.submit', async (_, e) => {
    submitted.push(e.text)
    return { text: e.text }
  })
  on('process.run', async () => ({ value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  // '## Nit\n\nUse `foo()` here.' then an ESC [31m and a newline
  on('fs.read', async () => ({ value: { base64: 'IyMgTml0CgpVc2UgYGZvbygpYCBoZXJlLhtbMzFtCg==' } }))
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const sha = 'fb45bdda1ae27282b4844fa4afa557cbcc9621cefc02ce030fa715a27e31006c'
  const ask = (key: string, question: string, extra = {}) => $.tool.call({
    tool: 'mcp__session-orchestration__ask_approval', key, question, options: [`Yes, ${question}`, `No, ${key}`], ...extra,
  })

  const wrong = await ask('PROJ-1', `post comment /tmp/c.md on app#2 (sha256 ${'0'.repeat(64)})`, { body_file: '/tmp/c.md', kind: 'issue' })
  expect(wrong.deny).toMatch(/must name its sha256 \(fb45bdda/)
  expect((await ask('PROJ-1', 'post comment /tmp/c.md on app#2', { body_file: '/tmp/c.md', kind: 'issue' })).deny).toMatch(/must name its sha256/)
  expect((await ask('PROJ-1', 'post', { body_file: 'rel.md' })).deny).toBeDefined()
  await ask('PROJ-1', `post comment /tmp/c.md on app#2 (sha256 ${sha})`, { body_file: '/tmp/c.md', kind: 'issue', target: 'app#2 src/a.ts:42', details: 'Replies to **the reviewer**' })
  await ask('PROJ-1', 'merge app#2')
  await ask('PROJ-2', 'merge app#3')

  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  expect((await ui.find({ type: 'Text', text: /APPROVE/ }))?.text).toBe(' ⚑ APPROVE 3  3 new')
  expect((await ui.find({ type: 'Button', key: 'askgrp-PROJ-1' }))?.text).toMatch(/^▸ PROJ-1 2 asks · 1 issue · 2 new · /)
  expect(await ui.find({ type: 'Button', key: 'askrow-1' })).toBeUndefined() // groups start closed
  await ui.press({ key: 'askgrp-PROJ-1' })
  expect((await ui.find({ type: 'Button', key: 'askrow-1' }))?.text).toMatch(/^▸ #1 NEW  ISSUE  post comment \/tmp\/c\.md on app#2 \(sha256 fb45bdda…\) /)
  expect(await ui.find({ type: 'Button', key: 'ask-1-0' })).toBeUndefined() // asks start closed
  await ui.press({ key: 'askrow-1' })
  expect((await ui.find({ type: 'Markdown', key: 'askbody-1' }))?.props.text).toBe('## Nit\n\nUse `foo()` here.\\x1b[31m\n') // the ESC shown, not sent
  expect((await ui.find({ type: 'Markdown', key: 'askdetails-1' }))?.props.text).toBe('Replies to **the reviewer**')
  expect(await ui.find({ type: 'Text', text: `body /tmp/c.md · sha256 ${sha}` })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: 'target app#2 src/a.ts:42' })).toBeDefined()
  expect((await ui.find({ type: 'Button', key: 'askgrp-PROJ-1' }))?.text).toMatch(/^▾ PROJ-1 2 asks · 1 issue · 1 new · /)
  await ui.press({ key: 'ask-1-0' })
  await clock.advance(HOLD_MS)
  expect((await ask('PROJ-3', `merge app#4 (sha256 ${sha})`)).deny).toMatch(/pass it as body_file/)
  expect((await ask('PROJ-3', 'merge app#4', { options: ['Yes\u202e', 'No'] })).deny).toMatch(/control or bidi/)
  // The answer line is unchanged: the option, then the question in full, sha256 and all.
  expect(submitted).toEqual([`Approval pane answer for PROJ-1: Yes, post comment /tmp/c.md on app#2 (sha256 ${sha}). Asked: post comment /tmp/c.md on app#2 (sha256 ${sha})`])
  // PROJ-1's last ask is alone in its open group: drawn open, so seen; PROJ-2's group stays closed.
  expect(await ui.find({ type: 'Button', key: 'ask-2-0' })).toBeDefined()
  expect((await ui.find({ type: 'Text', text: /APPROVE/ }))?.text).toBe(' ⚑ APPROVE 2  1 new')
  await ui.unmount()
})

test('a send question may name an attachment\'s sha256 beside the body file\'s, when it names that file by path', async ($, on) => {
  mock.clock(on)
  on('process.run', async () => ({ value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  // /tmp/a.png holds "hi"; every other path the body
  on('fs.read', async (_, e) => ({ value: { base64: e.path === '/tmp/a.png' ? 'aGk=' : 'IyMgTml0CgpVc2UgYGZvbygpYCBoZXJlLhtbMzFtCg==' } }))
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const sha = 'fb45bdda1ae27282b4844fa4afa557cbcc9621cefc02ce030fa715a27e31006c'
  const att = '8f434346648f6b96df89dda901c5176b10a6d83961dd3c1ac88b59b2dc327aa4'
  const send = (question: string) => $.tool.call({
    tool: 'mcp__session-orchestration__ask_approval', key: 'PROJ-1', question, options: ['Yes, send it', 'No, PROJ-1'], body_file: '/tmp/c.md',
  })
  expect((await send(`send teams message /tmp/c.md to 19:x --attachments /tmp/a.png (sha256 ${att}) (sha256 ${sha})`)).deny).toBeUndefined()
  expect((await send(`send teams message /tmp/c.md to 19:x --attachments /tmp/b.png (sha256 ${'1'.repeat(64)}) (sha256 ${sha})`)).deny).toMatch(/names sha256 1{64}, which is neither/)
  // a hash next to another file's path, or loose in the question, names nothing the user can check
  expect((await send(`send teams message /tmp/c.md to 19:x --attachments /tmp/b.png (sha256 ${att}) /tmp/a.png (sha256 ${sha})`)).deny).toMatch(/names sha256 8f43/)
  expect((await send(`send teams message /tmp/c.md to 19:x /tmp/a.png ${att} (sha256 ${sha})`)).deny).toMatch(/names sha256 8f43/)
  expect((await send(`send teams message /tmp/c.md to 19:x --attachments /tmp/a.png (sha256 ${att})`)).deny).toMatch(/must name its sha256/)
})

test('a body markdown would hide parts of is drawn as written', () => {
  expect(['[docs](https://x.example)', '[a]: https://x.example', 'hi <!-- @x -->', '<img src=x>'].every(s => HIDDEN_BY_MARKDOWN.test(s))).toBe(true)
  expect(['## Nit\n\nUse `foo()` here.', 'a < b and [x] done', 'see https://x.example'].some(s => HIDDEN_BY_MARKDOWN.test(s))).toBe(false)
})

test('a review finding post names its kind; a group lists its other asks, then issues, suggestions, questions, and counts them', async ($, on) => {
  mock.clock(on)
  on('process.run', async () => ({ value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  on('fs.read', async () => ({ value: { base64: 'IyMgTml0CgpVc2UgYGZvbygpYCBoZXJlLhtbMzFtCg==' } }))
  const sha = 'fb45bdda1ae27282b4844fa4afa557cbcc9621cefc02ce030fa715a27e31006c'
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const post = (kind?: string, n = '') => $.tool.call({
    tool: 'mcp__session-orchestration__ask_approval', key: 'PROJ-1', question: `post${kind === undefined ? '' : ` ${kind}`} comment${n} /tmp/c.md on app#2 (sha256 ${sha})`,
    options: ['Yes, post it', 'No, PROJ-1'], body_file: '/tmp/c.md', ...(kind === undefined ? {} : { kind }),
  })
  expect((await post()).deny).toBeUndefined() // a post that isn't a review finding: no kind, no badge
  expect((await post('nit')).deny).toMatch(/kind is one of/)
  await post('question')
  await post('issue')
  await post('suggestion')
  await post('question', ' 2')
  const merge = (extra = {}) => $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'PROJ-1', question: 'merge app#2', options: ['Yes, merge', 'No, PROJ-1'], ...extra })
  expect((await merge({ kind: 'issue' })).deny).toMatch(/goes with body_file/)
  await merge()

  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  expect((await ui.find({ type: 'Button', key: 'askgrp-PROJ-1' }))?.text).toMatch(/^▾ PROJ-1 6 asks · 1 issue · 1 suggestion · 2 questions · 6 new · /)
  // As drawn: the kindless post and the merge in queue order, then issues, suggestions, questions.
  const rows = (await ui.findAll({ type: 'Button', text: /^▸ #\d+ NEW / })).map(r => r.text.match(/^▸ #\d+ NEW  (\w+)/)?.[1] ?? 'none')
  expect(rows).toEqual(['none', 'none', 'ISSUE', 'SUGGESTION', 'QUESTION', 'QUESTION'])
  const ids = (as: { id: string }[]) => as.map(a => a.id)
  const a = (id: string, kind?: 'issue' | 'suggestion' | 'question') => ({ id, key: 'K', question: 'q', options: [], at: 0, ...(kind ? { kind } : {}) })
  expect(ids(byKind([a('1', 'question'), a('2'), a('3', 'issue'), a('4', 'suggestion'), a('5', 'issue')]))).toEqual(['2', '3', '5', '4', '1'])
  expect(kindCounts([a('1', 'question'), a('2', 'question'), a('3', 'issue')]).map(c => c.text)).toEqual(['1 issue', '2 questions'])
  await ui.unmount()
})

test('cancel_approval removes asks by key, by id or by question, and a stale click on one submits nothing', async ($, on) => {
  const clock = mock.clock(on)
  const submitted: string[] = []
  const cancel = (key: string, extra = {}) => $.tool.call({ tool: 'mcp__session-orchestration__cancel_approval', key, ...extra })
  let late: unknown
  const toasts: string[] = []
  on('ui.toast', async (_, e) => {
    toasts.push(e.text)
    return { value: undefined }
  })
  on('prompt.submit', async (_, e) => {
    // A cancel while this click's submit is pending, and the submit fails: the ask stays withdrawn.
    if (e.text.includes('race app#9')) {
      late = (await cancel('PROJ-3')).result
      throw new Error('not delivered')
    }
    if (e.text.includes('flaky app#8')) throw new Error('not delivered')
    submitted.push(e.text)
    return { text: e.text }
  })
  on('process.run', async () => ({ value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const ask = (key: string, question: string) => $.tool.call({
    tool: 'mcp__session-orchestration__ask_approval', key, question, options: [`Yes, ${question}`, `No, ${key}`],
  })
  let cancelled: unknown
  // The Button is the plugin's: from engine 2.1.327 a hook that doesn't name the plugin doesn't see its press.
  on('ui.press', { plugin: 'session-orchestration' }, async (_, e, next) => {
    if (e.element === 'ask-6-0') cancelled = (await cancel('PROJ-2')).result
    return next(e)
  })

  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  expect((await ask('IVAN-1', 'create IVAN-1 a')).result).toMatch(/^Queued IVAN-1 \(id 1\) /)
  await ask('IVAN-1', 'create IVAN-1 b')
  await ask('IVAN-1', 'create IVAN-1 a+b')
  await ask('PROJ-2', 'merge app#3')
  expect((await cancel('IVAN-1', { question: 'create IVAN-1 b' })).result).toBe('Removed 1 ask for IVAN-1: (id 2) create IVAN-1 b.')
  expect((await cancel('IVAN-1', { id: 1 })).result).toBe('Removed 1 ask for IVAN-1: (id 1) create IVAN-1 a.')
  expect((await cancel('IVAN-1', { id: '1' })).result).toBe('No queued ask matched IVAN-1 id 1.')
  expect((await cancel('PROJ-2', { question: 'nope' })).result).toBe('No queued ask matched PROJ-2 "nope".')
  expect((await cancel(' ')).deny).toBeDefined()
  // A blank id or question is not given, but blanks alone don't widen to every ask; id wins over question, said.
  expect((await cancel('PROJ-2', { id: '', question: ' ' })).deny).toMatch(/key alone/)
  expect((await cancel('PROJ-2', { id: '', question: 'merge app#3' })).result).toBe('Removed 1 ask for PROJ-2: (id 4) merge app#3.')
  await ask('PROJ-2', 'merge app#3')
  expect((await cancel('PROJ-2', { id: '5', question: 'merge app#3 (as shown)' })).result)
    .toBe('Removed 1 ask for PROJ-2: (id 5) merge app#3. Its question isn\'t the one passed: check it was the ask you meant.')
  await ask('PROJ-2', 'merge app#3')

  // PROJ-2's ask, opened, shows its buttons. The cancel lands in the press chain, before the Button's own onPress
  // (from the drawing made before the cancel) runs: that stale click finds nothing to answer.
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'askgrp-PROJ-2' })
  expect(await ui.find({ type: 'Button', key: 'ask-6-0' })).toBeDefined()
  await ui.press({ key: 'ask-6-0' })
  expect(cancelled).toBe('Removed 1 ask for PROJ-2: (id 6) merge app#3.')
  expect(toasts).toEqual(['That ask changed or went: check it again.'])
  expect(await ui.find({ type: 'Button', key: 'ask-6-0' })).toBeUndefined()
  expect((await cancel('IVAN-1')).result).toBe('Removed 1 ask for IVAN-1: (id 3) create IVAN-1 a+b.')

  await ask('PROJ-3', 'race app#9')
  await ui.press({ key: 'ask-7-0' })
  await clock.advance(HOLD_MS)
  expect(toasts.at(-1)).toMatch(/^The answer wasn't sent \(.+\); the ask is back in the pane\.$/)
  expect(late).toBe('No queued ask matched PROJ-3. (id 7) was answered just before: its answer may still arrive.')
  expect(await ui.find({ type: 'Button', key: 'ask-7-0' })).toBeUndefined() // not put back

  // A failed submit with no cancel: the ask is answerable again, in its place.
  await ask('PROJ-4', 'flaky app#8')
  await ui.press({ key: 'ask-8-0' })
  await clock.advance(HOLD_MS)
  expect(await ui.find({ type: 'Button', key: 'ask-8-0' })).toBeDefined()
  expect(submitted).toEqual([])
  await ui.unmount()
})

test('a click on an ask re-queued with other details since it was drawn submits nothing and says it changed; the new ask stays', async ($, on) => {
  mock.clock(on)
  const submitted: string[] = []
  const toasts: string[] = []
  on('ui.toast', async (_, e) => {
    toasts.push(e.text)
    return { value: undefined }
  })
  on('prompt.submit', async (_, e) => {
    submitted.push(e.text)
    return { text: e.text }
  })
  on('process.run', async () => ({ value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const ask = (details: string) => $.tool.call({
    tool: 'mcp__session-orchestration__ask_approval', key: 'PROJ-1', question: 'merge app#1', options: ['Yes, merge app#1', 'No, PROJ-1'], details,
  })
  // The re-queue (same key and question: same id and time) lands in the press chain, before the Button's own onPress
  // from the drawing made before it runs.
  on('ui.press', { plugin: 'session-orchestration' }, async (_, e, next) => {
    if (e.element === 'ask-1-0') await ask('Force-pushed since.')
    return next(e)
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  await ask('Rebased.')
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  expect((await ui.find({ type: 'Markdown', key: 'askdetails-1' }))?.props.text).toBe('Rebased.')
  await ui.press({ key: 'ask-1-0' })
  expect(toasts).toEqual(['That ask changed or went: check it again.'])
  expect(submitted).toEqual([])
  expect((await ui.find({ type: 'Markdown', key: 'askdetails-1' }))?.props.text).toBe('Force-pushed since.')
  expect(await ui.find({ type: 'Button', key: 'ask-1-0' })).toBeDefined()
  await ui.unmount()
})

test('features.notify: an ask waiting unseen N minutes shows one local notification, a count only', async ($, on) => {
  const t0 = 100 * 3600_000
  const clock = mock.clock(on, { now: t0 })
  on('session.id', async () => ({ value: 'sess-c' }))
  mock.env(on, { HOME: '/h' })
  let store: string | undefined
  on('fs.read', async () => {
    if (store === undefined) throw new Error('ENOENT')
    return { value: store }
  })
  on('fs.write', async (_, e) => {
    store = e.text
    return { value: undefined }
  })
  const shown: string[][] = []
  let check = 'configured: /work (work-coordinator)\nactive: tracker=none host=github delegate=off features=notify\n  notify: nothing to do.\n  notify after: 5 min\n'
  on('process.run', async (_, e) => {
    if (e.argv[0] === 'osascript') shown.push([...e.argv])
    const stdout = e.argv.includes('--check') ? check : e.argv.includes('root') ? '/work' : ''
    return { value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ask = (key: string, question: string) => $.tool.call({
    tool: 'mcp__session-orchestration__ask_approval', key, question, options: [`Yes, ${question}`, `No, ${key}`],
  })
  const note = (n: string) => ['osascript', '-e', `display notification "${n}" with title "Coordinator"`]
  await ask('PROJ-1', 'merge PROJ-1 app#1')
  await clock.advance(4 * 60_000)
  expect(shown).toEqual([])
  await clock.advance(60_000)
  expect(shown).toEqual([note('1 decision waiting')])
  // Once per ask; a newer overdue one counts every unseen ask still waiting.
  await clock.advance(3 * 60_000)
  await ask('PROJ-2', 'merge PROJ-2 app#2')
  await clock.advance(4 * 60_000)
  expect(shown).toHaveLength(1)
  await clock.advance(60_000)
  expect(shown).toEqual([note('1 decision waiting'), note('2 decisions waiting')])
  expect(shown.flat().join(' ')).not.toMatch(/PROJ|app#/)
  // A seen ask, or the feature off, notifies nothing.
  const a = { id: '1', key: 'PROJ-1', question: 'q', options: ['Yes', 'No'], at: t0 }
  expect(overdueAsks([a, { ...a, id: '2', seen: true }], t0 + 5 * 60_000, 5).map(x => x.id)).toEqual(['1'])
  expect(overdueAsks([a], t0 + 99 * 60_000, 0)).toEqual([])
  // Off (no notify line on reopen): a new ask never notifies.
  check = 'configured: /work (work-coordinator)\nactive: tracker=none host=github delegate=off\n'
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  await ask('PROJ-3', 'merge PROJ-3 app#3')
  await clock.advance(30 * 60_000)
  expect(shown).toHaveLength(2)
})

test('open_pane queues each migration ask once, by its key, and drops one the run no longer lists', async ($, on) => {
  mock.clock(on, { now: 100 * 3600_000 })
  mock.env(on, { HOME: '/h' })
  let store: string | undefined
  on('fs.read', async () => {
    if (store === undefined) throw new Error('ENOENT')
    return { value: store }
  })
  on('fs.write', async (_, e) => {
    store = e.text
    return { value: undefined }
  })
  on('session.id', async () => ({ value: 'sess-c' }))
  const check = 'configured: /work (work-coordinator)\nactive: tracker=none host=github delegate=off\n[m1 ask] delegation found in CLAUDE.md: run setup to move it\n'
  let migrate = [
    '[m4 auto] done', '  a → b',
    '[m1 ask] delegation found in CLAUDE.md: run setup to move it', '  approvals.delegate=true → .claude/coordination.local.json',
    '[m2 ask] detected ghostty: run setup to record it', '[m2 ask] second account found, accounts off', '  terminal="ghostty" → .claude/coordination.local.json',
    '[h1 hand] project memory is one flat file (~/m.md): a session splits it',
    'stamp: not yet (open: m1 m2 h1)',
  ].join('\n')
  const runs: unknown[] = []
  on('process.run', async (_, e) => {
    if (e.argv.includes('--migrate')) runs.push([e.init?.cwd, e.init?.env?.CLAUDE_CODE_SESSION_ID])
    const stdout = e.argv.includes('--check') ? check : e.argv.includes('root') ? '/work' : e.argv.includes('--migrate') ? migrate : ''
    return { value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const open = async () => (await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })).result
  const r = await open()
  expect(r).toContain(' Migration (an older setup\'s layout): fixed m4; 3 queued as pane asks (migrate-m1, migrate-m2, migrate-h1): on an answer run what its details name.')
  expect(r).not.toContain('[m1 ask]') // the config line leaves it to the ask
  expect(runs).toEqual([['/work', 'sess-c']])
  const asks = () => parseAsks(store ?? '[]') ?? []
  expect(asks().map(a => [a.key, a.question, a.options])).toEqual([
    ['migrate-m1', 'm1: delegation found in CLAUDE.md: run setup to move it', ['Apply', 'Decline']],
    ['migrate-m2', 'm2: detected ghostty: run setup to record it; second account found, accounts off', ['Apply', 'Decline']],
    ['migrate-h1', 'h1: project memory is one flat file (~/m.md): a session splits it', ['Start a session', 'Not now']],
  ])
  expect(asks()[0]?.details).toBe('What it changes:\napprovals.delegate=true → .claude/coordination.local.json\n\nApply: swarm init --migrate --apply=m1. Decline: swarm init --migrate --decline=m1 (open_pane stops asking; --check still names it).')
  const ids = asks().map(a => a.id)
  // a reopen whose text changed re-queues in place; a finished run that no longer lists m2 drops its ask
  migrate = ['[m1 ask] delegation found in CLAUDE.local.md: run setup to move it', '[h1 hand] project memory is one flat file (~/m.md): a session splits it', 'stamp: not yet (open: m1 h1)'].join('\n')
  await open()
  expect(asks().map(a => [a.key, a.id])).toEqual([['migrate-m1', ids[0]], ['migrate-h1', ids[2]]])
  expect(asks()[0]?.question).toBe('m1: delegation found in CLAUDE.local.md: run setup to move it')
  // a run that didn't finish (busy, failed to start) drops nothing
  migrate = 'busy: another --migrate runs for this project'
  expect(await open()).not.toContain('Migration')
  expect(asks()).toHaveLength(2)
  migrate = 'current: layout 10 (~/s.json)'
  await open()
  expect(asks()).toEqual([])
})

test('queued asks live in a store per project root: a new coordinator finds them, a re-queue replaces, an old ask is drawn as old and still answers', async ($, on) => {
  const t0 = 100 * 3600_000
  const clock = mock.clock(on, { now: t0 })
  mock.env(on, { HOME: '/h' })
  on('session.id', async () => ({ value: 'sess-c' })) // the coordinator-name check before an answer
  const H = 3600_000
  // What the last coordinator left: an ask queued 30h ago, one whose click never finished sending (11 min ago), and an
  // entry the store's check drops (a control character).
  let store: string | undefined = JSON.stringify([
    { id: '6', key: 'PROJ-5', question: 'merge app#5', options: ['Yes, merge PROJ-5', 'No, PROJ-5'], at: t0 - H, sending: t0 - 11 * 60_000 },
    { id: '7', key: 'PROJ-1', question: 'merge app#1', options: ['Yes, merge PROJ-1', 'No, PROJ-1'], at: t0 - 30 * H },
    { id: '8', key: 'PROJ-2', question: 'merge\u001b app#2', options: ['Yes', 'No'], at: t0 },
  ])
  const paths = new Set<string>()
  on('fs.read', async (_, e) => {
    if (store === undefined) throw new Error('ENOENT')
    paths.add(e.path)
    return { value: store }
  })
  on('fs.write', async (_, e) => {
    paths.add(e.path)
    store = e.text
    return { value: undefined }
  })
  on('process.run', async (_, e) => ({ value: { exitCode: 0, stdout: e.argv.includes('root') ? '/work' : e.argv.includes('name-check') ? 'free other' : '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const submitted: string[] = []
  const toasts: string[] = []
  on('ui.toast', async (_, e) => {
    toasts.push(e.text)
    return { value: undefined }
  })
  on('prompt.submit', async (_, e) => {
    if (e.text.includes('PROJ-5')) return { drop: 'busy' }
    submitted.push(e.text)
    return { text: e.text }
  })
  const ask = (key: string, question: string) => $.tool.call({
    tool: 'mcp__session-orchestration__ask_approval', key, question, options: [`Yes, ${question}`, `No, ${key}`],
  })
  const stored = () => (JSON.parse(store ?? '[]') as { id: string; question: string }[]).map(a => `${a.id} ${a.question}`)

  // The first ask loads the store and numbers past it.
  expect((await ask('PROJ-3', 'merge app#3')).result).toMatch(/^Queued PROJ-3 \(id 8\) /)
  expect([...paths]).toEqual([expect.stringMatching(/^\/h\/\.cache\/session-status\/asks\/[0-9a-f]{16}\.json$/)])
  // The stuck click is answerable again.
  expect(stored()).toEqual(['6 merge app#5', '7 merge app#1', '8 merge app#3'])
  expect(store).not.toContain('sending')
  // The same question again replaces the waiting one, id and age kept: no duplicate.
  expect((await ask('PROJ-3', 'merge app#3')).result).toMatch(/^Re-queued PROJ-3 \(id 8\): it replaces/)
  expect((await ask('PROJ-1', 'merge app#1')).result).toMatch(/^Re-queued PROJ-1 \(id 7\): it replaces/)
  expect(stored()).toEqual(['6 merge app#5', '7 merge app#1', '8 merge app#3'])
  expect(queuedText(parseAsks(store ?? '') ?? [], t0)).toBe(' Queued in the pane (3): PROJ-5 (id 6) merge app#5; PROJ-1 (id 7, queued 30h ago) merge app#1; PROJ-3 (id 8) merge app#3. 1 queued over a day ago: before you summarize, look each one up (PR merged or rebased, comment posted, ticket moved), cancel_approval what no longer applies and tell the user which still do.')
  // A long question is cut, on a whole character; an old one stays whole for its recheck.
  const long = { id: '9', key: 'PROJ-9', question: `merge ${'😀'.repeat(200)}`, options: ['Yes', 'No'], at: t0 }
  expect(queuedText([long], t0)).toBe(` Queued in the pane (1): PROJ-9 (id 9) merge ${'😀'.repeat(93)}….`)
  expect(queuedText([{ ...long, at: t0 - 30 * H }], t0)).toContain('😀'.repeat(200))

  // Another coordinator queues one meanwhile: this pane has it within a minute.
  store = JSON.stringify([...JSON.parse(store ?? '[]'), { id: '9', key: 'PROJ-4', question: 'merge app#4', options: ['Yes', 'No'], at: t0 }])
  await clock.advance(60_000)
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  expect((await ui.find({ type: 'Text', text: /APPROVE/ }))?.text).toMatch(/^ ⚑ APPROVE 4 /)

  // An answer the session drops (busy) isn't sent: the ask is back, answerable.
  await ui.press({ key: 'askgrp-PROJ-5' })
  await ui.press({ key: 'ask-6-0' })
  await clock.advance(HOLD_MS)
  expect(toasts).toEqual(["The answer wasn't sent (busy); the ask is back in the pane."])
  expect(stored()).toEqual(['6 merge app#5', '7 merge app#1', '8 merge app#3', '9 merge app#4'])
  expect(await ui.find({ type: 'Button', key: 'ask-6-0' })).toBeDefined()
  expect((await $.tool.call({ tool: 'mcp__session-orchestration__cancel_approval', key: 'PROJ-5' })).result).toBe('Removed 1 ask for PROJ-5: (id 6) merge app#5.')

  // The 30h-old ask is drawn as old and still answers; the answer clears it from the store.
  await ui.press({ key: 'askgrp-PROJ-1' })
  expect((await ui.find({ type: 'Button', key: 'askrow-7' }))?.text).toMatch(/OLD merge app#1 30h ago/)
  expect(await ui.find({ type: 'Text', text: /^⚠ Note for you, not sent with the answer: queued 30h ago, it may be out of date\. Ask the coordinator/ })).toBeDefined()
  await ui.press({ key: 'ask-7-0' })
  await clock.advance(HOLD_MS)
  expect(submitted).toEqual(['Approval pane answer for PROJ-1: Yes, merge app#1. Asked: merge app#1'])
  expect(stored()).toEqual(['8 merge app#3', '9 merge app#4'])
  // A cancel clears it from the store too.
  expect((await $.tool.call({ tool: 'mcp__session-orchestration__cancel_approval', key: 'PROJ-4' })).result).toBe('Removed 1 ask for PROJ-4: (id 9) merge app#4.')
  expect(stored()).toEqual(['8 merge app#3'])
  // A store that isn't a list leaves the pane as it is.
  expect(parseAsks('{}')).toBeUndefined()
  expect(parseAsks('not json')).toBeUndefined()
  await ui.unmount()
})

test('reload_plugins runs /reload-plugins once, when the turn ends', async ($, on) => {
  const ran: string[] = []
  on('command.run', { command: 'reload-plugins' }, async () => {
    ran.push('reload-plugins')
    return { text: '' }
  })
  on('turn.complete', async () => ({ text: '' }))
  const r = await $.tool.call({ tool: 'mcp__session-orchestration__reload_plugins' })
  expect(r.result).toMatch(/when this turn ends/)
  expect(ran).toEqual([])
  const end = { answer: '', durationMs: 1, isAborted: false, turnId: 't1', reason: 'answer' } as const
  await $.turn.complete(end)
  await $.turn.complete({ ...end, turnId: 't2' })
  expect(ran).toEqual(['reload-plugins'])
})

test('a reload that finds the pane up starts its refresh again; one without the pane opens nothing', async ($, on) => {
  mock.clock(on)
  let up = false
  let opened = 0
  on('ui.panes', async () => ({ value: up ? [{ id: 'coordinator', title: 'Coordinator', isShown: true, isFocused: false, isPlaced: true }] : [] }))
  on('ui.open', async () => {
    opened++
    return { value: { isPlaced: true } }
  })
  on('process.run', async () => ({ value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('session.start', async (_, e) => ({ cwd: e.cwd }))
  on('tool.register', async (_, e) => ({ value: { tool: e.name } }))
  on('command.register', async (_, e) => ({ value: { command: e.name } }))
  const start = { cwd: '/work', surface: 'terminal', isInteractive: true } as const
  await $.session.start(start)
  expect(opened).toBe(0)
  up = true
  await $.session.start(start)
  expect(opened).toBe(1)
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' }) // joins the sweep the open started
  await ui.unmount()
})

test('a failed /reload-plugins says so and names the command to run', async ($, on) => {
  on('command.run', { command: 'reload-plugins' }, async () => {
    throw new Error('busy')
  })
  on('turn.complete', async () => ({ text: 'done' }))
  await $.tool.call({ tool: 'mcp__session-orchestration__reload_plugins' })
  const r = await $.turn.complete({ answer: '', durationMs: 1, isAborted: false, turnId: 't1', reason: 'answer' })
  expect(r.text).toMatch(/^done\n\nReloading plugins failed \(.*\)\. Run \/reload-plugins\.$/)
})

test('a /reload-plugins the host refuses in its text is a failure; any other text is not', async ($, on) => {
  let text = "/reload-plugins isn't available over a remote connection in this session."
  on('command.run', { command: 'reload-plugins' }, async () => ({ text }))
  on('turn.complete', async () => ({ text: 'done' }))
  const end = { answer: '', durationMs: 1, isAborted: false, turnId: 't1', reason: 'answer' } as const
  await $.tool.call({ tool: 'mcp__session-orchestration__reload_plugins' })
  expect((await $.turn.complete(end)).text).toBe(`done\n\nReloading plugins failed (${text}). Only a new session has the new version.`)
  text = "Reloaded: 3 plugins. A server isn't available."
  await $.tool.call({ tool: 'mcp__session-orchestration__reload_plugins' })
  expect((await $.turn.complete({ ...end, turnId: 't2' })).text).toBe('done')
})

test('a tool the engine retracted mid-session is registered again at the turn\'s end, once per retraction; none missing, nothing',async ($, on) => {
  const all = ['open_pane', 'ask_approval', 'cancel_approval', 'phone_setup', 'phone_answers', 'reload_plugins', 'name_session', 'hand_command', 'reply']
  let listed = all
  const registered: string[] = []
  on('tool.list', async () => ({ value: listed.map(n => ({ name: `mcp__session-orchestration__${n}`, description: '', mcp: true })) }))
  let fail = false
  on('tool.register', async (_, e) => { if (fail) throw new Error('rebinding'); registered.push(e.name); return { value: { tool: e.name } } })
  on('turn.complete', async () => ({ text: '' }))
  const end = { answer: '', durationMs: 1, isAborted: false, turnId: 't1', reason: 'answer' } as const
  await $.turn.complete(end)
  expect(registered).toEqual([])
  listed = all.filter(n => n !== 'reply')
  await $.turn.complete({ ...end, turnId: 't2' })
  expect(registered).toEqual(['reply'])
  await $.turn.complete({ ...end, turnId: 't3' }) // still missing (a deny rule): not every turn
  expect(registered).toEqual(['reply'])
  listed = all
  await $.turn.complete({ ...end, turnId: 't4' })
  listed = all.filter(n => n !== 'reply')
  await $.turn.complete({ ...end, turnId: 't5' })
  expect(registered).toEqual(['reply', 'reply'])
  listed = all.filter(n => n !== 'hand_command')
  fail = true
  await $.turn.complete({ ...end, turnId: 't6' }) // the register failed: tried again the next turn
  fail = false
  await $.turn.complete({ ...end, turnId: 't7' })
  expect(registered).toEqual(['reply', 'reply', 'hand_command'])
})

test('usage names: fixed words lib.sh usage accepts', () => {
  const names = [...Object.values(BUILTIN_KEYS), ...USAGE_EXTRA, ...USAGE_SECTIONS.flatMap(s => [`fold ${s}`, `unfold ${s}`, `card ${s}`])].map(usageName)
  expect([...GROUPS, RESOLVED, STALE, STALE_ITEMS, OTHER_PROJECTS, OTHER, LEFTOVERS, SENT, REPORT_PAGES].filter(s => !USAGE_SECTIONS.includes(s))).toEqual([])
  expect(usageName('Attach in tab')).toBe('attach-in-tab')
  expect(names.every(n => /^[a-z0-9-]{1,40}$/.test(n))).toBe(true)
})

test('open_pane refuses in a sub-coordinator (context-watch\'s .kind says subcoordinator)', async ($, on) => {
  mock.env(on, { HOME: '/h' })
  on('session.id', async () => ({ value: 'sess-s' }))
  const read: string[] = []
  on('fs.read', async (_, e) => {
    read.push(e.path)
    return { value: 'subcoordinator PROJ-123 - 145000 170000 \n' }
  })
  let opened = 0
  on('ui.open', async () => {
    opened++
    return { value: { isPlaced: true } }
  })
  const r = await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  expect(r.deny).toBe('open_pane: a sub-coordinator has no pane: queue asks with ask_approval; the parent\'s pane shows them.')
  expect([read, opened]).toEqual([['/h/.cache/session-status/handoff-sess-s.kind'], 0])
})

test('a message from another session stamps .msg for the reply card; an agent\'s does not', async ($, on) => {
  mock.env(on, { HOME: '/h' })
  on('session.id', async () => ({ value: 'sess-1' }))
  on('session.receive', async (_, e) => ({ text: e.text }))
  const wrote: string[] = []
  on('fs.write', async (_, e) => {
    wrote.push(e.path)
    return { value: undefined }
  })
  const r = await $.session.receive({ origin: { kind: 'peer' }, text: 'status?' })
  expect(r).toEqual({ text: 'status?' })
  await $.session.receive({ origin: { kind: 'peer' }, text: 'stop', agentId: 'a1' })
  await $.session.receive({ origin: { kind: 'bridge' }, text: 'hi' })
  expect(wrote).toEqual(['/h/.cache/session-status/handoff-sess-1.msg'])
  await $.session.receive({ origin: { kind: 'peer-send-message' }, text: 'report?' }) // SendMessage's notification form
  expect(wrote).toEqual(['/h/.cache/session-status/handoff-sess-1.msg', '/h/.cache/session-status/handoff-sess-1.msg'])
})

test('the .msg stamp follows XDG_CACHE_HOME, and a failed write still delivers', async ($, on) => {
  mock.env(on, { HOME: '/h', XDG_CACHE_HOME: '/c' })
  on('session.id', async () => ({ value: 'sess-2' }))
  on('session.receive', async (_, e) => ({ text: e.text }))
  const wrote: string[] = []
  on('fs.write', async (_, e) => {
    wrote.push(e.path)
    throw new Error('read-only')
  })
  expect(await $.session.receive({ origin: { kind: 'peer' }, text: 'go' })).toEqual({ text: 'go' })
  expect(wrote).toEqual(['/c/session-status/handoff-sess-2.msg'])
})

test('reply answers the from it is given, else tries the live coordinators the project root lists, newest first', async ($, on) => {
  on('session.cwd', async () => ({ value: '/work/proj/.claude/worktrees/PROJ-1/sub' }))
  on('session.id', async () => ({ value: 'sess-3' }))
  let coords = 'proj-coordinator\nold-coordinator\n'
  let inbox = { exitCode: 3, stdout: '', stderr: '' } // no replies folder: the inbox takes nothing
  const ran: unknown[] = [], queued: unknown[] = []
  on('process.run', async (_, e) => {
    if (e.argv[3] === 'add') {
      queued.push([e.argv.slice(2), e.init?.cwd, e.init?.stdin, e.init?.env?.CLAUDE_CODE_SESSION_ID])
      return { value: { ...inbox, isStdoutTruncated: false, isStderrTruncated: false } }
    }
    ran.push([e.argv.slice(2), e.init?.cwd, e.init?.env?.CLAUDE_CODE_SESSION_ID])
    return { value: { exitCode: 0, stdout: coords, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  let live = ['old-coordinator', 'uds:/tmp/w.sock']
  const sent: string[] = []
  on('session.send', async (_, e) => {
    sent.push(`${e.to}: ${e.text}`)
    return live.includes(e.to) ? { isDelivered: true } : { isDelivered: false, reason: 'no session by that name' }
  })
  const reply = (input: Record<string, unknown>) => $.tool.call({ tool: 'mcp__session-orchestration__reply', ...input })
  expect((await reply({ text: ' ' })).deny).toBe('reply needs text.')
  expect((await reply({ text: 'PROJ-1 accepted', to: 'uds:/tmp/w.sock' })).result).toBe('Sent to uds:/tmp/w.sock.')
  expect(ran).toEqual([]) // an answer needs no lookup
  expect((await reply({ text: 'PROJ-1 · b · coding' })).result).toBe('Sent to old-coordinator.')
  expect(ran).toEqual([[['coord', 'live'], '/work/proj', 'sess-3']]) // the worker itself left out
  live = []
  expect((await reply({ text: 'PROJ-1 · b · blocked' })).deny).toBe('reply: not delivered (proj-coordinator: no session by that name; old-coordinator: no session by that name). The replies file is your report.')
  coords = ''
  expect((await reply({ text: 'PROJ-1 · b · idle' })).deny).toBe('reply: no coordinator of this project is running and the coordinator inbox took nothing (no replies folder?). Pass to, or the replies file is your report.')
  // with a replies folder, no live coordinator (none, mid-handover, another account): the coordinator inbox
  inbox = { exitCode: 0, stdout: '/work/docs/replies/coordinator-inbox.md #2\n', stderr: '' }
  expect((await reply({ text: 'PROJ-1 · b · idle' })).result).toBe('Queued, no coordinator live: it is in /work/docs/replies/coordinator-inbox.md #2, which the coordinator reads. Don\'t send it again.')
  expect((await reply({ text: 'PROJ-1 · b · done', to: 'proj-coordinator' })).result).toBe('Queued, no coordinator live (proj-coordinator: no session by that name): it is in /work/docs/replies/coordinator-inbox.md #2, which the coordinator reads. Don\'t send it again.')
  // an answer to a worker never goes to the coordinator inbox
  expect((await reply({ text: 'PROJ-2 go', to: 'PROJ-2-x' })).deny).toBe('reply: not delivered (PROJ-2-x: no session by that name). The replies file is your report.')
  // another project's coordinator, asleep: session-status --to queues it in that project's inbox, or says why not
  inbox = { exitCode: 2, stdout: '', stderr: 'only this project\'s coordinator writes to another project\'s inbox\n' }
  expect((await reply({ text: 'ask', to: 'other-coordinator' })).deny).toBe('reply: not delivered (other-coordinator: no session by that name; not queued: only this project\'s coordinator writes to another project\'s inbox). The replies file is your report.')
  const add = (to?: string) => ['inbox', 'add', ...(to ? ['--to', to] : []), 'sess-3']
  expect(queued).toEqual([[add(), '/work/proj', 'PROJ-1 · b · blocked', 'sess-3'], [add(), '/work/proj', 'PROJ-1 · b · idle', 'sess-3'],
    [add(), '/work/proj', 'PROJ-1 · b · idle', 'sess-3'], [add('proj-coordinator'), '/work/proj', 'PROJ-1 · b · done', 'sess-3'],
    [add('other-coordinator'), '/work/proj', 'ask', 'sess-3']])
  expect(sent).toEqual(['uds:/tmp/w.sock: PROJ-1 accepted', 'proj-coordinator: PROJ-1 · b · coding', 'old-coordinator: PROJ-1 · b · coding',
    'proj-coordinator: PROJ-1 · b · blocked', 'old-coordinator: PROJ-1 · b · blocked', 'proj-coordinator: PROJ-1 · b · done', 'PROJ-2-x: PROJ-2 go', 'other-coordinator: ask'])
})

test('reply with hold waits in the inbox for the coordinator\'s watcher, and goes now when none runs', async ($, on) => {
  on('session.cwd', async () => ({ value: '/work/proj' }))
  on('session.id', async () => ({ value: 'sess-3' }))
  let held = { exitCode: 0, stdout: '/work/docs/replies/coordinator-inbox.md #4\n', stderr: '' }
  const added: unknown[] = []
  on('process.run', async (_, e) => {
    if (e.argv[3] === 'add') {
      added.push([e.argv.slice(2), e.init?.stdin])
      return { value: { ...held, isStdoutTruncated: false, isStderrTruncated: false } }
    }
    return { value: { exitCode: 0, stdout: 'proj-coordinator\n', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  const sent: string[] = []
  on('session.send', async (_, e) => {
    sent.push(`${e.to}: ${e.text}`)
    return { isDelivered: true }
  })
  const reply = (input: Record<string, unknown>) => $.tool.call({ tool: 'mcp__session-orchestration__reply', ...input })
  expect((await reply({ text: 'x', hold: 'yes' })).deny).toBe('reply: hold is true or false.')
  expect((await reply({ text: 'x', hold: true, to: 'proj-coordinator' })).deny).toBe('reply: hold is for an unasked report to the coordinator: leave to out, or drop hold.')
  expect((await reply({ text: 'PROJ-1 · b · idle', hold: true })).result).toBe('Held in /work/docs/replies/coordinator-inbox.md #4: it reaches the coordinator with its next prompt, or with the others held meanwhile once the first has waited events.batch_s (15 min). Don\'t send it again.')
  // a plain done with a `Blocker: none` line is held too
  expect((await reply({ text: 'Done: PR #3 merged.\nBlocker: none.', hold: true })).result).toMatch(/^Held in /)
  expect((await reply({ text: 'Done: PR #3 merged.\n**Blocker:** _none_', hold: true })).result).toMatch(/^Held in /)
  expect(sent).toEqual([])
  // never held, whatever hold says: sent now, with the reason; the inbox not asked
  const now = async (text: string, why: string) =>
    expect((await reply({ text, hold: true })).result).toBe(`Sent to proj-coordinator. Sent now, not held: ${why}.`)
  await now('PROJ-1 · b · blocked\nwaiting on CI access', 'it is blocked')
  await now('Done with the fix.\nBlocker: the token has expired', 'it is blocked')
  await now('Needs your approval: merge #12?\nIt is green.', 'it opens with "needs your approval"')
  await now('Worked through the list.\nHanding over to PROJ-1-next: context full.', 'it opens with "handing over"')
  await now('**Decision**: A or B?', 'it opens with "decision"')
  await now('Done: x\n**Blocker:** nonexistent token', 'it is blocked')
  // the status in report, text a short note: still sent now
  expect((await reply({ text: 'Report updated.', report: 'PROJ-1 · b · blocked\nBlocker: CI token expired', hold: true })).result)
    .toBe('Sent to proj-coordinator. Sent now, not held: it is blocked. Report written to proj-coordinator.')
  expect(sent.length).toBe(7)
  sent.length = 0
  // no watcher running (exit 4): sent now
  held = { exitCode: 4, stdout: '', stderr: 'no coordinator watcher running: send it now' }
  expect((await reply({ text: 'PROJ-1 · b · done', hold: true })).result).toBe('Sent to proj-coordinator.')
  expect(added).toEqual([[['inbox', 'add', '--hold', 'sess-3'], 'PROJ-1 · b · idle'], [['inbox', 'add', '--hold', 'sess-3'], 'Done: PR #3 merged.\nBlocker: none.'],
    [['inbox', 'add', '--hold', 'sess-3'], 'Done: PR #3 merged.\n**Blocker:** _none_'],
    [['inbox', 'add', '--hold', 'sess-3'], 'PROJ-1 · b · done']])
  expect(sent).toEqual(['proj-coordinator: PROJ-1 · b · done'])
})

test('the model\'s SendMessage by a name the engine refused goes to the socket of the one session under another account carrying it', async ($, on) => {
  on('session.cwd', async () => ({ value: '/work/proj/.worktrees/PROJ-1' }))
  // --address NAME --other: other-coord lives under another account, here-coord under this one (exit 4), down a
  // failed listing (exit 3), anyone else nobody's (exit 2).
  const asked: unknown[] = []
  const exits: Record<string, [number, string]> = { 'other-coord': [0, ''], 'here-coord': [4, 'here-coord is live under this account'],
    down: [3, 'an account\'s session listing failed, so who carries down is unknown: try again'],
    'lap-coordinator': [5, 'lap-coordinator is your coordinator on another computer: SendMessage reaches it only while this session is connected to Remote Control (/remote-control)'] }
  on('process.run', async (_, e) => {
    asked.push([e.argv.slice(2), e.init?.cwd])
    const [rc, err] = exits[String(e.argv[4])] ?? [2, `no live session ${e.argv[4]} in any listed account`]
    return { value: { exitCode: rc, stdout: rc ? '' : 'uds:/tmp/cc-socks/42.sock\n', stderr: `${err}\n`, isStdoutTruncated: false, isStderrTruncated: false } }
  })
  const sent: string[] = []
  let up = true
  on('session.send', async (_, e) => {
    sent.push(e.to)
    if (e.to === 'mine') return { isDelivered: true }
    return e.to.startsWith('uds:') && up ? { isDelivered: true } : { isDelivered: false, reason: 'nobody by that name' }
  })
  const send = (to: string, kind: 'model' | 'plugin' = 'model') =>
    $.session.send({ to, text: 'hi', origin: kind === 'model' ? { kind } : { kind, name: 'x' } })
  expect(await send('mine')).toEqual({ isDelivered: true }) // delivered by name: nothing asked
  expect(asked).toEqual([])
  expect(await send('other-coord')).toEqual({ isDelivered: true })
  expect(asked).toEqual([[['session', 'address', 'other-coord', '--other'], '/work/proj']])
  expect(await send('here-coord')).toEqual({ isDelivered: false, reason: 'nobody by that name' })
  expect(await send('nobody')).toEqual({ isDelivered: false, reason: 'nobody by that name' })
  expect(await send('down')).toEqual({ isDelivered: false, reason: 'nobody by that name; under another account: an account\'s session listing failed, so who carries down is unknown: try again' })
  // a remote.tsv name (exit 5): why, without the other-account framing
  expect(await send('lap-coordinator')).toEqual({ isDelivered: false, reason: 'nobody by that name; lap-coordinator is your coordinator on another computer: SendMessage reaches it only while this session is connected to Remote Control (/remote-control)' })
  // an address and a plugin's send pass as they came, unasked
  await send('uds:/tmp/cc-socks/7.sock'); await send('gone', 'plugin')
  // a Remote Control or cloud session's id, refused: the engine's answer as it came, unasked
  expect(await send('session_01ShfF3a6rxrqysVCp7fzgiV')).toEqual({ isDelivered: false, reason: 'nobody by that name' })
  expect(asked.length).toBe(5)
  up = false
  expect(await send('other-coord')).toEqual({ isDelivered: false, reason: 'other-coord, live under another account at uds:/tmp/cc-socks/42.sock: nobody by that name' })
  expect(sent).toEqual(['mine', 'other-coord', 'uds:/tmp/cc-socks/42.sock', 'here-coord', 'nobody', 'down', 'lap-coordinator',
    'uds:/tmp/cc-socks/7.sock', 'gone', 'session_01ShfF3a6rxrqysVCp7fzgiV', 'other-coord', 'uds:/tmp/cc-socks/42.sock'])
})

test('reply with report writes it to the replies file first; not written, nothing is sent', async ($, on) => {
  on('session.cwd', async () => ({ value: '/work/proj/.worktrees/PROJ-1' }))
  on('session.id', async () => ({ value: 'sess-3' }))
  let file = { exitCode: 0, stdout: '/work/docs/replies/PROJ-1-fix.md\n', stderr: '' }
  const filed: unknown[] = []
  let checked: string[] = []
  on('process.run', async (_, e) => {
    if (e.argv[1] === '-c') checked = e.argv.slice(4)
    if (e.argv[3] === 'file') filed.push([e.argv.slice(2), e.init?.cwd, e.init?.stdin])
    const r = e.argv[3] === 'file' ? file : { exitCode: 0, stdout: 'proj-coordinator\n', stderr: '' }
    return { value: { ...r, isStdoutTruncated: false, isStderrTruncated: false } }
  })
  const sent: string[] = []
  on('session.send', async (_, e) => { sent.push(e.text); return { isDelivered: true } })
  const reply = (input: Record<string, unknown>) => $.tool.call({ tool: 'mcp__session-orchestration__reply', ...input })
  expect((await reply({ text: 'PROJ-1 · b · coding', report: ' ' })).deny).toBe('reply: report, when given, is the report text.')
  expect((await reply({ text: 'PROJ-1 · b · coding', report: '# PROJ-1\nfull report' })).result)
    .toBe('Sent to proj-coordinator. Report written to /work/docs/replies/PROJ-1-fix.md.')
  expect(filed).toEqual([[['report', 'file', 'sess-3'], '/work/proj', '# PROJ-1\nfull report']])
  await reply({ text: 'PROJ-1 · b · coding', report: 'r', key: 'PROJ-1' })
  expect(filed.at(-1)).toEqual([['report', 'file', 'sess-3', 'PROJ-1'], '/work/proj', 'r'])
  file = { exitCode: 3, stdout: '', stderr: 'no replies folder' }
  expect((await reply({ text: 'PROJ-1 · b · coding', report: 'r' })).result).toBe('Sent to proj-coordinator. No replies folder, so the report went with the message.')
  file = { exitCode: 2, stdout: '', stderr: 'session sess-3 has no name to file the report under: name_session first\n' }
  expect((await reply({ text: 'PROJ-1 · b · coding', report: 'r' })).deny)
    .toBe('reply: not sent, the report wasn\'t written (session sess-3 has no name to file the report under: name_session first). Fix that and reply again.')
  expect(sent).toEqual(['PROJ-1 · b · coding', 'PROJ-1 · b · coding', 'PROJ-1 · b · coding\n\nr'])
  // done report: the paths the report names are checked too
  file = { exitCode: 0, stdout: '/work/docs/replies/PROJ-1-fix.md\n', stderr: '' }
  await reply({ text: 'spike done', report: 'see /home/u/notes.md', done: 'report' })
  expect(checked).toEqual(['/home/u/notes.md'])
  // done with key and no report: the text is the report, so a new coordinator finds <KEY>.md
  expect((await reply({ text: 'PROJ-1 · b · done', done: 'report', key: 'PROJ-1' })).result)
    .toBe('Sent to proj-coordinator. Report written to /work/docs/replies/PROJ-1-fix.md.')
  expect(filed.at(-1)).toEqual([['report', 'file', '--if-none', 'sess-3', 'PROJ-1'], '/work/proj', 'PROJ-1 · b · done'])
  // a report already there is kept (exit 4); no replies folder: the text isn't sent twice; a failed filing still sends
  file = { exitCode: 4, stdout: '/work/docs/replies/PROJ-1.md\n', stderr: '' }
  expect((await reply({ text: 'PROJ-1 · b · done', done: 'report', key: 'PROJ-1' })).result).toBe('Sent to proj-coordinator.')
  file = { exitCode: 3, stdout: '', stderr: 'no replies folder' }
  await reply({ text: 'PROJ-1 · b · done', done: 'report', key: 'PROJ-1' })
  expect(sent.at(-1)).toBe('PROJ-1 · b · done')
  file = { exitCode: 2, stdout: '', stderr: 'key "a#3": letters only' }
  expect((await reply({ text: 'PROJ-1 · b · done', done: 'report', key: 'a#3' })).result)
    .toBe('Sent to proj-coordinator. Your done text wasn\'t filed as the report (key "a#3": letters only).')
  // no key, not done, or to a peer: nothing filed
  const n = filed.length
  await reply({ text: 'PROJ-1 · b · done', done: 'report' })
  await reply({ text: 'PROJ-1 · b · coding', key: 'PROJ-1' })
  await reply({ text: 'use branch X', done: 'report', key: 'PROJ-1', to: 'PROJ-2-other' })
  expect(filed.length).toBe(n)
})

test('reply done report refuses a report page retro.py didn\'t render, and opens none', async ($, on) => {
  on('session.cwd', async () => ({ value: '/work/proj' }))
  on('session.id', async () => ({ value: 'sess-4' }))
  mock.env(on, { HOME: '/h' })
  const files = new Map<string, string>()
  on('fs.read', async (_, e) => {
    const v = files.get(e.path)
    if (v === undefined) throw new Error('ENOENT')
    // As the engine: a read over 4 MiB rejects.
    if (v.length > 4 * 1024 * 1024) throw new Error('over 4 MiB')
    return { value: v }
  })
  on('fs.write', async (_, e) => { files.set(e.path, e.text); return { value: undefined } })
  const opened: string[] = []
  on('process.run', async (_, e) => {
    if (e.argv[1] === '-c' && /\bopen\b/.test(String(e.argv[2]))) opened.push(String(e.argv[4]))
    if (e.argv[1] === '-c' && /^head -c/.test(String(e.argv[2]))) {
      const v = files.get(String(e.argv[4]))
      const h = v === undefined ? { exitCode: 1, stdout: '', stderr: 'No such file or directory' } : { exitCode: 0, stdout: v.slice(0, 4096), stderr: '' }
      return { value: { ...h, isStdoutTruncated: false, isStderrTruncated: false } }
    }
    const r = { exitCode: 0, stdout: e.argv[3] === 'live' ? 'proj-coordinator\n' : '', stderr: '' }
    return { value: { ...r, isStdoutTruncated: false, isStderrTruncated: false } }
  })
  const sent: string[] = []
  on('session.send', async (_, e) => { sent.push(e.text); return { isDelivered: true } })
  const reply = (text: string) => $.tool.call({ tool: 'mcp__session-orchestration__reply', text, done: 'report' })
  const mark = '<meta name=generator content=retro.py>'
  // A page with its .md beside it and another renderer's head (pandoc's, or none) is refused before anything opens or
  // is sent; one with no .md (a cited source file) isn't checked.
  for (const p of ['/home/u/r', '/h/x/s']) files.set(`${p}.md`, '# R')
  files.set('/home/u/r.html', '<meta name="generator" content="pandoc">')
  files.set('/h/x/s.html', '')
  expect((await reply('audit done: /home/u/r.html and ~/x/s.html, see /home/u/repo/index.html')).deny).toContain('/home/u/r.html, ~/x/s.html wasn\'t made by retro.py html (no generator mark')
  expect([opened.length, sent.length]).toEqual([0, 0])
  // A page it can't read is said so, not called unmarked.
  files.set('/home/u/r.html', mark)
  files.delete('/h/x/s.html')
  expect((await reply('audit done: /home/u/r.html and ~/x/s.html')).deny).toContain('couldn\'t read ~/x/s.html (No such file or directory)')
  // A marked page over 4 MiB (screenshots inline) passes: only its head is read.
  files.set('/h/x/s.html', mark + 'x'.repeat(5 * 1024 * 1024))
  // Marked, it is sent as written and opens nothing: the coordinator opens each page, once.
  await reply('audit done: /home/u/r.html and ~/x/s.html, notes /home/u/n.md')
  expect(sent.at(-1)).toBe('audit done: /home/u/r.html and ~/x/s.html, notes /home/u/n.md')
  expect(opened).toEqual([])
})

test('reply with artifact records the page first and links it; not recorded, nothing is sent', async ($, on) => {
  on('session.cwd', async () => ({ value: '/work/proj/.worktrees/PROJ-1' }))
  on('session.id', async () => ({ value: 'sess-3' }))
  let rec = { exitCode: 0, stdout: '/work/docs/replies/report-artifacts.tsv\n', stderr: '' }
  const ran: unknown[] = []
  on('process.run', async (_, e) => {
    if (e.argv[3] === 'artifact') ran.push([e.argv.slice(2), e.init?.cwd])
    const r = e.argv[3] === 'artifact' ? rec : { exitCode: 0, stdout: 'proj-coordinator\n', stderr: '' }
    return { value: { ...r, isStdoutTruncated: false, isStderrTruncated: false } }
  })
  const sent: string[] = []
  on('session.send', async (_, e) => { sent.push(e.text); return { isDelivered: true } })
  const reply = (input: Record<string, unknown>) => $.tool.call({ tool: 'mcp__session-orchestration__reply', ...input })
  const url = 'https://claude.ai/code/artifact/0a1b2c3d'
  const artifact = { url, version_id: 'v-2', file: '/work/docs/replies/PROJ-1.md', kind: 'research' }
  expect((await reply({ text: 'PROJ-1 done', artifact })).deny).toBe('reply: artifact needs key, the report\'s task key.')
  expect((await reply({ text: 'PROJ-1 done', key: 'PROJ-1', artifact: { url } })).deny).toBe('reply: artifact needs url, version_id, file and kind.')
  expect((await reply({ text: 'PROJ-1 done', key: 'PROJ-1', artifact })).result).toBe('Sent to proj-coordinator. Page recorded.')
  expect(ran).toEqual([[['report', 'artifact', 'sess-3', 'PROJ-1', 'research', '/work/docs/replies/PROJ-1.md', url, 'v-2'], '/work/proj']])
  await reply({ text: `PROJ-1 done: ${url}`, key: 'PROJ-1', artifact })
  rec = { exitCode: 2, stdout: '', stderr: '--report-artifact: x isn\'t a claude.ai artifact link\n' }
  expect((await reply({ text: 'PROJ-1 done', key: 'PROJ-1', artifact })).deny)
    .toBe('reply: not sent, the page wasn\'t recorded (--report-artifact: x isn\'t a claude.ai artifact link). Fix that and reply again.')
  expect(sent).toEqual([`PROJ-1 done\nPage: ${url}`, `PROJ-1 done: ${url}`])
})

test('Report pages: a row\'s card links its page', async ($, on) => {
  mock.clock(on)
  const url = 'https://claude.ai/code/artifact/0a1b2c3d'
  const item = `PROJ-1 · research · Retry limits · ${url} · ~/.claude`
  sweep(on, `${STATUS}\n${REPORT_PAGES}:\n  * ${item}`)
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  expect((await ui.find({ type: 'Button', key: 'sec-Report pages' }))?.text).toMatch(/REPORT PAGES 1 /)
  await ui.press({ key: `${REPORT_PAGES}-${item}` })
  expect((await ui.find({ type: 'Link', text: 'Open the page' }))?.props.href).toBe(url)
  await ui.unmount()
})

test('a done reply is sent only once its kind holds: clean, pushed, a PR on the board without failing checks; a report\'s files exist', async ($, on) => {
  on('session.cwd', async () => ({ value: '/work/proj/.claude/worktrees/PROJ-1' }))
  on('session.id', async () => ({ value: 'sess-3' }))
  let porcelain = { exitCode: 0, stdout: ' M a.ts\n?? b.ts\n' }
  let ahead = { exitCode: 0, stdout: '0\n' }
  let forkHead = ''
  const row = (extra: string, title = 'Fix', status = 'In review') => `PROJ-1    ${status.padEnd(14)} ${extra} | wt dirty:0 unpushed:0 | sess:"x" working | ${title}\n`
  let board = row('-')
  const ran: unknown[] = []
  let checked: string[] = []
  on('process.run', async (_, e) => {
    const a = e.argv
    ran.push([a[0] === 'bash' && a[1] !== '-c' ? a.slice(2) : a.slice(0, 3), e.init?.cwd])
    if (a[1] === '-c') checked = a.slice(4)
    const r = a[0] === 'git' ? (a[1] === 'status' ? porcelain : a[1] === 'rev-parse' ? { exitCode: 0, stdout: 'abc\n' } : ahead)
      : a[0] === 'gh' ? { exitCode: 0, stdout: `${forkHead}\n` }
      : a[2] === LINK_FREE ? { exitCode: 0, stdout: a.slice(4).filter(p => p === 'node_modules').map(p => `${p}\n`).join('') }
      : a[1] === '-c' ? { exitCode: 0, stdout: a.slice(4).filter(p => p.includes('gone')).map(p => `${p}\n`).join('') }
      : { exitCode: 0, stdout: a.includes('live') ? 'proj-coordinator\n' : board }
    return { value: { ...r, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  const sent: string[] = []
  on('session.send', async (_, e) => { sent.push(e.text); return { isDelivered: true } })
  const reply = (input: Record<string, unknown>) => $.tool.call({ tool: 'mcp__session-orchestration__reply', ...input })
  expect((await reply({ text: 'PROJ-1 · b · done', done: 'yes' })).deny).toBe('reply: done is pr, pushed, report.')
  expect((await reply({ text: 'PROJ-1 · b · done', done: 'pr' })).deny).toBe('reply: not sent, done pr doesn\'t hold yet: 2 uncommitted file(s) in /work/proj/.claude/worktrees/PROJ-1: commit them; done pr needs key: the task key whose PR the board shows. Fix that and reply again (worker.md, Done).')
  // an untracked symlink (a linked node_modules) isn't uncommitted work (issue 480)
  porcelain = { exitCode: 0, stdout: '?? node_modules\n' }
  expect((await reply({ text: 'PROJ-1 · b · done', done: 'pushed' })).result).toBe('Sent to proj-coordinator.')
  expect(ran).toContainEqual([['bash', '-c', LINK_FREE], '/work/proj/.claude/worktrees/PROJ-1'])
  porcelain = { exitCode: 0, stdout: '?? node_modules\n?? b.ts\n' }
  expect((await reply({ text: 'PROJ-1 · b · done', done: 'pushed' })).deny).toContain(': 1 uncommitted file(s)')
  porcelain = { exitCode: 0, stdout: '' }
  ahead = { exitCode: 0, stdout: '2\n' }
  expect((await reply({ text: 'PROJ-1 · b · done', done: 'pushed' })).deny).toBe('reply: not sent, done pushed doesn\'t hold yet: 2 commit(s) not pushed: push them. Fix that and reply again (worker.md, Done).')
  expect(ran).toContainEqual([['git', 'rev-list', '--count'], '/work/proj/.claude/worktrees/PROJ-1']) // on no remote, not @{u}
  expect((await reply({ text: 'PROJ-1 · b · done', done: 'pr', key: 'PROJ-1' })).deny).toContain('2 commit(s) not pushed')
  // a fork PR's head: HEAD is an open PR's headRefOid, though no remote has it
  forkHead = 'abc'; board = row('app#3 OPEN')
  expect((await reply({ text: 'PROJ-1 · b · done', done: 'pr', key: 'PROJ-1' })).result).toStartWith('Sent to proj-coordinator.')
  expect((await reply({ text: 'PROJ-1 · b · done', done: 'pushed' })).deny).toContain('not pushed')
  expect(ran).toContainEqual([['gh', 'pr', 'view'], '/work/proj/.claude/worktrees/PROJ-1'])
  forkHead = ''; board = row('-')
  ahead = { exitCode: 0, stdout: '0\n' }
  expect((await reply({ text: 'PROJ-1 · b · done', done: 'pushed' })).result).toBe('Sent to proj-coordinator.')
  expect((await reply({ text: 'PROJ-1 · b · done', done: 'pr', key: 'PROJ-1' })).deny).toContain('the board shows no PR for PROJ-1 (swarm status PROJ-1)')
  expect(ran).toContainEqual([['status', 'PROJ-1'], '/work/proj']) // the board from the project root
  // worktree: git runs there, for a session whose cwd isn't the task's worktree
  ran.length = 0
  await reply({ text: 'PROJ-1 · b · done', done: 'pushed', worktree: '/work/proj/.worktrees/PROJ-1' })
  expect(ran[0]).toEqual([['git', 'status', '--porcelain'], '/work/proj/.worktrees/PROJ-1'])
  board = row('app#3 OPEN CI-FAILED CONFLICT')
  expect((await reply({ text: 'PROJ-1 · b · done', done: 'pr', key: 'PROJ-1' })).deny).toBe('reply: not sent, done pr doesn\'t hold yet: its PR\'s checks are failing: fix them and push; its PR has a merge conflict: rebase and push. Fix that and reply again (worker.md, Done).')
  board = row('app#3 OPEN CI-FAILED (PRs as of 10:15)')
  expect((await reply({ text: 'PROJ-1 · b · done', done: 'pr', key: 'PROJ-1' })).deny).toContain('fix them and push (the board\'s PR words are from 10:15: if fixed since, say so and reply without done)')
  // The words count only in EXTRA (not the title), a merged PR's are past, and a board without an adapter shows no PR.
  for (const b of [row('app#3 OPEN no-human-approval', 'Fix CONFLICT and CI-FAILED words'), row('app#3 MERGED CI-FAILED'), row('', 'Fix', '-')]) {
    board = b
    expect((await reply({ text: 'PROJ-1 · b · PR #3 open', done: 'pr', key: 'PROJ-1' })).result).toStartWith('Sent to proj-coordinator. Report written to')
  }
  // A report: no git, only the files it names (with an extension; a :LINE dropped), checked from the project root.
  porcelain = { exitCode: 128, stdout: '' }
  expect((await reply({ text: 'spike · - · idle\nDone: /home/u/replies/spike.md:12 and /home/u/replies/gone.md.', done: 'report' })).deny).toBe('reply: not sent, done report doesn\'t hold yet: /home/u/replies/gone.md doesn\'t exist. Fix that and reply again (worker.md, Done).')
  expect(ran.at(-1)).toEqual([['bash', '-c', 'for p; do [ -e "${p/#\\~/$HOME}" ] || echo "$p"; done'], '/work/proj'])
  expect(checked).toEqual(['/home/u/replies/spike.md', '/home/u/replies/gone.md'])
  expect((await reply({ text: 'spike · - · idle\nDone: run /reload-plugins, GET /api/v1/users, see https://x.io/a.md and ~/r/spike.md, and/or ask.', done: 'report' })).result).toBe('Sent to proj-coordinator.')
  expect(checked).toEqual(['~/r/spike.md'])
  expect((await reply({ text: 'PROJ-1 · b · done', done: 'pushed' })).deny).toContain('isn\'t a git worktree: pass worktree')
  expect(sent.length).toBe(8)
})

test('ask_approval with no pane in this session and no project store is refused: no pane would show it', async ($, on) => {
  mock.clock(on)
  on('process.run', async () => ({ value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  const r = await $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'PROJ-1', question: 'Merge?', options: ['Yes', 'No'] })
  expect(r.deny).toContain('no coordinator pane shows an ask from here')
})

test('ask_approval refuses a key that starts with another registered project\'s name, and names its coordinator', async ($, on) => {
  mock.clock(on)
  on('env.get', async (_, e) => ({ value: e.name === 'HOME' ? '/h' : undefined }))
  const wrote: string[] = []
  on('fs.read', async () => { throw new Error('ENOENT') })
  on('fs.write', async (_, e) => { wrote.push(e.path); return { value: undefined } })
  on('session.id', async () => ({ value: 'sess-c' }))
  let owner = { exitCode: 0, stdout: 'crypto_trader\tcrypto-trader-coordinator\n' }
  const asked: string[] = []
  on('process.run', async (_, e) => {
    const lib = e.argv.some(a => a.includes('foreign_owner'))
    if (lib) asked.push(e.argv.slice(-2).join(' '))
    return { value: { ...(lib ? owner : { exitCode: 0, stdout: e.argv.includes('root') ? '/work' : '' }), stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const ask = (key: string) => $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key, question: 'Merge?', options: ['Yes', 'No'] })
  const no = (await ask('crypto-trader-fix')).deny
  expect(no).toContain('crypto-trader-fix belongs to crypto_trader, another project')
  expect(no).toContain('Send the matter to crypto-trader-coordinator')
  expect(wrote.filter(p => p.includes('/asks/'))).toEqual([])
  owner = { exitCode: 1, stdout: '' } // none, the project's own, or one above or below it (lib.sh foreign_owner)
  expect((await ask('own-fix')).result).toStartWith('Queued own-fix (id ')
  expect(asked).toEqual(['crypto-trader-fix /work', 'own-fix /work'])
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS }) // lets the pane's first refresh finish in this test
  await ui.unmount()
})

test('in the hivemind app: ask_approval queues a card only with SO_APP_ASKS=1, feature asks only with SO_APP_FEATURES=1 and no release, and hand_command refuses', async ($, on) => {
  mock.clock(on)
  const env: Record<string, string> = { HOME: '/h', SO_HOST: 'app' }
  on('env.get', async (_, e) => ({ value: env[e.name] })) // live: the test changes env
  let store: string | undefined
  let full = false
  const wrote: string[] = []
  on('fs.read', async (_, e) => {
    if (!e.path.includes('/asks/') || store === undefined) throw new Error('ENOENT')
    return { value: store }
  })
  on('fs.write', async (_, e) => {
    if (full) throw new Error('disk full')
    wrote.push(e.path)
    if (e.path.includes('/asks/')) store = e.text
    return { value: undefined }
  })
  on('session.id', async () => ({ value: 'sess-c' }))
  on('session.cwd', async () => ({ value: '/work' }))
  let hosted = true
  on('process.run', async (_, e) => {
    const stdout = e.argv.includes('--check') ? 'configured: /work (work-coordinator)\n' : e.argv.includes('root') ? '/work' : ''
    const exitCode = !hosted && e.argv.some(a => a.includes('app_hosted')) ? 1 : 0
    return { value: { exitCode, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('ui.open', async () => ({ value: { isPlaced: false, reason: 'no panes' } }))
  const ask = (extra = {}) => $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'PROJ-1', question: 'Merge?', options: ['Yes', 'No'], ...extra })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' }) // checks this folder is set up (kept for the process, and the test before this one says no)
  wrote.length = 0
  store = undefined
  expect((await ask()).deny).toContain('AskUserQuestion')
  env.SO_APP_ASKS = '0'
  expect((await ask()).deny).toContain('AskUserQuestion')
  env.SO_APP_ASKS = '1'
  expect((await ask({ feature: { slices: ['a'], covers: ['start'], days: 7 } })).deny).toContain('AskUserQuestion')
  env.SO_APP_FEATURES = '0'
  expect((await ask({ feature: { slices: ['a'], covers: ['start'], days: 7 } })).deny).toContain('AskUserQuestion')
  env.SO_APP_FEATURES = '1'
  env.SO_APP_ASKS = '0'
  expect((await ask({ feature: { slices: ['a'], covers: ['start'], days: 7 } })).deny).toContain('AskUserQuestion')
  env.SO_APP_ASKS = '1'
  expect((await ask({ feature: { slices: ['proj-shop-c1'], covers: ['start', 'land', 'release'], days: 7 } })).deny).toMatch(/doesn't cover release/)
  expect((await ask({ feature: { slices: ['proj-shop-c1'], covers: ['release'] } })).deny).toMatch(/doesn't cover release/)
  expect((await ask({ key: 'settings-12345678' })).deny).toContain('start_session') // --set needs a pane click's grant
  const hand = () => $.tool.call({ tool: 'mcp__session-orchestration__hand_command', key: 'PROJ-1', command: 'plugin-release x', what: 'Releases it' })
  expect((await hand()).deny).toContain('`! <command>` line')
  env.SO_APP_COMMANDS = '0'
  expect((await hand()).deny).toContain('`! <command>` line')
  expect(wrote).toEqual([]) // every refusal stored nothing
  hosted = false // a claude an app session started from Bash inherits the variables: it isn't the app's
  expect((await hand()).result).toStartWith('Handed to the user in the coordinator pane')
  hosted = true
  expect((await ask()).result).toStartWith('Queued PROJ-1 (id 1): the app shows it as a card; the answer arrives as a message.')
  expect((await ask()).result).toStartWith('Re-queued PROJ-1 (id 1)')
  expect(parseAsks(store ?? '')?.map(a => [a.id, a.key, a.question])).toEqual([['1', 'PROJ-1', 'Merge?']])
  // With SO_APP_FEATURES=1, a feature ask without release is queued with covers ordered and default days filled in.
  const feat = await ask({ key: 'proj-shop', question: 'Approve the proj-shop feature?', options: ['Yes, approve proj-shop', 'No'], details: '- c1\n- c2', feature: { slices: ['proj-shop-c1', 'proj-shop-c2'], covers: ['land', 'start'] } })
  expect(feat.result).toStartWith('Queued proj-shop (id 2): the app shows it as a card; the answer arrives as a message.')
  expect(parseAsks(store ?? '')?.find(a => a.key === 'proj-shop')).toMatchObject({
    id: '2', key: 'proj-shop', question: 'Approve the proj-shop feature?', options: ['Yes, approve proj-shop', 'No'],
    details: '- c1\n- c2', feature: { slices: ['proj-shop-c1', 'proj-shop-c2'], covers: ['start', 'land'], days: 7 },
  })
  // Outside the app, release in covers is still allowed.
  hosted = false
  expect((await ask({ key: 'PROJ-2', question: 'Ship PROJ-2?', feature: { slices: ['proj-2-c1'], covers: ['release'], days: 7 } })).result).toStartWith('Queued PROJ-2 (id 3)')
  hosted = true
  full = true
  expect((await ask({ question: 'Another?' })).deny).toContain("couldn't be saved (")
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS }) // lets the pane's first refresh finish in this test
  await ui.unmount()
})

test('the app\'s answer line voids the grants of earlier answers for its key and writes none, only in the app\'s own prompt', async ($, on) => {
  mock.clock(on, { now: 1_000_000 })
  const env: Record<string, string> = { HOME: '/h', SO_HOST: 'app' }
  on('env.get', async (_, e) => ({ value: env[e.name] })) // live: the test changes env
  on('session.id', async () => ({ value: 'sess-c' }))
  const dir = '/h/.cache/session-status/grants'
  const grants = new Map<string, string>()
  const all = [['act-1', 'fix-it', 'merge a#1'], ['act-2', 'fix-it', 'delete b'], ['act-3', 'work-fix-it', 'merge a#1'], ['act-4', 'PROJ-2', 'merge a#2'], ['land-5', 'fix-it', '']] as const
  const wrote: string[] = []
  const got: string[] = []
  let hosted = true
  on('prompt.submit', async (_, e) => { got.push(e.text); return { text: e.text } })
  on('process.run', async (_, e) => {
    if (e.argv.includes('rm -f "$@"')) e.argv.slice(e.argv.indexOf('_') + 1).forEach(p => grants.delete(p))
    return { value: { exitCode: !hosted && e.argv.some(a => a.includes('app_hosted')) ? 1 : 0, stdout: e.argv.includes('root') ? '/x/work' : '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('fs.write', async (_, e) => { wrote.push(e.path); return { value: undefined } })
  on('fs.exists', async (_, e) => ({ value: e.path === dir }))
  on('fs.list', async (_, e) => ({ value: e.path !== dir ? [] : [...grants.keys()].map(p => ({ name: p.slice(dir.length + 1), kind: 'file' as const, size: 1, mtimeMs: 0, isLink: false })) }))
  on('fs.read', async (_, e) => {
    const t = e.path.includes('/asks/') ? JSON.stringify([{ id: '7', key: 'fix-it', question: 'Merge it?', options: ['Yes', 'No'], at: 1, action: 'merge a#1' }]) : grants.get(e.path)
    if (t === undefined) throw new Error('ENOENT')
    return { value: t }
  })
  const line = (option: string, id = '7') => `Answer to your ask fix-it (id ${id}), clicked in the app: ${option}. Asked: Merge it?`
  const send = async (text: string, kind: 'sdk' | 'peer' | 'composer' = 'sdk') => {
    for (const [f, key, action] of all) grants.set(`${dir}/${f}-1.json`, JSON.stringify({ kind: f.startsWith('land') ? 'land' : 'action', key, action }))
    await $.prompt.submit({ text, origin: { kind }, wait: false })
    expect(got.at(-1)).toBe(text) // the prompt always goes through, unchanged
    return [...grants.keys()].map(p => p.slice(dir.length + 1, -'-1.json'.length)).sort()
  }
  const kept = ['act-1', 'act-2', 'act-3', 'act-4', 'land-5']
  expect(await send(line('No'))).toEqual(['act-4', 'land-5'])
  expect(await send(`${line('No')}\n\n[digest] x`)).toEqual(['act-4', 'land-5']) // what the app adds comes after it
  expect(await send(`[digest] w1 finished a turn: blocked\n${line('No')}`)).toEqual(kept) // a worker's words
  expect(await send(line('Yes'))).toEqual(['act-2', 'act-4', 'land-5']) // a Yes to an ask with an action: that action's only
  expect(await send(line('Yes', '9'))).toEqual(['act-4', 'land-5']) // an ask no longer known: all the key's
  expect(await send(`he said: ${line('No')}`)).toEqual(kept) // not a line of its own
  expect(await send(line('No'), 'peer')).toEqual(kept)
  expect(await send(line('No'), 'composer')).toEqual(kept)
  hosted = false
  expect(await send(line('No'))).toEqual(kept)
  hosted = true
  delete env.SO_HOST
  expect(await send(line('No'))).toEqual(kept)
  expect(wrote.filter(p => p.includes('/grants/'))).toEqual([])
})

test('the app\'s feature answer line (with Feature tail) voids the pane feature grant under its key and root', async ($, on) => {
  mock.clock(on, { now: 1_000_000 })
  const env: Record<string, string> = { HOME: '/h', SO_HOST: 'app' }
  on('env.get', async (_, e) => ({ value: env[e.name] }))
  on('session.id', async () => ({ value: 'sess-c' }))
  const dir = '/h/.cache/session-status/grants'
  const grants = new Map<string, string>()
  const wrote: string[] = []
  let asksJson: string | undefined = JSON.stringify([{
    id: '7', key: 'proj-shop', question: 'Approve the proj-shop feature?', options: ['Yes, approve proj-shop', 'No'], at: 1,
    feature: { slices: ['proj-shop-c1', 'proj-shop-c2'], covers: ['start', 'land'], days: 7 },
  }])
  on('prompt.submit', async (_, e) => ({ text: e.text }))
  on('process.run', async (_, e) => {
    if (e.argv.includes('rm -f "$@"')) e.argv.slice(e.argv.indexOf('_') + 1).forEach(p => grants.delete(p))
    return { value: { exitCode: 0, stdout: e.argv.includes('root') ? '/home/u/proj' : '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('fs.write', async (_, e) => { wrote.push(e.path); return { value: undefined } })
  on('fs.exists', async (_, e) => ({ value: e.path === dir }))
  on('fs.list', async (_, e) => ({ value: e.path !== dir ? [] : [...grants.keys()].map(p => ({ name: p.slice(dir.length + 1), kind: 'file' as const, size: 1, mtimeMs: 0, isLink: false })) }))
  on('fs.read', async (_, e) => {
    const t = e.path.includes('/asks/') ? asksJson : grants.get(e.path)
    if (t === undefined) throw new Error('ENOENT')
    return { value: t }
  })
  const seed = () => {
    grants.clear()
    grants.set(`${dir}/feat-1-1.json`, JSON.stringify({ kind: 'feature', key: 'proj-shop', root: '/home/u/proj' }))
    grants.set(`${dir}/feat-2-1.json`, JSON.stringify({ kind: 'feature', key: 'shop', root: '/home/u/proj' }))
    grants.set(`${dir}/feat-3-1.json`, JSON.stringify({ kind: 'feature', key: 'proj-other', root: '/home/u/proj' }))
    grants.set(`${dir}/feat-4-1.json`, JSON.stringify({ kind: 'feature', key: 'proj-shop', root: '/home/u/other' }))
    grants.set(`${dir}/act-5-1.json`, JSON.stringify({ kind: 'action', key: 'proj-shop', action: 'merge a#1' }))
    grants.set(`${dir}/land-6-1.json`, JSON.stringify({ kind: 'land', key: 'proj-shop' }))
  }
  const send = async (text: string, kind: 'sdk' | 'peer' = 'sdk') => {
    seed()
    await $.prompt.submit({ text, origin: { kind }, wait: false })
    return [...grants.keys()].map(p => p.slice(dir.length + 1, -'-1.json'.length)).sort()
  }
  const sample = 'Answer to your ask proj-shop (id 7), clicked in the app: Yes, approve proj-shop. Asked: Approve the proj-shop feature? Feature: start, land of proj-shop-c1, proj-shop-c2 in /home/u/proj until 2026-10-20T12:00Z'
  const noLine = sample.replace('Yes, approve proj-shop.', 'No.')
  const withdrawLine = sample.replace('Yes, approve proj-shop.', 'Withdraw.')
  const kept = ['act-5', 'feat-1', 'feat-2', 'feat-3', 'feat-4', 'land-6']
  // With the ask still in the store: Yes, No, Withdraw, typed words without a tail, and a trailing digest all void this project's pane feature grant under the key.
  expect(await send(sample)).toEqual(['feat-2', 'feat-3', 'feat-4', 'land-6'])
  expect(await send(noLine)).toEqual(['feat-2', 'feat-3', 'feat-4', 'land-6'])
  expect(await send(withdrawLine)).toEqual(['feat-2', 'feat-3', 'feat-4', 'land-6'])
  expect(await send('Answer to your ask proj-shop (id 7), clicked in the app: only c1. Asked: Approve the proj-shop feature?')).toEqual(['feat-2', 'feat-3', 'feat-4', 'land-6'])
  expect(await send(`${noLine}\n\n[digest] w1 done`)).toEqual(['feat-2', 'feat-3', 'feat-4', 'land-6'])
  // Once the app has already removed the ask from the store (e.g. after a handover): the tail alone still voids them (short key voids its prefixed full key too).
  asksJson = '[]'
  expect(await send(sample)).toEqual(['feat-2', 'feat-3', 'feat-4', 'land-6'])
  expect(await send(noLine)).toEqual(['feat-2', 'feat-3', 'feat-4', 'land-6'])
  expect(await send(noLine.replace('ask proj-shop ', 'ask shop '))).toEqual(['feat-3', 'feat-4', 'land-6'])
  // A non-feature app answer for the key, a tail for another root, or a malformed tail leaves pane feature grants intact.
  expect(await send('Answer to your ask proj-shop (id 8), clicked in the app: No. Asked: Merge it?')).toEqual(['feat-1', 'feat-2', 'feat-3', 'feat-4', 'land-6'])
  expect(await send(noLine.replace('/home/u/proj', '/home/u/other'))).toEqual(['feat-1', 'feat-2', 'feat-3', 'feat-4', 'land-6'])
  expect(await send(noLine.replace('start, land', 'land, start'))).toEqual(['feat-1', 'feat-2', 'feat-3', 'feat-4', 'land-6'])
  // Not an app prompt or not the first line: leaves everything intact.
  expect(await send(sample, 'peer')).toEqual(kept)
  expect(await send(`[digest] w1 done\n${sample}`)).toEqual(kept)
  expect(wrote.filter(p => p.includes('/grants/'))).toEqual([])
})

test('ask_approval stores still_applies trimmed on the ask, and refuses one that isn\'t a PR ref', async ($, on) => {
  mock.clock(on)
  mock.env(on, { HOME: '/h' })
  let store: string | undefined
  on('fs.read', async () => {
    if (store === undefined) throw new Error('ENOENT')
    return { value: store }
  })
  on('fs.write', async (_, e) => {
    store = e.text
    return { value: undefined }
  })
  on('session.id', async () => ({ value: 'sess-c' }))
  on('process.run', async (_, e) => {
    const stdout = e.argv.includes('--check') ? 'configured: /work (work-coordinator)\n' : e.argv.includes('root') ? '/work' : ''
    return { value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ask = (still_applies: unknown) => $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'PROJ-1', question: 'merge app#5', options: ['Yes', 'No'], still_applies })
  for (const bad of ['true', 'acme/app#5; rm -rf ~', 'app#5', 'acme/app#5\nx', 42]) expect((await ask(bad)).deny).toBe('ask_approval: still_applies is a GitHub PR, OWNER/REPO#N.')
  expect((await ask('  acme/app#5 ')).deny).toBeUndefined()
  expect(parseAsks(store ?? '[]')?.map(a => a.still_applies)).toEqual(['acme/app#5'])
  // A hand-edited store: a bad still_applies drops that field, the ask stays.
  const a = { id: '1', key: 'PROJ-1', question: 'q', options: ['Yes', 'No'], at: 1 }
  expect(parseAsks(JSON.stringify([{ ...a, still_applies: 'false' }, { ...a, id: '2', still_applies: 'acme/app#7' }]))).toEqual([a, { ...a, id: '2', still_applies: 'acme/app#7' }])
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS }) // lets the pane's first refresh finish in this test
  await ui.unmount()
})

test('ask_approval: a post or a close with a comment needs body_file; action is stored and ends the answer prompt', async ($, on) => {
  mock.clock(on)
  on('process.run', async () => ({ value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  on('fs.read', async () => ({ value: { base64: 'IyMgTml0CgpVc2UgYGZvbygpYCBoZXJlLhtbMzFtCg==' } }))
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const sha = 'fb45bdda1ae27282b4844fa4afa557cbcc9621cefc02ce030fa715a27e31006c'
  const ask = (question: string, extra = {}) => $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'PROJ-1', question, options: ['Yes', 'No'], ...extra })
  expect((await ask('close #166 with a one-line comment?')).deny).toMatch(/draft the body first/)
  expect((await ask('Close PROJ-1?', { action: 'post comment /tmp/c.md on acme/app#2' })).deny).toMatch(/draft the body first/)
  expect((await ask('merge acme/app#2', { action: 'merge acme/app#2\n(PROJ-1)' })).deny).toMatch(/one non-empty line/)
  // a force-push the hook takes from no relay or grant (an own branch, a short sha) asks nothing on the pane
  expect((await ask('Force-push?', { action: 'force-push proj-1-fix (PROJ-1)', session: 'proj-1-fix' })).deny).toMatch(/hand_command/)
  expect((await ask('Force-push?', { action: 'force-push acme/app#2 with abc123 (PROJ-1)' })).deny).toMatch(/no relay or grant covers/)
  expect((await ask('Force-push?', { action: 'git push --force origin main (PROJ-1)' })).deny).toMatch(/no relay or grant covers/)
  expect((await ask('Force-push?', { action: `force-push acme/app#2 with ${'A'.repeat(40)} (PROJ-1)` })).deny).toMatch(/no relay or grant covers/)
  expect((await ask('Force-push?', { action: `force-push app#2 with ${'a'.repeat(40)} (PROJ-1)` })).deny).toMatch(/no relay or grant covers/)
  expect((await ask('Force-push?', { action: `force-push acme/app#2 with ${'a'.repeat(40)} (PROJ-1)` })).deny).toBeUndefined()
  const post = `post comment /tmp/c.md on acme/app#2 (sha256 ${sha})`
  expect((await ask(post, { body_file: '/tmp/c.md', action: `post comment /tmp/d.md on acme/app#2 (sha256 ${'1'.repeat(64)})` })).deny).toMatch(/the question doesn't/)
  expect((await ask(post, { body_file: '/tmp/c.md', action: post })).deny).toBeUndefined()
  const rev = `post comment review /tmp/c.md on acme/app#2 (sha256 ${sha})`
  expect((await ask(rev, { body_file: '/tmp/c.md', action: post })).deny).toMatch(/"post comment review", which the action drops/)
  expect((await ask(rev, { body_file: '/tmp/c.md', action: rev })).deny).toBeUndefined()
  expect((await ask(rev.replace('comment', 'request-changes'), { body_file: '/tmp/c.md', action: rev })).deny).toMatch(/"post request-changes review", which the action drops/)
  expect((await ask(`Post comment review finding /tmp/c.md on acme/app#2 (sha256 ${sha})?`, { body_file: '/tmp/c.md', action: post })).deny).toBeUndefined() // prose, not the review grammar
  expect((await ask('Post the PROJ-1 comment?')).deny).toBeUndefined() // a question about posting, no post grammar
  expect((await ask('Close PROJ-1 with the fix merged; no comment needed?')).deny).toBeUndefined()
  const a = { id: '1', key: 'PROJ-1', question: 'Land it?', options: ['Yes', 'No'], at: 1 }
  expect(answerText({ ...a, action: 'merge acme/app#2 (PROJ-1)' }, 'Yes')).toBe('Approval pane answer for PROJ-1: Yes. Asked: Land it? Action: merge acme/app#2 (PROJ-1)')
  // words the user typed may limit the action: no Action rides along, the coordinator relays what they approve
  expect(answerText({ ...a, action: 'merge acme/app#2 (PROJ-1)' }, 'only after Bob reviews it')).toBe('Approval pane answer for PROJ-1: only after Bob reviews it. Asked: Land it?')
  expect(answerText(a, 'Yes')).toBe('Approval pane answer for PROJ-1: Yes. Asked: Land it?')
  expect(parseAsks(JSON.stringify([{ ...a, action: 7 }]))).toEqual([])
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.unmount()
})

test('stale flags: the section splits into asks, handoff entries and the rest; a fold takes 2 or more', async () => {
  const s = staleOf(parseStatus('Stale:\n  * ask 7 ABC-1: ticket done; recheck: queued over 3d\n  * pending "deploy window": recheck: unchanged over 7d\n  * session "s" (abcd1234) ABC-7: decision not on the pane'))
  expect([...s.asks]).toEqual([['7', 'ticket done; recheck: queued over 3d']])
  expect([...s.pending]).toEqual([['deploy window', 'recheck: unchanged over 7d']])
  expect(s.rest).toEqual(['session "s" (abcd1234) ABC-7: decision not on the pane'])
  expect(weakStale('recheck: unchanged over 7d')).toBe(true)
  expect(weakStale('ticket done; recheck: queued over 3d')).toBe(false)
  // a reword offers Cancel on an ask, never Archive on an entry
  expect([weakStale('reword: names ask 22, not queued'), weakStale('reword: names ask 22, not queued', true)]).toEqual([false, true])
  // a label from the first line only, as `pending entries` reads it
  expect(parsePending('- 2026-11-01 deploy window\n  ask ops: tomorrow')?.[0]?.label).toBe('deploy window')
  expect([pendingLabel('ABC-1 (waits on review): x: y'), pendingLabel('deploy window: ask ops'), pendingLabel('PROJ-4842 all done.')])
    .toEqual(['ABC-1', 'deploy window', 'PROJ-4842 all done.'])
  const lo = ['A-1 Done — worktree clean+merged: git -C /home/u/r worktree remove a && git -C /home/u/r branch -d a',
    'A-2 Done — worktree clean+merged: git -C /home/u/r worktree remove b && git -C /home/u/r branch -d b', 'A-3 Done — session "old": claude stop 18a61163']
  expect(foldOf(LEFTOVERS, lo)).toEqual({ fold: lo.slice(0, 2), rest: lo.slice(2) })
  expect(foldOf(LEFTOVERS, lo.slice(1))).toEqual({ fold: [], rest: lo.slice(1) })
  const oth = ['"a" idle 2d (claude attach aaaaaaaa)', '"b" idle 0m · superseded by cccccccc (claude attach bbbbbbbb)',
    '"c" idle 5h (claude attach dddddddd)', '"d" working 3d (claude attach eeeeeeee)',
    '"e" working 5m · superseded by cccccccc (claude attach ffffffff)']
  // a running one never folds: Stop all would stop it mid-turn
  expect(foldOf(OTHER, oth)).toEqual({ fold: oth.slice(0, 2), rest: oth.slice(2) })
  expect(cancelText({ id: '7', key: 'ABC-1', question: 'Merge?', options: ['y', 'n'], at: 0 }, 'ticket done').startsWith('Approval pane answer for ')).toBe(false)
  // a blocked row whose task has an ask queued counts once, as the ask
  const set = onYouOf([{ id: '1', key: 'PROJ-4679', question: 'Merge?', options: ['y', 'n'], at: 0 }], parseStatus(STATUS), undefined).set
  expect([set.has('ask 1'), set.has('PROJ-4679')]).toEqual([true, false])
})

test('stale flags in the pane: a STALE chip, Cancel and Archive in one press, the section and folds', async ($, on) => {
  mock.clock(on)
  const runs = sweep(on, `${STATUS}

Leftovers (task finished):
  PROJ-1 Done — worktree clean+merged: git -C /home/u/r worktree remove a && git -C /home/u/r branch -d a
  PROJ-2 Done — worktree clean+merged: git -C /home/u/r worktree remove b && git -C /home/u/r branch -d b

Other sessions:
  "old one" idle 2d (claude attach aaaaaaaa)
  "older" idle 0m · superseded by cccccccc (claude attach bbbbbbbb)
  "fresh" idle 5m (claude attach dddddddd)

Stale:
  * ask 1 PROJ-4679: ticket done
  * pending "PROJ-4842 all done.": ticket done
  * session "x" (abcd1234): decision not on the pane`)
  const copied: string[] = [], submitted: string[] = []
  on('ui.copy', async (_, e) => { copied.push(e.text); return { value: { isCopied: true } } })
  on('prompt.submit', async (_, e) => { submitted.push(e.text); return { text: e.text } })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  await $.tool.call({ tool: 'mcp__session-orchestration__ask_approval', key: 'PROJ-4679', question: 'Merge app#236?', options: ['Yes', 'No'] })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  expect((await ui.find({ type: 'Button', key: 'askrow-1' }))?.text).toMatch(/STALE · ticket done/)
  // the Now line: the ask, not again its waiting session
  expect(await ui.find({ type: 'Text', text: /^Now: 1\. Answer ask #1 \(PROJ-4679\)$/ })).toBeDefined()
  // its session's waiting row points at the ask
  expect((await ui.find({ type: 'Button', key: 'wait-61c8fb76' }))?.text).toMatch(/→ ask 1/)
  // the Stale section keeps only what has no row of its own
  expect(await ui.find({ type: 'Button', key: 'Stale-session "x" (abcd1234): decision not on the pane' })).toBeDefined()
  expect(await ui.find({ type: 'Button', key: 'Stale-ask 1 PROJ-4679: ticket done' })).toBeUndefined()
  // Archive
  expect((await ui.find({ type: 'Button', key: 'pend-PROJ-4842 all done.' }))?.text).toMatch(/STALE · ticket done/)
  await ui.press({ key: 'pend-PROJ-4842 all done.' })
  await ui.press({ key: 'act-e' })
  expect(runs).toContainEqual(['pending', 'done', 'PROJ-4842 all done.', '--', 'stale: ticket done'])
  // the folds: one row each, a press copies every command
  expect((await ui.find({ type: 'Button', key: 'fold-Leftovers (task finished)' }))?.text).toBe('2 worktrees clean+merged')
  await ui.press({ key: 'fold-Leftovers (task finished)' })
  await ui.press({ key: 'act-c' })
  await ui.press({ key: 'fold-Other sessions' })
  await ui.press({ key: 'act-s' })
  expect(copied).toEqual([
    'git -C /home/u/r worktree remove a && git -C /home/u/r branch -d a; git -C /home/u/r worktree remove b && git -C /home/u/r branch -d b',
    'claude stop aaaaaaaa; claude stop bbbbbbbb',
  ])
  expect(await ui.find({ type: 'Button', key: 'other-dddddddd' })).toBeDefined()
  // Cancel: the ask is gone, the coordinator told
  await ui.press({ key: 'ask-1-cancel' })
  expect(submitted).toEqual(['Coordinator pane: the user cancelled the stale ask 1 for PROJ-4679 (ticket done). Asked: Merge app#236?. Don\'t act on it; tell a session waiting on it.'])
  expect(await ui.find({ type: 'Button', key: 'askrow-1' })).toBeUndefined()
  await ui.unmount()
})

test('the Now line, reminders, the uk labels and a Reply\'s text', () => {
  const a = { id: '1', key: 'A-1', question: 'Merge?', options: ['y', 'n'], at: 0 }
  const h = { id: 'h1', key: 'B-2', session: 's', cwd: '/p', account: '', command: 'make deploy', what: 'deploy', at: 0 }
  const blocked = (key: string) => ({ key, fact: 'session blocked on you' })
  // most pressing first, 3 at most; a session or task whose key has an ask is that ask, a waiting session its task
  expect(nowSteps([a], [h], [{ name: 'a one', key: 'A-1' }, { name: 'c three', key: 'C-3' }], [{ label: 'D-4' }], [blocked('A-1'), blocked('C-3')]))
    .toEqual(['Answer ask #1 (A-1)', 'Run "deploy" (B-2)', 'Reply to "c three"'])
  expect(nowSteps([], [], [{ name: 'c three', key: 'C-3' }], [{ label: 'D-4' }], [blocked('C-3'), blocked('E-5')]))
    .toEqual(['Reply to "c three"', 'Decide: D-4', 'E-5: session blocked on you'])
  expect(nowSteps([], [], [], [], [])).toEqual([])
  // after today only, soonest first, 5 at most
  const dated = ['2026-12-20', '2026-12-11', '2027-01-02', '2026-12-15', '2027-01-01', '2027-03-01'].map(date => ({ date, text: date }))
  expect(reminders([{ date: '2026-12-01', text: 'past' }, { date: '2026-12-10', text: 'today' }, { text: 'undated' }, ...dated], '2026-12-10').map(r => r.text))
    .toEqual(['2026-12-11', '2026-12-15', '2026-12-20', '2027-01-01', '2027-01-02'])
  expect(reminders(undefined, '2026-12-10')).toEqual([])
  expect(['changes asked by ann', '3 unpushed commits', '1 ask', '5m ago', 'Stop all 4', 'merge conflict'].map(s => tr('uk', s)))
    .toEqual(['правки просить ann', 'не надіслано комітів: 3', 'запитів: 1', '5 хв тому', 'Зупинити всі (4)', 'конфлікт злиття'])
  expect(['blocked: Bash `touch x`', 'blocked: Bash `curl x` · unanswered 7h; stop: claude stop 91d21a06'].map(s => tr('uk', s)))
    .toEqual(['чекає: Bash `touch x`', 'чекає: Bash `curl x` · без відповіді 7h; зупинити: claude stop 91d21a06'])
  expect(nowSteps([], [], [], [{ label: 'D-4' }], [blocked('E-5')], [], '', s => tr('uk', s))).toEqual(['Вирішити: D-4', 'E-5: сесія чекає на вас'])
  expect([tr('uk', 'Reply'), tr('uk', 'no such label'), tr('en', 'Reply')]).toEqual(['Відповісти', 'no such label', 'Reply'])
  // a reply approves nothing: never an approval answer's opening
  expect(replyText('fix it', '1111aaaa', 'rebase\n on main')).toBe('Coordinator pane reply for the session "fix it" (1111aaaa): rebase on main. Relay it per pane.md (Card actions).')
})

test('shortKey and entryRow leave out what the pane already says', () => {
  expect([shortKey('my-app-fix-login', 'my-app'), shortKey('PROJ-12', 'proj'), shortKey('my-app', 'my-app'), shortKey('fix', '')])
    .toEqual(['fix-login', 'PROJ-12', 'my-app', 'fix'])
  expect(entryRow('my-app-fix (1a2b3c4d): on you: pick one.', 'my-app')).toEqual({ label: 'fix', rest: 'pick one.' })
  expect(entryRow('on you: pick one.')).toEqual({ label: '', rest: 'pick one.' })
  expect(entryRow('PROJ-1 your call: prod data.')).toEqual({ label: 'PROJ-1', rest: 'prod data.' })
  // no label: a colon or parenthesis inside the sentence cuts nothing
  for (const t of ['PROJ-4842 all done.', 'Call ops at 14:30 about it', 'see https://host/x', 'Upgrade the db (prod) before Friday', 'fix (a (b) c): x'])
    expect(entryRow(t)).toEqual({ label: t, rest: '' })
})

test('a long title leaves room for what the row waits on, and takes the whole row when nothing follows', async ($, on) => {
  mock.clock(on)
  const long = 'x'.repeat(130)
  sweep(on, `PROJ-8     Code Review    app#7 OPEN  | no-wt | sess:"PROJ-8" blocked | ${long}
PROJ-9     Code Review    app#8 OPEN  | no-wt | sess:— | ${'y'.repeat(80)}

Waiting on you:
  "PROJ-8" (claude attach 61c8fb76) — blocked: Bash \`touch x\``)
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  expect((await ui.find({ type: 'Button', key: 'wait-61c8fb76' }))?.text).toMatch(/^PROJ-8 x+… .*blocked: Bash `touch x`$/)
  expect((await ui.find({ type: 'Button', key: 'task-PROJ-9' }))?.text).toBe(`PROJ-9 ${'y'.repeat(80)}`)
  expect(await ui.find({ type: 'Text', text: /^Now: .*x{39}…"/ })).toBeDefined()
  await ui.unmount()
})

test('a tracker status too long for a chip is written whole in the row', async ($, on) => {
  mock.clock(on)
  sweep(on, 'PROJ-7     Waiting for Deployment    -  | no-wt | sess:— | Ship it')
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  expect((await ui.find({ type: 'Button', key: 'task-PROJ-7:lead' }))?.text).toBe(' '.repeat(15))
  expect((await ui.find({ type: 'Button', key: 'task-PROJ-7' }))?.text).toBe('PROJ-7 Ship it (Waiting for Deployment)')
  await ui.unmount()
})

test('card actions: Now and reminders under the header, details, Reply sends the user\'s words, Archive stops an idle session', async ($, on) => {
  mock.clock(on, { now: new Date('2026-10-06T12:00').getTime() })
  const runs = sweep(on, `${STATUS}

Other sessions:
  "fresh" idle 5m (claude attach dddddddd)
  "busy one" working 5m (claude attach eeeeeeee)`)
  const submitted: string[] = []
  let said = 'rebase on main first'
  on('prompt.submit', async (_, e) => { submitted.push(e.text); return { text: e.text } })
  on('tool.call', { tool: 'AskUserQuestion' }, async (_, e) => ({ result: { questions: e.questions, answers: Object.fromEntries(e.questions.map(q => [q.question, said])) } }))
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  const labels = async () => (await ui.findAll({ type: 'Button' })).filter(b => String(b.key).startsWith('act-')).map(b => b.text)
  expect(await ui.find({ type: 'Text', text: /^Now: 1\. Reply to "pr review proj-4679"$/ })).toBeDefined()
  // the entry dated after today is a reminder; the one before it isn't
  expect(await ui.find({ type: 'Text', text: /^ {2}10-07 PROJ-4842 all done\.$/ })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: /10-05/ })).toBeUndefined()
  // details off: no raw command on the waiting card; on: there
  await ui.press({ key: 'wait-61c8fb76' })
  expect(await labels()).not.toContain('Archive') // blocked, no activity reading: it may be on a prompt
  const raw = /^CLAUDE_CONFIG_DIR=~\/\.claude-work claude attach 61c8fb76$/
  expect(await ui.find({ type: 'Text', text: raw })).toBeUndefined()
  await ui.press({ key: 'details' })
  expect(await ui.find({ type: 'Text', text: raw })).toBeDefined()
  // Reply: the words typed go to the coordinator; nothing typed, nothing sent
  await ui.press({ key: 'act-q' })
  expect(submitted).toEqual([replyText('pr review proj-4679', '61c8fb76', 'rebase on main first')])
  said = ''
  await ui.press({ key: 'act-q' })
  expect(submitted).toHaveLength(1)
  // Archive: an idle session stops; a working one has none
  await ui.press({ key: 'other-eeeeeeee' })
  expect(await labels()).not.toContain('Archive')
  await ui.press({ key: 'other-dddddddd' })
  await ui.press({ key: 'act-e' })
  expect(runs).toContainEqual(['session', 'stop', 'dddddddd'])
  await ui.unmount()
})

test('ui.language uk: a stale reason is drawn in Ukrainian, and archived in English', async ($, on) => {
  const uk = (why: string) => staleWhy('uk', why)
  expect(uk('ticket done; recheck: queued over 3d')).toBe('задачу завершено; перевірити: у черзі понад 3 дн.')
  expect(uk('reword: #12 merged, app#13 closed; names 1111aaaa, 2222bbbb, gone')).toBe('переписати: #12 злито, app#13 закрито; сесій уже немає: 1111aaaa, 2222bbbb')
  expect(uk('worktree /w/fix gone; reword: names ask 3, 4, not queued; = ask 5')).toBe('worktree /w/fix уже немає; переписати: запитів немає в черзі: 3, 4; = запит 5')
  expect([uk('#1 declined'), uk('recheck: unchanged over 7d'), uk('something new'), staleWhy('en', 'reword: #12 merged, #13 closed')])
    .toEqual(['#1 відхилено', 'перевірити: без змін понад 7 дн.', 'something new', 'reword: #12 merged, #13 closed'])
  mock.clock(on)
  const runs = sweep(on, `${STATUS}\n\nStale:\n  * pending "PROJ-4842 all done.": ticket done`, '{}', 'uk')
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  expect((await ui.find({ type: 'Button', key: 'pend-PROJ-4842 all done.' }))?.text).toMatch(/ЗАСТАРІЛЕ · задачу завершено/)
  await ui.press({ key: 'pend-PROJ-4842 all done.' })
  await ui.press({ key: 'act-e' })
  expect(runs).toContainEqual(['pending', 'done', 'PROJ-4842 all done.', '--', 'stale: ticket done'])
  await ui.unmount()
})

test('ui.language uk: bands, section titles, the header and card buttons', async ($, on) => {
  mock.clock(on)
  sweep(on, STATUS, '{}', 'uk')
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  expect(await ui.find({ type: 'Text', text: /^ ЧЕКАЄ НА ВАС \d+ $/ })).toBeDefined()
  expect((await ui.find({ type: 'Button', key: 'sec-In review' }))?.text).toMatch(/НА РЕВ’Ю \d+ ▾/)
  expect(await ui.find({ type: 'Text', text: /^◆ +1 на вас/ })).toBeDefined()
  expect((await ui.find({ type: 'Button', key: 'task-PROJ-4679' }))?.text).toMatch(/конфлікт злиття, не надіслано комітів: 1/)
  expect((await ui.find({ type: 'Button', key: 'wait-61c8fb76' }))?.text).toMatch(/чекає: Bash `touch x`$/)
  await ui.press({ key: 'wait-61c8fb76' })
  expect(await ui.find({ type: 'Text', text: /^чекає: Bash `touch x`$/ })).toBeDefined()
  const labels = (await ui.findAll({ type: 'Button' })).filter(b => String(b.key).startsWith('act-')).map(b => b.text)
  expect(labels).toEqual(expect.arrayContaining(['Відповісти', 'Запитати']))
  await ui.unmount()
})

// A folded on-you section still draws what is new since its title was last pressed (the seen store, per root).
const DECIDE = [1, 2, 3, 4, 5].map(n => `- 2026-10-05 PROJ-100${n} on you: pick ${n}.`)
function seenPane(on: On, pending: string, store: Record<string, string>) {
  const writes: string[] = []
  mock.env(on, { HOME: '/h' })
  on('process.run', async (_, e) => {
    const arg = e.argv.slice(2, 4).join(' ')
    const stdout = arg === 'config root' ? '/work' : arg === 'pending show' ? pending : arg === 'status urls' ? URLS : arg === 'status agents' ? AGENTS
      : e.argv[4] === 'pane.sections' ? '{"decisions":"line","waiting-on-you":"line","needs-action":"line"}' : arg === 'config pane-section' ? '' : STATUS
    return { value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('fs.read', async (_, e) => {
    const t = store[e.path]
    if (t === undefined) throw new Error('ENOENT')
    return { value: t }
  })
  on('fs.write', async (_, e) => {
    if (e.path.startsWith(SEEN)) writes.push(e.path)
    store[e.path] = e.text
    return { value: undefined }
  })
  on('session.id', async () => ({ value: 'sess-c' }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  return writes
}
const SEEN = '/h/.cache/session-status/seen/'
const seenStore = (o: Record<string, string[]>) => ({ [SEEN]: JSON.stringify(o) })
// The store's path holds the root's hash: the test learns it from the first write, so seed every path under SEEN.
function seeded(o: Record<string, string[]>) {
  const store: Record<string, string> = {}
  return new Proxy(store, { get: (t, k) => (typeof k === 'string' && k.startsWith(SEEN) ? t[k] ?? seenStore(o)[SEEN] : t[k as string]) })
}

test('a folded Decisions draws only its new items, keyed 1-9; a title press marks them all seen', async ($, on) => {
  mock.clock(on)
  const store = seeded({ decisions: ['PROJ-1001 on you: pick 1.', 'PROJ-1002 on you: pick 2.', 'PROJ-1003 on you: pick 3.'], 'waiting-on-you': ['pr review proj-4679'] })
  const writes = seenPane(on, DECIDE.slice(0, 4).join('\n'), store)
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  const dec = (n: number) => ui.find({ type: 'Button', key: `on-PROJ-100${n} on you: pick ${n}.:lead` })
  // Waiting on you's one session is seen: folded, it draws nothing, so the new decision gets key 1.
  expect((await ui.find({ type: 'Button', key: 'sec-Waiting on you' }))?.text).toMatch(/WAITING ON YOU 1 ▸ ─/)
  expect((await ui.find({ type: 'Button', key: 'sec-Decisions' }))?.text).toMatch(/DECISIONS 4 ▸ · 1 new ─/)
  expect((await dec(4))?.props.hotkey).toBe('1')
  expect(await dec(1)).toBeUndefined()
  // Needs action, folded by config before it had a store entry: what it holds now counts as seen
  expect((await ui.find({ type: 'Button', key: 'sec-Needs action' }))?.text).toMatch(/NEEDS ACTION 1 ▸ ─/)
  expect(await ui.find({ type: 'Button', key: 'task-PROJ-4679' })).toBeUndefined()
  await ui.press({ key: 'refresh' }) // the next sweep stores it
  // opening it draws all four and marks them seen, in the project's store
  await ui.press({ key: 'sec-Decisions' })
  expect((await ui.find({ type: 'Button', key: 'sec-Decisions' }))?.text).toMatch(/DECISIONS 4 ▾ ─/)
  expect(await dec(1)).toBeDefined()
  expect(new Set(writes)).toEqual(new Set([expect.stringMatching(/^\/h\/\.cache\/session-status\/seen\/[0-9a-f]{16}\.json$/)]))
  expect(JSON.parse(store[writes[0] ?? ''] ?? '{}')).toEqual({
    'needs-action': ['PROJ-4679 needs you'],
    decisions: ['PROJ-1001 on you: pick 1.', 'PROJ-1002 on you: pick 2.', 'PROJ-1003 on you: pick 3.', 'PROJ-1004 on you: pick 4.'], 'waiting-on-you': ['pr review proj-4679'],
  })
  // folded again: nothing new
  await ui.press({ key: 'sec-Decisions' })
  expect((await ui.find({ type: 'Button', key: 'sec-Decisions' }))?.text).toMatch(/DECISIONS 4 ▸ ─/)
  expect(await dec(4)).toBeUndefined()
  await ui.unmount()
})

test('a fresh pane reads the seen store: a folded Decisions still draws only the new one', async ($, on) => {
  mock.clock(on)
  const store = seeded({ decisions: ['PROJ-1001 on you: pick 1.', 'PROJ-1002 on you: pick 2.', 'PROJ-1003 on you: pick 3.', 'PROJ-1004 on you: pick 4.'], 'waiting-on-you': ['pr review proj-4679'] })
  seenPane(on, DECIDE.join('\n'), store)
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  expect((await ui.find({ type: 'Button', key: 'sec-Decisions' }))?.text).toMatch(/DECISIONS 5 ▸ · 1 new ─/)
  expect((await ui.find({ type: 'Button', key: 'on-PROJ-1005 on you: pick 5.:lead' }))?.props.hotkey).toBe('1')
  expect(await ui.find({ type: 'Button', key: 'on-PROJ-1004 on you: pick 4.:lead' })).toBeUndefined()
  await ui.unmount()
})

// Windows with Git for Windows' default PATH (Git\cmd only): git runs, a bare bash doesn't (issue 71)
const windows = (on: On, gitBash: boolean) => {
  mock.clock(on)
  on('session.id', async () => ({ value: 'sess-w' }))
  on('env.get', async (_, e) => ({ value: e.name === 'OS' ? 'Windows_NT' : undefined }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const ran: string[] = []
  on('process.run', async (_, e) => {
    const a = e.argv
    ran.push(a[0] ?? '')
    if (a[0] === 'bash') throw new Error('spawn bash ENOENT')
    if (e.init?.cwd?.startsWith('/')) throw new Error(`spawn ${a[0]} ENOENT`) // a Windows spawn can't start in /c/…
    if (e.init?.cwd) ran.push(`cwd ${e.init.cwd}`)
    if (a[0] === 'git' && !gitBash) return { value: { exitCode: 1, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
    const stdout = a[0] === 'git' ? 'C:\\Program Files\\Git\\mingw64\\libexec\\git-core\n'
      : a.includes('--check') ? 'configured: /c/u/proj (proj-coordinator)\n' : a.includes('root') ? '/c/u/proj' : a.includes('name-check') ? 'free other\n' : ''
    return { value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  return ran
}

test('on Windows without bash on PATH, open_pane runs Git for Windows\' bash.exe from git --exec-path (issue 71)', async ($, on) => {
  const ran = windows(on, true)
  const r = await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  expect(String(r.result)).toContain('This session becomes "proj-coordinator"')
  expect(ran.filter(a => a === 'git')).toEqual(['git'])
  expect(ran).not.toContain('bash')
  expect(ran).toContain('C:/Program Files/Git/bin/bash.exe')
  expect(ran).toContain('cwd C:/u/proj') // the name check runs in the root, as a Windows path
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' }) // joins the sweep the open started
  await ui.unmount()
})

test('nativePath turns Git Bash\'s drive path into a Windows one on Windows only (issue 71)', () => {
  expect(nativePath('/c/w/proj', true)).toBe('C:/w/proj')
  expect(nativePath('/d', true)).toBe('D:/')
  expect(nativePath('/home/u/proj', true)).toBe('/home/u/proj')
  expect(nativePath('/c/w/proj', false)).toBe('/c/w/proj')
})

test('open_pane names what --root answered when it isn\'t one Git Bash path, instead of "No project root" (issue 319)', async ($, on) => {
  mock.clock(on)
  on('session.id', async () => ({ value: 'sess-r' }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  on('process.run', async (_, e) => ({ value: {
    exitCode: 0, stdout: e.argv.includes('--check') ? 'configured: /c/u/proj (proj-coordinator)\n' : e.argv.includes('root') ? 'C:/u/proj\n' : '',
    stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  const r = await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  expect(String(r.result)).toContain('Couldn\'t find the project root, so this session keeps its name: swarm config root answered "C:/u/proj", not one Git Bash path (/…).')
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  await ui.unmount()
})

test('on Windows with no bash at all, open_pane names bash as the cause instead of "No project root" (issue 71)', async ($, on) => {
  windows(on, false)
  const r = await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  expect(String(r.result)).toContain('Couldn\'t find the project root, so this session keeps its name: bash failed to run (')
  expect(String(r.result)).toContain('set CLAUDE_CODE_GIT_BASH_PATH')
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  await ui.unmount()
})
