// Pure helpers for the phone inbox: the signed payload, the device thumbprint and the mirror document.
// No Node APIs: only crypto.subtle, TextEncoder and btoa; the I/O (phoneMirror and the rest) goes through $.tool.call and $.store.
import { atom, read, update } from 'claude-code'
import type { BuiltinToolInputs, Color, EngineInterface, RenderElement, RenderNode } from 'claude-code'

import { answerElsewhere, claimAndSubmit, clean, elsewhereOf, hex16, isOld, lastAtKey, loadAsks, parseActivity, parseStatus, projectRoot, runBash, staleOf } from './register'
import type { Activity } from './register'

import type { Ask, Board, PhoneView } from '../types'

export const PHONE_MAX_AGE_MS = 3_600_000
export const PHONE_SKEW_MS = 300_000
export const PAIR_MAX_AGE_MS = 600_000

const MAX_ASKS = 50
export const MIRROR_MAX_BYTES = 240_000
const MAX_TEXT = 4000
const MAX_ACTION = 2000

export type Jwk = { kty: 'EC'; crv: 'P-256'; x: string; y: string }
// v 3: the ask's time (askAt) and the sha256 of everything the phone drew of it (shown: shownHash) are signed too, so an
// answer holds only for the ask as the phone showed it: not for one queued again with other details (a re-queue keeps
// the id and the time), nor for a later ask given the same id (another time).
export type Payload = { v: 3; root: string; askId: string; askAt: number; key: string; question: string; option: string; shown: string; at: number; device: string }
export type AnswerRow = { id: string; version: number; root: string; payload: string; sig: string; device: string; result?: string }
export type Device = { jwk: Jwk; label: string; code: string; pairedAt: number }
export type PhoneAsk = { id: string; key: string; question: string; options: string[]; at: number; details?: string; target?: string; action?: string; session?: string }

const digest = async (text: string) =>
  new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text)))

export const sha256hex = async (text: string) =>
  [...await digest(text)].map(b => b.toString(16).padStart(2, '0')).join('')

// RFC 7638: SHA-256 over the required members in lexicographic order, base64url without padding.
export const thumbprint = async (jwk: Jwk): Promise<{ fp: string; code: string }> => {
  const bytes = await digest(JSON.stringify({ crv: jwk.crv, kty: jwk.kty, x: jwk.x, y: jwk.y }))
  const fp = btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
  const hex = [...bytes.slice(0, 8)].map(b => b.toString(16).padStart(2, '0')).join('').toUpperCase()
  return { fp, code: hex.match(/.{4}/g)!.join('-') }
}

const isObject = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v)
const str = (v: unknown): v is string => typeof v === 'string'
const filled = (v: unknown): v is string => typeof v === 'string' && v !== ''
const B64URL43 = /^[A-Za-z0-9_-]{43}$/

export const publicJwk = (v: unknown): Jwk | null => {
  try {
    if (!isObject(v) || 'd' in v) return null
    if (v.kty !== 'EC' || v.crv !== 'P-256') return null
    if (!str(v.x) || !str(v.y) || !B64URL43.test(v.x) || !B64URL43.test(v.y)) return null
    return { kty: 'EC', crv: 'P-256', x: v.x, y: v.y }
  } catch { return null }
}

export const parseAnswerRow = (id: string, version: number, v: unknown): AnswerRow | null => {
  try {
    if (!isObject(v) || !Number.isInteger(version) || version < 0) return null
    if (!filled(v.root) || !filled(v.payload) || !filled(v.sig) || !filled(v.device)) return null
    const row: AnswerRow = { id, version, root: v.root, payload: v.payload, sig: v.sig, device: v.device }
    if (str(v.result)) row.result = v.result
    return row
  } catch { return null }
}

const finite = (v: unknown): v is number => typeof v === 'number' && Number.isFinite(v)

// Only v 3: an earlier payload didn't sign what the phone drew, so it is a malformed answer.
export const parsePayload = (text: string): Payload | null => {
  try {
    const o: unknown = JSON.parse(text)
    if (!isObject(o) || o.v !== 3) return null
    if (!str(o.root) || !str(o.askId) || !str(o.key) || !str(o.question) || !str(o.option) || !str(o.shown) || !str(o.device)) return null
    if (!finite(o.at) || !finite(o.askAt)) return null
    return { v: 3, root: o.root, askId: o.askId, askAt: o.askAt, key: o.key, question: o.question, option: o.option, shown: o.shown, at: o.at, device: o.device }
  } catch { return null }
}

// `shown` gives an ask's shownHash of its mirrored form (toPhoneAsk), worked out by the caller (the digest is async):
// the hash of an ask the payload doesn't name is never asked for.
export const judgePayload = (
  p: Payload, row: AnswerRow,
  ctx: { root: string; now: number; hash: string; used: Record<string, number>; lastAt?: number; asks: Ask[]; shown: (a: Ask) => string | undefined },
): { ok: true; ask: Ask } | { ok: false; reason: string } => {
  const no = (reason: string) => ({ ok: false as const, reason })
  if (p.device !== row.device || p.root !== row.root || row.root !== ctx.root) return no('malformed answer')
  if (ctx.now - p.at > PHONE_MAX_AGE_MS) return no('expired')
  if (p.at - ctx.now > PHONE_SKEW_MS) return no('clock ahead')
  if (Object.prototype.hasOwnProperty.call(ctx.used, ctx.hash)) return no('already used')
  // The ask the phone drew: its id, key, question and time (an id reused by a later ask has another time), and
  // everything the phone drew of it unchanged (a re-queue keeps the id and the time).
  const ask = ctx.asks.find(a => a.id === p.askId && a.key === p.key && a.question === p.question && a.at === p.askAt &&
    ctx.shown(a) === p.shown)
  if (!ask) return no('withdrawn or changed')
  if (ask.sending) return no('already answered')
  // The key was answered (a pane click, or another phone answer) after the phone signed this one, and the ask is open
  // again: `--relay` takes the newest answer, so this older one must not be submitted after it.
  if (ctx.lastAt !== undefined && p.at < ctx.lastAt) return no('answered since')
  if (!ask.options.includes(p.option)) return no('not an option')
  return { ok: true, ask }
}

const enc = new TextEncoder()
const bytes = (s: string) => enc.encode(s).length

// Text over MAX_TEXT code points or MAX_TEXT UTF-8 bytes is cut at a code point to end in an ellipsis within both.
const cut = (s: string) => {
  const cps = Array.from(s)
  if (cps.length <= MAX_TEXT && bytes(s) <= MAX_TEXT) return s
  let out = '', n = 0, b = bytes('…')
  for (const c of cps) {
    const cb = bytes(c)
    if (n + 1 >= MAX_TEXT || b + cb > MAX_TEXT) break
    out += c; n++; b += cb
  }
  return `${out}…`
}

// An ask as the mirror sends it: the fields the phone draws, its details cut.
export const toPhoneAsk = (a: Ask): PhoneAsk => {
  const o: PhoneAsk = { id: a.id, key: a.key, question: a.question, options: [...a.options], at: a.at }
  if (a.details !== undefined) o.details = cut(a.details)
  if (a.target !== undefined) o.target = a.target
  if (a.action !== undefined) o.action = a.action
  if (a.session !== undefined) o.session = a.session
  return o
}
// Everything the phone draws of an ask, in a fixed order, null for a field it has none of: a phone answer signs its
// sha256 (shownHash). The page's shownText builds the same array from the ask in the document.
export const shownText = (o: PhoneAsk) =>
  JSON.stringify([o.question, o.details ?? null, o.target ?? null, o.options, o.action ?? null, o.session ?? null])
export const shownHash = (o: PhoneAsk) => sha256hex(shownText(o))

// A settings ask (agent-settings.md), by its key `settings-ID8` or its action: its Yes is a grant only a pane click
// writes, so a phone answer to it could never apply.
const SETTINGS_KEY = /^settings-[0-9a-f]{8}$/
const SETTINGS_ACTION = /^(set [0-9a-f]{8} to |clear the live override of |hand over [0-9a-f]{8} with )/
// Whether the mirror sends an ask (room in the document aside), and so whether a phone answer can take it. Left out:
// a comment post (its text is read, with its sha256, in the pane only); an action over MAX_ACTION (a long action is
// read in the pane); an OLD ask or one the status flags stale (`stale`: their ids), which the pane marks and the phone
// can't; a settings ask; a feature ask (its grant is the pane's click only).
const mirrorsAsk = (a: Ask, now: number, stale: ReadonlySet<string>) =>
  a.body === undefined && a.feature === undefined && !(a.action !== undefined && (a.action.length > MAX_ACTION || SETTINGS_ACTION.test(a.action))) &&
  !SETTINGS_KEY.test(a.key) && !isOld(a, now) && !stale.has(a.id)

export const mirrorDoc = (project: string, asks: Ask[], activity: string, now: number, stale: ReadonlySet<string> = new Set()):
  { v: 1; project: string; asks: PhoneAsk[]; activity: string; updatedAt: number } => {
  const doc = { v: 1 as const, project, asks: [] as PhoneAsk[], activity: cut(activity), updatedAt: now }
  let used = bytes(JSON.stringify(doc))
  for (const a of [...asks].sort((x, y) => x.at - y.at)) {
    if (!mirrorsAsk(a, now, stale)) continue
    if (doc.asks.length >= MAX_ASKS) break
    const o = toPhoneAsk(a)
    const next = used + bytes(JSON.stringify(o)) + (doc.asks.length > 0 ? 1 : 0)
    if (next > MIRROR_MAX_BYTES) continue
    doc.asks.push(o)
    used = next
  }
  return doc
}

const LINE_MAX = 120
// Sessions as the phone shows them: one `<name> — <state>` line each, nothing else (no ids, paths, times, nor what a
// session is doing or last wrote). A session with no name is left out.
export const activityLines = (acts: Activity[]): string => {
  const one = (s: string) => clean(s).replace(/\s+/g, ' ').trim()
  const lines: string[] = []
  for (const a of acts) {
    const name = one(a.name)
    if (!name) continue
    const state = one(a.state)
    const line = state ? `${name} — ${state}` : name
    const cps = Array.from(line)
    lines.push(cps.length > LINE_MAX ? `${cps.slice(0, LINE_MAX - 1).join('')}…` : line)
  }
  return lines.join('\n')
}

// The ids of the asks the status's Stale section flags, as the pane's Stale chips read them.
const staleIds = (b: Board | null): ReadonlySet<string> => new Set(staleOf(b ? parseStatus(b.status) : undefined).asks.keys())

// The pane's asks, activity and board, read here by the same keys (the engine's read wants atoms declared in this file).
const asks = atom({ plugin: 'session-orchestration', key: 'asks' } as const, [])
const activity = atom({ plugin: 'session-orchestration', key: 'activity' } as const, '')
const board = atom({ plugin: 'session-orchestration', key: 'board' } as const, null)

// What the pane shows of the phone inbox.
export const phone = atom({ plugin: 'session-orchestration', key: 'phone' } as const, { url: null, devices: [], pairing: [], last: null, error: null, move: null, pairUntil: null })

export const PHONE_URL = /^https:\/\/claude\.ai\/(code\/)?artifact\/[A-Za-z0-9_-]{8,64}$/

const oneLine = (s: string) => s.replace(/\s+/g, ' ').trim().slice(0, 200)
const asObject = (v: unknown): Record<string, unknown> => (isObject(v) ? v : {})
// The engine follows $ only into functions declared at the top of a file of this module, so these are plain
// functions over module state (one phone inbox per module), not a factory taking callbacks.
// The last document text written (updatedAt left out), the version it left and its updatedAt, for the url they were
// written to.
let seenUrl: string | null = null
let lastText: string | undefined
let version: number | undefined
let writtenAt: number | undefined
let running: Promise<void> | undefined
let again = false
let gen = 0 // bumped whenever the phone url changes or is cleared
let clearing = 0 // phone_setup "" is clearing the page: no mirror writes meanwhile
// An unchanged document is written again once its last write is older than this: the page's time ("as of HH:MM") is
// then when this coordinator last checked in, not only when something last changed.
const HEARTBEAT_MS = 900_000

const forget = () => {
  lastText = undefined
  version = undefined
  writtenAt = undefined
}
type ViewPatch = { url?: string | null; last?: string | null; error?: string | null; pairing?: PhoneView['pairing']; devices?: PhoneView['devices']; move?: string | null; pairUntil?: number | null }
function patch($: EngineInterface, p: ViewPatch) {
  return update($, phone, v => ({ ...v, ...p }))
}
// The url, read from the store each time: another session (another project's coordinator) may have moved the pin or
// turned the inbox off. When it changed, the pairing rows and window go too: a request listed from the old page must
// not be paired under the new one (movePin rejected only the keys on the new page).
async function storedUrl($: EngineInterface) {
  const u = await $.store.get('phone.url')
  const url = typeof u === 'string' && u ? u : null
  if (url !== seenUrl) {
    seenUrl = url
    forget()
    gen++
    pairDocs = new Map()
    pairSeen = null
    await patch($, { pairing: [], pairUntil: null }).catch(() => undefined) // the rows can't be pressed already: pairDocs is empty
  }
  return url
}

// One ArtifactData call: its result object, and the refusal's line when it was refused. A throw (no such tool in
// a -p session) is the caller's error line.
async function artifactData($: EngineInterface, url: string, input: Omit<BuiltinToolInputs['ArtifactData'], 'url'>) {
  const r = asObject(await $.tool.call({ tool: 'ArtifactData', url, ...input }))
  const text = String(r.text ?? (typeof r.result === 'string' ? r.result : ''))
  return { result: asObject(r.result), text, error: r.isError === true ? oneLine(text || 'refused') : undefined }
}

// The documents of a query or list result. The structured docs carry only id and version (their `data` is empty);
// the fields are the JSON lines of the text, between a BEGIN and an END line with one nonce. A doc whose line can't be
// found (or doesn't agree on its version) is left out: nothing is ever done to a row that was not read.
type Doc = { id: string; version: number | undefined; data: Record<string, unknown> }
function dbDocs(r: { result: Record<string, unknown>; text: string }): Doc[] {
  const structured = asObject(r.result.db_read).docs
  if (!Array.isArray(structured)) return []
  const begin = /^=== BEGIN ARTIFACT DB (\S+) /m.exec(r.text)
  if (!begin) return []
  const from = begin.index + begin[0].length
  const end = r.text.indexOf(`\n=== END ARTIFACT DB ${begin[1]} ===`, from)
  if (end < 0) return []
  const lines = new Map<string, Record<string, unknown> | null>() // null: the id appears twice
  for (const line of r.text.slice(from, end).split('\n')) {
    if (!line.startsWith('{')) continue
    try {
      const o = asObject(JSON.parse(line))
      if (!str(o.id)) continue
      lines.set(o.id, lines.has(o.id) ? null : o)
    } catch {
      // not a document line
    }
  }
  const out: Doc[] = []
  for (const s of structured) {
    const d = asObject(s)
    const line = str(d.id) ? lines.get(d.id) : undefined
    if (!str(d.id) || !line || !isObject(line.data)) continue
    const version = typeof d.version === 'number' ? d.version : undefined
    if (typeof line.version === 'number' && line.version !== version) continue
    out.push({ id: d.id, version, data: line.data })
  }
  return out
}

const projectName = (rootPath: string) => rootPath.split('/').filter(Boolean).at(-1) ?? ''
type CoordDoc = ReturnType<typeof mirrorDoc> & { off?: true }

// One write of this project's document (its id `root`), pinned to the version `pinned` when one is known. It reads the
// document and writes once more only for a version refusal, or for a first write (no version known: after a start or a
// url change) that may have met a document that already exists, and only while `mayRetry` (when given) still says
// so. Any other refusal is final. Gives the version left, or the refusal's line.
async function putDoc($: EngineInterface, url: string, root: string, doc: CoordDoc, pinned: number | undefined, mayRetry?: () => boolean): Promise<{ version: number } | { error: string }> {
  const put = async (pin: number | undefined): Promise<{ error: string; stale: boolean } | { version: number }> => {
    const r = await artifactData($, url, { action: 'set', collection: 'coordinators', doc_id: root, data: doc, ...(pin !== undefined ? { if_version: pin } : {}) })
    if (r.error) return { error: r.error, stale: r.error.includes('version_mismatch') }
    const v = asObject(r.result.db_write).version
    return typeof v === 'number' ? { version: v } : { error: 'ArtifactData answered without a version', stale: false }
  }
  let w = await put(pinned)
  if ('error' in w && (w.stale || pinned === undefined) && (mayRetry?.() ?? true)) {
    const g = await artifactData($, url, { action: 'get', collection: 'coordinators', doc_id: root })
    if (g.error) return { error: g.error }
    const d = Array.isArray(asObject(g.result.db_read).docs) ? (asObject(g.result.db_read).docs as unknown[])[0] : undefined
    const v = asObject(d).version
    w = await put(typeof v === 'number' ? v : undefined)
  }
  return 'error' in w ? { error: w.error } : w
}

async function mirrorOnce($: EngineInterface) {
  let url: string | null = null
  const mine = gen
  try {
    if (clearing > 0) return
    url = await storedUrl($)
    if (!url) return
    // A url change or "" while this run was in flight: its url is no longer the phone's, so it commits nothing.
    const current = () => mine === gen
    const rootPath = await projectRoot($)
    if (!rootPath) {
      if (current()) await patch($, { url, error: 'no project root: nothing mirrored' })
      return
    }
    const root = await hex16(rootPath)
    // Only this project's sessions, as the pane's rows have them: with all projects on, the activity has every project's.
    const b = await read($, board)
    const acts = parseActivity(await read($, activity))
    const away = elsewhereOf(acts, b?.agents ?? '', rootPath)
    const here = acts.filter(a => !away.includes(a))
    const now = await $.clock.now()
    const doc = mirrorDoc(projectName(rootPath), await read($, asks), activityLines(here), now, staleIds(b))
    const text = JSON.stringify({ ...doc, updatedAt: 0 })
    if (text === lastText && writtenAt !== undefined && now - writtenAt <= HEARTBEAT_MS) return
    // No retry once phone_setup "" is clearing (or has cleared) the page: the refusal may be its off doc landing, and
    // the re-read would write the asks back over it.
    const w = await putDoc($, url, root, doc, version, () => current() && clearing === 0)
    if (!current()) return
    if ('error' in w) {
      forget()
      await patch($, { url, error: `phone mirror failed: ${w.error}` })
      return
    }
    lastText = text
    version = w.version
    writtenAt = now
    await patch($, { url, error: null })
  } catch (err) {
    if (mine !== gen) return
    forget()
    // A store that cannot be read leaves no url to show it under: the view keeps its last state.
    if (url) await patch($, { url, error: `phone mirror failed: ${oneLine(err instanceof Error ? err.message : String(err))}` }).catch(() => undefined)
  }
}

// Writes the document when it changed; a request made while one runs makes it run once more afterwards.
export function phoneMirror($: EngineInterface): Promise<void> {
  if (running) {
    again = true
    return running
  }
  // `running` is cleared inside, right after the loop's last check, so a request can't land between the two.
  running = (async () => {
    try {
      do {
        again = false
        await mirrorOnce($)
      } while (again)
    } finally {
      running = undefined
    }
  })()
  return running
}

// Page integrity. The phone page holds the signing key, so answers (and pairing requests) are taken only while the
// published page is byte for byte the plugin's own inbox.html. The read-back's text carries the page between the
// publish skeleton's `</head><body>` and `</body></html>` inside <cowritten-artifact-html>, equal to the source
// after trimming; nothing else is normalised.
const PAGE_FILE = 'skills/orchestrating-sessions/phone-inbox/inbox.html'
const PAGE_CHANGED = 'page changed'
const CANT_CHECK = "can't check the phone page"
const refusalText = (url: string) => `The page at ${url} isn't the plugin's inbox.html: republish it from the plugin (phone-inbox.md), then call phone_setup again.`
type PagePin = { sha: string; ver: string }
type PageVerdict = { kind: 'match'; hash: string; ver: string } | { kind: 'mismatch' } | { kind: 'unreadable'; why: string }

// The body of the published page from the Artifact read's text, or why there is none.
// Two layouts: inside a <cowritten-artifact-html> block (another session's publish), or bare from `<!doctype html>`
// to the end (this session's own). Either way the document has to be the whole page: its UTF-8 length is the read's
// `bytes` and it ends in `</body></html>`; a cut-short read (a head only) or a page carrying a fake ending fails that.
function pageBody(text: string, bytes: unknown): { body: string } | { why: string } {
  const start = '\n<cowritten-artifact-html>\n'
  const head = '</head><body>'
  const tail = '</body></html>'
  let doc: string
  const open = text.indexOf(start)
  if (open >= 0) {
    const end = text.lastIndexOf('</cowritten-artifact-html>')
    if (end < open) return { why: 'no page content in the answer' }
    doc = text.slice(open + start.length, end).replace(/\n$/, '')
  } else {
    const at = text.indexOf('<!doctype html>')
    const last = text.lastIndexOf(tail)
    if (at < 0 || last < at || text.slice(last + tail.length).trim() !== '') return { why: 'no page content in the answer' }
    doc = text.slice(at, last + tail.length)
  }
  if (typeof bytes !== 'number' || bytes !== enc.encode(doc).length || !doc.endsWith(tail)) return { why: "the page wasn't read in full" }
  const a = doc.indexOf(head)
  if (a < 0) return { why: "the page isn't in the expected layout" }
  return { body: doc.slice(a + head.length, doc.length - tail.length).trim() }
}

// With `pin` (the sha and published version id phone_setup accepted), the page also has to be that very version: a
// republish of identical content still changes the version id, so an altered page put back between sweeps is caught.
async function pageVerdict($: EngineInterface, url: string, pin?: PagePin): Promise<PageVerdict> {
  try {
    const mine = (await $.fs.read(`${$.plugin.root}/${PAGE_FILE}`)) as unknown
    if (typeof mine !== 'string') return { kind: 'unreadable', why: "the plugin's inbox.html is not text" }
    const r = asObject(await $.tool.call({ tool: 'Artifact', action: 'read', url }))
    const text = typeof r.text === 'string' ? r.text : ''
    if (r.isError === true) return { kind: 'unreadable', why: oneLine(text || 'refused') }
    const got = pageBody(text, asObject(asObject(r.result).read).bytes)
    if ('why' in got) return { kind: 'unreadable', why: got.why }
    const ver = asObject(asObject(r.result).artifactRead).ver
    if (!filled(ver)) return { kind: 'unreadable', why: 'no version id in the answer' }
    const hash = await sha256hex(got.body)
    if (hash !== (await sha256hex(mine.trim()))) return { kind: 'mismatch' }
    if (pin && (pin.sha !== hash || pin.ver !== ver)) return { kind: 'mismatch' }
    return { kind: 'match', hash, ver }
  } catch (err) {
    return { kind: 'unreadable', why: errText(err) }
  }
}

// One read per sweep, made only when something needs it.
function pageGate($: EngineInterface, url: string): () => Promise<PageVerdict> {
  let once: Promise<PageVerdict> | undefined
  return () => (once ??= pageGateRead($, url))
}
async function pageGateRead($: EngineInterface, url: string): Promise<PageVerdict> {
  try {
    const o = asObject(await $.store.get('phone.page'))
    if (!filled(o.sha) || !filled(o.ver)) return { kind: 'unreadable', why: 'the page was not accepted by phone_setup: call it again' }
    return await pageVerdict($, url, { sha: o.sha, ver: o.ver })
  } catch (err) {
    return { kind: 'unreadable', why: errText(err) }
  }
}
const pageError = (v: PageVerdict, url: string) =>
  v.kind === 'mismatch' ? refusalText(url) : v.kind === 'unreadable' ? `${CANT_CHECK}: ${v.why}` : undefined
const isPageError = (e: string) => e.startsWith(CANT_CHECK) || e.startsWith("The page at ")

// A whole collection, read unordered, a page of 1000 at a time (an ordered query is one page, and a writer picks its own
// createdAt): the structured id and version of every document, and the documents whose text line could be read.
// `unreadable`, when given, is the error for a page whose documents were not all read. Without it a document with no
// id is an error; with it, such a document is skipped and the per-page count check catches it. Errors: a read that
// failed, more than 10 pages, a result of another shape.
const CLEAR_PAGE = 1000
const CLEAR_PAGES = 10
async function listAll($: EngineInterface, url: string, collection: string, unreadable?: string): Promise<{ error: string } | { listed: { id: string; version: number | undefined }[]; docs: Doc[] }> {
  const listed: { id: string; version: number | undefined }[] = []
  const docs: Doc[] = []
  let cursor: string | undefined
  for (let page = 0; ; page++) {
    if (page === CLEAR_PAGES) return { error: 'too many rows' }
    const q = await artifactData($, url, { action: 'list', collection, query: { limit: CLEAR_PAGE, ...(cursor !== undefined ? { cursor } : {}) } })
    if (q.error) return { error: q.error }
    const readResult = asObject(q.result.db_read)
    const structured = readResult.docs
    if (!Array.isArray(structured)) return { error: `the ${collection} could not be read` }
    for (const s of structured) {
      const d = asObject(s)
      if (!str(d.id)) {
        if (unreadable === undefined) return { error: `a document of ${collection} has no id` }
        continue // the count check below names it
      }
      listed.push({ id: d.id, version: typeof d.version === 'number' ? d.version : undefined })
    }
    const read = dbDocs(q)
    if (unreadable !== undefined && read.length !== structured.length) return { error: unreadable }
    docs.push(...read)
    const next = readResult.next_cursor ?? q.result.next_cursor
    if (next === undefined || next === null || next === '') break
    if (!filled(next)) return { error: `the ${collection} could not be read` }
    cursor = next
  }
  return { listed, docs }
}
// Every unhandled answer row on the page, of every root (the pin is the account's, so are the rows it vouched for),
// refused `page changed` (versioned writes only); with `only`, just the rows of the project `only.root`, refused
// `only.reason` (phone_setup ""). Returns why it could not (a read or write that failed, a row it could not read,
// more than 10 pages, no ArtifactData), else undefined. A version refusal is another session having taken the row.
async function refuseOpenRows($: EngineInterface, url: string, only?: { root: string; reason: string }): Promise<string | undefined> {
  try {
    const got = await listAll($, url, 'answers', 'some answer rows could not be read')
    if ('error' in got) return got.error
    for (const d of got.docs) {
      if (d.data.result !== undefined || typeof d.data.createdAt !== 'number') continue
      if (only && d.data.root !== only.root) continue
      if (d.version === undefined) return 'an answer row has no version'
      const w = await writeRow($, url, d.id, d.version, { result: 'refused', reason: only?.reason ?? PAGE_CHANGED, resultAt: await $.clock.now() })
      if ('error' in w) return w.error
    }
    return undefined
  } catch (err) {
    return errText(err)
  }
}

export async function phoneSetup($: EngineInterface, url: unknown): Promise<string> {
  const u = typeof url === 'string' ? url.trim() : undefined
  if (u === undefined || (u !== '' && !PHONE_URL.test(u))) {
    return 'phone_setup: url must be a private claude.ai artifact link, https://claude.ai/artifact/<id> (or https://claude.ai/code/artifact/<id>), or "" to turn the phone inbox off.'
  }
  if (!u) return turnOff($)
  // The verifier runs on a known signature before anything is stored: without node, no answer could ever be checked.
  const probe = await runNode($, PROBE.jwk, PROBE.payload, PROBE.sig)
  if (probe !== 'valid') {
    return `phone_setup: node 20 or later must be on PATH: phone answers are checked with verify-sig.mjs (features/phone-inbox.md). It said: ${typeof probe === 'object' ? probe.cant : probe}`
  }
  const verdict = await pageVerdict($, u)
  if (verdict.kind === 'mismatch') return refusalText(u)
  if (verdict.kind === 'unreadable') return `Couldn't read the page at ${u} back (${verdict.why}): check the URL, then call phone_setup again.`
  const prev = asObject(await $.store.get('phone.page'))
  // Moving an existing pin unpairs every phone, and the phone state is the account's: the user confirms it in the pane
  // (phoneMove). Nothing is stored until then.
  if (filled(prev.sha) && (prev.sha !== verdict.hash || prev.ver !== verdict.ver || prev.url !== u)) {
    pendingMove = { url: u, hash: verdict.hash, ver: verdict.ver }
    await patch($, { move: u })
    return `Moving the phone page to ${u} unpairs every phone: the user confirms it in the pane's Phone section.`
  }
  pendingMove = undefined
  await patch($, { move: null })
  return movePin($, u, verdict, prev)
}

// phone_setup "": the page is cleared, then the url dropped. No mirror writes meanwhile, and one in flight lands first
// (waited for up to OFF_WAIT_MS), so nothing overwrites the clearing. The page is the stored url's, or once the inbox
// is off the pinned page's, so a second call clears what a first one couldn't. A page that can't be cleared still has
// the inbox turned off, and the result says so: the user must not take the page for clear. A page that is gone, or
// that this account can no longer open, has nothing on it to clear (clearPage's `gone`): the pin and the phones paired
// through it are dropped, so no later call targets it.
const INBOX_OFF = 'inbox off'
const OFF_WAIT_MS = 5_000
// What ArtifactData answers for an artifact, collection or document that isn't there or can't be opened. Probed on
// 2026-12-01 with a get and a set on a well-formed id with no artifact behind it:
//   read:  "db read failed (invalid_argument): no such artifact, collection, or document (or no access — the two are
//          deliberately indistinguishable), … On a read this is almost always the artifact's link or this account's
//          access to it, because a missing collection or document normally comes back empty. …"
//   write: "db write failed (invalid_argument): no such artifact, collection, or document (or no access — …), …"
const NO_SUCH = 'no such artifact, collection, or document'
async function turnOff($: EngineInterface): Promise<string> {
  clearing++
  try {
    const settled = await mirrorSettled($)
    const stored = await $.store.get('phone.url')
    const pin = asObject(await $.store.get('phone.page'))
    const url = typeof stored === 'string' && stored ? stored : filled(pin.url) ? pin.url : undefined
    const res: Cleared = url ? await clearPage($, url) : { cleared: true }
    // The pin stays: turning the inbox off and on must not be a way to move it without refusing the open rows. Only a
    // page that is gone drops it, and with it every paired phone, so no trust carries over to a page set up later.
    if ('gone' in res) {
      await $.store.delete('phone.page')
      await $.store.set('phone.devices', {})
    }
    await $.store.delete('phone.url')
    seenUrl = null
    forget()
    gen++
    pendingMove = undefined
    pairDocs = new Map()
    pairSeen = null
    await patch($, { url: null, last: null, error: null, move: null, pairing: [], pairUntil: null, ...('gone' in res ? { devices: [] } : {}) })
    if ('gone' in res) return `Phone inbox off. The page at ${url} is gone, or this account can no longer open it (${res.gone}), so there is nothing on it to clear. phone_setup forgets it and the phones paired through it: to use the phone inbox again, publish the page anew, call phone_setup with its URL and pair each phone again.`
    const why = [...(settled ? [] : [`a write to it was still in flight after ${OFF_WAIT_MS / 1000} s`]), ...('why' in res ? [res.why] : [])]
    if (why.length === 0) return 'Phone inbox off.'
    return `Phone inbox off, but the page at ${url} isn't cleared (${why.join('; ')}): it may still show this project's asks as answerable, or answers as Sent, and nothing reads them now. To clear it, call phone_setup "" again.`
  } finally {
    clearing--
  }
}

// Waits for a mirror write already in flight, for at most OFF_WAIT_MS. Whether none is left.
async function mirrorSettled($: EngineInterface): Promise<boolean> {
  let inFlight = running
  if (!inFlight) return true
  let late = false
  let timer: { cancel: () => void } | undefined
  const deadline = new Promise<void>(r => {
    timer = $.clock.after(OFF_WAIT_MS, () => {
      late = true
      r()
    })
  })
  try {
    while (inFlight && !late) {
      await Promise.race([inFlight, deadline])
      inFlight = running // another run may have started meanwhile (it writes nothing while clearing)
    }
  } finally {
    timer?.cancel()
  }
  return !inFlight
}

// This project on the page, cleared: its document written with no asks and `off` (the page says the inbox is off for
// the project, where a live coordinator's document with no asks says there is nothing to answer), and its waiting
// answer rows refused `inbox off`, since nothing reads them now. Other projects' documents and rows are left as they
// are. `gone`: the page is gone or this account can't open it. The write's NO_SUCH refusal alone doesn't show that,
// since its text covers a missing collection or document too; a read of the collection comes back empty for those,
// so only a read refused the same way does. Anything else takes the failed-clear path, rows refused as on it.
type Cleared = { cleared: true } | { gone: string } | { why: string }
async function clearPage($: EngineInterface, url: string): Promise<Cleared> {
  try {
    const rootPath = await projectRoot($)
    if (!rootPath) return { why: "no project root here: call it from the coordinator's project folder" }
    const root = await hex16(rootPath)
    const doc: CoordDoc = { ...mirrorDoc(projectName(rootPath), [], '', await $.clock.now()), off: true }
    const w = await putDoc($, url, root, doc, url === seenUrl ? version : undefined)
    if ('error' in w && w.error.includes(NO_SUCH)) {
      const r = await artifactData($, url, { action: 'list', collection: 'coordinators', query: { limit: 1 } }).catch(err => ({ error: errText(err) }))
      if (r.error?.includes(NO_SUCH)) return { gone: r.error }
    }
    const rows = await refuseOpenRows($, url, { root, reason: INBOX_OFF })
    const why = [...('error' in w ? [`asks not cleared: ${w.error}`] : []), ...(rows !== undefined ? [`answers not refused: ${oneLine(rows)}`] : [])]
    return why.length > 0 ? { why: why.join('; ') } : { cleared: true }
  } catch (err) {
    return { why: errText(err) }
  }
}

// What the pane's Move page and Keep buttons act on: the page phone_setup read, kept only until one of them is pressed.
let pendingMove: { url: string; hash: string; ver: string } | undefined

// Move page: the page has to be the same one the user was shown (same hash and version), then the move runs. The
// pane's state (`move`, the prompt) outlives a plugin reload and pendingMove doesn't: a press then clears the prompt
// and says so, never nothing.
const MOVE_LOST = "Phone page not moved: phone_setup's request didn't survive a plugin reload: call phone_setup again."
export async function phoneMove($: EngineInterface): Promise<void> {
  const p = pendingMove
  if (!p) {
    try {
      if ((await read($, phone)).move) await patch($, { move: null, last: MOVE_LOST })
    } catch {
      // the view can't be read or written: nothing to clear
    }
    return
  }
  pendingMove = undefined
  try {
    await patch($, { move: null })
    const v = await pageVerdict($, p.url)
    if (v.kind !== 'match' || v.hash !== p.hash || v.ver !== p.ver) {
      await patch($, { last: `Phone page not moved: the page at ${p.url} is not the one you were shown: call phone_setup again.` })
      return
    }
    await patch($, { last: await movePin($, p.url, v, asObject(await $.store.get('phone.page'))) })
  } catch (err) {
    await patch($, { last: `Phone page not moved: ${errText(err)}` }).catch(() => undefined)
  }
}

export async function phoneKeep($: EngineInterface): Promise<void> {
  pendingMove = undefined
  await patch($, { move: null }).catch(() => undefined)
}

// Stores the accepted page (first acceptance, the same page again, or a confirmed move) and mirrors.
async function movePin($: EngineInterface, u: string, verdict: { hash: string; ver: string }, prev: Record<string, unknown>): Promise<string> {
  // Moving the pin (another version or url) first refuses the rows written so far: they were signed on whatever the
  // page was until now, and a swap-and-restore followed by this call must not accept them. When that can't be done,
  // nothing is stored. The very first acceptance has no pin to move and no rows from an earlier page: best effort.
  const moved = prev.sha !== verdict.hash || prev.ver !== verdict.ver || prev.url !== u
  // A moved pin also rejects every phone key the page database holds, whatever its state: a changed page runs in the
  // phone's origin and can store a key of its own there and leave a pairing request for it. When the keys can't be
  // listed, nothing is stored (the very first acceptance has no pin to move: best effort).
  let rejecting: { id: string; version: number | undefined; marked: boolean }[] = []
  if (moved) {
    const why = await refuseOpenRows($, u)
    if (why !== undefined && filled(prev.sha)) return `Couldn't clear the phone's pending answers (${oneLine(why)}): call phone_setup again.`
    const got = await listAll($, u, 'devices').catch(err => ({ error: errText(err) }))
    if ('error' in got) {
      if (filled(prev.sha)) return `Couldn't reject the old phone keys (${oneLine(got.error)}): call phone_setup again.`
    } else {
      const readable = new Map(got.docs.map(d => [d.id, d.data]))
      rejecting = got.listed.map(d => ({ ...d, marked: asObject(readable.get(d.id)).state === 'rejected' }))
      if (rejecting.length > 0) {
        const known = storedRejected(await $.store.get('phone.rejected'))
        await $.store.set('phone.rejected', [...new Set([...known, ...rejecting.map(d => d.id)])])
      }
    }
  }
  // An existing pin that moves unpairs every phone: what a phone signed while the page was another is not taken later
  // (the payload's time is the signer's own), and a key paired through the old page is not trusted on the new one.
  const unpaired = moved && filled(prev.sha)
  if (unpaired) await $.store.set('phone.devices', {})
  await $.store.set('phone.url', u)
  await $.store.set('phone.page', { sha: verdict.hash, ver: verdict.ver, url: u })
  seenUrl = u
  forget()
  gen++
  pairDocs = new Map()
  await patch($, { url: u, error: null, ...(unpaired ? { devices: [], pairing: [], pairUntil: null } : {}) })
  await phoneMirror($)
  const v = await read($, phone)
  // The documents are told last and never block the move: the sweep sends `rejected` again to any that lost it.
  const now = await $.clock.now()
  let markError: string | undefined
  for (const d of rejecting) {
    if (d.marked) continue
    const err = await markDoc($, u, d.id, 'rejected', d.version, now)
    markError ??= err
  }
  if (markError) await patch($, { error: `${DEV_ERR}: ${markError}` })
  if (v.error === 'no project root: nothing mirrored') {
    return 'Phone inbox set, but this folder has no project root, so nothing is mirrored yet: run it from the coordinator\'s project folder.'
  }
  if (rejecting.length > 0) {
    return `Phone inbox set. The page changed, so every phone pairs again: press Pair a phone in the pane, then open ${u} on the phone (close and reopen it if it is open), tap Pair again within 10 minutes, and approve its new code in the pane.`
  }
  return `Phone inbox set: press Pair a phone in the pane, then open ${u} on your phone, tap Pair this phone within 10 minutes, and approve its code in the pane.`
}

// Pairing. The page writes devices/<fp>; the sweep lists the requests that are fresh, valid and not yet decided.
const DEV_ERR = 'phone devices failed'
const LABEL_MAX = 24
// Pairing is the one trust step, so the label (the phone's own words, or a row another session wrote) is plain: letters,
// digits, spaces, - and ' only, on one line, cut at LABEL_MAX, and never anything that could pass for a code: after the
// filter, with look-alike letters folded (O to 0, I and l to 1, S to 5) and the spaces, - and ' taken out, 8 hex
// characters in a row make it `Phone`. The page's cleanLabel does the same.
export const labelOf = (v: unknown) => {
  const t = (typeof v === 'string' ? v : '').replace(/\s+/g, ' ').replace(/[^A-Za-z0-9 '-]/g, '').replace(/ +/g, ' ').trim()
  const probe = t.replace(/[Oo]/g, '0').replace(/[Il]/g, '1').replace(/[Ss]/g, '5').replace(/[ '-]/g, '')
  if (/[0-9a-f]{8}/i.test(probe)) return 'Phone'
  return t.slice(0, LABEL_MAX).trim() || 'Phone'
}
// Requests are listed only inside a window the user opens from the pane (Pair a phone), for this long, and only those the
// hub had not yet seen when the button was pressed: `pairSeen` holds the ones it had. It is module state, so a reload
// (the atom's pairUntil survives it) leaves no open window: an open window needs both.
export const PAIR_WINDOW_MS = 600_000
let pairSeen: Set<string> | null = null
const windowOpen = (until: number | null, now: number) => until !== null && now < until && pairSeen !== null
const PAIR_OLD = 'That pairing request is over 10 minutes old: tap Pair again on the phone.'
const PAIR_TWO = 'Two phones asked to pair at once: reject them, then pair one phone at a time.'
const storedDevices = (v: unknown): Record<string, Device> => {
  const out: Record<string, Device> = {}
  for (const [fp, d] of Object.entries(asObject(v))) {
    const o = asObject(d)
    const jwk = publicJwk(o.jwk)
    if (jwk && str(o.label) && str(o.code) && typeof o.pairedAt === 'number') out[fp] = { jwk, label: o.label, code: o.code, pairedAt: o.pairedAt }
  }
  return out
}
const storedRejected = (v: unknown): string[] => (Array.isArray(v) ? v.filter(str) : [])
// The paired devices that are trusted: a rejected fp never is, even when a Pair or Unpair press racing phone_setup
// wrote it back into the paired list.
async function trustedDevices($: EngineInterface): Promise<Record<string, Device>> {
  const paired = storedDevices(await $.store.get('phone.devices'))
  for (const fp of storedRejected(await $.store.get('phone.rejected'))) delete paired[fp]
  return paired
}
const deviceViews = (d: Record<string, Device>): PhoneView['devices'] =>
  Object.entries(d).sort((a, b) => a[1].pairedAt - b[1].pairedAt).map(([fp, x]) => ({ fp, label: x.label, code: x.code }))
// The documents behind the pairing rows (their JWK and version), as the last sweep read them.
let pairDocs = new Map<string, { jwk: Jwk; version: number | undefined }>()

// Writes the decision to the device's document; the refusal's line, if any.
async function markDoc($: EngineInterface, url: string, fp: string, state: 'paired' | 'rejected', version: number | undefined, now: number) {
  try {
    const r = await artifactData($, url, { action: 'update', collection: 'devices', doc_id: fp, data: { state, stateAt: now }, ...(version !== undefined ? { if_version: version } : {}) })
    return r.error
  } catch (err) {
    return oneLine(err instanceof Error ? err.message : String(err))
  }
}

// Lists the pairing requests and the paired devices in the view; sends a decision again to a document that lost it.
// Returns its error line, if any.
async function sweepDevices($: EngineInterface, url: string, gate: () => Promise<PageVerdict>): Promise<string | undefined> {
  const mine = gen
  const q = await artifactData($, url, { action: 'query', collection: 'devices', query: { order_by: { field: 'createdAt', direction: 'desc' }, limit: 50 } })
  if (q.error) {
    // Rows an earlier sweep listed can't be vouched for now: none stays pressable.
    if (mine === gen) {
      pairDocs = new Map()
      await patch($, { pairing: [] })
    }
    return `${DEV_ERR}: ${q.error}`
  }
  const now = await $.clock.now()
  // The window as it is now; if it changed while this sweep ran, its rows are dropped (below).
  const until = (await read($, phone)).pairUntil
  const seen0 = pairSeen
  const open = windowOpen(until, now)
  const rejected = storedRejected(await $.store.get('phone.rejected'))
  const paired = await trustedDevices($)
  const rows: PhoneView['pairing'] = []
  const docs = new Map<string, { jwk: Jwk; version: number | undefined }>()
  const heals: Promise<string | undefined>[] = []
  const cands: (PhoneView['pairing'][number] & { jwk: Jwk; version: number | undefined })[] = []
  for (const doc of dbDocs(q)) {
    const id = doc.id
    const data = doc.data
    const ver = doc.version
    const jwk = publicJwk(data.jwk)
    if (!str(id) || !jwk) continue
    const { fp, code } = await thumbprint(jwk) // never the doc's own idea of its fp
    if (fp !== id) continue
    if (rejected.includes(fp)) {
      if (data.state !== 'rejected') heals.push(markDoc($, url, fp, 'rejected', ver, now))
      continue
    }
    if (Object.prototype.hasOwnProperty.call(paired, fp)) {
      if (data.state !== 'paired') heals.push(markDoc($, url, fp, 'paired', ver, now))
      continue
    }
    const at = data.createdAt
    if (data.state !== undefined || typeof at !== 'number' || !Number.isFinite(at) || now - at > PAIR_MAX_AGE_MS || at - now > PHONE_SKEW_MS) continue
    if (!open || seen0?.has(fp)) continue // no window, or a request the hub saw before the press
    cands.push({ fp, label: labelOf(data.label), code, at, jwk, version: ver })
  }
  // A request is listed only while the page is the plugin's own: a changed or unreadable page lists none.
  if (cands.length > 0 && (await gate()).kind === 'match') {
    for (const c of cands) {
      rows.push({ fp: c.fp, label: c.label, code: c.code, at: c.at })
      docs.set(c.fp, { jwk: c.jwk, version: c.version })
    }
  }
  const healed = (await Promise.all(heals)).find(e => e)
  if (mine !== gen) return undefined
  // The window is the one this sweep read, or its rows are dropped (a Pair, a Reject or a new press changed it).
  const same = (await read($, phone)).pairUntil === until && pairSeen === seen0
  if (same) pairDocs = docs
  // An ended window is closed here; one opened while this sweep ran stays.
  if (until !== null && until <= now && pairSeen === seen0) pairSeen = null
  await update($, phone, v => ({
    ...v,
    pairing: same ? rows.sort((a, b) => a.at - b.at) : v.pairing,
    devices: deviceViews(paired),
    pairUntil: v.pairUntil !== null && v.pairUntil <= now ? null : v.pairUntil,
  }))
  return healed ? `${DEV_ERR}: ${healed}` : undefined
}

// The answers. The phone writes answers/<id>; this sweep verifies each row's signature (in Node: verify-sig.mjs),
// judges it against the asks, and submits it exactly as a pane click does (claimAndSubmit), so the approval gate that
// trusts that text works unchanged. Every write to a row is pinned to the version this sweep last saw: that is the lock
// between two coordinators of one project (a handover's overlap).
const ANS_ERR = "can't verify phone answers"
const ANS_FAIL = 'phone answers failed'
const SWEEP_ERR = 'phone sweep failed'
const NOTHING = 'Phone: nothing new'
const ANSWER_KEEP_MS = 86_400_000
const MAX_VERIFY = 10
const errText = (err: unknown) => oneLine(err instanceof Error ? err.message : String(err))
const hasOwn = (o: object, k: string) => Object.prototype.hasOwnProperty.call(o, k)
const storedUsed = (v: unknown, now: number): Record<string, number> => {
  const out: Record<string, number> = {}
  for (const [h, at] of Object.entries(asObject(v))) {
    if (typeof at === 'number' && Number.isFinite(at) && now - at <= PHONE_MAX_AGE_MS + PHONE_SKEW_MS) out[h] = at
  }
  return out
}

// A valid signature, for phone_setup's check that node can run the verifier. Made once with node's WebCrypto: a P-256 key,
// ECDSA SHA-256 over `payload`, the public JWK and the 64-byte r||s signature as base64url. phone-inbox.test.sh reads
// this literal (from `const PROBE = {` to the closing `}` alone on its line) and runs it through verify-sig.mjs.
const PROBE = {
  jwk: { kty: 'EC', crv: 'P-256', x: 'TXW-e0Vyr2hA5HxI5_AnFHLu0ULR_8ry7tGHYQt3jIM', y: 'pmWjBqQFYR2j4nCQf_JAoFctstLLUfKFI7Yk5CPVMcM' } as Jwk,
  payload: 'phone-inbox node check',
  sig: 'tzdKfwjtmMeeJTx837jaWGKBxz0_IM-pJEQxfYlptKe1YYFsHta7kxJ0WaqLkuBhRZ4dUFpt5YBetasKC6klTg',
}
export const PROBE_STDIN = JSON.stringify(PROBE)

// 'valid', 'bad' and 'malformed' are the verifier's verdicts, each only with the exit code AND the text verify-sig.mjs
// prints with it (stdout `valid`; stderr `bad signature`; stderr `malformed input: ...`). Anything else (no node, a
// crash, a timeout, node's own exit 1 for a module that won't load, an exit 0 that verified nothing) is that it
// couldn't verify.
async function runNode($: EngineInterface, jwk: Jwk, payload: string, sig: string): Promise<'valid' | 'bad' | 'malformed' | { cant: string }> {
  try {
    const r = await runBash($, ['-c', 'exec node "$0"', `${$.plugin.root}/hooks/verify-sig.mjs`], { stdin: JSON.stringify({ jwk, payload, sig }), timeoutMs: 10_000 })
    if (r.exitCode === 0 && r.stdout.trim() === 'valid') return 'valid'
    if (r.exitCode === 1 && r.stderr.trim() === 'bad signature') return 'bad'
    if (r.exitCode === 2 && r.stderr.trim().startsWith('malformed input: ')) return 'malformed'
    return { cant: `verifier exited ${r.exitCode}${r.stderr.trim() ? `: ${oneLine(r.stderr)}` : ''}` }
  } catch (err) {
    return { cant: errText(err) }
  }
}

// One versioned update of an answer row: its new version, a version refusal (another session took the row), or an error line.
async function writeRow($: EngineInterface, url: string, id: string, version: number, data: Record<string, unknown>): Promise<{ version: number } | { stale: true } | { error: string }> {
  try {
    const r = await artifactData($, url, { action: 'update', collection: 'answers', doc_id: id, data, if_version: version })
    if (r.error) return r.error.includes('version_mismatch') ? { stale: true } : { error: r.error }
    const v = asObject(r.result.db_write).version
    return typeof v === 'number' ? { version: v } : { error: 'ArtifactData answered without a version' }
  } catch (err) {
    return { error: errText(err) }
  }
}

// When the answer's submit settles (the turn started, or it was dropped): the row says delivered or why not. Never throws.
async function settleRow($: EngineInterface, url: string, id: string, version: number, sent: Promise<string | undefined>): Promise<void> {
  try {
    let data: Record<string, unknown>
    try {
      const why = await sent
      data = why === undefined ? { result: 'delivered' } : { result: 'refused', reason: `not delivered: ${oneLine(why)}` }
    } catch (err) {
      data = { result: 'refused', reason: `not delivered: ${errText(err)}` }
    }
    const w = await writeRow($, url, id, version, { ...data, resultAt: await $.clock.now() })
    if ('error' in w) await patch($, { error: `${ANS_FAIL}: ${w.error}` })
  } catch {
    // the view can't be written either: nothing more to do
  }
}

async function sweepAnswers($: EngineInterface, url: string, gate: () => Promise<PageVerdict>): Promise<{ line: string; error?: string }> {
  const rootPath = await projectRoot($)
  if (!rootPath) return { line: NOTHING }
  const root = await hex16(rootPath)
  const q = await artifactData($, url, { action: 'query', collection: 'answers', query: { where: [['root', '==', root]], order_by: { field: 'createdAt', direction: 'desc' }, limit: 100 } })
  if (q.error) return { line: NOTHING, error: `${ANS_FAIL}: ${q.error}` }
  // Only this project's rows are ever read further or written, whatever the query returned.
  // The newest 100 come back (a batch of old or junk rows can't push out newer answers); the unhandled ones are
  // handled oldest first, so the first tap on an ask wins.
  const all = dbDocs(q)
  const unread = Array.isArray(asObject(q.result.db_read).docs) && (asObject(q.result.db_read).docs as unknown[]).length !== all.length
  const docs = all.filter(d => d.data.root === root)
    .sort((a, b) => Number(a.data.createdAt ?? 0) - Number(b.data.createdAt ?? 0))
  // Only the session holding the coordinator's name takes answers: main's gate would refuse another's at send, after
  // its row was locked and its hash used, so the tap could never be retried. Checked once, when there is an unhandled
  // row, before any row is touched; from another session (an old coordinator in a handover's overlap, /coordinator in
  // a task session) every row stays for the coordinator's sweep. The gate still checks each answer.
  if (docs.some(d => d.data.result === undefined && finite(d.data.createdAt) && typeof d.version === 'number')) {
    const elsewhere = await answerElsewhere($)
    // A check that failed (not another session holding the name): the rows wait, and the next sweep checks again.
    const failed = elsewhere?.startsWith("couldn't check")
    const line = failed ? `Phone: answers wait: ${elsewhere!.replace(/: try again$/, '')}; the next sweep tries again` : `Phone: not taken here: ${elsewhere}`
    if (elsewhere) return { line, error: unread ? `${ANS_FAIL}: some answer rows could not be read` : undefined }
  }
  const mine: Record<string, number> = {} // the hashes this sweep accepted
  const keys: string[] = []
  const reasons: string[] = []
  let refused = 0
  let error: string | undefined = unread ? `${ANS_FAIL}: some answer rows could not be read` : undefined
  const refuse = async (id: string, version: number, reason: string) => {
    const w = await writeRow($, url, id, version, { result: 'refused', reason, resultAt: await $.clock.now() })
    if ('version' in w) {
      refused++
      reasons.push(reason)
    } else if ('error' in w) {
      error ??= `${ANS_FAIL}: ${w.error}`
    }
  }
  const gone = new Set<string>()
  const drop = async (d: Doc) => {
    gone.add(d.id)
    try {
      const r = await artifactData($, url, { action: 'delete', collection: 'answers', doc_id: d.id, if_version: d.version })
      if (r.error && !r.error.includes('version_mismatch')) error ??= `${ANS_FAIL}: ${r.error}`
    } catch (err) {
      error ??= `${ANS_FAIL}: ${errText(err)}`
    }
  }
  const t0 = await $.clock.now()
  let verified = 0
  for (const d of docs) {
    const data = asObject(d.data)
    const id = d.id
    const ver = d.version
    if (typeof ver !== 'number' || !Number.isInteger(ver)) continue
    if (!finite(data.createdAt)) { await drop(d); continue } // not a row the phone's page writes
    // A result is one this module wrote; anything else is junk, and as unhandled-looking rows it would fill the page for good.
    if (data.result !== undefined && !(typeof data.result === 'string' && ['queued', 'delivered', 'refused'].includes(data.result))) { await drop(d); continue }
    if (data.result !== undefined) continue
    try {
      // An unhandled row of this root is work: the page is read (once per sweep) before anything is verified or submitted.
      const page = await gate()
      if (page.kind === 'unreadable') continue // untouched; the sweep's error line says why
      if (page.kind === 'mismatch') { await refuse(id, ver, PAGE_CHANGED); continue }
      if (data.createdAt - t0 > PHONE_SKEW_MS) { await refuse(id, ver, 'clock ahead'); continue } // no verifier spawned for it
      const row = parseAnswerRow(id, ver, data)
      if (!row) { await refuse(id, ver, 'malformed answer'); continue }
      // Read again for each row: a phone unpaired during this sweep gets no further answer accepted.
      const devices = await trustedDevices($)
      if (!hasOwn(devices, row.device)) { await refuse(id, ver, 'unpaired device'); continue }
      // At most MAX_VERIFY node runs a sweep: rows naming a paired phone with junk signatures cost a spawn each. The
      // rest stay untouched for the next sweep.
      if (verified >= MAX_VERIFY) continue
      verified++
      const verdict = await runNode($, devices[row.device]!.jwk, row.payload, row.sig)
      if (typeof verdict === 'object') {
        error = `${ANS_ERR}: ${verdict.cant}`
        break // the rest wait for a sweep that can verify
      }
      if (verdict === 'bad') { await refuse(id, ver, 'bad signature'); continue }
      if (verdict === 'malformed') { await refuse(id, ver, 'malformed answer'); continue }
      const p = parsePayload(row.payload)
      if (!p) { await refuse(id, ver, 'malformed answer'); continue }
      const now = await $.clock.now()
      const hash = await sha256hex(row.payload)
      // The used hashes are read again for each row: another coordinator may have added some since the sweep began.
      const used = { ...storedUsed(await $.store.get('phone.used'), now), ...mine }
      // Only an ask the mirror sends now takes a phone answer (an OLD, stale or settings ask is the pane's), and only as
      // the phone drew it: the hash of its mirrored form, for the ask the payload names. The asks are read from the
      // store first (another coordinator's re-queue or reused id reaches this session's list only at its next read),
      // so the judging sees the list the claim takes it from.
      await loadAsks($).catch(() => undefined)
      const stale = staleIds(await read($, board))
      const live = (await read($, asks)).filter(a => mirrorsAsk(a, now, stale))
      const shown = new Map<Ask, string>()
      for (const a of live) if (a.id === p.askId) shown.set(a, await shownHash(toPhoneAsk(a)))
      const lastAt = asObject(await $.store.get('answers.lastAt'))[lastAtKey(root, p.key)]
      const judged = judgePayload(p, row, { root, now, hash, used, lastAt: finite(lastAt) ? lastAt : undefined, asks: live, shown: a => shown.get(a) })
      if (!judged.ok) { await refuse(id, ver, judged.reason); continue }
      // The lock: queued, pinned to the version read. A refusal means another session has the row.
      const queued = await writeRow($, url, id, ver, { result: 'queued', resultAt: now })
      if ('stale' in queued) continue
      if ('error' in queued) {
        error ??= `${ANS_FAIL}: ${queued.error}`
        continue
      }
      mine[hash] = now
      await $.store.set('phone.used', { ...used, [hash]: now })
      // The claim reads the store again and takes only the ask as judged. It misses when another answer for it is on
      // its way, or when the ask changed or went since the judging; the list it read says which. It records the
      // answer's own signing time for the key, the time the next row is judged against.
      const claim = await claimAndSubmit($, judged.ask, p.option, 'Phone answer', { answeredAt: p.at })
      if (!claim) {
        const taken = (await read($, asks)).some(a => a.id === judged.ask.id && a.key === judged.ask.key && a.sending !== undefined)
        await refuse(id, queued.version, taken ? 'already answered' : 'withdrawn or changed')
        continue
      }
      keys.push(judged.ask.key)
      // The submit queues until this coordinator's turn ends: awaiting it here would hold the turn that has to end first.
      void settleRow($, url, id, queued.version, claim.sent)
    } catch (err) {
      error ??= `${ANS_FAIL}: ${errText(err)}`
      break
    }
  }
  // Answered rows are kept a day for the phone to show, then deleted; so is a row dated in the future or with no
  // usable time (the page never writes one): a batch of them could otherwise fill the query's page for good.
  const now = await $.clock.now()
  for (const d of docs) {
    const data = asObject(d.data)
    if (gone.has(d.id) || typeof data.result !== 'string' || typeof d.version !== 'number') continue
    const old = !finite(data.resultAt) || now - data.resultAt > ANSWER_KEEP_MS || data.resultAt - now > PHONE_SKEW_MS
    const future = finite(data.createdAt) && data.createdAt - t0 > PHONE_SKEW_MS
    if (old || future) await drop(d)
  }
  const line = keys.length + refused === 0 ? NOTHING
    : `Phone: ${keys.length} taken${keys.length ? ` (${keys.join(', ')})` : ''}, ${refused} refused${refused ? ` (${[...new Set(reasons)].join(', ')})` : ''}`
  return { line, error }
}

let sweepRun: Promise<string> | undefined
let rerun = false
// The mirror again, so activity changes reach the phone, then the devices, then the answers. Never throws.
async function runSweep($: EngineInterface): Promise<string> {
  try {
    const url = await storedUrl($)
    if (!url) return 'phone inbox off'
    await phoneMirror($)
    // Each part reads the page itself, after its own query: a read made before the answers were queried would vouch
    // for rows written after it.
    const checks: PageVerdict[] = []
    const devGate = pageGate($, url)
    const ansGate = pageGate($, url)
    const devErr = await sweepDevices($, url, () => devGate().then(v => (checks.push(v), v))).catch(err => `${DEV_ERR}: ${errText(err)}`)
    const ans = await sweepAnswers($, url, () => ansGate().then(v => (checks.push(v), v))).catch(err => ({ line: NOTHING, error: `${ANS_FAIL}: ${errText(err)}` }))
    const checked = checks.find(v => v.kind !== 'match') ?? checks[0]
    if (checked && checked.kind !== 'match') {
      // A page that isn't the plugin's leaves no pairing row pressable, whatever an earlier sweep listed.
      pairDocs = new Map()
      await patch($, { pairing: [] })
    }
    // The mirror owns the error line it left; the devices', the answers' and a failed sweep's from an earlier sweep are
    // replaced by this one's (the mirror, with nothing new to write, writes no line of its own to clear them).
    const cur = (await read($, phone)).error
    const own = cur && ![DEV_ERR, ANS_ERR, ANS_FAIL, PAIR_OLD, SWEEP_ERR].some(p => cur.startsWith(p)) && !isPageError(cur)
    // A page check made by this sweep replaces an earlier verdict; with no work to gate, the earlier one stands.
    const kept = cur && isPageError(cur) && !checked ? cur : undefined
    const err = (own ? cur : undefined) ?? (checked ? pageError(checked, url) : undefined) ?? kept ?? ans.error ?? devErr ?? null
    const t = new Date(await $.clock.now()).toTimeString().slice(0, 5)
    // What the sweep did with the answers shows beside the time: the pane's status line is where the person (and a test) reads it.
    await patch($, { url, last: `${t} ${err ? 'failed' : 'mirrored'}${ans.line === NOTHING ? '' : ` · ${ans.line}`}`, error: err })
    return err ?? 'mirrored'
  } catch (err) {
    const line = `${SWEEP_ERR}: ${errText(err)}`
    await patch($, { error: line }).catch(() => undefined)
    return line
  }
}

// Each minute. One sweep at a time. `now` (phone_answers) asks for one more run when one is already going, so rows
// written since it began are read too.
export async function phoneSweep($: EngineInterface, now = false): Promise<string> {
  if (sweepRun) {
    if (now) rerun = true
    return 'sweep running'
  }
  let status = ''
  do {
    rerun = false
    const run = runSweep($)
    sweepRun = run
    try {
      status = await run
    } finally {
      sweepRun = undefined
    }
  } while (rerun)
  return status
}

// phone_answers: why there is nothing to sweep, or undefined. The sweep itself does not run in the tool's hook: the
// host refuses a prompt.submit made while a tool.call hook runs (it would wait on the turn the hook holds), and a
// sweep submits. register.tsx runs it from a timer.
export async function phoneOff($: EngineInterface): Promise<string | undefined> {
  const url = await storedUrl($).catch(() => null)
  return url ? undefined : 'Phone inbox is off: call phone_setup first.'
}

// Pair a request listed in the pane: stored first (so a lost document write is sent again by the sweep), then the document.
export async function phonePair($: EngineInterface, fp: string): Promise<void> {
  try {
    const url = await storedUrl($)
    const row = (await read($, phone)).pairing.find(r => r.fp === fp)
    const doc = pairDocs.get(fp)
    if (!url || !row || !doc) return // a stale press
    pairDocs.delete(fp)
    // The row was listed up to a minute ago, under a page that was the plugin's then: read the page again first.
    const page = await pageGateRead($, url)
    if (page.kind !== 'match') {
      pairDocs = new Map()
      await patch($, { pairing: [], error: pageError(page, url) ?? null })
      return
    }
    const t = await thumbprint(doc.jwk)
    if (t.fp !== fp) return
    const now = await $.clock.now()
    // Only inside an open window (the press recorded, not ended), and never a request the hub saw before the press.
    const cur = await read($, phone)
    if (!windowOpen(cur.pairUntil, now) || pairSeen?.has(fp)) {
      await update($, phone, v => ({ ...v, pairing: [] }))
      return
    }
    // Two requests at once are never paired (the pane shows only Reject for them): one phone at a time.
    if (cur.pairing.length > 1) return
    // The listing is up to a minute old: a request that has aged out meanwhile is not paired.
    if (now - row.at > PAIR_MAX_AGE_MS) {
      await update($, phone, v => ({ ...v, pairing: v.pairing.filter(r => r.fp !== fp), error: PAIR_OLD }))
      return
    }
    // Read again, right before the write: a fp rejected meanwhile (phone_setup, Reject) is never paired.
    if (storedRejected(await $.store.get('phone.rejected')).includes(fp)) {
      await update($, phone, v => ({ ...v, pairing: v.pairing.filter(r => r.fp !== fp) }))
      return
    }
    const paired = await trustedDevices($)
    paired[fp] = { jwk: doc.jwk, label: row.label, code: t.code, pairedAt: now }
    await $.store.set('phone.devices', paired)
    // A Pair closes the window: the next phone needs Pair a phone again.
    pairDocs = new Map()
    pairSeen = null
    await update($, phone, v => ({ ...v, pairing: [], pairUntil: null, devices: deviceViews(paired) }))
    const err = await markDoc($, url, fp, 'paired', doc.version, now)
    if (err) await patch($, { error: `${DEV_ERR}: ${err}` })
  } catch (err) {
    await patch($, { error: `${DEV_ERR}: ${oneLine(err instanceof Error ? err.message : String(err))}` }).catch(() => undefined)
  }
}

// The pane's Pair a phone: opens the pairing window. The undecided requests the hub can see now are recorded and never
// listed (the phone to pair makes its request after this press). A page database that can't be read opens no window.
export async function phonePairWindow($: EngineInterface): Promise<void> {
  try {
    const url = await storedUrl($)
    if (!url) return
    const q = await artifactData($, url, { action: 'query', collection: 'devices', query: { order_by: { field: 'createdAt', direction: 'desc' }, limit: 50 } })
    if (q.error) {
      await patch($, { error: `${DEV_ERR}: ${q.error}` })
      return
    }
    const seen = new Set<string>()
    for (const d of dbDocs(q)) if (str(d.id) && d.data.state === undefined) seen.add(d.id)
    const now = await $.clock.now()
    pairDocs = new Map()
    pairSeen = seen
    await update($, phone, v => ({ ...v, pairUntil: now + PAIR_WINDOW_MS, pairing: [], error: v.error === PAIR_OLD ? null : v.error }))
    void phoneSweep($, true) // a request already on its way shows sooner than the next minute
  } catch (err) {
    await patch($, { error: `${DEV_ERR}: ${errText(err)}` }).catch(() => undefined)
  }
}

export async function phoneReject($: EngineInterface, fp: string): Promise<void> {
  try {
    const url = await storedUrl($)
    const row = (await read($, phone)).pairing.find(r => r.fp === fp)
    if (!url || !row) return
    const now = await $.clock.now()
    const rejected = storedRejected(await $.store.get('phone.rejected'))
    if (!rejected.includes(fp)) await $.store.set('phone.rejected', [...rejected, fp])
    const version = pairDocs.get(fp)?.version
    pairDocs.delete(fp)
    // A Reject made while two or more requests are listed closes the window: the others are not left pairable, and the
    // next pairing needs a new press (and a new tap on the phone).
    const many = (await read($, phone)).pairing.length > 1
    if (many) {
      pairDocs = new Map()
      pairSeen = null
    }
    await update($, phone, v => (many ? { ...v, pairing: [], pairUntil: null } : { ...v, pairing: v.pairing.filter(r => r.fp !== fp) }))
    const err = await markDoc($, url, fp, 'rejected', version, now)
    if (err) await patch($, { error: `${DEV_ERR}: ${err}` })
  } catch (err) {
    await patch($, { error: `${DEV_ERR}: ${oneLine(err instanceof Error ? err.message : String(err))}` }).catch(() => undefined)
  }
}

export async function phoneUnpair($: EngineInterface, fp: string): Promise<void> {
  try {
    const paired = await trustedDevices($)
    delete paired[fp]
    await $.store.set('phone.devices', paired)
    await update($, phone, v => ({ ...v, devices: v.devices.filter(d => d.fp !== fp) }))
  } catch (err) {
    await patch($, { error: `${DEV_ERR}: ${oneLine(err instanceof Error ? err.message : String(err))}` }).catch(() => undefined)
  }
}

// The status line (the url, the last sweep, any error) as plain text; phoneSection draws it dim.
export async function phoneRows($: EngineInterface, _accent: Color): Promise<RenderNode[]> {
  const v = await read($, phone)
  if (!v.url && !v.error && !v.last) return []
  return [[v.url ?? 'phone inbox off', v.last, v.error].filter(Boolean).join(' · ')]
}

// The pane's Phone section: nothing while the inbox is off; else a Pair a phone button while no pairing window is open,
// a row per pairing request inside one (Pair, Reject; only Reject when two asked at once), a line per paired device
// (Unpair) and a dim status line. `ui` is the pane's resolved components. With `on` false (features.phone_inbox is off)
// only the status line is drawn: no button starts a sweep or touches a phone.
export async function phoneSection($: EngineInterface, ui: Pick<ReturnType<EngineInterface['ui']['resolve']>, 'Box' | 'Text' | 'Button'>, on = true): Promise<{ count: number; nodes: RenderElement[] }> {
  // A store that can't be read (a session without one) is an inbox that is off: the pane draws without the section.
  const url = await storedUrl($).catch(() => null)
  const v = await read($, phone)
  if (!url && !v.move && !v.last) return { count: 0, nodes: [] }
  const { Box, Text, Button } = ui
  const first = (await phoneRows($, 'inactive'))[0]
  const base = typeof first === 'string' ? first : (url ?? 'phone inbox off')
  // No window: say how to open one. (The window may have ended since the last sweep; the sweep closes it.)
  const isOpen = windowOpen(v.pairUntil, await $.clock.now())
  const status = isOpen || !url ? base : `${base} · Pair a phone opens pairing for 10 minutes`
  const two = v.pairing.length > 1
  if (!on) return { count: 0, nodes: [<Text key="phone-status" dimColor wrap="truncate-end">{base}</Text>] }
  const nodes: RenderElement[] = [
    ...(v.move ? [(
      <Box key="phone-move" flexDirection="column">
        <Text>{`Move the phone page to ${v.move}? This unpairs every phone.`}</Text>
        <Box columnGap={2}>
          <Button key="phone-move-page" plain label="Move page" onPress={() => phoneMove($)} />
          <Button key="phone-move-keep" plain label="Keep" onPress={() => phoneKeep($)} />
        </Box>
      </Box>
    )] : []),
    ...(url && !isOpen ? [<Button key="phone-pair-window" plain label="Pair a phone" onPress={() => phonePairWindow($)} />] : []),
    ...(two ? [<Text key="phone-two">{PAIR_TWO}</Text>] : []),
    ...v.pairing.map(r => (
      <Box key={`phone-row-${r.fp}`} flexDirection="column">
        <Text>{`Pair phone ${r.code} ("${r.label}")? Pair only if your phone shows this code.`}</Text>
        <Box columnGap={2}>
          {two ? null : <Button key={`phone-pair-${r.fp}`} plain label="Pair" onPress={() => phonePair($, r.fp)} />}
          <Button key={`phone-reject-${r.fp}`} plain label="Reject" onPress={() => phoneReject($, r.fp)} />
        </Box>
      </Box>
    )),
    ...v.devices.map(d => (
      <Box key={`phone-dev-${d.fp}`} columnGap={2}>
        <Text>{`Paired: ${d.label} ${d.code}`}</Text>
        <Button key={`phone-unpair-${d.fp}`} plain label="Unpair" onPress={() => phoneUnpair($, d.fp)} />
      </Box>
    )),
    <Text key="phone-status" dimColor wrap="truncate-end">{status}</Text>,
  ]
  return { count: v.pairing.length + v.devices.length + (v.move ? 1 : 0), nodes }
}
