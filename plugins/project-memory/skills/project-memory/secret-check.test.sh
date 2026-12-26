#!/usr/bin/env bash
# Self-test for secret-check. All test secrets are fabricated and assembled at runtime so neither scrub-check.sh
# nor secret scanners match the test file itself. Prints "ok" or the failures.
set -u
here=$(cd "$(dirname "$0")" && pwd)
SC=$here/secret-check
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fails=0; fail() { echo "FAIL $*"; fails=$((fails + 1)); }

# must_refuse LABEL TEXT WANT_KIND SECRET_SUBSTR: exits 1, stdout names WANT_KIND, neither stdout nor stderr contains SECRET_SUBSTR.
must_refuse() {
  local label=$1 text=$2 want=$3 secret=$4 out err rc
  out=$(printf '%s\n' "$text" | "$SC" 2>"$T/err"); rc=$?; err=$(<"$T/err")
  if [ "$rc" != 1 ]; then
    fail "$label: exit $rc, want 1 (out=$out err=$err)"
  elif [[ $out != *"$want"* ]]; then
    fail "$label: want kind '$want', got '$out'"
  elif [ -n "$err" ]; then
    fail "$label: unexpected stderr '$err'"
  elif [ -n "$secret" ] && [[ $out == *"$secret"* || $err == *"$secret"* ]]; then
    fail "$label: leaked secret into output"
  fi
}

# must_pass LABEL TEXT: exits 0, stdout and stderr both empty.
must_pass() {
  local label=$1 text=$2 out err rc
  out=$(printf '%s\n' "$text" | "$SC" 2>"$T/err"); rc=$?; err=$(<"$T/err")
  if [ "$rc" != 0 ] || [ -n "$out" ] || [ -n "$err" ]; then
    fail "$label: exit $rc out='$out' err='$err', want clean pass"
  fi
}

# --- Secrets that must be refused (fabricated and split so static scanners never trip) ---
s_pem="-----BEGIN ""OPENSSH PRIVATE KEY-----"
must_refuse "private key block" "$s_pem" "private key block" "$s_pem"

s_rsa="-----BEGIN ""RSA PRIVATE KEY-----"
must_refuse "RSA private key" "$s_rsa" "private key block" "$s_rsa"

s_pgp="-----BEGIN ""PGP PRIVATE KEY BLOCK-----"
must_refuse "PGP private key" "$s_pgp" "private key block" "$s_pgp"

s_ghp="ghp""_a1b2c3d4e5f6g7h8i9j0k1l2"
must_refuse "GitHub ghp token" "use $s_ghp for clone" "GitHub token" "$s_ghp"

s_ghpat="github_pat""_11FAKE00001234567890"
must_refuse "GitHub fine-grained PAT" "token: $s_ghpat" "GitHub token" "$s_ghpat"

s_gl="gl""pat-FakeGitLabTok1234"
must_refuse "GitLab token" "CI uses $s_gl" "GitLab token" "$s_gl"

s_slack="xox""b-1234567890-FakeSlack999"
must_refuse "Slack token" "bot $s_slack" "Slack token" "$s_slack"

s_sk_ant="sk-""ant-api03-FakeKey1234567890"
must_refuse "sk-ant API key" "key $s_sk_ant" "API key (sk- prefix)" "$s_sk_ant"

s_sk_plain="sk-""AbCd1234EfGh5678IjKl"
must_refuse "sk- plain API key" "key $s_sk_plain" "API key (sk- prefix)" "$s_sk_plain"

s_stripe="sk_""live_FakeStripe1234567890"
must_refuse "Stripe key" "stripe $s_stripe" "Stripe key" "$s_stripe"

s_whsec="wh""sec_FakeWebhook1234567890"
must_refuse "webhook secret" "stripe $s_whsec" "Stripe key" "$s_whsec"

s_google="AI""zaSyFakeGoogleApi1234567890"
must_refuse "Google API key" "maps $s_google" "Google API/OAuth token" "$s_google"

s_oauth="ya""29.FakeOAuthToken1234567890"
must_refuse "Google OAuth token" "oauth $s_oauth" "Google API/OAuth token" "$s_oauth"

s_hf="hf""_FakeHuggingFace1234567890"
must_refuse "Hugging Face token" "$s_hf" "Hugging Face token" "$s_hf"

s_npm="npm""_FakeNpmToken1234567890"
must_refuse "npm token" "$s_npm" "npm token" "$s_npm"

s_pypi="py""pi-FakePypiToken1234567890"
must_refuse "PyPI token" "$s_pypi" "PyPI token" "$s_pypi"

s_aws="AK""IA0123456789ABCDEF"
must_refuse "AWS access key" "aws $s_aws" "AWS access key" "$s_aws"

s_jwt="eyJ""hbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.fakeSig123456789"
must_refuse "JWT token" "got $s_jwt" "JWT token" "$s_jwt"

s_bearer="dXNlcjpwYXNzMTIzNDU2"
must_refuse "Bearer credential" "Authorization: Bearer $s_bearer" "Bearer/Basic auth credential" "$s_bearer"
must_refuse "Basic credential" "Authorization: Basic $s_bearer" "Bearer/Basic auth credential" "$s_bearer"

s_auth="myFakeAuthTok99"
must_refuse "Authorization header with scheme" "curl -H \"Authorization: Token $s_auth\" https://api.example.test" "authorization header" "$s_auth"
must_refuse "Authorization header raw" "curl -H \"Authorization: $s_auth\" https://api.example.test" "authorization header" "$s_auth"
must_refuse "Multi-key JSON Authorization" "{\"Authorization\": \"$s_auth\", \"Accept\": \"application/json\"}" "authorization header" "$s_auth"
must_refuse "Escaped JSON Authorization" "{\\\"Authorization\\\": \\\"Token $s_auth\\\"}" "authorization header" "$s_auth"

s_cookie="9f8e7d6c5b4a3210"
must_refuse "Set-Cookie header" "Set-Cookie: session_id=$s_cookie; HttpOnly; Secure" "cookie header" "$s_cookie"
must_refuse "Cookie header" "Cookie: sid=$s_cookie" "cookie header" "$s_cookie"

s_dbpw="p4ssw0rdFake99"
must_refuse "URL user:pass" "postgres://admin:$s_dbpw@db.internal/prod" "URL with embedded credentials" "$s_dbpw"
must_refuse "URL :pass" "redis://:$s_dbpw@cache.internal:6379" "URL with embedded credentials" "$s_dbpw"
must_refuse "URL percent-encoded pass" "postgres://admin:%21$s_dbpw@db.internal/prod" "URL with embedded credentials" "$s_dbpw"

s_urltok="9f8e7d6c5b4a3210fedc"
must_refuse "URL token userinfo" "https://$s_urltok@git.example.test/org/repo" "URL with embedded credentials" "$s_urltok"

s_qt="0123456789abcdef0123"
must_refuse "URL ?t= query token" "http://127.0.0.1:4123/?t=$s_qt" "URL query token" "$s_qt"
must_refuse "URL api_key query param" "https://api.example.test/v1?foo=1&api_key=abcd1234efgh" "URL query token" "abcd1234efgh"

s_hex48="0123456789abcdef0123456789abcdef0123456789abcdef"
must_refuse "48-char hex token" "app token $s_hex48" "long hex token" "$s_hex48"

s_pw="hunter2Fake99"
must_refuse "password=value" "password=$s_pw" "secret assignment" "$s_pw"
must_refuse "JSON api_key" "{\"api_key\": \"$s_pw\"}" "secret assignment" "$s_pw"
must_refuse "YAML secret" "client_secret: $s_pw" "secret assignment" "$s_pw"
must_refuse "header X-Api-Key" "X-Api-Key: $s_pw" "secret assignment" "$s_pw"
must_refuse "db_pass assignment" "db_pass=$s_pw" "secret assignment" "$s_pw"
must_refuse "PGPASSWORD assignment" "PGPASSWORD=$s_pw" "secret assignment" "$s_pw"
must_refuse "dollar-prefixed password" "password='\$ecret99!'" "secret assignment" "ecret99!"
must_refuse "quoted passphrase" "passphrase=\"correct horse battery staple\"" "secret assignment" "battery staple"
must_refuse "backticked assignment" '- 2026-12-26 PROJ-1: run `API_KEY='"$s_pw"' deploy.sh`' "secret assignment" "$s_pw"

must_refuse "CLI --token" "curl --token $s_pw https://api.example.test" "secret CLI flag" "$s_pw"
must_refuse "CLI --password=" "tool --password=$s_pw" "secret CLI flag" "$s_pw"
must_refuse "CLI --api-key" "tool --api-key $s_pw" "secret CLI flag" "$s_pw"

# --- Ordinary text that must pass ---
must_pass "short commit sha" "- 2026-12-26 PROJ-1: fixed in e95df80 and 02bf34f0b3a5"
must_pass "full 40-char commit sha" "- 2026-12-26 PROJ-1: landed in 02bf34f0b3a5818006ef6300d4addf8933417539"
must_pass "session UUID" "- 2026-12-26 PROJ-1: session 5cd9d4e1-c126-42c1-b814-84e52498fcec handed over cleanly"
must_pass "file paths" "- 2026-12-26 PROJ-1: script at /home/u/app/scripts/login.sh:12 writes ~/.local/state/session-orchestration/projects/-home-u-app/memory/misc.md"
must_pass "ssh key path" "- 2026-12-26 PROJ-1: ssh_key: ~/.ssh/id_ed25519 and token_file=/etc/app/token"
must_pass "keychain ref" '{"key": "keychain:api-credit", "file": "file:/home/u/.secret"}'
must_pass "env var refs" 'export API_KEY=$API_KEY GITHUB_TOKEN=${GITHUB_TOKEN} DB_PASS=$DB_PASS'
must_pass "placeholders" 'api_key=<api-key> password=[redacted] token=YOUR_TOKEN secret: none password: null token=…'
must_pass "Basic authentication prose" "- 2026-12-26 PROJ-1: staging uses Basic authentication behind nginx"
must_pass "plural tokens prose" "- 2026-12-26 PROJ-1: at 200k tokens: hand over before compaction"
must_pass "password prose" "- 2026-12-26 PROJ-1: It doesn't try the password: a mistyped one shows at the first request"
must_pass "password contraction prose" "- 2026-12-26 PROJ-1: password: doesn't accept spaces"
must_pass "password status prose" "- 2026-12-26 PROJ-1: password: required. token: expired; refresh first"
must_pass "bare --key flag" "- 2026-12-26 PROJ-1: run swarm --key PROJ-123 and aws s3api --key path/to/obj"
must_pass "labelled sha256 digest" "- 2026-12-26 PROJ-1: sha256: 0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
must_pass "env var name placeholder" "- 2026-12-26 PROJ-1: api_key: AWS_API_KEY and token: GITHUB_TOKEN"
must_pass "authorization prose" "- 2026-12-26 PROJ-1: Authorization: check the RBAC docs before changing routes"
must_pass "cookie attributes prose" "- 2026-12-26 PROJ-1: cookie: must be HttpOnly and SameSite=Strict on staging"
must_pass "CLI flag in prose" "- 2026-12-26 PROJ-1: never pass --token from a shell history; read it from stdin"
must_pass "npm env var names" "- 2026-12-26 PROJ-1: npm_config_registry and npm_package_version stay unset in CI"
must_pass "non-secret keys" "- 2026-12-26 PROJ-1: cache_key: lockfile_hash; key_pattern: PROJ-123; sort_key=updated_at"
must_pass "sk- kebab branch name" "- 2026-12-26 PROJ-1: branch sk-deploy-migration-fix rebased onto main"
must_pass "ssh git URL" "- 2026-12-26 PROJ-1: remote is ssh://git@github.com/org/repo.git"
must_pass "short ?t= timestamp" "- 2026-12-26 PROJ-1: talk at https://example.test/watch?t=42"
must_pass "PR URL" "- 2026-12-26 PROJ-1: see https://github.com/hiverness/session-orchestration/pull/42"
must_pass "all-zero 48 hex" "- 2026-12-26 PROJ-1: null sha 000000000000000000000000000000000000000000000000"
must_pass "empty input" ""

# --- CLI interface (D4): files, -, --, exit codes, line numbers, non-UTF8 ---
printf 'clean line\nuse %s here\n' "$s_ghp" > "$T/a.md"
printf 'all good\n' > "$T/clean.md"
printf 'also %s\n' "$s_aws" > "$T/-dash.md"

out=$("$SC" "$T/clean.md" 2>"$T/err"); [ $? = 0 ] && [ -z "$out" ] && [ ! -s "$T/err" ] || fail "clean file: $out"
out=$("$SC" "$T/a.md" 2>"$T/err"); [ $? = 1 ] && [ "$out" = "$T/a.md:2: GitHub token" ] && [ ! -s "$T/err" ] || fail "file match: $out"
out=$(printf 'line 1\n%s\n' "$s_aws" | "$SC" - 2>"$T/err"); [ $? = 1 ] && [ "$out" = "stdin:2: AWS access key" ] || fail "stdin '-': $out"
out=$(cd "$T" && "$SC" -- -dash.md 2>"$T/err"); [ $? = 1 ] && [ "$out" = "-dash.md:1: AWS access key" ] || fail "-- dash file: $out"
out=$("$SC" "$T/clean.md" "$T/a.md" 2>"$T/err"); [ $? = 1 ] && [ "$out" = "$T/a.md:2: GitHub token" ] || fail "multi-file: $out"

# Exit 2 on usage / I/O error (and exit 2 overrides exit 1 when a file is missing).
"$SC" --unknown-flag </dev/null >/dev/null 2>"$T/err"; [ $? = 2 ] && [ -s "$T/err" ] || fail "unknown flag exit 2"
"$SC" "$T/missing.md" >/dev/null 2>"$T/err"; [ $? = 2 ] && [ -s "$T/err" ] || fail "missing file exit 2"
"$SC" "$T" >/dev/null 2>"$T/err"; [ $? = 2 ] && [ -s "$T/err" ] || fail "directory exit 2"
"$SC" "$T/a.md" "$T/missing.md" >/dev/null 2>"$T/err"; [ $? = 2 ] && [ -s "$T/err" ] || fail "mixed match+missing exit 2"

# Non-UTF8 bytes do not crash (file and stdin).
printf '\xff\xfe clean\n' > "$T/bin.md"
"$SC" "$T/bin.md" >/dev/null 2>"$T/err"; [ $? = 0 ] && [ ! -s "$T/err" ] || fail "non-utf8 file clean"
printf '\xff\xfe clean\n' | "$SC" >/dev/null 2>"$T/err"; [ $? = 0 ] && [ ! -s "$T/err" ] || fail "non-utf8 stdin clean"

# --- memory-add: check-and-append in one call (hivemind's memory_add interface) ---
MA=$here/memory-add
MROOT=$T/mproj; MSTATE=$T/mstate; MOTHER=$T/other
mkdir -p "$MROOT" "$MSTATE" "$MOTHER"
# 1. Default state-folder memory (no CLAUDE.md line)
real_mroot=$(cd "$MROOT" && pwd -P)
enc_mroot=$(sed 's/[^A-Za-z0-9]/-/g' <<<"$real_mroot")
SMEM=$MSTATE/session-orchestration/projects/$enc_mroot
mkdir -p "$SMEM/memory"
printf '# Project memory\n' > "$SMEM/memory.md"
printf '# Memory: misc\n' > "$SMEM/memory/misc.md"
printf '# Memory: deploys\n' > "$SMEM/memory/deploys.md"

# Clean append to default topic (misc.md) and explicit topic (deploys / deploys.md)
entry='- 2026-12-26 P-1: commit 02bf34f0b3a5818006ef6300d4addf8933417539 session 5cd9d4e1-c126-42c1-b814-84e52498fcec at /home/u/app'
out=$(printf '%s\n' "$entry" | XDG_STATE_HOME=$MSTATE "$MA" --root "$MROOT" 2>"$T/err"); rc=$?
[ "$rc" = 0 ] && [ "$out" = "$(cd "$SMEM" && pwd -P)/memory/misc.md" ] && [ ! -s "$T/err" ] &&
  grep -qxF -- "$entry" "$SMEM/memory/misc.md" || fail "memory-add default misc.md: rc=$rc out=$out err=$(cat "$T/err")"

out=$(printf '%s' "- 2026-12-26 P-2: deploys run at 02:00 UTC" | XDG_STATE_HOME=$MSTATE "$MA" --root "$MROOT" --topic deploys 2>"$T/err"); rc=$?
[ "$rc" = 0 ] && [ "$out" = "$(cd "$SMEM" && pwd -P)/memory/deploys.md" ] &&
  grep -qxF -- "- 2026-12-26 P-2: deploys run at 02:00 UTC" "$SMEM/memory/deploys.md" || fail "memory-add --topic deploys: rc=$rc out=$out"

# File without trailing newline still appends on its own new line.
printf '# Memory: noeol' > "$SMEM/memory/noeol.md"
printf '%s\n' "- 2026-12-26 P-3: second line" | XDG_STATE_HOME=$MSTATE "$MA" --root "$MROOT" --topic noeol.md >/dev/null 2>"$T/err" &&
  [ "$(wc -l < "$SMEM/memory/noeol.md" | tr -d ' ')" = 2 ] &&
  [ "$(tail -1 "$SMEM/memory/noeol.md")" = "- 2026-12-26 P-3: second line" ] || fail "memory-add missing trailing newline"

# Secret refused: exit 1, one line on stderr naming kind, secret not repeated, file untouched.
before=$(cat "$SMEM/memory/misc.md")
out=$(printf '%s\n' "- 2026-12-26 P-4: token $s_ghp" | XDG_STATE_HOME=$MSTATE "$MA" --root "$MROOT" --topic misc.md 2>"$T/err"); rc=$?
err=$(<"$T/err")
[ "$rc" = 1 ] && [ -z "$out" ] && [ "$(wc -l < "$T/err" | tr -d ' ')" = 1 ] &&
  [[ $err == *"GitHub token"* ]] && [[ $err != *"$s_ghp"* ]] && [ "$(cat "$SMEM/memory/misc.md")" = "$before" ] ||
  fail "memory-add secret refused: rc=$rc out=$out err=$err"

# Multi-line or empty stdin refused (exit 2), nothing written.
printf 'line 1\nline 2\n' | XDG_STATE_HOME=$MSTATE "$MA" --root "$MROOT" --topic misc.md >/dev/null 2>"$T/err"; [ $? = 2 ] || fail "memory-add multiline"
printf '   \n' | XDG_STATE_HOME=$MSTATE "$MA" --root "$MROOT" --topic misc.md >/dev/null 2>"$T/err"; [ $? = 2 ] || fail "memory-add empty"
[ "$(cat "$SMEM/memory/misc.md")" = "$before" ] || fail "memory-add modified on exit 2"

# Bad topic names and unknown topic refused (exit 2).
for badt in '../evil.md' '..' '/etc/passwd' 'a/b.md' '.hidden.md' 'memory.md' 'nonexistent.md'; do
  printf 'clean\n' | XDG_STATE_HOME=$MSTATE "$MA" --root "$MROOT" --topic "$badt" >/dev/null 2>"$T/err"; [ $? = 2 ] || fail "memory-add bad topic '$badt'"
done

# Symlink refusal: topic file, memory/ folder, index, and --dir with trailing slash.
ln -s "$MOTHER/escape.md" "$SMEM/memory/sym.md"; : > "$MOTHER/escape.md"
printf 'clean\n' | XDG_STATE_HOME=$MSTATE "$MA" --root "$MROOT" --topic sym.md >/dev/null 2>"$T/err"; [ $? = 2 ] && [ ! -s "$MOTHER/escape.md" ] || fail "memory-add symlink topic"

mkdir -p "$T/symdir-real/memory"; printf '# Project memory\n' > "$T/symdir-real/memory.md"; : > "$T/symdir-real/memory/misc.md"
ln -s "$T/symdir-real" "$T/symdir-link"
printf 'clean\n' | "$MA" --dir "$T/symdir-link/" >/dev/null 2>"$T/err"; [ $? = 2 ] && [ ! -s "$T/symdir-real/memory/misc.md" ] || fail "memory-add --dir trailing slash symlink"

mkdir -p "$T/symmem"; printf '# Project memory\n' > "$T/symmem/memory.md"; ln -s "$T/symdir-real/memory" "$T/symmem/memory"
printf 'clean\n' | "$MA" --dir "$T/symmem" --topic misc.md >/dev/null 2>"$T/err"; [ $? = 2 ] && [ ! -s "$T/symdir-real/memory/misc.md" ] || fail "memory-add symlink memory/ folder"

mkdir -p "$T/symidx/memory"; ln -s "$T/symdir-real/memory.md" "$T/symidx/memory.md"; : > "$T/symidx/memory/misc.md"
printf 'clean\n' | "$MA" --dir "$T/symidx" --topic misc.md >/dev/null 2>"$T/err"; [ $? = 2 ] && [ ! -s "$T/symidx/memory/misc.md" ] || fail "memory-add symlink index"

# CLAUDE.md Project memory: inside ROOT works; pointing outside ROOT/state is refused (exit 2).
mkdir -p "$MROOT/docs/claude/memory"
printf '# Project memory\n' > "$MROOT/docs/claude/memory.md"
printf '# Memory: misc\n' > "$MROOT/docs/claude/memory/misc.md"
printf -- '- Project memory: `docs/claude/memory.md`\n' > "$MROOT/CLAUDE.md"
out=$(printf '%s\n' "- 2026-12-26 P-5: via CLAUDE.md" | XDG_STATE_HOME=$MSTATE "$MA" --root "$MROOT" --topic misc.md 2>"$T/err"); rc=$?
[ "$rc" = 0 ] && [ "$out" = "$real_mroot/docs/claude/memory/misc.md" ] &&
  grep -qxF -- "- 2026-12-26 P-5: via CLAUDE.md" "$MROOT/docs/claude/memory/misc.md" || fail "memory-add CLAUDE.md path: rc=$rc out=$out"

printf '# Project memory\n' > "$MOTHER/memory.md"; mkdir -p "$MOTHER/memory"; : > "$MOTHER/memory/misc.md"
printf -- '- Project memory: `%s/memory.md`\n' "$MOTHER" > "$MROOT/CLAUDE.md"
printf 'clean\n' | XDG_STATE_HOME=$MSTATE "$MA" --root "$MROOT" --topic misc.md >/dev/null 2>"$T/err"; [ $? = 2 ] && [ ! -s "$MOTHER/memory/misc.md" ] ||
  fail "memory-add CLAUDE.md escape outside root"

# Flat memory.md (no memory/ folder) via --dir
mkdir -p "$T/flat" && printf '# Project memory\n' > "$T/flat/memory.md"
out=$(printf '%s\n' "- 2026-12-26 P-6: flat entry" | "$MA" --dir "$T/flat" 2>"$T/err"); rc=$?
[ "$rc" = 0 ] && grep -qxF -- "- 2026-12-26 P-6: flat entry" "$T/flat/memory.md" || fail "memory-add flat --dir: rc=$rc out=$out"

[ "$fails" = 0 ] && echo ok || { echo "$fails failed"; exit 1; }
