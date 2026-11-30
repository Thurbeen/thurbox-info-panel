--- The POSIX sh program that reads each provider's quota on one machine. It
--- prints `@@at <epoch>`, then one `@@<provider> <status>` frame per provider
--- with a credential, followed by the provider's response body. The status is
--- the HTTP code, or `missing <tool>`. Tokens reach curl only on its standard
--- input (`-K -`), never in an argument. Holds no single quote, so it can travel
--- single-quoted to another machine.
return [==[
has() { command -v "$1" >/dev/null 2>&1; }
within() { tr -d "\n\r" | sed -n "s/.*\"$1/\"$1/p"; }
field() {
  tr -d "\n\r" | tr ",{}" "\n\n\n" \
    | sed -n "s/^[[:space:]]*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -n 1
}
frame() { printf "@@%s %s\n:%s\n" "$1" "$2" "$3"; }
header() {
  case $1 in *[![:print:]]*) return 0 ;; esac
  printf "header = \"%s\"\n" "$(printf "%s" "$1" | sed "s/[\\\\\"]/\\\\&/g")"
}
fetch() {
  config=$1
  limit=$2
  shift 2
  out=$("$config" | curl -sS --connect-timeout 4 -m "$limit" -K - -w "\n%{http_code}" "$@" 2>/dev/null)
  code=$(printf "%s" "$out" | tail -n 1)
  body=$(printf "%s" "$out" | sed "\$d" | tr -d "\n\r")
}
send() {
  name=$1
  shift
  if has curl; then
    fetch "$@"
    frame "$name" "$code" "$body"
  else
    frame "$name" "missing curl" ""
  fi
}

printf "@@at %s\n" "$(date +%s)"

claude_token=${CLAUDE_CODE_OAUTH_TOKEN:-}
claude_file=${CLAUDE_CONFIG_DIR:-$HOME/.claude}/.credentials.json
if [ -z "$claude_token" ] && [ -r "$claude_file" ]; then
  claude_token=$(within claudeAiOauth < "$claude_file" | field accessToken)
fi
claude_config() {
  header "Authorization: Bearer $claude_token"
  header "anthropic-beta: oauth-2025-04-20"
  header "User-Agent: claude-code/2.1.332"
  header "Accept: application/json"
}
claude() {
  if [ -z "$claude_token" ] && has security; then
    claude_token=$(security find-generic-password -s "Claude Code-credentials" -w 2>/dev/null | within claudeAiOauth | field accessToken)
  fi
  if [ -n "$claude_token" ]; then
    send claude claude_config 8 https://api.anthropic.com/api/oauth/usage
  fi
}

codex_file=${CODEX_HOME:-$HOME/.codex}/auth.json
codex_token=
codex_account=
if [ -r "$codex_file" ]; then
  codex_token=$(field access_token < "$codex_file")
  codex_account=$(field account_id < "$codex_file")
fi
codex_config() {
  header "Authorization: Bearer $codex_token"
  header "Accept: application/json"
  if [ -n "$codex_account" ]; then header "ChatGPT-Account-Id: $codex_account"; fi
}
codex() {
  [ -n "$codex_token" ] || return 0
  if ! has curl; then
    frame codex "missing curl" ""
    return 0
  fi
  fetch codex_config 5 https://chatgpt.com/backend-api/wham/usage
  if [ "$code" != 200 ]; then
    rejected=$code
    fetch codex_config 5 https://chatgpt.com/backend-api/codex/usage
    case $rejected:$code in 401:2* | 403:2*) ;; 401:* | 403:*) code=$rejected ;; esac
  fi
  frame codex "$code" "$body"
}

copilot_file=${XDG_CONFIG_HOME:-$HOME/.config}/github-copilot/apps.json
gh_file=${GH_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/gh}/hosts.yml
copilot_token=
[ -r "$copilot_file" ] && copilot_token=$(within github.com: < "$copilot_file" | field oauth_token)
if [ -z "$copilot_token" ] && [ -r "$gh_file" ]; then
  copilot_token=$(awk "/^[^ ]/ { host = (\$1 == \"github.com:\") } host && \$1 == \"oauth_token:\" { t = \$2; gsub(/[\"\\047]/, \"\", t); print t; exit }" "$gh_file")
fi
copilot_config() {
  header "Authorization: Bearer $copilot_token"
  header "Accept: application/json"
  header "User-Agent: GitHubCopilotCLI/1.0"
}
copilot() {
  if [ -n "$copilot_token" ]; then
    send copilot copilot_config 8 https://api.github.com/copilot_internal/user
  fi
}

agy_ports() {
  if has lsof; then
    lsof -nP -a -p "$1" -iTCP -sTCP:LISTEN 2>/dev/null | sed -n "s/.*:\([0-9][0-9]*\) (LISTEN).*/\1/p"
  elif has ss; then
    ss -ltnpH 2>/dev/null | grep "pid=$1," | awk "{ n = split(\$4, a, \":\"); print a[n] }"
  fi
}
agy_config() {
  header "Content-Type: application/json"
  header "Connect-Protocol-Version: 1"
  if [ -n "$csrf" ]; then header "X-Codeium-Csrf-Token: $csrf"; fi
}
agy_probe() {
  agy_code=
  agy_until=$(($(date +%s) + 8))
  while read -r pid cmd; do
    case $cmd in
      *[Aa]ntigravity*language_server* | *[Aa]ntigravity*language-server*) ;;
      *) continue ;;
    esac
    csrf=$(printf "%s\n" "$cmd" | sed -n "s/.*--csrf_token[= ]\([^ ]*\).*/\1/p")
    for port in $(agy_ports "$pid"); do
      for scheme in https http; do
        [ "$(date +%s)" -lt "$agy_until" ] || break 3
        fetch agy_config 2 -k -X POST --data "{\"request\":{},\"forceRefresh\":false}" \
          "$scheme://127.0.0.1:$port/exa.language_server_pb.LanguageServerService/RetrieveUserQuotaSummary"
        if [ "$code" = 200 ]; then
          frame antigravity 200 "$body"
          return 0
        fi
        if [ "$code" != 000 ]; then
          agy_code=$code
          agy_body=$body
        fi
      done
    done
  done
  if [ -n "$agy_code" ]; then frame antigravity "$agy_code" "$agy_body"; fi
}
antigravity() {
  if has ps && has curl; then
    ps -u "$(id -u)" -o pid=,args= 2>/dev/null | agy_probe
  fi
}

umask 077
readers="claude codex copilot antigravity"
answers=$(mktemp -d 2>/dev/null) || {
  answers=${TMPDIR:-/tmp}/quota-probe.$$
  mkdir -m 700 "$answers" 2>/dev/null || answers=
}
if [ -z "$answers" ]; then
  echo "no writable temporary directory" >&2
  exit 1
fi
trap "rm -rf \"$answers\"" EXIT
trap "exit 1" HUP INT TERM
for reader in $readers; do
  "$reader" > "$answers/$reader" &
done
wait
for reader in $readers; do
  cat "$answers/$reader"
done
exit 0
]==]
