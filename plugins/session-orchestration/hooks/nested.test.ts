import { expect, mock, test } from 'claude-code/testing'
import { HOLD_MS, claimAndSubmit, editStore, hex16, nestedKey, nestedNote, parseNestedRoots, sendHeld, takeAnswered } from './register'

// Nested projects' asks (relaying.md, Nested projects' asks): listed on an ancestor coordinator's pane, answered there,
// and taken by the nested project's own pane (takeAnswered).

// This project's root in the hand-made tests (the module caches the first root it reads), the ancestor's session.
const ROOT = '/w/up'
const OUTER = '0e2b6c1a-1111-4222-8333-444455556666'
const GRANTS = '/h/.cache/session-status/grants'
const NESTED_FILE = '/h/.cache/session-status/asks/nested.json'
// Lets the delivered answer's store writes finish (all of them resolve at once here).
const tick = async () => { for (let i = 0; i < 100; i++) await Promise.resolve() }

// A hand-made `$` with a grants folder: rm -f through runBash deletes from `files`, `--root` answers `root`, the name
// check passes, and `run` answers any other command first (false: exit 1).
type Init = { cwd?: string; stdin?: string; env?: Record<string, string> }
function hand(files: Map<string, string>, o: { root?: string; own?: unknown[]; now?: number; run?: (argv: string[], init: Init) => string | false | undefined } = {}) {
  const store = new Map<string, { value: unknown; version: number }>([['session-orchestration/asks', { value: o.own ?? [{ id: '9', key: 'OWN-1', question: 'Own?', options: ['Yes', 'No'], at: 0 }], version: 1 }]])
  const submits: string[] = []
  const removed: string[] = []
  const toasts: string[] = []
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
    clock: { now: async () => o.now ?? 1000, after: () => ({ cancel: () => undefined }) },
    env: { get: async () => '/h' },
    fs: {
      read: async (p: string) => files.get(p) ?? '', write: async (p: string, t: string) => { files.set(p, t) },
      exists: async (d: string) => [...files.keys()].some(p => p.startsWith(`${d}/`)),
      list: async (d: string) => [...files.keys()].filter(p => p.startsWith(`${d}/`)).map(p => ({ kind: 'file', name: p.slice(d.length + 1) })),
    },
    process: {
      run: async (argv: string[], init: Init = {}) => {
        const i = argv.indexOf('rm -f "$@"')
        if (i >= 0) for (const p of argv.slice(i + 2)) if (files.delete(p)) removed.push(p)
        // takeAnswered's take-once stamp: exit 3 when it's there, else made; rmdir removes it.
        const p = argv[argv.length - 1] ?? ''
        if (argv.some(x => x.startsWith('d=${1%/*}'))) {
          if (files.has(p)) return { exitCode: 3, stdout: '', stderr: '' }
          files.set(p, '')
        }
        if (argv.includes('rmdir "$1"')) files.delete(p)
        const out = o.run?.(argv, init)
        if (out === false) return { exitCode: 1, stdout: '', stderr: '' }
        return { exitCode: 0, stdout: out ?? (argv.includes('root') ? o.root ?? ROOT : argv.includes('name-check') ? 'free next' : ''), stderr: '' }
      },
    },
    plugin: { root: '/plugin' },
    session: { id: async () => OUTER, cwd: async () => '/w' },
    ui: { status: () => undefined, toast: (t: string) => { toasts.push(t) } },
    prompt: { submit: async (e: { text: string }) => { submits.push(e.text); return { text: e.text } } },
  } as unknown as Parameters<typeof claimAndSubmit>[0]
  return { $, submits, removed, store, toasts }
}
const grantFiles = (files: Map<string, string>) => [...files.keys()].filter(p => p.startsWith(GRANTS) && !p.startsWith(`${GRANTS}/taken/`))
const stamps = (files: Map<string, string>) => [...files.keys()].filter(p => p.startsWith(`${GRANTS}/taken/`))

test('nested projects: --nested-roots lines parse, a short key gets the project prefix, a tracker or prefixed key stays', () => {
  expect(parseNestedRoots('/w/hivemind\thivemind-coordinator\nfailed: boom\n/w/x\n\tx-coordinator\n/w/y\tnot a name')).toEqual([{ root: '/w/hivemind', name: 'hivemind-coordinator' }])
  expect(parseNestedRoots('')).toEqual([])
  expect(nestedKey('hivemind-coordinator', 'fix-x')).toBe('hivemind-fix-x')
  expect(nestedKey('hivemind-coordinator', 'hivemind-fix-x')).toBe('hivemind-fix-x')
  expect(nestedKey('hivemind-coordinator', 'ABC-12')).toBe('ABC-12')
})

test('a click on a nested project\'s ask sends the full-key answer and the note, and records it on the ask there, with no grant', async () => {
  const ask = { id: '3', key: 'fix-x', question: 'Merge PR 7?', options: ['Yes', 'No'], at: 0, session: 'hivemind-fix-x', action: 'gh pr merge 7' }
  const own = { id: '3', key: 'OWN-1', question: 'Merge own?', options: ['Yes', 'No'], at: 0 }
  const files = new Map<string, string>([[NESTED_FILE, JSON.stringify([ask])]])
  const { $, submits, store } = hand(files, { own: [own] })
  const n = { root: '/w/hivemind', name: 'hivemind-coordinator' }
  const key = nestedKey(n.name, ask.key)
  const edit = (f: Parameters<typeof editStore>[2]) => editStore($, NESTED_FILE, f)
  const route = { by: OUTER, cwd: '/w', name: 'up-coordinator' }
  const c = await claimAndSubmit($, ask, 'Yes', 'x', { grant: false, edit, key, note: nestedNote(n, ask), id: 'nabc-3', route })
  expect(c).not.toBeNull()
  expect((JSON.parse(files.get(NESTED_FILE) ?? '[]') as { sending?: number }[]).map(a => a.sending)).toEqual([1000]) // claimed there
  void sendHeld($)
  expect(await c!.sent).toBeUndefined()
  expect(JSON.parse(files.get(NESTED_FILE) ?? '[]')).toEqual([{ ...ask, answered: { ...route, option: 'Yes', at: 1000 } }]) // kept, answered
  expect(store.get('session-orchestration/asks')?.value).toEqual([own]) // this project's ask of the same id untouched
  expect(submits).toEqual([
    'Approval pane answer for hivemind-fix-x: Yes. Asked: Merge PR 7? Action: gh pr merge 7\n' +
    'Coordinator pane: that answer went to hivemind-coordinator (ask #3 of /w/hivemind) as its own pane\'s answer; nothing for you to do.',
  ])
  expect(grantFiles(files)).toEqual([]) // that project's pane writes the grant when it takes the answer
  // A second click here finds it answered.
  expect(await claimAndSubmit($, ask, 'No', 'x', { edit, key, route })).toBeNull()
})

// The claim the pane and the hivemind app both take before answering an ask (claim.sh, its rules: claim.test.sh).
const CLAIMED = { id: '4', key: 'fix-y', question: 'Go on?', options: ['Yes', 'No'], at: 7 }
const ASK_CLAIM = NESTED_FILE.replace('.json', '-4-7.claim')
function claims(held: Map<string, { st: string; run: string }>, log: string[]) {
  return (argv: string[]) => {
    const i = argv.findIndex(a => a.endsWith('/hooks/claim.sh'))
    if (i < 0) return
    const [cmd = '', path = '', run = '', , , , dead] = argv.slice(i + 1)
    const was = held.get(path)
    if (cmd === 'state') return argv.slice(i + 2).map(p => `${p}\t${held.get(p)?.st ?? 'none'}\t${held.get(p)?.run ?? ''}\tapp\n`).join('')
    log.push(cmd)
    if (cmd === 'take' ? was : cmd === 'takeover' ? was?.run !== dead : was?.run !== run) return false
    if (cmd === 'release') held.delete(path)
    else held.set(path, { st: 'own', run })
    return ''
  }
}
const answerClaimed = ($: ReturnType<typeof hand>['$'], more: object = {}) =>
  claimAndSubmit($, CLAIMED, 'Yes', 'x', { grant: false, checked: true, edit: f => editStore($, NESTED_FILE, f), key: 'fix-y', id: 'nabc-4', rootId: 'nested', ...more })

test('an ask the app is answering is not answered here; a dead claim is taken over by the click, held while it sends and freed after', async () => {
  const files = new Map([[NESTED_FILE, JSON.stringify([CLAIMED])]]), held = new Map([[ASK_CLAIM, { st: 'live', run: 'r-app' }]]), log: string[] = []
  const { $, submits } = hand(files, { run: claims(held, log) })
  expect(await answerClaimed($)).toBeNull()
  void sendHeld($)
  await tick()
  expect(submits).toEqual([])
  expect(files.get(NESTED_FILE)).toBe(JSON.stringify([CLAIMED])) // not marked as sending either
  expect(held.get(ASK_CLAIM)?.run).toBe('r-app')
  held.set(ASK_CLAIM, { st: 'dead', run: 'r-app' })
  const c = await answerClaimed($)
  expect(c).not.toBeNull()
  expect(held.get(ASK_CLAIM)?.st).toBe('own')
  void sendHeld($)
  await c!.sent
  await tick()
  expect(submits).toHaveLength(1)
  expect(log).toEqual(['take', 'takeover', 'release'])
  expect(held.size).toBe(0)
})

test('an ask put back because its answer was dropped frees the claim', async () => {
  const files = new Map([[NESTED_FILE, JSON.stringify([CLAIMED])]]), held = new Map<string, { st: string; run: string }>(), log: string[] = []
  const { $ } = hand(files, { run: claims(held, log) })
  Object.assign($.prompt, { submit: async () => ({ drop: 'no' }) })
  const c = await answerClaimed($)
  void sendHeld($)
  await c!.sent.catch(() => undefined)
  await tick()
  expect(log).toEqual(['take', 'release'])
  expect((JSON.parse(files.get(NESTED_FILE) ?? '[]') as { sending?: number }[]).map(a => a.sending)).toEqual([undefined])
})

test('an ask gone by the time it is claimed sends nothing and frees the claim', async () => {
  const files = new Map([[NESTED_FILE, '[]']]), held = new Map<string, { st: string; run: string }>(), log: string[] = []
  const { $, submits } = hand(files, { run: claims(held, log) })
  expect(await answerClaimed($)).toBeNull()
  expect(log).toEqual(['take', 'release'])
  expect(held.size).toBe(0)
  expect(submits).toEqual([])
})

test('a click answers a nested ask whose earlier send died: its claim dead, or none and 10 minutes gone; a newer send with no claim is left alone', async () => {
  const now = 60 * 60_000
  const click = async (sending: number, dead: boolean) => {
    const files = new Map([[NESTED_FILE, JSON.stringify([{ ...CLAIMED, sending }])]])
    const held = new Map(dead ? [[ASK_CLAIM, { st: 'dead', run: 'r-gone' }]] : [])
    const { $, submits } = hand(files, { now, run: claims(held, []) })
    const c = await answerClaimed($)
    void sendHeld($)
    await c?.sent
    await tick()
    expect(held.size).toBe(0)
    return submits.length
  }
  expect(await click(now - 60_000, true)).toBe(1)
  expect(await click(now - 30 * 60_000, false)).toBe(1)
  expect(await click(now - 60_000, false)).toBe(0)
})

test('an ask being sent stays so while its claim is live, however long; a dead claim makes it answerable, and with none 10 minutes do', async () => {
  const now = 60 * 60_000, held = new Map([[ASK_CLAIM, { st: 'live', run: 'r-app' }]])
  const after = async (sending: number) => {
    const files = new Map([[NESTED_FILE, JSON.stringify([{ ...CLAIMED, sending }])]])
    const { $ } = hand(files, { now, run: claims(held, []) })
    let seen: { sending?: number }[] = []
    await editStore($, NESTED_FILE, l => { seen = l; return l })
    return seen[0]?.sending
  }
  expect(await after(1)).toBe(1)
  held.set(ASK_CLAIM, { st: 'dead', run: 'r-app' })
  expect(await after(now - 1)).toBeUndefined()
  held.clear()
  expect(await after(now - 1)).toBe(now - 1)
  expect(await after(1)).toBeUndefined()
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
    { id: '6', key: 'feat-z', question: 'Ship z?', options: ['Yes', 'No'], at: 0, feature: { slices: ['hivemind-z-c1'], covers: ['land'], days: 3 } }, // a feature ask: listed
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
    exitCode: 0, stderr: '', isStdoutTruncated: false, isStderrTruncated: false,
    stdout: e.argv.includes('nested') ? '/w/hivemind\thivemind-coordinator' : e.argv.includes('root') ? ROOT : e.argv.includes('name-check') ? 'free next' : '',
  } }))
  on('session.id', async () => ({ value: OUTER }))
  on('session.cwd', async () => ({ value: '/w' }))
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  const submitted: string[] = []
  on('prompt.submit', async (_, e) => {
    submitted.push(e.text)
    return { text: e.text }
  })
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  await clock.advance(0)
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  expect((await ui.find({ type: 'Text', text: /APPROVE · hivemind-coordinator/ }))?.text).toBe(" ⚑ APPROVE · hivemind-coordinator 2  /w/hivemind")
  const pre = `ask-n-${await hex16('/w/hivemind')}-`
  expect(await ui.find({ type: 'Button', key: `${pre}4-0` })).toBeUndefined()
  expect(await ui.find({ type: 'Button', key: `${pre}5-0` })).toBeUndefined()
  expect(await ui.find({ type: 'Button', key: `${pre}6-0` })).toBeDefined()
  expect((await ui.find({ type: 'Text', text: /^Covers: land/ }))?.text).toMatch(/^Covers: land · Slices: hivemind-z-c1 · until /)
  await ui.press({ key: `${pre}3-0` })
  await clock.advance(HOLD_MS) // the feature ask still waits: the answer goes once the hold ends
  // It goes, and waits in that project's store for its own pane.
  expect(submitted).toEqual([expect.stringMatching(/^Approval pane answer for hivemind-fix-x: Yes\. Asked: Merge PR 7\? Action: gh pr merge 7\nCoordinator pane: that answer went to hivemind-coordinator \(ask #3 of \/w\/hivemind\) as its own pane's answer; nothing for you to do\.$/)])
  const kept = JSON.parse(files.get(nestedFile) ?? '[]') as { id: string; answered?: unknown }[]
  expect(kept.map(a => a.id)).toEqual(['3', '4', '5', '6'])
  expect(kept[0]?.answered).toEqual({ by: OUTER, cwd: '/w', name: 'up-coordinator', option: 'Yes', at: expect.any(Number) })
  expect(await ui.find({ type: 'Button', key: `${pre}3-0` })).toBeUndefined()
  expect((await ui.find({ type: 'Text', text: /waiting for hivemind-coordinator/ }))?.text).toBe('1 answer waiting for hivemind-coordinator')
  await ui.unmount()
})

test('a project set to all: its line parses with all, and its asks without an action list and go to its own pane', async ($, on) => {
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
    exitCode: 0, stderr: '', isStdoutTruncated: false, isStderrTruncated: false,
    stdout: e.argv.includes('nested') ? '/w/so\tso-coordinator\tall' : e.argv.includes('root') ? ROOT : e.argv.includes('name-check') ? 'free next' : '',
  } }))
  on('session.id', async () => ({ value: OUTER }))
  on('session.cwd', async () => ({ value: '/w' }))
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
  // The last ask answered: both go at once, each with the line saying it went to that project's own pane.
  expect(submitted).toEqual([
    'Approval pane answer for so-plan-z: B. Asked: Which plan?\n' +
    'Coordinator pane: that answer went to so-coordinator (ask #6 of /w/so) as its own pane\'s answer; nothing for you to do.\n' +
    'Approval pane answer for so-start-y: Yes. Asked: Start y? Starts: so-y\n' +
    'Coordinator pane: that answer went to so-coordinator (ask #4 of /w/so) as its own pane\'s answer; nothing for you to do.',
  ])
  expect((JSON.parse(files.get(nestedFile) ?? '[]') as { id: string; answered?: { option: string } }[]).map(a => [a.id, a.answered?.option]))
    .toEqual([['4', 'Yes'], ['6', 'B'], ['5', undefined], ['7', undefined]])
  await ui.unmount()
})

// takeAnswered, on this project's (ROOT's) pane: the ancestor at /w answered ask #3 at 500 s. verify-approval.sh is
// mocked as the ancestor's transcript would answer it: only the line it holds (`row`, at `rowAt` s), from NOT_BEFORE on.
const ASKED = { id: '3', key: 'fix-x', question: 'Merge PR 7?', options: ['Yes', 'No'], at: 0, session: 'up-fix-x', action: 'gh pr merge 7' }
const ROW = 'Approval pane answer for up-fix-x: Yes. Asked: Merge PR 7? Action: gh pr merge 7'
const ANSWERED = { option: 'Yes', by: OUTER, cwd: '/w', name: 'w-coordinator', at: 500_000 }
function taker(o: { answered?: Partial<typeof ANSWERED>; ask?: Partial<typeof ASKED>; now?: number; nested?: string; row?: string; rowAt?: number } = {}) {
  const files = new Map<string, string>()
  const verifies: { args: string[]; init: Init }[] = []
  const own = [{ ...ASKED, ...o.ask, answered: { ...ANSWERED, ...o.answered } }]
  const h = hand(files, {
    own, now: o.now ?? 600_000,
    run: (argv, init) => {
      if (argv.includes('nested')) return init.cwd === '/w' ? o.nested ?? `${ROOT}\tup-coordinator` : ''
      if (!argv[1]?.endsWith('/verify-approval.sh')) return undefined
      verifies.push({ args: argv.slice(2), init })
      const row = 'row' in o ? o.row : ROW
      return init.stdin === row && Number(init.env?.NOT_BEFORE) <= (o.rowAt ?? 500) ? 'verified\nrow: r1#0' : 'rejected: no pane answer matches'
    },
  })
  const asks = () => h.store.get('session-orchestration/asks')?.value as { answered?: unknown; bounced?: string }[]
  return { ...h, files, verifies, asks }
}

test('takeAnswered: a verified answer from an ancestor\'s pane is submitted as this pane\'s own, with its grant and the click time', async () => {
  const t = taker()
  await takeAnswered(t.$)
  await sendHeld(t.$)
  await tick()
  expect(t.verifies).toEqual([{
    args: [OUTER, '/w', 'w-coordinator', 'up-fix-x'],
    init: { cwd: ROOT, stdin: ROW, timeoutMs: 60_000, env: { NOT_BEFORE: '500', MAX_AGE_H: '24', ROW_ID: '1' } },
  }])
  expect(stamps(t.files)).toEqual([`${GRANTS}/taken/${await hex16(`${OUTER}|r1#0`)}`])
  expect(t.submits).toEqual([
    'Approval pane answer for fix-x: Yes. Asked: Merge PR 7? Action: gh pr merge 7\n' +
    'Coordinator pane: the answer above was clicked at 1970-01-01T00:08:20Z on w-coordinator\'s pane, and counts from then.',
  ])
  const [grant] = grantFiles(t.files)
  expect(JSON.parse(t.files.get(grant ?? '') ?? '{}')).toMatchObject({ session: 'up-fix-x', action: 'gh pr merge 7' })
  expect(t.asks()).toEqual([]) // taken: gone from the store
})

test('takeAnswered: what it can\'t verify mints nothing and puts the ask back with the reason', async () => {
  const cases: [string, Parameters<typeof taker>[0], string, boolean][] = [
    ['a forged answer with no row', { row: undefined }, 'no pane answer matches', true],
    ['an option the row doesn\'t carry', { answered: { option: 'Delete prod' } }, 'no pane answer matches', true],
    ['a row older than the answer time', { answered: { at: 550_000 } }, 'no pane answer matches', true],
    ['an answer time older than the ask', { ask: { at: 520_000 } }, 'its time is outside the ask\'s', false],
    ['one over 24 hours', { now: 500_000 + 24 * 3600_000 + 1 }, 'not taken within 24 hours', false],
    ['from_ancestor off', { nested: '' }, '/w doesn\'t list this project as nested (approvals.from_ancestor off)', false],
    ['a cwd not above this project', { answered: { cwd: '/elsewhere' } }, '/elsewhere isn\'t a folder above this project', false],
  ]
  for (const [what, o, why, verified] of cases) {
    const t = taker(o)
    await takeAnswered(t.$)
    await sendHeld(t.$)
    await tick()
    expect([what, t.submits]).toEqual([what, []])
    expect([what, grantFiles(t.files)]).toEqual([what, []])
    expect([what, t.verifies.length]).toEqual([what, verified ? 1 : 0])
    const [a] = t.asks()
    expect([what, a?.answered, a?.bounced]).toEqual([what, undefined, `an answer from w-coordinator's pane didn't verify (${why}): answer here`])
  }
})

test('takeAnswered: a copy of a taken answer record is never taken again (the click\'s stamp)', async () => {
  const t = taker()
  await takeAnswered(t.$)
  await sendHeld(t.$)
  await tick()
  // A session writes the same ask and answer record back into the store (it's anyone's to write).
  await t.$.state.set({ plugin: 'session-orchestration', key: 'asks' } as never, [{ ...ASKED, answered: ANSWERED }])
  await takeAnswered(t.$)
  await sendHeld(t.$)
  await tick()
  expect(t.submits.length).toBe(1)
  expect(grantFiles(t.files).length).toBe(1)
  expect(t.asks()[0]?.bounced).toBe('an answer from w-coordinator\'s pane didn\'t verify (that click was taken already): answer here')
})

test('takeAnswered: a merge-shaped ask with no action writes no land grant (as Approve all merges)', async () => {
  const q = 'merge acme/hm#7'
  const t = taker({ ask: { question: q, action: undefined }, row: `Approval pane answer for up-fix-x: Yes. Asked: ${q} Starts: up-fix-x` })
  await takeAnswered(t.$)
  await sendHeld(t.$)
  await tick()
  expect(t.submits.length).toBe(1)
  expect(grantFiles(t.files)).toEqual([])
})

// A feature ask (asking.md, Feature asks): the ancestor's click names this project's root and its own click time in the
// Feature tail, writes no grant there; this pane takes it and writes the feature grant itself (`by` this coordinator),
// dated from the click, so the row the clicked-at line ages backs it.
const FEATURE = { slices: ['up-c1', 'up-c2'], covers: ['start' as const, 'land' as const, 'release' as const], days: 7 }
const FEAT_TAIL = ' Feature: start, land, release of up-c1, up-c2 in /w/up until 1970-01-08T00:08Z' // 500 s + 7 days, to the minute

test('a click on a nested project\'s feature ask sends the Feature tail with that project\'s root, and writes no grant here', async () => {
  const ask = { id: '4', key: 'feat', question: 'Ship it?', options: ['Yes', 'No'], at: 0, feature: FEATURE }
  const files = new Map<string, string>([[NESTED_FILE, JSON.stringify([ask])]])
  const { $, submits } = hand(files, { now: 500_000 })
  const n = { root: ROOT, name: 'up-coordinator' }
  const edit = (f: Parameters<typeof editStore>[2]) => editStore($, NESTED_FILE, f)
  const c = await claimAndSubmit($, ask, 'Yes', 'x', { grant: false, edit, key: nestedKey(n.name, ask.key), root: n.root, note: nestedNote(n, ask), id: 'nabc-4', route: { by: OUTER, cwd: '/w', name: 'w-coordinator' } })
  void sendHeld($)
  expect(await c!.sent).toBeUndefined()
  expect(submits[0]?.split('\n')[0]).toBe(`Approval pane answer for up-feat: Yes. Asked: Ship it?${FEAT_TAIL}`)
  expect(grantFiles(files)).toEqual([])
})

test('takeAnswered: a feature ask\'s answer from an ancestor\'s pane is taken here, and this pane writes the feature grant from the click', async () => {
  const files = new Map<string, string>()
  const verified: string[] = []
  const own = [{ id: '4', key: 'feat', question: 'Ship it?', options: ['Yes', 'No'], at: 0, feature: FEATURE, answered: ANSWERED }]
  const h = hand(files, {
    own, now: 600_000,
    run: (argv, init) => {
      if (argv.includes('nested')) return init.cwd === '/w' ? `${ROOT}\tup-coordinator` : ''
      if (!argv[1]?.endsWith('/verify-approval.sh')) return undefined
      verified.push(init.stdin ?? '')
      return init.stdin === `Approval pane answer for up-feat: Yes. Asked: Ship it?${FEAT_TAIL}` ? 'verified\nrow: r1#0' : 'rejected: no pane answer matches'
    },
  })
  await takeAnswered(h.$)
  await sendHeld(h.$)
  await tick()
  const quote = `Approval pane answer for feat: Yes. Asked: Ship it?${FEAT_TAIL}`
  expect(verified.length).toBe(1)
  expect(h.submits).toEqual([`${quote}\nCoordinator pane: the answer above was clicked at 1970-01-01T00:08:20Z on w-coordinator's pane, and counts from then.`])
  const [grant] = grantFiles(files)
  expect(grant).toMatch(/\/feat-4-500\.json$/)
  expect(JSON.parse(files.get(grant ?? '') ?? '{}')).toEqual({ kind: 'feature', key: 'feat', root: ROOT, slices: FEATURE.slices, covers: FEATURE.covers, until: 605_280, quote, at: 500, by: OUTER })
})

test('takeAnswered: a check that couldn\'t run leaves the answer for the next minute', async () => {
  const t = taker()
  t.verifies.length = 0
  const h = hand(t.files, { own: t.asks(), now: 600_000, run: argv => (argv[1]?.endsWith('/verify-approval.sh') ? 'jq: error' : argv.includes('nested') ? `${ROOT}\tup-coordinator` : undefined) })
  await takeAnswered(h.$)
  await sendHeld(h.$)
  expect(h.submits).toEqual([])
  expect((h.store.get('session-orchestration/asks')?.value as { answered?: unknown }[])[0]?.answered).toEqual(ANSWERED)
})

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
  expect(grantFiles(files)).toEqual([])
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
  expect(grantFiles(files)).toEqual([`${GRANTS}/act-3-1.json`])
})

test('this project\'s own No voids a grant an ancestor\'s pane wrote under its full key', async () => {
  const files = new Map<string, string>([[`${GRANTS}/act-n1-1.json`, grantOf('up-fix-x')]])
  const mine = { id: '9', key: 'fix-x', question: 'Merge PR 7?', options: ['Yes', 'No'], at: 0 }
  const { $ } = hand(files, { own: [mine] })
  const c = await claimAndSubmit($, mine, 'No', 'x', { checked: true })
  expect(c).not.toBeNull()
  await sendHeld($)
  expect(await c!.sent).toBeUndefined()
  expect(grantFiles(files)).toEqual([])
})
