import type { On } from 'claude-code'
import { expect, mock, test } from 'claude-code/testing'
import type { Engine } from 'claude-code/testing'

import './register'
import { HOLD_MS, parseActions, parseOverride } from './register'

test('parseOverride keeps valid fields, drops bad ones, and rejects the rest', () => {
  expect(parseOverride('{"model":"sonnet","effort":"low"}')).toEqual({ model: 'sonnet', effort: 'low' })
  expect(parseOverride('{"model":"opus[1m]"}')).toEqual({ model: 'opus[1m]' })
  expect(parseOverride('{"model":"rm -rf /","effort":"low"}')).toEqual({ effort: 'low' })
  expect(parseOverride('{"effort":"extreme"}')).toBeUndefined()
  expect(parseOverride('{')).toBeUndefined()
  expect(parseOverride('null')).toBeUndefined()
  expect(parseOverride('[1]')).toBeUndefined()
  expect(parseOverride('{"model":5,"effort":{}}')).toBeUndefined()
})

const PATH = '/h/.cache/session-status/settings/s1.json'
const step = async (
  $: Engine, extra: { agentId?: string; model?: string } = {},
) => {
  const s = $.turn.step({ turnId: 't', index: 0, model: 'opus', effort: 'max', messageCount: 1, ...extra })
  for await (const _ of s) { /* drain */ }
}

const setup = (on: On, file: string | undefined) => {
  mock.env(on, { HOME: '/h' })
  on('session.id', async () => ({ value: 's1' }))
  on('fs.read', async (_, e) => {
    if (e.path === PATH && file !== undefined) return { value: file }
    throw new Error('ENOENT')
  })
  const seen: [string | undefined, number | string | undefined][] = []
  on('turn.step', async function* (_, e) {
    seen.push([e.model, e.effort])
    return { turnId: e.turnId, index: e.index, answer: '', toolUses: [], stopReason: null, usage: null }
  })
  return seen
}

test('a main-loop step takes the override file\'s model and effort', async ($, on) => {
  const seen = setup(on, '{"model":"sonnet","effort":"low","by":"x","why":"y","at":"z"}')
  await step($)
  expect(seen).toEqual([['sonnet', 'low']])
})

test('an effort-only file leaves the model alone', async ($, on) => {
  const seen = setup(on, '{"effort":"low"}')
  await step($)
  expect(seen).toEqual([['opus', 'low']])
})

test('a subagent step is untouched', async ($, on) => {
  const seen = setup(on, '{"model":"sonnet","effort":"low"}')
  await step($, { agentId: 'a1' })
  expect(seen).toEqual([['opus', 'max']])
})

test('no file, or a malformed one, passes the step through', async ($, on) => {
  const none = setup(on, undefined)
  await step($)
  expect(none).toEqual([['opus', 'max']])
})

test('a malformed file passes the step through', async ($, on) => {
  const seen = setup(on, '{"model":')
  await step($)
  expect(seen).toEqual([['opus', 'max']])
})

test('a project action can\'t take j or v, the pane\'s own Up and Down a rung', () => {
  expect(parseActions('[{"label":"X","hotkey":"j","command":"x"}]').errors[0]).toMatch(/pane's own/)
  expect(parseActions('[{"label":"X","hotkey":"v","command":"x"}]').errors[0]).toMatch(/pane's own/)
})

const PANE = { plugin: 'session-orchestration', component: 'Pane', requestId: 'coordinator' } as const
const PROPS = { title: 'Coordinator', isFocused: false, bodyColumns: 160, placement: 'dock', scroll: { offset: 0, bodyRows: 60 }, view: {} } as const
const NOW = Date.UTC(2026, 9, 13, 12, 0)
const ACT = ['1a2b3c4d-aaaa', 'w1', 'blocked', String(NOW / 1000 - 60), '', '0', 'Done.', '300000', '1000000', 'idle', 'background'].join('\t')
const STATUS = `PROJ-4157  Code Review    app#76 OPEN no-human-approval  | no-wt | sess:"w1" blocked | Race to settle`

type Call = { args: string[], env: Record<string, string> | undefined }
// A press on the card's act-j / act-v, with the dry run answering `exitCode` and `out`. `then` runs on the mounted pane
// after the press. No project root is answered, so the asks stay in this session, and a click on one is how the test
// reads it: the answer the coordinator gets and the grant written carry its question, options, action and session.
const press = async ($: Engine, on: On, key: string, exitCode: number, out: string, then: (click: (key: string) => Promise<unknown>) => Promise<unknown> = async () => undefined) => {
  const clock = mock.clock(on, { now: NOW })
  mock.env(on, { HOME: '/h' })
  on('session.id', async () => ({ value: 's1' }))
  const calls: Call[] = []
  const toasts: string[] = []
  const submits: string[] = []
  const grants: string[] = []
  on('ui.toast', async (_, e) => { toasts.push(String(e.text ?? e)); return { value: undefined } })
  on('prompt.submit', async (_, e) => { submits.push(e.text); return { text: e.text } })
  on('fs.write', async (_, e) => { if (e.path.includes('/grants/act-')) grants.push(e.text); return { value: undefined } })
  on('fs.exists', async () => ({ value: false }))
  on('process.run', async (_, e) => {
    const args = e.argv.slice(2)
    calls.push({ args, env: e.init?.env })
    const dry = args.includes('--dry-run')
    const stdout = dry ? out : args[0] === '--activity' ? ACT : args.length === 0 ? STATUS : ''
    return { value: { exitCode: dry ? exitCode : 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('ui.open', async () => ({ value: { isPlaced: true } }))
  await $.tool.call({ tool: 'mcp__session-orchestration__open_pane' })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: PROPS })
  await ui.press({ key: 'refresh' })
  await ui.press({ key: 'task-PROJ-4157' })
  await ui.press({ key })
  const queued = (await ui.find({ type: 'Button', key: 'ask-1-0' }))?.text
  const submitted = [...submits]
  await then(async key => { await ui.press({ key }); await clock.advance(HOLD_MS) })
  await ui.unmount()
  return { calls, toasts, submits, submitted, grants, queued }
}

const UP = 'action: set 1a2b3c4d to model opus, effort xhigh\n'
const DOWN = 'action: set 1a2b3c4d to effort low\n'

test('j queues an Up a rung ask carrying the dry run\'s action and the coordinator as its session', async ($, on) => {
  const r = await press($, on, 'act-j', 5, `"w1" (1a2b3c4d): model opus, effort xhigh needs your approval\n${UP}`, click => click('ask-1-0'))
  expect(r.queued).toBe('Yes, set "w1" to model opus, effort xhigh')
  expect(r.submitted).toEqual([]) // nothing is sent until the user clicks
  expect(r.toasts).toContain('Up a rung for "w1" waits for your Yes in APPROVE')
  // the click on its Yes: the question and option it was queued with, and the grant with its action and session
  expect(r.submits).toEqual(['Approval pane answer for settings-1a2b3c4d: Yes, set "w1" to model opus, effort xhigh. Asked: Up a rung: set "w1" (1a2b3c4d) to model opus, effort xhigh? Action: set 1a2b3c4d to model opus, effort xhigh'])
  expect(r.grants).toHaveLength(1)
  expect(r.grants[0]).toContain('"action":"set 1a2b3c4d to model opus, effort xhigh"')
  expect(r.grants[0]).toContain('"session":"s1"')
})

test('v answers a Down a rung ask at once and writes its grant', async ($, on) => {
  const r = await press($, on, 'act-v', 0, DOWN)
  expect(r.submits).toEqual(['Approval pane answer for settings-1a2b3c4d: Yes, set "w1" to effort low. Asked: Down a rung: set "w1" (1a2b3c4d) to effort low? Action: set 1a2b3c4d to effort low'])
  expect(r.grants).toHaveLength(1)
  expect(r.grants[0]).toContain('"action":"set 1a2b3c4d to effort low"')
  expect(r.grants[0]).toContain('"session":"s1"')
  expect(r.queued).toBeUndefined() // answered, so no longer waiting
  expect(r.toasts).toContain('Down a rung for "w1": sent to the coordinator to apply')
})

test('the dry run runs with this coordinator\'s id, ending --up --dry-run', async ($, on) => {
  const r = await press($, on, 'act-j', 5, UP)
  const run = r.calls.find(c => c.args.includes('--dry-run'))
  expect(run?.env?.CLAUDE_CODE_SESSION_ID).toBe('s1')
  expect(run?.args.slice(-2)).toEqual(['--up', '--dry-run'])
})

test('v\'s dry run ends --down --dry-run', async ($, on) => {
  const r = await press($, on, 'act-v', 0, DOWN)
  expect(r.calls.find(c => c.args.includes('--dry-run'))?.args.slice(-2)).toEqual(['--down', '--dry-run'])
})

test('a dry run that fails toasts its line and queues nothing', async ($, on) => {
  const r = await press($, on, 'act-j', 2, 'no session 1a2b3c4d in any account\n')
  expect(r.toasts).toContain('Settings "w1": no session 1a2b3c4d in any account')
  expect(r.queued).toBeUndefined()
  expect(r.submits).toEqual([])
})

test('a normal step takes the override model', async ($, on) => {
  const seen = setup(on, '{"model":"sonnet","effort":"low"}')
  on('session.model', async () => ({ value: 'opus' }))
  await step($, { model: 'claude-opus-5-5' })
  expect(seen).toEqual([['sonnet', 'low']])
})

test('a fallback step keeps its model', async ($, on) => {
  const seen = setup(on, '{"model":"sonnet","effort":"low"}')
  on('session.model', async () => ({ value: 'opus' }))
  await step($, { model: 'claude-haiku-5-5' })
  expect(seen).toEqual([['claude-haiku-5-5', 'low']])
})

test('a session model that is not one family (opusplan) never reads as a fallback', async ($, on) => {
  const seen = setup(on, '{"model":"haiku","effort":"low"}')
  on('session.model', async () => ({ value: 'opusplan' }))
  await step($, { model: 'claude-sonnet-5-5' }) // opusplan sends sonnet in its execution steps
  expect(seen).toEqual([['haiku', 'low']])
})

// Last in the file: the Fable-limit flag is module state and stays set for the tests after it.
test('after the Fable limit row, an override naming fable no longer sets the model', async ($, on) => {
  const seen = setup(on, '{"model":"fable","effort":"max"}')
  on('session.model', async () => ({ value: 'opus' }))
  on('fs.write', async () => ({ value: undefined }))
  mock.session(on)
  await step($)
  expect(seen).toEqual([['fable', 'max']])
  await $.session.append({
    message: { type: 'assistant' as const, role: 'assistant' as const, content: [{ type: 'text', text: "You've hit your Fable limit · resets 9pm" }] },
    door: 'response' as const, origin: { kind: 'model' as const, model: '<synthetic>' }, uuid: 'row-1',
  })
  seen.length = 0
  await step($)
  expect(seen).toEqual([['opus', 'max']])
})
