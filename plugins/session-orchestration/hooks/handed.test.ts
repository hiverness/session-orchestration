import type { On, ToolCallResult } from 'claude-code'
import type { Engine } from 'claude-code/testing'
import { expect, mock, test } from 'claude-code/testing'

import { bashOutcome, HANDED_DONE_DIR, HANDED_TTL, handedBlocked, handedId, handedProblem, nowSteps, onYouOf, orderHanded, ownRelay, parseHanded, parseHandedDone, ranText, relayBlock, retryText, runConsent, runTail, sameCommand, USER_NO } from './register'

const PANE = { plugin: 'session-orchestration', component: 'Pane', requestId: 'coordinator' } as const
const PROPS = { title: 'Coordinator', isFocused: false, bodyColumns: 120, placement: 'dock', scroll: { offset: 0, bodyRows: 40 }, view: {} } as const
const DIR = '/h/.cache/session-status/commands'
const DONE = `/h/${HANDED_DONE_DIR}`
const CLAIMS = '/h/.cache/session-status/handed-claims/'
const ok = { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false }

test('a handed-over command is one plain line; a file that fails the same checks is ignored', async () => {
  expect(handedProblem('PROJ-1', 'plugin-release x', 'Releases it')).toBeUndefined()
  expect(handedProblem('PROJ-1', 'cdk deploy', 'Deploys it')).toBeUndefined() // a cd only as the whole first word
  const bad = [['PROJ 1', 'a', 'b'], ['PROJ-1', '', 'b'], ['PROJ-1', 'a', ' '], ['PROJ-1', 'a\nb', 'c'], ['PROJ-1', 'a\u001b[2Jb', 'c'],
    ['PROJ-1', 'a‮b', 'c'], ['PROJ-1', 'x'.repeat(2001), 'c'], ['PROJ-1', 42, 'c'], ['PROJ-1', 'a\u200bb', 'c'], ['PROJ-1', 'a', 'b\u2028c'],
    ['PROJ-1', 'cd /w && make', 'c'], ['PROJ-1', ' pushd /w', 'c'], ['PROJ-1', 'cd', 'c']] as const
  expect(bad.map(([k, c, w]) => handedProblem(k, c, w) !== undefined)).toEqual(bad.map(() => true))
  const tui = ['claude attach a648efd2', 'claude', 'claude --resume abc', 'X=1 claude -c', 'vim f', 'tmux attach',
    'make && claude --resume abc', 'env X=1 /usr/local/bin/claude attach x', 'claude --model opus']
  expect(tui.map(c => handedProblem('PROJ-1', c, 'w') !== undefined)).toEqual(tui.map(() => true))
  const batch = ['claude plugin update x@y', 'claude -r abc -p hi', 'claude --bg -n x', 'claude-foo', 'lessc a']
  expect(batch.map(c => handedProblem('PROJ-1', c, 'w'))).toEqual(batch.map(() => undefined))
  const h = { id: await handedId('s1', 'ls'), key: 'PROJ-1', session: 's1', cwd: '/w', account: '', command: 'ls', what: 'Lists', at: 1 }
  expect(h.id).toMatch(/^[0-9a-f]{16}$/)
  expect(await handedId('s1', 'ls')).toBe(h.id) // the same command again replaces it
  expect(parseHanded(JSON.stringify(h))).toEqual(h)
  expect(parseHanded(JSON.stringify({ ...h, command: 'a\nb' }))).toBeUndefined()
  expect(parseHanded(JSON.stringify({ ...h, id: '../x' }))).toBeUndefined()
  expect(parseHanded('not json')).toBeUndefined()
  // Counted on you under its task, once with the task's other items.
  expect([...onYouOf([], undefined, undefined, [h, { ...h, id: 'b' }]).set]).toEqual(['PROJ-1'])
  expect(runConsent(h)).toBe('The user pressed "Run" in the coordinator pane on this exact command: ls')
  expect(ranText(h, false, 'refused: no')).toContain('it failed: refused: no. Command: ls.')
  // A failure keeps its last lines and stderr's; a success its last line.
  expect(runTail('a\nb\nc\nd\nnothing pushed', 'error: auth failed\nnothing pushed', false)).toBe('c | d | nothing pushed | error: auth failed')
  expect(runTail('a\nreleased 1.0\n', 'warn: x', true)).toBe('released 1.0')
  expect(runTail('a\nreleased 1.0\n', '', true)).toBe('released 1.0')
  expect(runTail('checking for errors... done\nnothing pushed', 'error', false)).toBe('checking for errors... done | nothing pushed | error')
  // A relay's Run passes its whole block on, not only the Source line.
  const blk = 'APPROVAL relayed from the user\nQuote: q\nAction: merge o/r#1 (s)\nSource: id /w'
  expect(relayBlock(`note\n${blk}\nsent\n`)).toBe(blk) // up to the Source line, not what follows
  expect(relayBlock('released 1.0')).toBe('')
  expect(ranText(h, true, 'Source: id /w', blk)).toEndWith(`\nIt was your own swarm approval relay; its relay block, whole:\n${blk}`)
  const rel = { ...h, command: "swarm approval relay PROJ-1 'merge o/r#1 (s)'" }
  expect(ownRelay(rel, 's1')).toBe(true)
  expect(ownRelay({ ...h, command: "/p/swarm approval relay PROJ-1 'merge o/r#1 (s)'" }, 's1')).toBe(true)
  expect(ownRelay({ ...h, command: "docker swarm approval relay PROJ-1 'x'" }, 's1')).toBe(false)
  expect(ownRelay(rel, 's2')).toBe(false) // another session's command
  expect(ownRelay({ ...rel, command: `printf '${blk}'` }, 's1')).toBe(false)
  expect(ownRelay({ ...rel, command: `${rel.command} && echo sent` }, 's1')).toBe(false)
  const res = { stdout: blk, stderr: '', interrupted: false }
  expect(bashOutcome({ text: blk, result: res }).block).toBe(blk)
  expect(bashOutcome({ isError: true, text: blk, result: res }).block).toBe('') // a failed run passes no block
})

test('hand_command writes the command for the pane, with who handed it', async ($, on) => {
  mock.clock(on, { now: 5000 })
  mock.env(on, { HOME: '/h', CLAUDE_CONFIG_DIR: '/h/.claude-work' })
  on('session.id', async () => ({ value: 'sess-1' }))
  on('session.cwd', async () => ({ value: '/w/tree' }))
  const wrote: { path: string; text: string }[] = []
  on('fs.write', async (_, e) => {
    wrote.push({ path: e.path, text: e.text })
    return { value: undefined }
  })
  on('fs.read', async (_, e) => ({ value: wrote.find(w => w.path === e.path)?.text ?? '' }))
  const rm: string[] = []
  on('process.run', async (_, e) => {
    if (e.argv[2] === 'rm -f "$@"') rm.push(String(e.argv[4]))
    return { value: ok }
  })
  const bad = await $.tool.call({ tool: 'mcp__session-orchestration__hand_command', key: 'PROJ-1', command: 'a\nb', what: 'x' })
  expect(bad.deny).toContain('one line')
  const r = await $.tool.call({ tool: 'mcp__session-orchestration__hand_command', key: 'PROJ-1', command: 'plugin-release rnd-x', what: 'Releases the plugin' })
  const id = await handedId('sess-1', 'plugin-release rnd-x')
  expect(String(r.result)).toContain('! plugin-release rnd-x')
  expect(wrote.map(w => w.path)).toEqual([`${DIR}/${id}.json`])
  expect(JSON.parse(wrote[0]?.text ?? '')).toEqual({
    id, key: 'PROJ-1', session: 'sess-1', cwd: '/w/tree', account: '/h/.claude-work', command: 'plugin-release rnd-x', what: 'Releases the plugin', at: 5000,
  })
  // withdraw: its own file goes; another key, or a command never handed, removes nothing.
  const call = (key: string, command: string) => $.tool.call({ tool: 'mcp__session-orchestration__hand_command', key, command, withdraw: true })
  expect(String((await call('PROJ-2', 'plugin-release rnd-x')).result)).toContain('Nothing to withdraw')
  expect(String((await call('PROJ-1', 'other')).result)).toContain('Nothing to withdraw')
  expect(rm).toEqual([])
  expect(String((await call('PROJ-1', 'plugin-release rnd-x')).result)).toContain(`Withdrawn (id ${id})`)
  expect(rm).toEqual([`${DIR}/${id}.json`])
})

test('a command the pane has as an action (a sign-in button) is refused, pointing at the button', async ($, on) => {
  expect(sameCommand('npx -y @x/tool-cli@latest  login')).toBe('tool-cli login')
  expect(sameCommand('npx --yes @x/tool-cli@1.2.3 login')).toBe('tool-cli login')
  expect(sameCommand('git push origin a@b')).toBe('git push origin a@b')
  expect(sameCommand('ssh deploy@prod restart')).not.toBe(sameCommand('ssh deploy@dev restart'))
  expect(sameCommand('ssh deploy@10.0.0.1 restart')).not.toBe(sameCommand('ssh deploy@10.0.0.2 restart'))
  expect(sameCommand('npm i @types/node')).toBe('npm i @types/node')
  expect(sameCommand('tool-cli@2 login')).toBe('tool-cli login')
  mock.clock(on, { now: 5000 })
  mock.env(on, { HOME: '/h' })
  on('session.id', async () => ({ value: 'sess-1' }))
  on('session.cwd', async () => ({ value: '/w/tree' }))
  const acts = '/w/.claude/coordinator-actions.json'
  on('process.run', async (_, e) => ({ value: { ...ok, stdout: e.argv.includes('root') ? '/w\n' : '' } }))
  on('fs.exists', async (_, e) => ({ value: e.path === acts }))
  on('fs.read', async () => ({ value: JSON.stringify([{ label: 'Tool login', hotkey: 'g', command: 'npx -y @x/tool-cli@latest login' }]) }))
  const wrote: string[] = []
  on('fs.write', async (_, e) => {
    wrote.push(e.path)
    return { value: undefined }
  })
  const r = await $.tool.call({ tool: 'mcp__session-orchestration__hand_command', key: 'PROJ-1', command: 'npx @x/tool-cli login', what: 'Signs in' })
  expect(r.deny).toContain('the pane\'s "Tool login" action (key g)')
  expect(wrote).toEqual([])
  const other = await $.tool.call({ tool: 'mcp__session-orchestration__hand_command', key: 'PROJ-1', command: 'tool-cli logout', what: 'Signs out' })
  expect(other.deny).toBeUndefined()
  expect(wrote).toHaveLength(1)
})

// The pane open, with these command files in DIR (and optional completed records in DONE); records Bash calls, removals and prompts.
async function pane($: Engine, on: On, files: object[], bash: () => ToolCallResult, claims = '', doneFiles?: object[]) {
  mock.clock(on, { now: 10_000 })
  mock.env(on, { HOME: '/h' })
  on('session.id', async () => ({ value: 'sess-c' }))
  const rm: string[] = [], calls: { command: string; consent?: string }[] = [], prompts: string[] = [], wrote: string[] = []
  on('fs.write', async (_, e) => {
    wrote.push(`${e.path}\t${e.text}`)
    return { value: undefined }
  })
  on('process.run', async (_, e) => {
    if (e.argv[2] === 'rm -f "$@"') rm.push(...e.argv.slice(4).map(String))
    const out = e.argv.includes('root') ? '/w\n' : e.argv.includes('agents') ? 'sess-9\tplugin-x\tworking\tclaude\t1\t/repo\tbackground\n' : ''
    return { value: { ...ok, stdout: out } }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  on('fs.exists', async (_, e) => ({
    value: e.path === DIR || files.some(f => e.path === `${DIR}/${(f as { id?: string }).id}.json`) ||
      (doneFiles !== undefined && (e.path === DONE || doneFiles.some(f => e.path === `${DONE}/${(f as { id?: string }).id}.json`))),
  }))
  on('fs.list', async (_, e) => ({
    value: (e.path === DONE ? (doneFiles ?? []) : files)
      .map((f, i) => ({ name: `${(f as { id?: string }).id ?? i}.json`, kind: 'file' as const, size: 1, mtimeMs: 0, isLink: false })),
  }))
  on('fs.read', async (_, e) => ({
    value: e.path.startsWith(CLAIMS) ? claims
      : e.path.startsWith(`${DONE}/`) ? JSON.stringify((doneFiles ?? []).find(f => e.path.endsWith(`/${(f as { id?: string }).id}.json`)) ?? {})
      : JSON.stringify(files.find(f => e.path.endsWith(`/${(f as { id?: string }).id}.json`)) ?? {}),
  }))
  on('tool.call', { tool: 'Bash' }, async (_, e) => {
    calls.push({ command: e.command, consent: (e as { consent?: string }).consent })
    return bash()
  })
  on('prompt.submit', async (_, e) => {
    prompts.push(e.text)
    return { text: e.text }
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  return { ui, rm, calls, prompts, wrote }
}

test('the pane lists handed commands under their key; Run makes the Bash call with the press as consent, then clears it', async ($, on) => {
  const h = { id: 'a'.repeat(16), key: 'PROJ-1', session: 'sess-1234-x', cwd: '/w', account: '', command: 'plugin-release rnd-x', what: 'Releases the plugin', at: 9000 }
  const old = { ...h, id: 'b'.repeat(16), command: 'echo old', at: 10_000 - HANDED_TTL - 1 }
  const { ui, rm, calls, prompts } = await pane($, on, [h, old], () => ({ result: { stdout: 'released 0.36.0', stderr: '', interrupted: false }, text: 'released 0.36.0' }))
  expect(await ui.find({ type: 'Text', text: '! plugin-release rnd-x' })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: '! echo old' })).toBeUndefined() // past its TTL: removed
  expect([...new Set(rm)]).toEqual([`${DIR}/${old.id}.json`]) // each read removes it: the sweep reads twice
  await ui.press({ key: `hrun-${h.id}` })
  expect(calls).toEqual([{ command: 'plugin-release rnd-x', consent: runConsent(h) }])
  expect(rm).toContain(`${DIR}/${h.id}.json`)
  expect(prompts).toEqual([ranText(h, true, 'released 0.36.0')])
  expect(await ui.find({ type: 'Text', text: '! plugin-release rnd-x' })).toBeUndefined()
  await ui.unmount()
})

test('a command from a session this pane runs shows wherever it works, saying where from; another project\'s stays out', async ($, on) => {
  // sess-9 is in the sweep's agents (a plugin session in another repo's worktree); sess-7 is no session of this pane's.
  const h = { id: 'd'.repeat(16), key: 'plugin-x', session: 'sess-9', cwd: '/repo/.claude/worktrees/x', account: '', command: 'plugin-release x', what: 'Releases it', at: 9000 }
  const other = { ...h, id: 'e'.repeat(16), key: 'FM-1', session: 'sess-7', cwd: '/fm', command: 'echo fm' }
  const inside = { ...h, id: 'f'.repeat(16), key: 'PROJ-3', session: 'sess-3', cwd: '/w', command: 'echo here' }
  const { ui } = await pane($, on, [h, other, inside], () => ({ result: '' }))
  expect(await ui.find({ type: 'Text', text: '! plugin-release x' })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: 'handed over from /repo/.claude/worktrees/x; it runs in /w' })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: '! echo here' })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: 'handed over from /w; it runs in /w' })).toBeUndefined()
  expect(await ui.find({ type: 'Text', text: '! echo fm' })).toBeUndefined()
  await ui.unmount()
})

test('a command this project\'s pane listed stays for the next coordinator once its session has ended', async ($, on) => {
  // sess-9 is live: its command is claimed for this root. sess-gone ended (a handover), its command claimed earlier;
  // sess-old's is no longer there, so its claim goes. No session's command file is rewritten.
  const h = { id: '1'.repeat(16), key: 'plugin-x', session: 'sess-9', cwd: '/repo/.claude/worktrees/x', account: '', command: 'plugin-release x', what: 'Releases it', at: 9000 }
  const gone = { ...h, id: '2'.repeat(16), session: 'sess-gone', command: 'plugin-release y' }
  const elsewhere = { ...gone, id: '3'.repeat(16), command: 'plugin-release z' }
  const { ui, wrote } = await pane($, on, [h, gone, elsewhere], () => ({ result: '' }), `${gone.id}\n${'4'.repeat(16)}\n`)
  expect(wrote.filter(w => w.startsWith(DIR))).toEqual([])
  expect(wrote.filter(w => w.startsWith(CLAIMS)).map(w => w.split('\t')[1]).at(-1)).toBe(`${gone.id}\n${h.id}`)
  expect(await ui.find({ type: 'Text', text: '! plugin-release y' })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: '! plugin-release z' })).toBeUndefined()
  await ui.unmount()
})

test('a command its session withdrew (its file gone) is not run when Run is pressed before the next read', async ($, on) => {
  const h = { id: '9'.repeat(16), key: 'PROJ-4', session: 'sess-4', cwd: '/w', account: '', command: 'teams-send msg.txt', what: 'Posts the reply', at: 9000 }
  const files: object[] = [h]
  const { ui, calls, prompts } = await pane($, on, files, () => ({ result: '' }))
  expect(await ui.find({ type: 'Text', text: '! teams-send msg.txt' })).toBeDefined()
  files.length = 0 // the session sent it itself on a relayed approval and removed its file
  await ui.press({ key: `hrun-${h.id}` })
  expect(calls).toEqual([])
  expect(prompts).toEqual([])
  expect(await ui.find({ type: 'Text', text: '! teams-send msg.txt' })).toBeUndefined()
  await ui.unmount()
})

test('a refused Run keeps the command with what happened, for another try or Copy', async ($, on) => {
  const h = { id: 'c'.repeat(16), key: 'PROJ-2', session: 'sess-5678', cwd: '/w', account: '/h/.claude-work', command: 'git push origin main', what: 'Pushes main', at: 9000 }
  const { ui, rm, prompts } = await pane($, on, [h], () => ({ deny: 'Permission denied by the user' }))
  expect(await ui.find({ type: 'Text', text: "handed over under /h/.claude-work; it runs under this session's" })).toBeDefined()
  await ui.press({ key: `hrun-${h.id}` })
  expect(rm).toEqual([])
  expect(prompts).toEqual([ranText(h, false, 'refused: Permission denied by the user')]) // the user's own No: no retry
  expect(await ui.find({ type: 'Text', text: 'last run: refused: Permission denied by the user' })).toBeDefined()
  await ui.press({ key: `hdrop-${h.id}` })
  expect(rm).toEqual([`${DIR}/${h.id}.json`])
  await ui.unmount()
})

test('a Run refused for want of a permission prompt asks the coordinator to make the call, where the prompt shows', async ($, on) => {
  const h = { id: 'c'.repeat(16), key: 'PROJ-2', session: 'sess-5678', cwd: '/w', account: '', command: 'make land-5', what: 'Lands it', at: 9000 }
  const { ui, rm, prompts } = await pane($, on, [h], () => ({ deny: 'needs a person approval, which a mod\'s own call cannot ask for' }))
  await ui.press({ key: `hrun-${h.id}` })
  expect(rm).toEqual([])
  expect(prompts).toEqual([retryText(h, 'refused: needs a person approval, which a mod\'s own call cannot ask for')])
  expect(prompts[0]).toContain('Make that Bash call yourself now, this exact command, so your permission prompt asks the user: make land-5.')
  expect(USER_NO.test("The user doesn't want to proceed with this tool use.")).toBe(true)
  await ui.unmount()
})

test('the coordinator withdraws a command its pane lists once it is done another way; a command it does not list finds nothing', async ($, on) => {
  const h = { id: '7'.repeat(16), key: 'PROJ-5', session: 'sess-5', cwd: '/w', account: '', command: 'make land-7', what: 'Lands it', at: 9000 }
  const { ui, rm } = await pane($, on, [h], () => ({ result: '' }))
  expect(await ui.find({ type: 'Text', text: '! make land-7' })).toBeDefined()
  const call = (key: string, command: string) => $.tool.call({ tool: 'mcp__session-orchestration__hand_command', key, command, withdraw: true })
  expect(String((await call('PROJ-5', 'make land-8')).result)).toContain('Nothing to withdraw')
  expect(String((await call('PROJ-5', 'make land-7')).result)).toContain('Withdrawn from the pane (handed over by sess-5)')
  expect(rm).toContain(`${DIR}/${h.id}.json`)
  expect(await ui.find({ type: 'Text', text: '! make land-7' })).toBeUndefined()
  await ui.unmount()
})

test('after validation, ordering, handedBlocked and nowSteps', async () => {
  expect(handedProblem('PROJ-1', 'step2', 'Runs step 2', 'step1')).toBeUndefined()
  const badAfter = ['', '   ', 123, 'a\nb', 'a\u200bb', 'x'.repeat(2001), 'step2'] as const
  expect(badAfter.map(a => handedProblem('PROJ-1', 'step2', 'Runs step 2', a) !== undefined)).toEqual(badAfter.map(() => true))
  const s1 = { id: '1'.repeat(16), key: 'PROJ-1', session: 's1', cwd: '/w', account: '', command: 'npm run release', what: 'Releases', at: 20 }
  const s2 = { id: '2'.repeat(16), key: 'PROJ-1', session: 's1', cwd: '/w', account: '', command: 'install-agent', what: 'Installs', at: 10, after: s1.command }
  const s3 = { id: '3'.repeat(16), key: 'PROJ-1', session: 's1', cwd: '/w', account: '', command: 'verify-agent', what: 'Verifies', at: 5, after: s2.id }
  expect(parseHanded(JSON.stringify(s2))).toEqual(s2)
  expect(parseHanded(JSON.stringify({ ...s2, after: s2.id }))).toBeUndefined()
  expect(parseHanded(JSON.stringify({ ...s2, after: '' }))).toBeUndefined()
  const d1 = { id: s1.id, key: 'PROJ-1', command: s1.command, at: 30 }
  expect(parseHandedDone(JSON.stringify(d1))).toEqual(d1)
  expect(parseHandedDone(JSON.stringify({ ...d1, id: 'bad' }))).toBeUndefined()
  // Predecessor renders before dependent even when dependent has an earlier `at`; cycles terminate safely.
  expect(orderHanded([s3, s2, s1]).map(x => x.id)).toEqual([s1.id, s2.id, s3.id])
  const cycA = { ...s1, id: 'a'.repeat(16), after: 'b'.repeat(16) }
  const cycB = { ...s2, id: 'b'.repeat(16), after: 'a'.repeat(16) }
  expect(orderHanded([cycA, cycB]).map(x => x.id).sort()).toEqual([cycA.id, cycB.id])
  // Blocked while pending, blocked when missing (never succeeded), blocked when only another key succeeded; allowed once same key succeeded.
  expect(handedBlocked(s1, [s1, s2], [])).toBeUndefined()
  expect(handedBlocked(s2, [s1, s2], [])).toBe(s1.command)
  expect(handedBlocked(s2, [s1, s2], [d1])).toBe(s1.command) // re-handed predecessor still pending blocks even if an older done exists
  expect(handedBlocked(s2, [s2], [])).toBe(s1.command) // dismissed or never handed: still blocked
  expect(handedBlocked(s2, [s2], [{ ...d1, key: 'OTHER-1' }])).toBe(s1.command) // different key does not unlock
  expect(handedBlocked(s2, [s2], [d1])).toBeUndefined()
  expect(handedBlocked(s3, [s2, s3], [d1])).toBe(s2.command) // id-based after resolves to pending command's text
  // Now: excludes blocked commands until their predecessor succeeds.
  expect(nowSteps([], [s1, s2], [], [], [], [])).toEqual(['Run "Releases" (PROJ-1)'])
  expect(nowSteps([], [s2], [], [], [], [d1])).toEqual(['Run "Installs" (PROJ-1)'])
  // two of a kind: the verb once
  expect(nowSteps([], [s1, { ...s1, id: 'c'.repeat(16), key: 'app-x', what: 'Tags' }], [], [], [], [], 'app')).toEqual(['Run "Releases" (PROJ-1)', '"Tags" (x)'])
})

test('hand_command stores after, refuses self-reference, and clears stale done on re-hand', async ($, on) => {
  mock.clock(on, { now: 5000 })
  mock.env(on, { HOME: '/h' })
  on('session.id', async () => ({ value: 'sess-1' }))
  on('session.cwd', async () => ({ value: '/w' }))
  const id1 = await handedId('sess-1', 'npm run release')
  const id2 = await handedId('sess-1', 'install-agent')
  const wrote: { path: string; text: string }[] = []
  const rm: string[] = []
  on('fs.exists', async (_, e) => ({ value: e.path === DONE }))
  on('fs.list', async (_, e) => ({ value: e.path === DONE ? [{ name: `${id1}.json`, kind: 'file' as const, size: 1, mtimeMs: 0, isLink: false }] : [] }))
  on('fs.read', async (_, e) => ({ value: e.path === `${DONE}/${id1}.json` ? JSON.stringify({ id: id1, key: 'PROJ-1', command: 'npm run release', at: 1000 }) : '' }))
  on('fs.write', async (_, e) => {
    wrote.push({ path: e.path, text: e.text })
    return { value: undefined }
  })
  on('process.run', async (_, e) => {
    if (e.argv[2] === 'rm -f "$@"') rm.push(...e.argv.slice(4).map(String))
    return { value: ok }
  })
  const selfCmd = await $.tool.call({ tool: 'mcp__session-orchestration__hand_command', key: 'PROJ-1', command: 'install-agent', what: 'Installs', after: 'install-agent' })
  expect(selfCmd.deny).toContain('itself')
  const selfId = await $.tool.call({ tool: 'mcp__session-orchestration__hand_command', key: 'PROJ-1', command: 'install-agent', what: 'Installs', after: id2 })
  expect(selfId.deny).toContain('itself')
  // Re-handing step 1 clears its previous done file so dependents wait again.
  const r1 = await $.tool.call({ tool: 'mcp__session-orchestration__hand_command', key: 'PROJ-1', command: 'npm run release', what: 'Releases' })
  expect(r1.deny).toBeUndefined()
  expect(rm).toEqual([`${DONE}/${id1}.json`])
  const r2 = await $.tool.call({ tool: 'mcp__session-orchestration__hand_command', key: 'PROJ-1', command: 'install-agent', what: 'Installs', after: 'npm run release' })
  expect(String(r2.result)).toContain('Run stays disabled until "npm run release" succeeds under PROJ-1')
  expect(JSON.parse(wrote[1]?.text ?? '')).toMatchObject({ id: id2, key: 'PROJ-1', command: 'install-agent', after: 'npm run release' })
})

test('dependent command disables Run until its predecessor under the same key succeeds (failed Run keeps it disabled)', async ($, on) => {
  const s1 = { id: 'a'.repeat(16), key: 'app-install', session: 'sess-1', cwd: '/w', account: '', command: 'npm run release', what: 'Builds and publishes', at: 9000 }
  const s2 = { id: 'b'.repeat(16), key: 'app-install', session: 'sess-1', cwd: '/w', account: '', command: 'launchctl load agent.plist', what: 'Installs LaunchAgent', at: 9001, after: s1.command }
  let failFirst = true
  const { ui, calls, wrote } = await pane($, on, [s1, s2], () => {
    if (failFirst) {
      failFirst = false
      return { isError: true, text: 'build failed', result: { stdout: '', stderr: 'build failed', interrupted: false } }
    }
    return { result: { stdout: 'done', stderr: '', interrupted: false }, text: 'done' }
  })
  // Before step 1 runs: step 1 has Run, step 2 has no Run button and shows what it waits on.
  expect(await ui.find({ type: 'Button', key: `hrun-${s1.id}` })).toBeDefined()
  expect(await ui.find({ type: 'Button', key: `hrun-${s2.id}` })).toBeUndefined()
  expect(await ui.find({ type: 'Text', text: 'after: npm run release' })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: 'Run (waiting)' })).toBeDefined()
  // Step 1 fails: step 2 stays disabled.
  await ui.press({ key: `hrun-${s1.id}` })
  expect(calls.map(c => c.command)).toEqual(['npm run release'])
  expect(await ui.find({ type: 'Button', key: `hrun-${s2.id}` })).toBeUndefined()
  // Step 1 succeeds: done record written, step 2's Run button unlocks and runs.
  await ui.press({ key: `hrun-${s1.id}` })
  expect(wrote.some(w => w.startsWith(`${DONE}/${s1.id}.json\t`))).toBe(true)
  expect(await ui.find({ type: 'Button', key: `hrun-${s2.id}` })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: 'Run (waiting)' })).toBeUndefined()
  await ui.press({ key: `hrun-${s2.id}` })
  expect(calls.map(c => c.command)).toEqual(['npm run release', 'npm run release', 'launchctl load agent.plist'])
  await ui.unmount()
})

test('other-key success and Dismiss never unlock a dependent; withdraw (done another way) unlocks it', async ($, on) => {
  const other = { id: '1'.repeat(16), key: 'OTHER-1', session: 'sess-1', cwd: '/w', account: '', command: 'npm run release', what: 'Other release', at: 9000 }
  const s1 = { id: '2'.repeat(16), key: 'PROJ-1', session: 'sess-1', cwd: '/w', account: '', command: 'npm run release', what: 'Step 1', at: 9001 }
  const s2 = { id: '3'.repeat(16), key: 'PROJ-1', session: 'sess-1', cwd: '/w', account: '', command: 'install-agent', what: 'Step 2', at: 9002, after: s1.id }
  const w1 = { id: '4'.repeat(16), key: 'PROJ-2', session: 'sess-2', cwd: '/w', account: '', command: 'make release', what: 'Release', at: 9003 }
  const w2 = { id: '5'.repeat(16), key: 'PROJ-2', session: 'sess-2', cwd: '/w', account: '', command: 'make deploy', what: 'Deploy', at: 9004, after: w1.command }
  const { ui, calls } = await pane($, on, [other, s1, s2, w1, w2], () => ({ result: { stdout: 'ok', stderr: '', interrupted: false }, text: 'ok' }))
  // Id-based after displays predecessor's command text.
  expect(await ui.find({ type: 'Text', text: 'after: npm run release' })).toBeDefined()
  expect(await ui.find({ type: 'Button', key: `hrun-${s2.id}` })).toBeUndefined()
  // Same command succeeding under a different key does not unlock PROJ-1's step 2.
  await ui.press({ key: `hrun-${other.id}` })
  expect(await ui.find({ type: 'Button', key: `hrun-${s2.id}` })).toBeUndefined()
  // Dismissing step 1 without running it does not unlock step 2.
  await ui.press({ key: `hdrop-${s1.id}` })
  expect(await ui.find({ type: 'Button', key: `hrun-${s2.id}` })).toBeUndefined()
  // Withdrawing a predecessor (coordinator verified it succeeded via `!` or retry) unlocks its dependent.
  expect(await ui.find({ type: 'Button', key: `hrun-${w2.id}` })).toBeUndefined()
  await $.tool.call({ tool: 'mcp__session-orchestration__hand_command', key: 'PROJ-2', command: 'make release', withdraw: true })
  expect(await ui.find({ type: 'Button', key: `hrun-${w2.id}` })).toBeDefined()
  await ui.press({ key: `hrun-${w2.id}` })
  expect(calls.map(c => c.command)).toEqual(['npm run release', 'make deploy'])
  await ui.unmount()
})

test('a fresh pane unlocks a dependent from persisted handed-done, keeps expired done records while a live dependent needs them, and drops unreferenced expired ones', async ($, on) => {
  const s2 = { id: '6'.repeat(16), key: 'PROJ-1', session: 'sess-1', cwd: '/w', account: '', command: 'install-agent', what: 'Installs', at: 9001, after: 'npm run release' }
  const staleDep = { id: '7'.repeat(16), key: 'PROJ-2', session: 'sess-1', cwd: '/w', account: '', command: 'deploy', what: 'Deploys', at: 9001, after: 'build' }
  const otherDep = { id: 'a'.repeat(16), key: 'OTHER-1', session: 'sess-99', cwd: '/other', account: '', command: 'publish', what: 'Publishes', at: 9001, after: 'c'.repeat(16) }
  const freshDone = { id: '8'.repeat(16), key: 'PROJ-1', command: 'npm run release', at: 9500 }
  const keptDone = { id: '9'.repeat(16), key: 'PROJ-2', command: 'build', at: 10_000 - HANDED_TTL - 1 }
  const otherKeptDone = { id: 'c'.repeat(16), key: 'OTHER-1', command: 'pack', at: 10_000 - HANDED_TTL - 1 }
  const orphanDone = { id: 'd'.repeat(16), key: 'PROJ-3', command: 'build', at: 10_000 - HANDED_TTL - 1 }
  const { ui, rm, calls } = await pane($, on, [s2, staleDep, otherDep], () => ({ result: { stdout: 'ok', stderr: '', interrupted: false }, text: 'ok' }), '', [freshDone, keptDone, otherKeptDone, orphanDone])
  expect(await ui.find({ type: 'Button', key: `hrun-${s2.id}` })).toBeDefined()
  expect(await ui.find({ type: 'Button', key: `hrun-${staleDep.id}` })).toBeDefined()
  expect(rm).not.toContain(`${DONE}/${keptDone.id}.json`)
  expect(rm).not.toContain(`${DONE}/${otherKeptDone.id}.json`)
  expect(rm).toContain(`${DONE}/${orphanDone.id}.json`)
  await ui.press({ key: `hrun-${s2.id}` })
  await ui.press({ key: `hrun-${staleDep.id}` })
  expect(calls.map(c => c.command)).toEqual(['install-agent', 'deploy'])
  await ui.unmount()
})
