import { expect, mock, test } from 'claude-code/testing'
import { claimAndSubmit, editStore, hex16, nestedKey, nestedNote, parseNestedRoots, sendHeld } from './register'

// Nested projects' asks (relaying.md, Nested projects' asks): listed on an ancestor coordinator's pane, answered there.

test('nested projects: --nested-roots lines parse, a short key gets the project prefix, a tracker or prefixed key stays', () => {
  expect(parseNestedRoots('/w/hivemind\thivemind-coordinator\nfailed: boom\n/w/x\n\tx-coordinator\n/w/y\tnot a name')).toEqual([{ root: '/w/hivemind', name: 'hivemind-coordinator' }])
  expect(parseNestedRoots('')).toEqual([])
  expect(nestedKey('hivemind-coordinator', 'fix-x')).toBe('hivemind-fix-x')
  expect(nestedKey('hivemind-coordinator', 'hivemind-fix-x')).toBe('hivemind-fix-x')
  expect(nestedKey('hivemind-coordinator', 'ABC-12')).toBe('ABC-12')
})

// claimAndSubmit on a hand-made `$`, as register.test.ts's: files kept per path, so the two stores stay apart.
test('a click on a nested project\'s ask claims it in that project\'s store and sends the full-key answer and the routing line', async () => {
  const ask = { id: '3', key: 'fix-x', question: 'Merge PR 7?', options: ['Yes', 'No'], at: 0, session: 'hivemind-fix-x', action: 'gh pr merge 7' }
  const own = { id: '3', key: 'OWN-1', question: 'Merge own?', options: ['Yes', 'No'], at: 0 }
  const NESTED = '/h/.cache/session-status/asks/nested.json'
  const files = new Map<string, string>([[NESTED, JSON.stringify([ask])]])
  const store = new Map<string, { value: unknown; version: number }>([['session-orchestration/asks', { value: [own], version: 1 }]])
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
    env: { get: async () => '/h' },
    fs: {
      read: async (p: string) => files.get(p) ?? '', write: async (p: string, t: string) => { files.set(p, t) },
      exists: async () => false, list: async () => [],
    },
    process: { run: async () => ({ exitCode: 0, stdout: '', stderr: '' }) },
    plugin: { root: '/plugin' },
    session: { id: async () => 'coord-1' },
    ui: { status: () => undefined, toast: () => undefined },
    prompt: { submit: async (e: { text: string }) => { submits.push(e.text); return { text: e.text } } },
  } as unknown as Parameters<typeof claimAndSubmit>[0]
  const n = { root: '/w/hivemind', name: 'hivemind-coordinator' }
  const key = nestedKey(n.name, ask.key)
  const edit = (f: Parameters<typeof editStore>[2]) => editStore($, NESTED, f)
  const c = await claimAndSubmit($, ask, 'Yes', 'x', { grant: true, edit, key, note: nestedNote(n, ask, key), id: 'nabc-3' })
  expect(c).not.toBeNull()
  expect((JSON.parse(files.get(NESTED) ?? '[]') as { sending?: number }[]).map(a => a.sending)).toEqual([1000]) // claimed there
  void sendHeld($)
  expect(await c!.sent).toBeUndefined()
  expect(files.get(NESTED)).toBe('[]') // dropped from its store on delivery
  expect(store.get('session-orchestration/asks')?.value).toEqual([own]) // this project's ask of the same id untouched
  expect(submits).toEqual([
    'Approval pane answer for hivemind-fix-x: Yes. Asked: Merge PR 7? Action: gh pr merge 7\n' +
    'Coordinator pane: the answer above is to ask #3 of the nested project /w/hivemind (coordinator hivemind-coordinator), asked there under fix-x: relay it per relaying.md (Nested projects\' asks): session-status --relay hivemind-fix-x to the session that runs it (hivemind-fix-x), then tell hivemind-coordinator, which approves nothing.',
  ])
  // The grant carries the full key, in a file named apart from this project's ask 3.
  const [grantFile, grant] = [...files].find(([p]) => p.includes('/grants/')) ?? []
  expect(grantFile).toMatch(/\/grants\/act-nabc-3-1\.json$/)
  expect(JSON.parse(grant ?? '{}')).toMatchObject({ key: 'hivemind-fix-x', session: 'hivemind-fix-x', action: 'gh pr merge 7' })
  // A second click finds it gone.
  expect(await claimAndSubmit($, ask, 'No', 'x', { edit, key })).toBeNull()
})

const PANE = { plugin: 'session-orchestration', component: 'Pane', requestId: 'coordinator' } as const
const PROPS = { title: 'Coordinator', isFocused: false, bodyColumns: 120, placement: 'dock', scroll: { offset: 0, bodyRows: 40 }, view: {} } as const

test('the pane lists an opted-in nested project\'s asks with an action in a box of their own; a click answers it there', async ($, on) => {
  const clock = mock.clock(on)
  mock.env(on, { HOME: '/h' })
  const nestedFile = `/h/.cache/session-status/asks/${await hex16('/w/hivemind')}.json`
  const asks = [
    { id: '3', key: 'fix-x', question: 'Merge PR 7?', options: ['Yes', 'No'], at: 0, session: 'hivemind-fix-x', action: 'gh pr merge 7' },
    { id: '4', key: 'start-y', question: 'Start y?', options: ['Yes', 'No'], at: 0, session: 'hivemind-y' }, // a start ask: stays there
    { id: '5', key: 'migrate-m10', question: 'Apply m10?', options: ['Yes', 'No'], at: 0, action: 'apply m10' }, // its coordinator's own
  ]
  const files = new Map<string, string>([[nestedFile, JSON.stringify(asks)]])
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
    exitCode: 0, stdout: e.argv.includes('--nested-roots') ? '/w/hivemind\thivemind-coordinator' : '', stderr: '',
    isStdoutTruncated: false, isStderrTruncated: false },
  }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const submitted: string[] = []
  on('prompt.submit', async (_, e) => {
    submitted.push(e.text)
    return { text: e.text }
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  await clock.advance(0)
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  expect((await ui.find({ type: 'Text', text: /APPROVE · hivemind-coordinator/ }))?.text).toBe(" ⚑ APPROVE · hivemind-coordinator 1  /w/hivemind")
  const pre = `ask-n-${await hex16('/w/hivemind')}-`
  expect(await ui.find({ type: 'Button', key: `${pre}4-0` })).toBeUndefined()
  expect(await ui.find({ type: 'Button', key: `${pre}5-0` })).toBeUndefined()
  await ui.press({ key: `${pre}3-0` })
  await clock.advance(0)
  // The last ask answered: it goes at once.
  expect(submitted).toEqual([expect.stringMatching(/^Approval pane answer for hivemind-fix-x: Yes\. Asked: Merge PR 7\? Action: gh pr merge 7\nCoordinator pane: the answer above is to ask #3 of the nested project \/w\/hivemind /)])
  expect((JSON.parse(files.get(nestedFile) ?? '[]') as { id: string }[]).map(a => a.id)).toEqual(['4', '5'])
  await ui.unmount()
})

test('a project set to all: its line parses with all, and its asks without an action list and route to its coordinator', async ($, on) => {
  expect(parseNestedRoots('/w/so\tso-coordinator\tall\n/w/x\tx-coordinator\tsome')).toEqual([{ root: '/w/so', name: 'so-coordinator', all: true }])
  const clock = mock.clock(on)
  mock.env(on, { HOME: '/h' })
  const nestedFile = `/h/.cache/session-status/asks/${await hex16('/w/so')}.json`
  const asks = [
    { id: '4', key: 'start-y', question: 'Start y?', options: ['Yes', 'No'], at: 0, session: 'so-y' }, // a start ask: listed
    { id: '6', key: 'plan-z', question: 'Which plan?', options: ['A', 'B'], at: 0 }, // a choice: listed
    { id: '5', key: 'migrate-m10', question: 'Apply m10?', options: ['Yes', 'No'], at: 0, action: 'apply m10' }, // still its own
    { id: '7', key: 'link-bob', question: 'Send link message to bob?', options: ['Yes', 'No'], at: 0 }, // its own pane's Yes only
  ]
  const files = new Map<string, string>([[nestedFile, JSON.stringify(asks)]])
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
    exitCode: 0, stdout: e.argv.includes('--nested-roots') ? '/w/so\tso-coordinator\tall' : '', stderr: '',
    isStdoutTruncated: false, isStderrTruncated: false },
  }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const submitted: string[] = []
  on('prompt.submit', async (_, e) => {
    submitted.push(e.text)
    return { text: e.text }
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  await clock.advance(0)
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  expect((await ui.find({ type: 'Text', text: /APPROVE · so-coordinator/ }))?.text).toBe(' ⚑ APPROVE · so-coordinator 2  /w/so')
  const pre = `ask-n-${await hex16('/w/so')}-`
  expect(await ui.find({ type: 'Button', key: `${pre}5-0` })).toBeUndefined()
  expect(await ui.find({ type: 'Button', key: `${pre}7-0` })).toBeUndefined()
  await ui.press({ key: `${pre}6-1` })
  await ui.press({ key: `${pre}4-0` })
  await clock.advance(0)
  // The last ask answered: both go at once, each with the line that sends it to its coordinator, which acts on it.
  expect(submitted).toEqual([
    'Approval pane answer for so-plan-z: B. Asked: Which plan?\n' +
    'Coordinator pane: the answer above is to ask #6 of the nested project /w/so (coordinator so-coordinator), asked there under plan-z: send so-coordinator the answer line and this line as they are, in one message, per relaying.md (Nested projects\' asks): it acts on the answer; you relay nothing unless it asks.\n' +
    'Approval pane answer for so-start-y: Yes. Asked: Start y? Starts: so-y\n' +
    'Coordinator pane: the answer above is to ask #4 of the nested project /w/so (coordinator so-coordinator), asked there under start-y: send so-coordinator the answer line and this line as they are, in one message, per relaying.md (Nested projects\' asks): it acts on the answer; you relay nothing unless it asks.',
  ])
  expect((JSON.parse(files.get(nestedFile) ?? '[]') as { id: string }[]).map(a => a.id)).toEqual(['5', '7'])
  await ui.unmount()
})

// A hand-made `$` with a grants folder: rm -f through runBash deletes from `files`, and `--root` answers `root`.
function hand(files: Map<string, string>, root = '', own: unknown[] = [{ id: '9', key: 'OWN-1', question: 'Own?', options: ['Yes', 'No'], at: 0 }]) {
  const store = new Map<string, { value: unknown; version: number }>([['session-orchestration/asks', { value: own, version: 1 }]])
  const submits: string[] = []
  const removed: string[] = []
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
    env: { get: async () => '/h' },
    fs: {
      read: async (p: string) => files.get(p) ?? '', write: async (p: string, t: string) => { files.set(p, t) },
      exists: async (d: string) => [...files.keys()].some(p => p.startsWith(`${d}/`)),
      list: async (d: string) => [...files.keys()].filter(p => p.startsWith(`${d}/`)).map(p => ({ kind: 'file', name: p.slice(d.length + 1) })),
    },
    process: {
      run: async (argv: string[]) => {
        const i = argv.indexOf('rm -f "$@"')
        if (i >= 0) for (const p of argv.slice(i + 2)) if (files.delete(p)) removed.push(p)
        return { exitCode: 0, stdout: argv.includes('--root') ? root : '', stderr: '' }
      },
    },
    plugin: { root: '/plugin' },
    session: { id: async () => 'coord-1' },
    ui: { status: () => undefined, toast: () => undefined },
    prompt: { submit: async (e: { text: string }) => { submits.push(e.text); return { text: e.text } } },
  } as unknown as Parameters<typeof claimAndSubmit>[0]
  return { $, submits, removed }
}
const GRANTS = '/h/.cache/session-status/grants'
const NESTED_FILE = '/h/.cache/session-status/asks/nested.json'
const MERGE = { id: '3', key: 'fix-x', question: 'Merge PR 7?', options: ['Yes', 'No'], at: 0, session: 'hivemind-fix-x', action: 'gh pr merge 7' }
const grantOf = (key: string) => JSON.stringify({ kind: 'action', session: 'hivemind-fix-x', key, action: 'gh pr merge 7', at: 1, by: 'other' })

test('a nested ask its coordinator cancelled during the hold: the answer isn\'t sent and its grant goes', async () => {
  const files = new Map<string, string>([[NESTED_FILE, JSON.stringify([MERGE])]])
  const { $, submits, removed } = hand(files)
  const edit = (f: Parameters<typeof editStore>[2]) => editStore($, NESTED_FILE, f)
  const c = await claimAndSubmit($, MERGE, 'Yes', 'x', { grant: true, edit, key: 'hivemind-fix-x', id: 'nabc-3' })
  expect(c).not.toBeNull()
  files.set(NESTED_FILE, '[]') // its coordinator's cancel_approval
  await sendHeld($)
  expect(await c!.sent).toBe('withdrawn')
  expect(submits).toEqual([])
  expect(removed).toContain(`${GRANTS}/act-nabc-3-1.json`) // written by its gate, then dropped
  expect([...files.keys()].filter(p => p.startsWith(GRANTS))).toEqual([])
})

test('a stuck send in a nested store is answerable again; a No there voids grants under its short and full key', async () => {
  const files = new Map<string, string>([
    [NESTED_FILE, JSON.stringify([{ ...MERGE, sending: 1000 - 10 * 60_000 }])],
    [`${GRANTS}/act-1-1.json`, grantOf('fix-x')], [`${GRANTS}/act-2-1.json`, grantOf('hivemind-fix-x')], [`${GRANTS}/act-3-1.json`, grantOf('other-y')],
  ])
  const { $, submits } = hand(files)
  const edit = (f: Parameters<typeof editStore>[2]) => editStore($, NESTED_FILE, f)
  const c = await claimAndSubmit($, MERGE, 'No', 'x', { grant: true, edit, key: 'hivemind-fix-x', id: 'nabc-3' })
  expect(c).not.toBeNull()
  await sendHeld($)
  expect(await c!.sent).toBeUndefined()
  expect(submits).toEqual([expect.stringMatching(/^Approval pane answer for hivemind-fix-x: No\./)])
  expect([...files.keys()].filter(p => p.startsWith(GRANTS))).toEqual([`${GRANTS}/act-3-1.json`])
})

// Last: it sets the module's cached project root.
test('this project\'s own No voids a grant an ancestor\'s pane wrote under its full key', async () => {
  const files = new Map<string, string>([[`${GRANTS}/act-n1-1.json`, grantOf('hivemind-fix-x')]])
  const mine = { id: '9', key: 'fix-x', question: 'Merge PR 7?', options: ['Yes', 'No'], at: 0 }
  const { $ } = hand(files, '/w/hivemind', [mine])
  const c = await claimAndSubmit($, mine, 'No', 'x', { checked: true })
  expect(c).not.toBeNull()
  await sendHeld($)
  expect(await c!.sent).toBeUndefined()
  expect([...files.keys()].filter(p => p.startsWith(GRANTS))).toEqual([])
})
