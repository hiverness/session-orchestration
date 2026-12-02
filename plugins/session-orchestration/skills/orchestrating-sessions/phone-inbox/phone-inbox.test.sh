#!/usr/bin/env bash
# Self-check for hooks/verify-sig.mjs: node generates a P-256 key pair and signs with WebCrypto the way the phone does
# (P1363 r||s, base64url, over the payload's UTF-8 bytes); each case is piped into the CLI and its exit code compared.
# Run: bash phone-inbox.test.sh  (prints "ok" or the first failure).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cli=$here/../../../hooks/verify-sig.mjs
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

# Writes one JSON case file per scenario into $1.
cat > "$tmp/gen.mjs" <<'EOF'
import { writeFileSync } from 'node:fs';
import { join } from 'node:path';
const dir = process.argv[2];
const { subtle } = globalThis.crypto;
const b64u = (buf) => Buffer.from(buf).toString('base64url');
const gen = () => subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
const pub = async (k) => { const { kty, crv, x, y } = await subtle.exportKey('jwk', k.publicKey); return { kty, crv, x, y }; };
const sign = async (k, s) => b64u(await subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, k.privateKey, new TextEncoder().encode(s)));
const put = (name, v) => writeFileSync(join(dir, name), typeof v === 'string' ? v : JSON.stringify(v));

const a = await gen(), b = await gen();
const jwk = await pub(a);
const payload = '{"id":"f1","status":"approved","final":"Use ?? here — ñ ✓"}';
const sig = await sign(a, payload);
put('valid', { jwk, payload, sig });
put('tampered', { jwk, payload: payload.replace('f1', 'f2'), sig });
put('otherkey', { jwk: await pub(b), payload, sig });
put('withd', { jwk: { ...(await subtle.exportKey('jwk', a.privateKey)) }, payload, sig });
put('short', { jwk, payload, sig: b64u(Buffer.from(sig, 'base64url').subarray(0, 63)) });
put('notjson', 'this is not json');
const big = 'x'.repeat(9 * 1024);
put('big', { jwk, payload: big, sig: await sign(a, big) });
const edge = 'y'.repeat(8192);
put('edge', { jwk, payload: edge, sig: await sign(a, edge) });
put('badchars', { jwk, payload, sig: sig.slice(0, -2) + '!!' });
put('nosig', { jwk, payload });
put('sigtype', { jwk, payload, sig: 5 });
put('payloadtype', { jwk, payload: 5, sig });
put('wrongcrv', { jwk: { ...jwk, crv: 'P-384' }, payload, sig });
put('wrongkty', { jwk: { ...jwk, kty: 'RSA' }, payload, sig });
put('badpoint', { jwk: { ...jwk, y: jwk.x.slice(0, -4) + 'AAAA' }, payload, sig });
EOF
node "$tmp/gen.mjs" "$tmp"

check() { # $1 case file, $2 wanted exit code
  local got=0
  node "$cli" < "$tmp/$1" >"$tmp/out" 2>"$tmp/err" || got=$?
  [ "$got" = "$2" ] || { echo "FAIL $1: exit $got, want $2 ($(head -c 200 "$tmp/err"))"; exit 1; }
  if [ "$2" = 0 ]; then
    [ "$(cat "$tmp/out")" = valid ] && [ ! -s "$tmp/err" ] || { echo "FAIL $1: want exactly valid on stdout and nothing on stderr"; exit 1; }
  else
    [ ! -s "$tmp/out" ] && [ "$(wc -l < "$tmp/err" | tr -d ' ')" = 1 ] || { echo "FAIL $1: want one stderr line and no stdout"; exit 1; }
    # the hooks module takes exit 1 only with exactly this line, exit 2 only with this prefix
    if [ "$2" = 1 ]; then [ "$(cat "$tmp/err")" = "bad signature" ] || { echo "FAIL $1: exit 1 needs stderr exactly 'bad signature'"; exit 1; }; fi
    if [ "$2" = 2 ]; then case "$(cat "$tmp/err")" in "malformed input: "*) ;; *) echo "FAIL $1: exit 2 needs stderr starting 'malformed input: '"; exit 1;; esac; fi
  fi
}
check valid 0
check edge 0                    # exactly 8 KiB is allowed
check tampered 1
check otherkey 1
check withd 2
check short 2
check notjson 2
check big 2                     # validly signed, so the 2 comes from the size check
check badchars 2
check nosig 2
check sigtype 2
check payloadtype 2
check wrongcrv 2
check wrongkty 2
check badpoint 2

# The CLI must run however it is reached: a symlink, a path with "..", the way the hooks module launches it.
ln -s "$cli" "$tmp/link.mjs"
runvia() { # $1 label, $2 case file, $3 wanted exit; the rest is the command
  local label=$1 f=$2 want=$3 got=0; shift 3
  "$@" < "$tmp/$f" >"$tmp/out" 2>"$tmp/err" || got=$?
  [ "$got" = "$want" ] || { echo "FAIL $label $f: exit $got, want $want ($(head -c 200 "$tmp/err"))"; exit 1; }
}
for c in "valid 0" "notjson 2" "tampered 1"; do
  set -- $c
  runvia symlink "$1" "$2" node "$tmp/link.mjs"
  runvia dotdot "$1" "$2" node "$(dirname "$cli")/../hooks/verify-sig.mjs"
  runvia exec-form "$1" "$2" bash -c 'exec node "$0"' "$cli"
  runvia exec-symlink "$1" "$2" bash -c 'exec node "$0"' "$tmp/link.mjs"
done

# Imported, the module runs no CLI: it neither reads stdin nor exits, and verifySig resolves true for a valid triple.
cat > "$tmp/imp.mjs" <<'EOF'
import { readFileSync } from 'node:fs';
const { verifySig } = await import(process.argv[2]);
const c = JSON.parse(readFileSync(process.argv[3], 'utf8'));
if ((await verifySig(c.jwk, c.payload, c.sig)) !== true) throw new Error('verifySig did not resolve true');
console.log('imported');
EOF
got=0; out=$(node "$tmp/imp.mjs" "file://$cli" "$tmp/valid" < /dev/null 2>&1) || got=$?
[ "$got" = 0 ] && [ "$out" = imported ] || { echo "FAIL import: exit $got: $out"; exit 1; }

# phone.tsx's PROBE, the signature phone_setup's node check runs (phone.test.ts fakes that run), verifies with the real CLI.
[ "$(node -e 'const m = /^const PROBE = (\{[\s\S]*?\n\})/m.exec(require("fs").readFileSync(process.argv[1], "utf8")); process.stdout.write(JSON.stringify(new Function("return " + m[1].replace(/ as Jwk/g, ""))()))' "$(dirname "$cli")/phone.tsx" | node "$cli" 2>&1)" = valid ] || { echo "FAIL probe: phone.tsx's PROBE does not verify with verify-sig.mjs"; exit 1; }

# No crypto.subtle is an unexpected failure: exit 3, one stderr line (never 1 or 2).
echo "Object.defineProperty(globalThis, 'crypto', { value: {}, configurable: true });" > "$tmp/nosubtle.mjs"
got=0; node --import "$tmp/nosubtle.mjs" "$cli" < "$tmp/valid" >"$tmp/out" 2>"$tmp/err" || got=$?
[ "$got" = 3 ] && [ ! -s "$tmp/out" ] && [ "$(wc -l < "$tmp/err" | tr -d ' ')" = 1 ] || { echo "FAIL no subtle: exit $got, want 3 ($(head -c 200 "$tmp/err"))"; exit 1; }

# --- The page (inbox.html): its pure block must agree with the module end to end. ---
page=$here/inbox.html
[ -f "$page" ] || { echo "FAIL page: inbox.html is missing"; exit 1; }
[ "$(head -c 7 "$page")" = "<title>" ] || { echo "FAIL page: must be a fragment starting with <title>"; exit 1; }
if grep -qiE '<!doctype|<html|<head|<body' "$page"; then echo "FAIL page: no document skeleton allowed"; exit 1; fi
if grep -qE '<script[^>]*src=' "$page"; then echo "FAIL page: no external scripts"; exit 1; fi
grep -q 'devTimer = setTimeout' "$page" || { echo "FAIL page: the device-doc read has no loading timer"; exit 1; }
grep -q 'clearTimeout(devTimer)' "$page" || { echo "FAIL page: the device-doc timer is never cleared"; exit 1; }
grep -q 'metadata.fromCache) return' "$page" || { echo "FAIL page: a cached device snapshot must not be acted on"; exit 1; }
# An answer belongs to a card by root, ask id, the ask's time, key and the hash of what the card drew (ask ids restart
# in each coordinator session; a re-queued ask keeps its id and time but may change what it shows: that is a fresh card).
grep -qF 'JSON.stringify([p.root, p.askId, p.askAt, p.key, p.shown])' "$page" || { echo "FAIL page: an answer must be keyed with its ask's time and what was drawn"; exit 1; }
grep -qF 'JSON.stringify([root, ask.id, ask.at, ask.key, shown])' "$page" || { echo "FAIL page: a card must be keyed with its ask's time and what it draws"; exit 1; }
grep -qF 'const busy = !shown ||' "$page" || { echo "FAIL page: a card must take no tap before its hash is known"; exit 1; }
# A document phone_setup "" marked off says the inbox is off for its project, and draws no card (features/phone-inbox.md).
sed -n '/if (c.data.off === true) {/,/continue/p' "$page" | grep -qF "'The phone inbox is off for this project'" || { echo "FAIL page: a document marked off must say the inbox is off for its project and draw no card"; exit 1; }
# The pane lists only a request made after its Pair a phone press (features/phone-inbox.md, "Pairing"): the pairing view says so.
sed -n '/<section id="v-pair"/,/<\/section>/p' "$page" | grep -qF 'Press Pair a phone in the coordinator pane first' || { echo "FAIL page: the pairing view must say to press Pair a phone in the pane first"; exit 1; }
sed -n '/phone-inbox:pure-start/,/phone-inbox:pure-end/p' "$page" > "$tmp/pure.js"
[ -s "$tmp/pure.js" ] || { echo "FAIL page: pure block not found"; exit 1; }

cat > "$tmp/page.mjs" <<'EOF'
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';
const [pureFile, cli] = process.argv.slice(2);
const fns = new Function(readFileSync(pureFile, 'utf8') + '\nreturn { b64url, thumbprintInput, codeOf, payloadFor, shownText, sha256hex };')();
const eq = (a, b, what) => { if (a !== b) { console.log(`FAIL ${what}: got ${a} want ${b}`); process.exit(1); } };

// Thumbprint fixture, pinned in Task 3 too.
const jwk = { kty: 'EC', crv: 'P-256', x: 'CxijAnQFbFv29yvXuSU527dJRP1-fkjFNuFGLj9mbdw', y: 'cMplI_UDWlXdeRMubUmOKJj7yQ_QgWVvNdP0kYrE58Y' };
eq(fns.thumbprintInput(jwk), '{"crv":"P-256","kty":"EC","x":"' + jwk.x + '","y":"' + jwk.y + '"}', 'thumbprintInput');
const digest = createHash('sha256').update(fns.thumbprintInput(jwk)).digest();
eq(digest.toString('base64url'), 'h3lQ9rYMb8Y4b1jtz1xMXr8nWCFztltYAKjaYNRNJs0', 'fixture fp');
eq(fns.b64url(digest), 'h3lQ9rYMb8Y4b1jtz1xMXr8nWCFztltYAKjaYNRNJs0', 'b64url');
eq(fns.b64url(new Uint8Array([251, 255, 254])), '-__-', 'b64url alphabet');
eq(fns.b64url(new Uint8Array([1])), 'AQ', 'b64url no padding');
eq(fns.codeOf(digest), '8779-50F6-B60C-6FC6', 'fixture code');

// shownText: what the card draws, in the hub's order (hooks/phone.tsx shownText; phone.test.ts pins the same string and
// hash): question, details, target, options, action, session, null for a field the ask has none of.
const ask = { id: 'a1', key: 'k-7', question: 'Use "?" — ñ ✓', options: ['Yes', 'No'], at: 1700000000001 };
const FP = 'h3lQ9rYMb8Y4b1jtz1xMXr8nWCFztltYAKjaYNRNJs0';
const textBare = '["Use \\"?\\" — ñ ✓",null,null,["Yes","No"],null,null]';
eq(fns.shownText(ask), textBare, 'shownText, an ask with no details, target, action or session');
const askAll = { ...ask, details: 'd', target: 't', action: 'merge acme/app#45 (PROJ-1) — "now"', session: 'w1' };
const textAll = '["Use \\"?\\" — ñ ✓","d","t",["Yes","No"],"merge acme/app#45 (PROJ-1) — \\"now\\"","w1"]';
eq(fns.shownText(askAll), textAll, 'shownText, every field');
eq(fns.shownText({ ...ask, session: 'w1' }), '["Use \\"?\\" — ñ ✓",null,null,["Yes","No"],null,"w1"]', 'shownText, a start ask');
const HASH_ALL = '5db818e4705f45aef79ed903e00efc4db12d0285cfc77cc77f061ae57cd90fa8';
eq(createHash('sha256').update(textAll).digest('hex'), HASH_ALL, 'the pinned hash');
eq(await fns.sha256hex(textAll), HASH_ALL, 'sha256hex');
// Emoji, and details as the mirror cut them by the byte limit (999 emoji and the ellipsis, 3999 bytes): the document
// carries them cut, and phone.test.ts pins this string and hash for the module's shownText of the same ask.
const askEmoji = { ...ask, question: 'Ship 🚀 now?', options: ['Yes 👍', 'No'], details: '😀'.repeat(999) + '…', action: 'merge acme/app#9 (PROJ-9) 🚀', session: 'w1' };
const textEmoji = '["Ship 🚀 now?","' + '😀'.repeat(999) + '…",null,["Yes 👍","No"],"merge acme/app#9 (PROJ-9) 🚀","w1"]';
eq(fns.shownText(askEmoji), textEmoji, 'shownText, emoji and cut details');
eq(await fns.sha256hex(textEmoji), '0f2acec345876ded5c502081137bb5c6cad528c4493177c7527eaf2a7d99b991', 'sha256hex, emoji and cut details');
// payloadFor: v 3, the exact string, keys in this order; the ask's time and the sha256 of its shownText are signed.
const wantAll = '{"v":3,"root":"0123456789abcdef","askId":"a1","askAt":1700000000001,"key":"k-7","question":"Use \\"?\\" — ñ ✓","option":"Yes","shown":"' + HASH_ALL + '","at":1700000000000,"device":"' + FP + '"}';
const payloadAS = await fns.payloadFor('0123456789abcdef', askAll, 'Yes', FP, 1700000000000);
eq(payloadAS, wantAll, 'payloadFor, an ask with every field');
const payload = await fns.payloadFor('0123456789abcdef', ask, 'Yes', FP, 1700000000000);
eq(payload, wantAll.replace(HASH_ALL, createHash('sha256').update(textBare).digest('hex')), 'payloadFor, a bare ask');

// End to end: sign the page's payload with WebCrypto and verify through the module's CLI.
const { subtle } = globalThis.crypto;
const kp = await subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
const ex = await subtle.exportKey('jwk', kp.publicKey);
const pub = { kty: ex.kty, crv: ex.crv, x: ex.x, y: ex.y };
const sign = async (p) => fns.b64url(await subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, kp.privateKey, new TextEncoder().encode(p)));
const run = (p, sig) => spawnSync('node', [cli], { input: JSON.stringify({ jwk: pub, payload: p, sig }), encoding: 'utf8' });
for (const [name, p] of [['a bare ask', payload], ['every field', payloadAS]]) {
  const sig = await sign(p);
  const good = run(p, sig);
  eq(good.status, 0, 'verify-sig exit for the page payload with ' + name + ' (' + good.stderr.trim() + ')');
  eq(run(p.replace('"Yes"', '"No"'), sig).status, 1, 'verify-sig exit for a changed option, ' + name);
}
eq(run(payloadAS.replace(HASH_ALL, HASH_ALL.replace(/^5/, '6')), await sign(payloadAS)).status, 1, 'verify-sig exit for another drawing');
eq(run(payloadAS.replace('1700000000001', '1700000000002'), await sign(payloadAS)).status, 1, 'verify-sig exit for another ask time');
console.log('page ok');
EOF
got=0; out=$(node "$tmp/page.mjs" "$tmp/pure.js" "$cli" 2>&1) || got=$?
[ "$got" = 0 ] && [ "$out" = "page ok" ] || { echo "FAIL page: exit $got: $out"; exit 1; }

# The label the phone sends is cleaned the way the hub cleans it (hooks/phone.tsx labelOf): plain characters only, never
# anything that reads as 8 hex characters in a row once look-alike letters are folded, cut at 24.
sed -n '/^  function cleanLabel/,/^  }/p' "$page" > "$tmp/label.js"
[ -s "$tmp/label.js" ] || { echo "FAIL page: cleanLabel not found"; exit 1; }
grep -q 'maxlength="24"' "$page" || { echo "FAIL page: the label input must have maxlength 24"; exit 1; }
cat > "$tmp/label.mjs" <<'EOS'
import { readFileSync } from 'node:fs';
const clean = new Function('MAX_LABEL', readFileSync(process.argv[2], 'utf8') + '\nreturn cleanLabel;')(24);
const want = [
  ['Phone', 'Phone'], ["Dad's phone", "Dad's phone"], ['"A" 1A2B-3C4D-5E6F-7A8B', 'Phone'], ['Mine 8779 50F6', 'Phone'],
  ['Line1\nLine2\t<b>', 'Line1 Line2 b'], ['x'.repeat(40), 'x'.repeat(24)], ['😀', 'Phone'], ['   ', 'Phone'], ['Dad 2025', 'Dad 2025'],
  // the real code in other dress: no dashes, other separators, the letter O for 0 (I or l for 1, S for 5)
  ['877950F6B60C6FC6', 'Phone'], ['8779.50F6.B60C.6FC6', 'Phone'], ['8779_50F6_B60C_6FC6', 'Phone'], ['8779/50F6/B60C/6FC6', 'Phone'],
  ['8779-5OF6-B6OC-6FC6', 'Phone'], ['B6OC-6FC6-8779-5OF6', 'Phone'], ["dead'beef", 'Phone'], ['l5 beef dad', 'Phone'],
];
for (const [raw, out] of want) if (clean(raw) !== out) { console.log(`FAIL cleanLabel ${JSON.stringify(raw)}: got ${JSON.stringify(clean(raw))} want ${JSON.stringify(out)}`); process.exit(1); }
console.log('label ok');
EOS
got=0; out=$(node "$tmp/label.mjs" "$tmp/label.js" 2>&1) || got=$?
[ "$got" = 0 ] && [ "$out" = "label ok" ] || { echo "FAIL label: exit $got: $out"; exit 1; }
echo ok
