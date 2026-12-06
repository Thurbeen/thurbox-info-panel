--- The POSIX sh program that reads each provider's quota on one machine. It
--- prints `@@at <epoch>`, then one `@@<provider> <status>` frame per provider
--- with a credential, followed by the provider's response body. The status is
--- the HTTP code, `missing <tool>`, `keyonly` for a key whose provider has
--- no quota API, or `nologin` for an extra account home with no credential.
--- `info_accounts`, when the caller sets it, lists extra homes as
--- `<provider>|<name>|<home>` words; each answers as `@@<provider>@<name>`. Tokens reach curl only on its standard input (`-K -`), never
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
config_line() {
  case $2 in *[![:print:]]*) return 0 ;; esac
  printf "%s = \"%s\"\n" "$1" "$(printf "%s" "$2" | sed "s/[\\\\\"]/\\\\&/g")"
}
header() { config_line header "$1"; }
fetch() {
  config=$1
  limit=$2
  shift 2
  out=$("$config" | curl -sS --connect-timeout 4 -m "$limit" -K - -w "\n%{http_code}" "$@" 2>/dev/null)
  code=$(printf "%s" "$out" | tail -n 1)
  body=$(printf "%s" "$out" | sed "\$d" | tr -d "\n\r")
}
no_curl() {
  has curl && return 1
  frame "$1" "missing curl" ""
}
auth_refused() {
  case $code in 401 | 403) return 0 ;; esac
  return 1
}
retry_with() { auth_refused && [ -n "$2" ] && [ "$2" != "$1" ]; }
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
    frame "${1:-codex}" "missing curl" ""
    return 0
  fi
  fetch codex_config 5 https://chatgpt.com/backend-api/wham/usage
  if [ "$code" != 200 ]; then
    rejected=$code
    fetch codex_config 5 https://chatgpt.com/backend-api/codex/usage
    case $rejected:$code in 401:2* | 403:2*) ;; 401:* | 403:*) code=$rejected ;; esac
  fi
  frame "${1:-codex}" "$code" "$body"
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

bounded() {
  if has timeout; then
    timeout 8 "$@"
    return
  fi
  "$@" &
  job=$!
  (
    sleep 8
    kill "$job"
  ) > /dev/null 2>&1 &
  watch=$!
  wait "$job"
  finished=$?
  kill "$watch" 2>/dev/null
  return "$finished"
}
cli_failed() {
  case $2 in
    124 | 143) frame "$1" timeout "" ;;
    *) frame "$1" "exit $2" "" ;;
  esac
}
quote=$(printf "\047")
cursor_db=${CURSOR_STATE_DB:-${XDG_CONFIG_HOME:-$HOME/.config}/Cursor/User/globalStorage/state.vscdb}
darwin=
has uname && [ "$(uname)" = Darwin ] && darwin=1
if [ -n "$darwin" ] && [ -z "${CURSOR_STATE_DB:-}" ]; then
  cursor_db="$HOME/Library/Application Support/Cursor/User/globalStorage/state.vscdb"
fi
cursor_value() {
  sql="select value from ItemTable where key = $quote$1$quote limit 1;"
  bounded sqlite3 -readonly "$cursor_db" "$sql" < /dev/null 2>/dev/null | tr -d "\n\r"
}
cursor_editor_token() {
  raw=$(cursor_value cursorAuth/accessToken)
  case $raw in \"*\") raw=${raw#\"} raw=${raw%\"} ;; esac
  literal "$raw"
}
cursor_cli_file=${CURSOR_CLI_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/cursor/auth.json}
cursor_cli_token=
if [ -z "$darwin" ] && [ -r "$cursor_cli_file" ]; then
  cursor_cli_token=$(literal "$(field accessToken < "$cursor_cli_file")")
fi
cursor_api=https://api2.cursor.sh/aiserver.v1.DashboardService
cursor_config() {
  bearer_config "$cursor_auth"
  header "Content-Type: application/json"
  header "Connect-Protocol-Version: 1"
}
cursor_call() { fetch cursor_config 5 -X POST --data "{}" "$cursor_api/$1"; }
cursor() {
  cursor_token=
  if [ -r "$cursor_db" ]; then
    if has sqlite3; then
      cursor_token=$(cursor_editor_token)
    elif [ -z "$cursor_cli_token" ]; then
      frame cursor "missing sqlite3" ""
      return 0
    fi
  fi
  cursor_auth=${cursor_token:-$cursor_cli_token}
  [ -n "$cursor_auth" ] || return 0
  no_curl cursor && return 0
  cursor_call GetCurrentPeriodUsage
  if retry_with "$cursor_auth" "$cursor_cli_token"; then
    cursor_auth=$cursor_cli_token
    cursor_call GetCurrentPeriodUsage
  fi
  if [ "$code" != 200 ]; then
    frame cursor "$code" "$body"
    return 0
  fi
  usage=$body
  cursor_call GetSandUsageStatus
  sand=null
  if [ "$code" = 200 ]; then
    case $body in \{*\}) sand=$body ;; esac
  fi
  frame cursor 200 "{\"usage\":$usage,\"sand\":$sand}"
}

toml() {
  awk -v want_section="$2" -v want="$3" "
    /^[[:space:]]*\\[/ { t = \$0; sub(/#.*/, \"\", t); gsub(/[[:space:]]/, \"\", t); section = t; next }
    section == want_section && /=/ {
      k = \$0; sub(/=.*/, \"\", k); gsub(/[[:space:]]/, \"\", k)
      if (k != want) next
      v = \$0; sub(/^[^=]*=[[:space:]]*/, \"\", v)
      if (v ~ /^\"/) { sub(/^\"/, \"\", v); sub(/\".*/, \"\", v) }
      else if (v ~ /^\\047/) { sub(/^\\047/, \"\", v); sub(/\\047.*/, \"\", v) }
      else next
      print v; exit
    }" "$1"
}
trimmed_url() { printf "%s" "$1" | sed "s/^[[:space:]]*//; s/[[:space:]]*\$//; s:/*\$::"; }

kimi_token=$(pi_typed_key kimi-coding "api_key oauth")
kimi_home=${KIMI_CODE_HOME:-$HOME/.kimi-code}
kimi_provider="[providers.\"managed:kimi-code\"]"
kimi_oauth="[providers.\"managed:kimi-code\".oauth]"
kimi_setting() {
  [ -r "$kimi_home/config.toml" ] || return 0
  section=$1
  shift
  for name in "$@"; do
    case $name in
      oauth.*) value=$(toml "$kimi_home/config.toml" "$kimi_provider" "$name") ;;
      *) value=$(toml "$kimi_home/config.toml" "$section" "$name") ;;
    esac
    if [ -n "$value" ]; then
      printf "%s" "$value"
      return 0
    fi
  done
}
kimi_base=$(trimmed_url "$(kimi_setting "$kimi_provider" base_url baseUrl)")
kimi_host=$(trimmed_url "$(kimi_setting "$kimi_oauth" oauth_host oauthHost oauth.oauth_host oauth.oauthHost)")
kimi_key=$(kimi_setting "$kimi_oauth" key oauth.key)
kimi_storage=$(kimi_setting "$kimi_oauth" storage oauth.storage)
case ${kimi_key:-oauth/kimi-code} in
  kimi-code | oauth/kimi-code) kimi_slot=kimi-code ;;
  oauth/*) kimi_slot=${kimi_key#oauth/} ;;
  *) kimi_slot=$kimi_key ;;
esac
case $kimi_slot in .* | */* | *[!A-Za-z0-9._-]*) kimi_slot= ;; esac
case $kimi_base:$kimi_host in
  : | https://api.kimi.com/coding/v1: | :https://auth.kimi.com) kimi_region=com ;;
  https://api.kimi.com/coding/v1:https://auth.kimi.com) kimi_region=com ;;
  https://api.kimi.ai/coding/v1: | :https://auth.kimi.ai | https://api.kimi.ai/coding/v1:https://auth.kimi.ai) kimi_region=ai ;;
  *) kimi_region= ;;
esac
case ${kimi_storage:-file}:$kimi_slot:$kimi_region in
  file:kimi-code:com) kimi_url=https://api.kimi.com/coding/v1/usages ;;
  file:kimi-code:* | file::* | file:*:com | file:*:) kimi_url= ;;
  file:*:ai) kimi_url=https://api.kimi.ai/coding/v1/usages ;;
  *) kimi_url= ;;
esac
kimi_more=
if [ -n "$kimi_url" ] && [ -r "$kimi_home/credentials/$kimi_slot.json" ]; then
  kimi_more=$(literal "$(field access_token < "$kimi_home/credentials/$kimi_slot.json")")
fi
kimi_config() { bearer_config "$kimi_auth"; }
kimi() {
  [ -n "$kimi_token$kimi_more" ] || return 0
  no_curl kimi && return 0
  kimi_auth=$kimi_token
  if [ -n "$kimi_auth" ]; then
    fetch kimi_config 5 https://api.kimi.com/coding/v1/usages
    retry_with "$kimi_auth" "$kimi_more" || {
      frame kimi "$code" "$body"
      return 0
    }
  fi
  kimi_auth=$kimi_more
  fetch kimi_config 5 "$kimi_url"
  frame kimi "$code" "$body"
}

devin_literal() {
  case $1 in
    devin-session-token\$*)
      case ${1#devin-session-token\$} in
        "" | *[!A-Za-z0-9_.=-]*) ;;
        *) printf "%s" "$1" ;;
      esac
      ;;
    *\"* | *\\*) ;;
    *) literal "$1" ;;
  esac
}
devin_server() {
  case ${1:-https://server.codeium.com} in
    https://server.codeium.com | https://server.codeium.com/) return 0 ;;
    https://server.codeium.com:443 | https://server.codeium.com:443/) return 0 ;;
  esac
  return 1
}
devin_token=
devin_server "${WINDSURF_API_SERVER_URL:-}" && devin_token=$(devin_literal "${WINDSURF_API_KEY:-}")
devin_file=${XDG_DATA_HOME:-$HOME/.local/share}/devin/credentials.toml
devin_more=
if [ -r "$devin_file" ] && devin_server "$(toml "$devin_file" "" api_server_url)"; then
  devin_more=$(devin_literal "$(toml "$devin_file" "" windsurf_api_key)")
fi
devin_config() {
  header "Content-Type: application/json"
  header "Accept: application/json"
  header "Connect-Protocol-Version: 1"
  client="\"ideName\":\"thurbox-info-panel\",\"ideVersion\":\"1.0.0\""
  client="$client,\"extensionName\":\"thurbox-info-panel\",\"extensionVersion\":\"1.0.0\""
  config_line data "{\"metadata\":{\"apiKey\":\"$devin_auth\",$client}}"
}
devin_call() {
  fetch devin_config 5 https://server.codeium.com/exa.seat_management_pb.SeatManagementService/GetUserStatus
}
devin() {
  [ -n "$devin_token$devin_more" ] || return 0
  no_curl devin && return 0
  devin_auth=${devin_token:-$devin_more}
  devin_call
  if retry_with "$devin_auth" "$devin_more"; then
    devin_auth=$devin_more
    devin_call
  fi
  frame devin "$code" "$body"
}

alibaba() {
  has bl || return 0
  out=$(bounded bl usage token-plan --output json < /dev/null 2>/dev/null)
  status=$?
  if [ "$status" -ne 0 ]; then
    cli_failed alibaba "$status"
  else
    frame alibaba 200 "$(printf "%s" "$out" | tr -d "\n\r")"
  fi
}

higgsfield_signin="not logged|unauthori[sz]ed|unauthenticated|please log in|sign[- ]?in|access token expired|reauth"
higgsfield_quota() {
  has higgsfield || return 0
  out=$(bounded higgsfield account status --json < /dev/null 2>"$answers/higgsfield.err")
  status=$?
  if [ "$status" -ne 0 ]; then
    if grep -qiE "$higgsfield_signin" "$answers/higgsfield.err"; then
      frame higgsfield 401 ""
    else
      cli_failed higgsfield "$status"
    fi
    return 0
  fi
  spent=$(bounded higgsfield account transactions --json --size 100 < /dev/null 2>/dev/null | tr -d "\n\r")
  case $spent in \{*\} | \[*\]) ;; *) spent=null ;; esac
  frame higgsfield 200 "{\"status\":$(printf "%s" "$out" | tr -d "\n\r"),\"transactions\":$spent}"
}

number_of() {
  tr -d "\n\r" | tr ",{}" "\n\n\n" \
    | sed -n "s/^[[:space:]]*\"$1\"[[:space:]]*:[[:space:]]*\(-\{0,1\}[0-9][0-9.eE+-]*\)[[:space:]]*\$/\1/p" | head -n 1
}
fingerprint() {
  if has sha256sum; then
    sha256sum
  elif has shasum; then
    shasum -a 256
  else
    cksum
  fi | awk "{ print \$1 }"
}
muse_file=${XDG_CONFIG_HOME:-$HOME/.config}/muse/auth.json
muse_token=
[ -r "$muse_file" ] && muse_token=$(literal "$(entry meta < "$muse_file" | field access_token)")
muse_more=$(literal "${META_API_KEY:-}")
muse_cache=${XDG_CACHE_HOME:-$HOME/.cache}/thurbox-info-panel
muse_ledger=$muse_cache/muse
muse_config() {
  bearer_config "$muse_auth"
  header "Content-Type: application/json"
  header "User-Agent: thurbox-info-panel"
  header "x-api-version: 1.0.0"
}
muse_call() { fetch muse_config 5 -X POST --data "{\"onboard\":false}" https://api.meta.ai/muse-code/key; }
muse_window() {
  inner=$(printf "%s" "$body" | entry "$1")
  parts=
  for name in used_percent window_duration_mins resets_at; do
    n=$(printf "%s" "$inner" | number_of "$name")
    [ -n "$n" ] && parts="$parts${parts:+,}\"$name\":$n"
  done
  [ -n "$parts" ] && printf ",\"%s\":{%s}" "$1" "$parts"
}
muse_usage() {
  active=$(printf "%s" "$body" | tr -d "\n\r" | sed -n "s/.*\"is_subs_active\"[[:space:]]*:[[:space:]]*\([a-z]*\).*/\1/p")
  tier=$(printf "%s" "$body" | field subs_tier_name | tr -cd "A-Za-z0-9 ._-")
  windows=$(muse_window window)$(muse_window weekly)
  usage="{\"subs_tier_name\":\"$tier\""
  case $active in true | false) usage="$usage,\"is_subs_active\":$active" ;; esac
  [ -n "$windows" ] && usage="$usage,\"subs_usage\":{${windows#,}}"
  printf "%s}" "$usage"
}
muse_record() {
  printf "%s %s\n%s\n" "$now" "$seen" "$1" > "$muse_ledger.$$" 2>/dev/null \
    && mv "$muse_ledger.$$" "$muse_ledger" 2>/dev/null
}
muse_lock() {
  printf "%s\n" "$now" > "$muse_ledger.lock.$$" 2>/dev/null || return 1
  ln "$muse_ledger.lock.$$" "$muse_ledger.lock" 2>/dev/null
  locked=$?
  rm -f "$muse_ledger.lock.$$"
  return "$locked"
}
muse_claim() {
  if ! muse_lock; then
    held=
    read -r held < "$muse_ledger.lock" 2>/dev/null
    case $held in "" | *[!0-9]*) held=0 ;; esac
    [ $((now - held)) -gt 60 ] || return 1
    rm -f "$muse_ledger.lock"
    muse_lock || return 1
  fi
  last=0
  last_seen=
  [ -r "$muse_ledger" ] && read -r last last_seen < "$muse_ledger"
  case $last in "" | *[!0-9]*) last=0 ;; esac
  age=$((now - last))
  if [ "$last_seen" = "$seen" ] && [ "$age" -lt 300 ] && [ "$age" -gt -300 ]; then
    sed 1d "$muse_ledger"
    claimed=replayed
  elif muse_record "$(frame muse deferred "")"; then
    claimed=yes
  else
    rm -f "$muse_ledger.$$"
    claimed=
  fi
  rm -f "$muse_ledger.lock"
  [ -n "$claimed" ]
}
muse() {
  [ -n "$muse_token$muse_more" ] || return 0
  no_curl muse && return 0
  now=$(date +%s)
  seen=$(printf "%s\n%s" "$muse_token" "$muse_more" | fingerprint)
  mkdir -p "$muse_cache" 2>/dev/null
  if ! muse_claim; then
    frame muse deferred ""
    return 0
  fi
  [ "$claimed" = yes ] || return 0
  muse_auth=${muse_token:-$muse_more}
  muse_call
  if [ "$code" = 401 ] && [ -n "$muse_more" ] && [ "$muse_more" != "$muse_auth" ]; then
    muse_auth=$muse_more
    muse_call
  fi
  if [ "$code" = 200 ]; then
    answer=$(frame muse 200 "$(muse_usage)")
  else
    answer=$(frame muse "$code" "")
  fi
  body=
  muse_record "$answer" || rm -f "$muse_ledger.$$"
  printf "%s\n" "$answer"
}

account_reader() {
  case $1 in
    claude)
      claude_token=
      claude_file=$3/.credentials.json
      if [ -r "$claude_file" ]; then
        claude_token=$(within claudeAiOauth < "$claude_file" | field accessToken)
      fi
      if [ -z "$claude_token" ]; then
        frame "claude@$2" nologin ""
      else
        send "claude@$2" claude_config 8 https://api.anthropic.com/api/oauth/usage
      fi
      ;;
    codex)
      codex_token=
      codex_account=
      codex_file=$3/auth.json
      if [ -r "$codex_file" ]; then
        codex_token=$(field access_token < "$codex_file")
        codex_account=$(field account_id < "$codex_file")
      fi
      if [ -z "$codex_token" ]; then
        frame "codex@$2" nologin ""
      else
        codex "codex@$2"
      fi
      ;;
  esac
}

umask 077
readers="claude codex copilot opencode minimax mimo deepseek openrouter elevenlabs commandcode"
readers="$readers cursor kimi devin alibaba higgsfield_quota muse antigravity"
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
accounts=0
for account in ${info_accounts:-}; do
  accounts=$((accounts + 1))
  rest=${account#*"|"}
  account_reader "${account%%"|"*}" "${rest%%"|"*}" "${rest#*"|"}" > "$answers/account.$accounts" &
done
wait
for reader in $readers; do
  cat "$answers/$reader"
done
index=0
while [ "$index" -lt "$accounts" ]; do
  index=$((index + 1))
  cat "$answers/account.$index"
done
exit 0
]==]
