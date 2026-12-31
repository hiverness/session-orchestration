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

# --- Finding 2: Markdown-style passwords and natural-language separators ---
must_refuse "Markdown backticked password" '`password:` `'"$s_pw"'`' "secret assignment" "$s_pw"
must_refuse "Markdown bold password" "**Password:** $s_pw" "secret assignment" "$s_pw"
must_refuse "Markdown table password row" "| password | $s_pw |" "secret assignment" "$s_pw"
must_refuse "Markdown table bold/code row" '| **API Key** | `'"$s_pw"'` |' "secret assignment" "$s_pw"
must_refuse "Walrus := assignment" "password := $s_pw" "secret assignment" "$s_pw"
must_refuse "Arrow => assignment" "password => $s_pw" "secret assignment" "$s_pw"
must_refuse "Parenthetical qualifier" "password (staging): $s_pw" "secret assignment" "$s_pw"
must_refuse "Prose 'password is V'" "the staging password is $s_pw" "secret assignment" "$s_pw"

# --- Finding 3: camelCase, leading underscore, AccountKey, pwd/pw/pass ---
must_refuse "camelCase accessToken" "accessToken=$s_pw" "secret assignment" "$s_pw"
must_refuse "camelCase clientSecret" "clientSecret: $s_pw" "secret assignment" "$s_pw"
must_refuse "camelCase authToken" "authToken=$s_pw" "secret assignment" "$s_pw"
must_refuse "npm _authToken" "//registry.npmjs.org/:_authToken=$s_pw" "secret assignment" "$s_pw"
must_refuse "AccountKey" "AccountKey=$s_pw" "secret assignment" "$s_pw"
must_refuse "pwd=" "pwd=$s_pw" "secret assignment" "$s_pw"
must_refuse "pw:" "pw: $s_pw" "secret assignment" "$s_pw"
must_refuse "pass:" "pass: $s_pw" "secret assignment" "$s_pw"
must_refuse "PASS=" "PASS=$s_pw" "secret assignment" "$s_pw"

# --- Finding 4: Secrets that look like paths, shell vars, or env-var placeholders ---
must_refuse "slash-prefixed password" "password=/$s_pw" "secret assignment" "$s_pw"
s_dollar_pw="ecretPassw0rd"
must_refuse "dollar-prefixed alnum password" 'password=$'"$s_dollar_pw" "secret assignment" "$s_dollar_pw"
s_prod_key="PROD_KEY_9F8A7"
must_refuse "secret with random suffix" "password=$s_prod_key" "secret assignment" "$s_prod_key"
s_aws_sec="/AbCdEf0123456789+XyZ/abCdef0123456789AB"
must_refuse "slash-prefixed AWS secret key" "aws_secret_access_key=$s_aws_sec" "secret assignment" "$s_aws_sec"

# --- Finding 9: Additional provider tokens & CLI short flags ---
s_sg="SG"".FakeSendGrid123456.FakeSendGridSecret123456"
must_refuse "SendGrid key" "mail $s_sg" "SendGrid" "$s_sg"
s_slack_wh="https://hooks.slack.com/services/T""12345678/B87654321/FakeWebhookToken123456"
must_refuse "Slack webhook URL" "notify $s_slack_wh" "webhook URL" "$s_slack_wh"
s_disc_wh="https://discord.com/api/webhooks/123456789012345678/""FakeDiscordWebhookToken1234567890abcd"
must_refuse "Discord webhook URL" "notify $s_disc_wh" "webhook URL" "$s_disc_wh"
s_do="dop_v1_""0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
must_refuse "DigitalOcean token" "do $s_do" "DigitalOcean" "$s_do"
s_shp="shpat_""0123456789abcdef0123456789abcdef"
must_refuse "Shopify token" "shop $s_shp" "Shopify" "$s_shp"
s_tg="123456789:AA""FakeTelegramBotToken1234567890abcd"
must_refuse "Telegram bot token" "bot $s_tg" "Telegram" "$s_tg"
s_goc="GOCSPX-""FakeGoogleClientSecret12345"
must_refuse "Google OAuth secret" "client $s_goc" "Google" "$s_goc"
s_dckr="dckr_pat_""FakeDockerPatToken123456"
must_refuse "Docker PAT" "docker $s_dckr" "Docker" "$s_dckr"
s_glrt="glrt-""FakeGitLabRunnerTok1234"
must_refuse "GitLab runner token" "runner $s_glrt" "GitLab" "$s_glrt"
s_hvs="hvs.""FakeVaultServiceToken123456"
must_refuse "Vault token" "vault $s_hvs" "Vault" "$s_hvs"
s_lin="lin_api_""FakeLinearApiKey1234567890"
must_refuse "Linear API key" "linear $s_lin" "Linear" "$s_lin"
s_att="ATATT3x""FakeAtlassianToken1234567890abcd"
must_refuse "Atlassian token" "jira $s_att" "Atlassian" "$s_att"
s_groq="gsk_""FakeGroqApiKey1234567890abcd"
must_refuse "Groq API key" "groq $s_groq" "Groq" "$s_groq"
s_xai="xai-""FakeXaiApiKey1234567890abcd"
must_refuse "xAI API key" "xai $s_xai" "xAI" "$s_xai"
s_age="AGE-SECRET-KEY-1""QPZRY9X8GF2TVDW0S3JN54KHCE6MUA7L"
must_refuse "age secret key" "age $s_age" "age secret key" "$s_age"
must_refuse "curl -u user:pass" "curl -u admin:$s_pw https://api.example.test" "CLI credential flag" "$s_pw"
must_refuse "sshpass -p" "sshpass -p $s_pw ssh host" "CLI credential flag" "$s_pw"
must_refuse "mysql -pPASS" "mysql -u root -p$s_pw mydb" "CLI credential flag" "$s_pw"
must_refuse "docker login -p" "docker login -u bot -p $s_pw registry.example.test" "CLI credential flag" "$s_pw"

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

# --- Finding 2/3/12: Ordinary prose, code, tables and flags that must pass ---
must_pass "basic kebab prose" "- 2026-12-26 PROJ-1: run the basic session-orchestration checks before pushing"
must_pass "password is prose" "- 2026-12-26 PROJ-1: the staging password is stored in keychain and not required locally"
must_pass "table header prose" "| Key | Value |"
must_pass "table status prose" "| password | required |"
must_pass "bypass non-secret word" "bypass=true compass=north cacheKey=abc123def456"
must_pass "pass status prose" "pass: ok; pass: all green"
must_pass "pass result prose" "pass: 2026-01-01; pass: shellcheck-clean"
must_pass "pwd path" "pwd: /home/u/app"
must_pass "password auto-generated" "- 2026-12-26 PROJ-1: password: auto-generated on first boot"
must_pass "CLI --password stdin" "- 2026-12-26 PROJ-1: use --password stdin or docker login --password-stdin"
must_pass "pypi action name" "- 2026-12-26 PROJ-1: workflow uses pypi-publish-action-v1"
must_pass "function call assignment" "- 2026-12-26 PROJ-1: const token = getToken()"
must_pass "command substitution ref" '- 2026-12-26 PROJ-1: password=$(pass show staging)'
must_pass "numeric timestamp query" "- 2026-12-26 PROJ-1: link https://example.test/page?t=1700000000000"

# --- Finding 1: Overlong lines refused fast; linear scan on adversarial inputs ---
t0=$(python3 -c 'import time; print(int(time.time()))')
out=$(python3 -c 'print("sk-" * 20000)' | "$SC" 2>"$T/err"); rc=$?
[ "$rc" = 1 ] && [[ $out == *"overlong line"* ]] && [ ! -s "$T/err" ] || fail "overlong sk- line: rc=$rc out=$out"
out=$(python3 -c 'print("cookie: " + "a." * 20000)' | "$SC" 2>"$T/err"); rc=$?
[ "$rc" = 1 ] && [[ $out == *"overlong line"* ]] && [ ! -s "$T/err" ] || fail "overlong cookie line: rc=$rc out=$out"
# Adversarial inputs under the line-length cap must also complete quickly (linear regexes).
python3 -c 'print("sk-" * 4000)' | "$SC" >/dev/null 2>"$T/err"; [ $? = 0 ] || fail "12KB sk- line"
python3 -c 'print("cookie: " + "a." * 5000)' | "$SC" >/dev/null 2>"$T/err"; [ $? = 0 ] || fail "10KB cookie line"
python3 -c 'print(("0123456789abcdef" * 3 + " ") * 250)' | "$SC" >/dev/null 2>"$T/err"; [ $? = 1 ] || fail "12KB hex48 line"
t1=$(python3 -c 'import time; print(int(time.time()))')
[ $((t1 - t0)) -lt 5 ] || fail "adversarial scan too slow: $((t1 - t0))s"

# --- Names and phrasings around a password; stars after a name must not backtrack ---
s_v="Zx81k""Qp02LmN"
while IFS= read -r l; do must_refuse "name form '$l'" "${l%V}$s_v" "secret assignment" "$s_v"; done <<'L'
staging API key: V
the API key is V
access key: V
private key = V
SECRET_KEY_BASE=V
API_KEY_2=V
DB_PASSWORD_PROD=V
password1=V
CLOUDFLARE_R2_PRODUCTION_SECRET_ACCESS_KEY=V
NEXT_PUBLIC_SUPABASE_SERVICE_ROLE_PRODUCTION_SECRET=V
the password is: V
password for staging: V
the password for staging is V
L
while IFS= read -r l; do must_pass "note '$l'" "$l"; done <<'L'
a basic docs/claude/memory.md layout
add a basic claude-opus-5-6 run
a basic session-status.test.sh run
headers use Bearer process.env.API_TOKEN
token: docs/auth.md
token: `docs/auth.md`
credentials: Keychain
token: boolean
token: 2026-01-01
access token: 3600s
pass2: 2026-01-01
the token for staging: rotate it weekly
L
# With a timeout: the old pattern never ended on the stars.
python3 - "$SC" <<'E' || fail "slow name patterns"
import subprocess, sys
text = "\n".join(["password" + "*" * 4000, "password " * 1500, "api_" * 3000, "password" + " " * 9000])
try:
    sys.exit(subprocess.run([sys.executable, sys.argv[1]], input=text, text=True, timeout=60).returncode)
except subprocess.TimeoutExpired:
    sys.exit(3)
E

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
# Finding 7: unknown option must not echo secret back on stderr; closed stdin must exit 2 (never 1).
"$SC" "--password=$s_pw" </dev/null >/dev/null 2>"$T/err"; rc=$?; err=$(<"$T/err")
[ "$rc" = 2 ] && [ -n "$err" ] && [[ $err != *"$s_pw"* ]] || fail "secret-check unknown opt leaked secret: rc=$rc err=$err"
# Through python3, not the shebang: Ubuntu 26.04's env (Rust) reopens a closed stdin as /dev/null, a valid empty input.
python3 "$SC" <&- >"$T/out" 2>"$T/err"; rc=$?
[ "$rc" = 2 ] || fail "secret-check closed stdin exit 2: rc=$rc out=$(<"$T/out") err=$(<"$T/err")"
"$SC" <&- >/dev/null 2>&1; [ $? != 1 ] || fail "secret-check closed stdin must never read as a secret"
# A reader that went away still gets exit 1 for a secret, never 0 or 120; a secret passed as FILE is not echoed.
for n in 1 20000; do
  python3 -c "print('password=$s_pw\n' * $n)" 2>/dev/null | "$SC" 2>"$T/err" | true; rc=${PIPESTATUS[1]}
  [ "$rc" = 1 ] || fail "secret-check reader gone ($n findings): rc=$rc err=$(cat "$T/err")"
done
err=$("$SC" "password=$s_pw" 2>&1 >/dev/null); rc=$?
[ "$rc" = 2 ] && [[ $err != *"$s_pw"* ]] || fail "secret-check leaked a secret given as FILE: rc=$rc err=$err"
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

# Finding 7: memory-add never exits 1 on crash (closed stdin, deleted cwd, missing git) and never echoes secret in unknown arg.
"$MA" --dir "$T/flat" <&- >/dev/null 2>"$T/err"; [ $? = 2 ] || fail "memory-add closed stdin exit 2"
err=$("$MA" --dir "$T/flat" "- password=$s_pw" </dev/null 2>&1 >/dev/null); rc=$?
[ "$rc" = 2 ] && [[ $err != *"$s_pw"* ]] || fail "memory-add unknown arg leaked secret: rc=$rc err=$err"
mkdir -p "$T/gone"
(cd "$T/gone" && rmdir "$T/gone" && printf 'clean\n' | XDG_STATE_HOME=$MSTATE "$MA" >/dev/null 2>"$T/err"); [ $? = 2 ] || fail "memory-add deleted cwd exit 2"
py_bin=$(command -v python3)
(cd "$MROOT" && rm -f "$MROOT/CLAUDE.md" && printf '%s\n' "- 2026-12-26 P-7: no git on PATH" | env PATH="/nonexistent" XDG_STATE_HOME=$MSTATE "$py_bin" "$MA" >/dev/null 2>"$T/err"); rc=$?
[ "$rc" = 0 ] || fail "memory-add missing git on PATH: rc=$rc err=$(cat "$T/err")"

# Finding 8: CLAUDE.md prose mentioning "Project memory" on one line and backticks on a later line must not cross lines.
printf 'Project memory is kept per topic.\nRun tests with: `npm test`\n' > "$MROOT/CLAUDE.md"
out=$(printf '%s\n' "- 2026-12-26 P-8: multiline CLAUDE.md prose" | XDG_STATE_HOME=$MSTATE "$MA" --root "$MROOT" --topic misc.md 2>"$T/err"); rc=$?
[ "$rc" = 0 ] && [ "$out" = "$(cd "$SMEM" && pwd -P)/memory/misc.md" ] || fail "memory-add multiline CLAUDE.md prose: rc=$rc out=$out err=$(cat "$T/err")"

# The files sessions read their rules from: a linked CLAUDE.md is followed, an AGENTS.md counts only when imported.
mkdir -p "$T/shared"; printf -- '- Project memory: `docs/claude/memory.md`\n' > "$T/shared/rules.md"
rm -f "$MROOT/CLAUDE.md"; ln -s "$T/shared/rules.md" "$MROOT/CLAUDE.md"
out=$(printf '%s\n' "- 2026-12-26 P-10: linked" | XDG_STATE_HOME=$MSTATE "$MA" --root "$MROOT" 2>&1)
[ "$out" = "$real_mroot/docs/claude/memory/misc.md" ] || fail "memory-add linked CLAUDE.md: $out"
rm -f "$MROOT/CLAUDE.md"; cp "$T/shared/rules.md" "$MROOT/AGENTS.md"; printf 'See `@AGENTS.md`\n' > "$MROOT/CLAUDE.md"
out=$(printf '%s\n' "- 2026-12-26 P-11: not imported" | XDG_STATE_HOME=$MSTATE "$MA" --root "$MROOT" 2>&1)
[ "$out" = "$(cd "$SMEM" && pwd -P)/memory/misc.md" ] || fail "memory-add AGENTS.md not imported: $out"
printf '@AGENTS.md\n' > "$MROOT/CLAUDE.md"
out=$(printf '%s\n' "- 2026-12-26 P-12: imported" | XDG_STATE_HOME=$MSTATE "$MA" --root "$MROOT" 2>&1)
[ "$out" = "$real_mroot/docs/claude/memory/misc.md" ] || fail "memory-add imported AGENTS.md: $out"
rm -f "$MROOT/AGENTS.md" "$MROOT/CLAUDE.md"

# Finding 19: closed stdout pipe exits 0 after writing (not 120).
(printf '%s\n' "- 2026-12-26 P-9: closed stdout" | "$MA" --dir "$T/flat" 2>"$T/err" | true; exit "${PIPESTATUS[1]}")
rc=$?
[ "$rc" = 0 ] && grep -qxF -- "- 2026-12-26 P-9: closed stdout" "$T/flat/memory.md" || fail "memory-add broken pipe exit 0: rc=$rc err=$(cat "$T/err")"

[ "$fails" = 0 ] && echo ok || { echo "$fails failed"; exit 1; }
