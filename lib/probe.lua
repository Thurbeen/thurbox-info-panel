--- The POSIX sh program that reads each provider's quota on one machine. It
--- prints `@@at <epoch>`, then one `@@<provider> <status>` frame per provider
--- with a credential, followed by the provider's response body. The status is
--- the HTTP code, `missing <tool>`, or `keyonly` for a key whose provider has
--- no quota API. Tokens reach curl only on its standard input (`-K -`), never
--- in an argument. Holds no single quote, so it can travel single-quoted to
--- another machine.
return [==[
has() { command -v "$1" >/dev/null 2>&1; }
within() { tr -d "\n\r" | sed -n "s/.*\"$1/\"$1/p"; }
field() {
  tr -d "\n\r" | tr ",{}" "\n\n\n" \
    | sed -n "s/^[[:space:]]*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -n 1
}
frame() { printf "@@%s %s\n:%s\n" "$1" "$2" "$3"; }
entry() {
  tr -d "\n\r" | sed -n "s/\"$1\"[[:space:]]*:[[:space:]]*{/@@entry@@/; s/.*@@entry@@//p" \
    | sed -e :a -e "s/{[^{}]*}//" -e ta -e "s/}.*//"
}
literal() {
  case $1 in
    !* | *\$* | *[![:print:]]*) ;;
    *[![:space:]]*) printf "%s" "$1" ;;
  esac
}
first_key() {
  for name in "$@"; do
    key=$(literal "$(printf "%s" "$entry" | field "$name")")
    if [ -n "$key" ]; then
      printf "%s" "$key"
      return 0
    fi
  done
}
entry_key() {
  [ -r "$2" ] || return 0
  entry=$(entry "$1" < "$2")
  shift 2
  if [ $# -eq 0 ]; then set -- key apiKey api_key access token; fi
  first_key "$@"
}
case ${PI_CODING_AGENT_DIR:-} in
  "") pi_file=$HOME/.pi/agent/auth.json ;;
  "~") pi_file=$HOME/auth.json ;;
  "~/"*) pi_file=$HOME/${PI_CODING_AGENT_DIR#"~/"}/auth.json ;;
  *) pi_file=$PI_CODING_AGENT_DIR/auth.json ;;
esac
env_or_pi() {
  key=$(literal "$1")
  name=$2
  shift 2
  [ -n "$key" ] || key=$(entry_key "$name" "$pi_file" "$@")
  printf "%s" "$key"
}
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

bearer_config() {
  header "Authorization: Bearer $1"
  header "Accept: application/json"
}

opencode_file=${XDG_DATA_HOME:-$HOME/.local/share}/opencode/auth.json
opencode_token=$(entry_key opencode-go "$opencode_file")
[ -n "$opencode_token" ] || opencode_token=$(entry_key opencode "$opencode_file")
opencode_config() { bearer_config "$opencode_token"; }
opencode() {
  [ -n "$opencode_token" ] || return 0
  send opencode opencode_config 8 https://opencode.ai/zen/go/v1/usage
}

minimax_base=https://api.minimax.io
case ${MINIMAX_BASE_URL:-} in https://api.minimaxi.com | https://api.minimaxi.com/*) minimax_base=https://api.minimaxi.com ;; esac
minimax_token=$(env_or_pi "${MINIMAX_API_KEY:-}" minimax key apiKey api_key access accessToken)
mmx_file=${MMX_CONFIG_DIR:-$HOME/.mmx}/config.json
if [ -z "$minimax_token" ] && [ -r "$mmx_file" ]; then
  minimax_token=$(literal "$(entry oauth < "$mmx_file" | field access_token)")
  [ -n "$minimax_token" ] || minimax_token=$(literal "$(field api_key < "$mmx_file")")
  mmx_base=$(field base_url < "$mmx_file")
  [ -n "$mmx_base" ] || mmx_base=$(entry oauth < "$mmx_file" | field resource_url)
  case $mmx_base:$(field region < "$mmx_file" | tr A-Z a-z) in
    https://api.minimaxi.com* | :cn) minimax_base=https://api.minimaxi.com ;;
    https://api.minimax.io*) minimax_base=https://api.minimax.io ;;
  esac
fi
minimax_config() { bearer_config "$minimax_token"; }
minimax() {
  [ -n "$minimax_token" ] || return 0
  case $minimax_token in
    sk-api-*) send minimax minimax_config 8 "$minimax_base/account/query_balance" ;;
    *) send minimax minimax_config 8 "$minimax_base/v1/token_plan/remains" ;;
  esac
}

pi_typed_key() {
  [ -r "$pi_file" ] || return 0
  entry=$(entry "$1" < "$pi_file")
  case " $2 :$(printf "%s" "$entry" | field type)" in
    *" api_key "*:api_key) first_key key ;;
    *" oauth "*:oauth) first_key access ;;
  esac
}
mimo_token=$(literal "${MIMO_API_KEY:-}")
for mimo_entry in xiaomi xiaomi-token-plan-sgp xiaomi-token-plan-cn xiaomi-token-plan-ams; do
  [ -n "$mimo_token" ] || mimo_token=$(pi_typed_key "$mimo_entry" api_key)
done
mimo() {
  [ -n "$mimo_token" ] || return 0
  frame mimo keyonly ""
}

deepseek_token=$(env_or_pi "${DEEPSEEK_API_KEY:-}" deepseek)
deepseek_config() { bearer_config "$deepseek_token"; }
deepseek() {
  [ -n "$deepseek_token" ] || return 0
  send deepseek deepseek_config 8 https://api.deepseek.com/user/balance
}

openrouter_token=$(env_or_pi "${OPENROUTER_API_KEY:-}" openrouter)
openrouter_config() { bearer_config "$openrouter_token"; }
openrouter() {
  [ -n "$openrouter_token" ] || return 0
  send openrouter openrouter_config 8 https://openrouter.ai/api/v1/key
}

elevenlabs_token=$(literal "${ELEVENLABS_API_KEY:-}")
elevenlabs_config() {
  header "xi-api-key: $elevenlabs_token"
  header "Accept: application/json"
}
elevenlabs() {
  [ -n "$elevenlabs_token" ] || return 0
  send elevenlabs elevenlabs_config 8 https://api.elevenlabs.io/v1/user/subscription
}

commandcode_token=$(pi_typed_key commandcode "api_key oauth")
[ -n "$commandcode_token" ] || commandcode_token=$(literal "${COMMAND_CODE_API_KEY:-}")
[ -n "$commandcode_token" ] || commandcode_token=$(literal "${COMMANDCODE_API_KEY:-}")
if [ -z "$commandcode_token" ] && [ -r "$HOME/.commandcode/auth.json" ]; then
  commandcode_token=$(literal "$(field apiKey < "$HOME/.commandcode/auth.json")")
fi
omp_file=$HOME/.omp/agent/auth.json
[ -n "$commandcode_token" ] || commandcode_token=$(entry_key commandcode "$omp_file" key access apiKey)
[ -n "$commandcode_token" ] || commandcode_token=$(entry_key command-code "$omp_file" key access apiKey)
commandcode_config() { bearer_config "$commandcode_token"; }
commandcode() {
  [ -n "$commandcode_token" ] || return 0
  if ! has curl; then
    frame commandcode "missing curl" ""
    return 0
  fi
  fetch commandcode_config 5 "https://api.commandcode.ai/alpha/whoami?limits=1"
  if [ "$code" != 200 ]; then
    frame commandcode "$code" "$body"
    return 0
  fi
  org=$(printf "%s" "$body" | entry org | field id)
  [ -n "$org" ] || org=$(printf "%s" "$body" | entry organization | field id)
  org=$(printf "%s" "$org" | tr -cd "A-Za-z0-9_-")
  if [ -n "$org" ]; then
    fetch commandcode_config 5 "https://api.commandcode.ai/alpha/billing/credits?orgId=$org"
  else
    fetch commandcode_config 5 https://api.commandcode.ai/alpha/billing/credits
  fi
  frame commandcode "$code" "$body"
}

umask 077
readers="claude codex copilot opencode minimax mimo deepseek openrouter elevenlabs commandcode antigravity"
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
