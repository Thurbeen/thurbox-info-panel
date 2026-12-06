local UI = assert(arg[1], "pass a Thurbox ui/ directory")
local SHELL = os.getenv("PROBE_SH") or "sh"
package.path = UI .. "/?.lua;./?.lua;" .. package.path
for _, name in ipairs({ "quota", "format", "host_quota", "probe" }) do
  package.preload["thurbox-info-panel.lib." .. name] = function()
    return dofile("lib/" .. name .. ".lua")
  end
end
local quota = require("thurbox-info-panel.lib.quota")
thurbox = {}
text = {
  width = function(s)
    return utf8.len(s)
  end,
  truncate = function(s, n)
    if utf8.len(s) <= n then
      return s
    end
    return s:sub(1, (utf8.offset(s, math.max(1, n)) or 1) - 1) .. "…"
  end,
  pad = function(s, n)
    return s .. string.rep(" ", math.max(0, n - utf8.len(s)))
  end,
}

local function sh(command)
  local pipe = assert(io.popen(command))
  local out = pipe:read("a")
  local _, _, code = pipe:close()
  return out, code
end

local function write(path, content, mode)
  local f = assert(io.open(path, "w"))
  f:write(content)
  f:close()
  if mode then
    assert(os.execute("chmod " .. mode .. " '" .. path .. "'"))
  end
end

local function read(path)
  local f = io.open(path)
  if not f then
    return ""
  end
  local s = f:read("a")
  f:close()
  return s
end

local function mkdir(path)
  assert(os.execute("mkdir -p '" .. path .. "'"))
end

local scratch = sh("mktemp -d"):gsub("%s+$", "")
local fixtures = "tests/fixtures/providers/"

local SECRETS = {
  claude = "fixture-claude-oauth-SECRET",
  claude_env = "fixture-claude-env-SECRET",
  codex = "fixture-codex-access-SECRET",
  copilot = "fixture-copilot-apps-SECRET",
  gh = "fixture-gh-hosts-SECRET",
  csrf = "fixture-agy-csrf-SECRET",
  opencode = "fixture-opencode-go-SECRET",
  minimax = "fixture-minimax-pi-SECRET",
  minimax_cli = "fixture-minimax-oauth-SECRET",
  minimax_balance = "sk-api-fixture-minimax-SECRET",
  mimo = "fixture-mimo-env-SECRET",
  deepseek = "fixture-deepseek-env-SECRET",
  deepseek_pi = "fixture-deepseek-pi-SECRET",
  openrouter = "fixture-openrouter-pi-SECRET",
  openrouter_env = "fixture-openrouter-env-SECRET",
  elevenlabs = "fixture-elevenlabs-env-SECRET",
  commandcode = "fixture-commandcode-cli-SECRET",
  commandcode_pi = "fixture-commandcode-pi-SECRET",
  cursor = "fixture-cursor-editor-SECRET",
  cursor_cli = "fixture-cursor-cli-SECRET",
  kimi = "fixture-kimi-pi-SECRET",
  kimi_cli = "fixture-kimi-code-SECRET",
  devin = "devin-session-token$fixture.devin-env.SECRET",
  devin_file = "fixture-devin-file-SECRET",
  muse = "fixture-muse-auth-SECRET",
  muse_minted = "MUSE-MINTED-MODEL-KEY-SECRET",
}

local LINKED_TOOLS = {
  "sh",
  "mktemp",
  "rm",
  "sleep",
  "tr",
  "sed",
  "awk",
  "head",
  "tail",
  "date",
  "cat",
  "id",
  "grep",
  "sort",
  "mkdir",
  "mv",
  "cksum",
  "ln",
}

local STUB_CURL = [=[#!/bin/sh
url=
for a in "$@"; do
  case $a in http://* | https://*) url=$a ;; esac
done
case $url in
  https://api.anthropic.com/api/oauth/usage) key=claude ;;
  https://chatgpt.com/backend-api/wham/usage) key=codex-wham ;;
  https://chatgpt.com/backend-api/codex/usage) key=codex-usage ;;
  https://api.github.com/copilot_internal/user) key=copilot ;;
  https://opencode.ai/zen/go/v1/usage) key=opencode ;;
  https://api.minimax.io/v1/token_plan/remains) key=minimax ;;
  https://api.minimax.io/account/query_balance) key=minimax-balance ;;
  https://api.minimaxi.com/v1/token_plan/remains) key=minimax-cn ;;
  https://api.deepseek.com/user/balance) key=deepseek ;;
  https://openrouter.ai/api/v1/key) key=openrouter ;;
  https://api.elevenlabs.io/v1/user/subscription) key=elevenlabs ;;
  "https://api.commandcode.ai/alpha/whoami?limits=1") key=commandcode-whoami ;;
  https://api.commandcode.ai/alpha/billing/credits*) key=commandcode ;;
  https://api2.cursor.sh/aiserver.v1.DashboardService/GetCurrentPeriodUsage) key=cursor-usage ;;
  https://api2.cursor.sh/aiserver.v1.DashboardService/GetSandUsageStatus) key=cursor-sand ;;
  https://api.kimi.com/coding/v1/usages) key=kimi ;;
  https://api.kimi.ai/coding/v1/usages) key=kimi-ai ;;
  https://server.codeium.com/exa.seat_management_pb.SeatManagementService/GetUserStatus) key=devin ;;
  https://api.meta.ai/muse-code/key) key=muse ;;
  https://127.0.0.1:*) key=agy-https ;;
  http://127.0.0.1:*) key=agy-http ;;
  *) key=unknown ;;
esac
printf "%s\n" "$*" >> "$STUB_LOG/argv"
cat > "$STUB_LOG/$key.config.$$"
cat "$STUB_LOG/$key.config.$$" > "$STUB_LOG/$key.config"
printf "%s\n" "$key" >> "$STUB_LOG/calls"
[ -f "$STUB_FIXTURES/$key.delay" ] && sleep "$(cat "$STUB_FIXTURES/$key.delay")"
if [ -f "$STUB_FIXTURES/$key.deny" ] && grep -q -F -f "$STUB_FIXTURES/$key.deny" "$STUB_LOG/$key.config.$$"; then
  printf "{}\n401"
  exit 0
fi
code=000
[ -f "$STUB_FIXTURES/$key.code" ] && code=$(cat "$STUB_FIXTURES/$key.code")
[ -f "$STUB_FIXTURES/$key.json" ] && cat "$STUB_FIXTURES/$key.json"
printf "\n%s" "$code"
]=]

local STUB_PS = [=[#!/bin/sh
printf "%s\n" "$*" >> "$STUB_LOG/ps"
[ -f "$STUB_FIXTURES/ps" ] && cat "$STUB_FIXTURES/ps"
exit 0
]=]

local STUB_LSOF = [=[#!/bin/sh
printf "%s\n" "$*" >> "$STUB_LOG/lsof"
[ -f "$STUB_FIXTURES/lsof" ] && cat "$STUB_FIXTURES/lsof"
exit 0
]=]

local STUB_SQLITE3 = [=[#!/bin/sh
printf "sqlite3 %s\n" "$*" >> "$STUB_LOG/argv"
cat >> "$STUB_LOG/stdin"
case $* in
  *"key = 'cursorAuth/accessToken' limit 1;"*) [ -f "$STUB_FIXTURES/cursor-token" ] && cat "$STUB_FIXTURES/cursor-token" ;;
esac
exit 0
]=]

local STUB_CLI = [=[#!/bin/sh
tool=${0##*/}
printf "%s %s\n" "$tool" "$*" >> "$STUB_LOG/argv"
cat >> "$STUB_LOG/stdin"
key=$tool-$1-$2
printf "%s\n" "$key" >> "$STUB_LOG/calls"
[ -f "$STUB_FIXTURES/$key.delay" ] && exec sleep "$(cat "$STUB_FIXTURES/$key.delay")"
[ -f "$STUB_FIXTURES/$key.stderr" ] && cat "$STUB_FIXTURES/$key.stderr" >&2
[ -f "$STUB_FIXTURES/$key.json" ] && cat "$STUB_FIXTURES/$key.json"
code=0
[ -f "$STUB_FIXTURES/$key.exit" ] && code=$(cat "$STUB_FIXTURES/$key.exit")
exit "$code"
]=]

local function toolbox(name, stubs)
  local bin = scratch .. "/" .. name .. "/bin"
  mkdir(bin)
  for _, tool in ipairs(LINKED_TOOLS) do
    local path = sh("command -v " .. tool):gsub("%s+$", "")
    assert(path ~= "", "the harness needs " .. tool)
    assert(os.execute("ln -sf '" .. path .. "' '" .. bin .. "/" .. tool .. "'"))
  end
  for tool, body in pairs(stubs) do
    write(bin .. "/" .. tool, body, "+x")
  end
  return bin
end

local function scenario(name, spec)
  local root = scratch .. "/" .. name
  local home, served, log = root .. "/home", root .. "/served", root .. "/log"
  mkdir(home)
  mkdir(served)
  mkdir(log)
  for path, content in pairs(spec.files or {}) do
    mkdir((home .. "/" .. path):match("^(.*)/"))
    write(home .. "/" .. path, content)
  end
  for key, what in pairs(spec.serve or {}) do
    local code, body = 200, nil
    if type(what) == "table" then
      code, body = what[1], what[2]
    else
      body = read(fixtures .. what)
    end
    write(served .. "/" .. key .. ".code", tostring(code))
    if body then
      write(served .. "/" .. key .. ".json", body)
    end
  end
  if spec.ps then
    write(served .. "/ps", spec.ps)
  end
  if spec.lsof then
    write(served .. "/lsof", spec.lsof)
  end
  for file, content in pairs(spec.stub_files or {}) do
    write(served .. "/" .. file, content)
  end
  local stubs = { ps = STUB_PS, lsof = STUB_LSOF }
  if spec.curl ~= false then
    stubs.curl = STUB_CURL
  end
  for _, tool in ipairs(spec.tools or {}) do
    stubs[tool] = tool == "sqlite3" and STUB_SQLITE3 or STUB_CLI
  end
  return {
    home = home,
    log = log,
    bin = toolbox(name, stubs),
    served = served,
    env = spec.env or {},
  }
end

local function kernel_run(program, s, prefix)
  local file = s.log .. "/program"
  write(file, (prefix or "") .. program)
  local errors = s.log .. "/stderr"
  local env = { "HOME='" .. s.home .. "'", "PATH='" .. s.bin .. "'" }
  env[#env + 1] = "STUB_LOG='" .. s.log .. "' STUB_FIXTURES='" .. s.served .. "'"
  for k, v in pairs(s.env) do
    env[#env + 1] = k .. "='" .. v .. "'"
  end
  local shell = sh("command -v " .. SHELL):gsub("%s+$", "")
  local stdout, code = sh(
    "env -i "
      .. table.concat(env, " ")
      .. " '"
      .. shell
      .. "' -c \"$(cat '"
      .. file
      .. "')\" 2>'"
      .. errors
      .. "'"
  )
  return { state = "done", status = code, ok = code == 0, stdout = stdout, stderr = read(errors) }
end

local function assert_no_secret(s, answer)
  local seen = {
    argv = read(s.log .. "/argv"),
    ps = read(s.log .. "/ps"),
    stdin = read(s.log .. "/stdin"),
    cache = sh("cat '" .. s.home .. "'/.cache/thurbox-info-panel/* 2>/dev/null"),
  }
  seen.stdout, seen.stderr = answer.stdout, answer.stderr
  for where, content in pairs(seen) do
    for name, secret in pairs(SECRETS) do
      assert(not content:find(secret, 1, true), name .. " token leaked into " .. where)
    end
  end
end

local function flatten(node, lines)
  if node.frame and type(node.frame.title) == "table" then
    local parts = {}
    for _, span in ipairs(node.frame.title) do
      parts[#parts + 1] = span.text or ""
    end
    for _, span in ipairs((node.frame.overlay or {}).top_right or {}) do
      parts[#parts + 1] = span.text or ""
    end
    lines[#lines + 1] = table.concat(parts)
  end
  if node.type == "text" and type(node.text) == "table" then
    for _, line in ipairs(node.text) do
      local parts = {}
      for _, span in ipairs(line) do
        parts[#parts + 1] = span.text or ""
      end
      lines[#lines + 1] = table.concat(parts)
    end
  end
  for _, child in ipairs(node.children or {}) do
    flatten(child, lines)
  end
  return lines
end

local function pane_with(snapshot)
  store, state = {}, {}
  thurbox = snapshot
  local asked = {}
  run = function(key, program, opts)
    asked[key] = { program = program, opts = opts }
  end
  run_forget = function() end
  command = function() end
  local pane = dofile("info_panel.lua")
  pane.on_action("info.quota.refresh")
  return pane, asked
end

local function render(pane)
  local flat = table.concat(flatten(pane.render({ width = 80, height = 400 }), {}), "\n")
  return flat:gsub("%s*\n%s*", " ")
end

local function snapshot(extra)
  local s = {
    taken_at_ms = os.time() * 1000,
    sessions = {},
    hosts = { { name = "local" } },
    fleets = { { name = "local", transport = "local Fleet", remote = false } },
    registry = { settings = {} },
    theme = { roles = {} },
    metrics = {},
    platform = { os = "linux" },
    runs = {},
  }
  for k, v in pairs(extra or {}) do
    s[k] = v
  end
  return s
end

local function rows_by_provider(reading)
  assert(reading.status == "ready", "reading not ready: " .. tostring(reading.reason))
  local rows = {}
  for _, row in ipairs(reading.rows) do
    assert(not rows[row.provider], "two rows for " .. row.provider)
    rows[row.provider] = row
  end
  return rows
end

local function windows(row)
  local out = {}
  for _, window in ipairs(row.windows) do
    out[#out + 1] = window.label .. "=" .. tostring(window.remaining)
  end
  return table.concat(out, ",")
end

local function expect(row, want, provider)
  assert(row, "no row for " .. provider)
  assert(row.status == "fresh", provider .. " status " .. tostring(row.status))
  assert(windows(row) == want, provider .. ": got " .. windows(row) .. " want " .. want)
end

local function iso(s)
  return quota.epoch(s)
end

local AGY_PS = "  4242 /usr/share/antigravity/resources/app/extensions/antigravity/bin/"
  .. "language_server_linux_x64 --enable_lsp --csrf_token "
  .. SECRETS.csrf
  .. " --extension_server_port 41001 --random_port\n"
  .. "  4300 /usr/bin/vim notes.txt\n"
local AGY_LSOF = "language_ 4242 me 9u IPv4 0x0 0t0 TCP 127.0.0.1:41000 (LISTEN)\n"
  .. "language_ 4242 me 10u IPv4 0x0 0t0 TCP 127.0.0.1:41001 (LISTEN)\n"

local CLAUDE_FILE = '{"mcpOAuth":{"early":{"accessToken":"mcp-before"}},"claudeAiOauth":{"accessToken":"'
  .. SECRETS.claude
  .. '","refreshToken":"r","expiresAt":1,"scopes":["user:inference"]},'
  .. '"mcpOAuth2":{"late":{"accessToken":"mcp-after"}}}'
local CODEX_FILE = '{\n  "OPENAI_API_KEY": null,\n  "tokens": {\n    "id_token": "x.y.z",\n'
  .. '    "access_token": "'
  .. SECRETS.codex
  .. '",\n    "refresh_token": "r",\n    "account_id": "acct-fixture-1"\n  }\n}\n'
local COPILOT_FILE = '{"ghe.corp:Iv1.a":{"oauth_token":"ghe-before"},'
  .. '"github.com:Iv1.b507a08c87ecfe98":{"user":"octocat","oauth_token":"'
  .. SECRETS.copilot
  .. '","githubAppId":"Iv1.b507a08c87ecfe98"},"ghe.other:Iv1.c":{"oauth_token":"ghe-after"}}'
local GH_HOSTS = "ghe.example.com:\n    oauth_token: other-host-token\n    user: me\n"
  .. "github.com:\n    git_protocol: ssh\n    users:\n        octocat:\n"
  .. '            oauth_token: "'
  .. SECRETS.gh
  .. '"\n    oauth_token: "'
  .. SECRETS.gh
  .. '"\n    user: octocat\n'

local pane, asked = pane_with(snapshot())
assert(asked.quota, "the pane asked for no local quota")
assert(asked.quota.opts.machine == "local", "local quota must run on this machine")
assert(asked.quota.program == dofile("lib/probe.lua"), "local quota must run the panel's own probe")
local all = scenario("all", {
  files = {
    [".claude/.credentials.json"] = CLAUDE_FILE,
    [".codex/auth.json"] = CODEX_FILE,
    [".config/github-copilot/apps.json"] = COPILOT_FILE,
  },
  serve = {
    claude = "claude.json",
    ["codex-wham"] = "codex.json",
    copilot = "copilot.json",
    ["agy-https"] = "antigravity.json",
  },
  ps = AGY_PS,
  lsof = AGY_LSOF,
})
local answer = kernel_run(asked.quota.program, all)
assert(answer.status == 0, "probe failed: " .. answer.stderr)
assert_no_secret(all, answer)
local reading = quota.parse(answer, os.time(), 30)
local rows = rows_by_provider(reading)
assert(math.abs(reading.generated_at - os.time()) <= 5, "the probe stamps when it ran")
expect(rows.claude, "session=80.0,week=60.0,Opus week=90.0", "claude")
assert(rows.claude.windows[1].resets_at == iso("2026-10-07T15:00:00Z"), "claude reset")
assert(rows.claude.bindings[1].label == "week", "the lowest window binds")
expect(rows.codex, "session=33.0,week=45.0,GPT-5-Codex-Spark session=100.0", "codex")
assert(rows.codex.windows[2].resets_at == 1791806400, "codex reset_at is epoch seconds")
expect(rows.copilot, "premium interactions=42.5", "copilot")
assert(rows.copilot.windows[1].resets_at == iso("2026-11-01T00:00:00Z"), "copilot reset")
expect(rows.antigravity, "Gemini 5-hour=75.0,Gemini weekly=50.0,Claude/GPT weekly=100.0", "agy")
local claude_config = read(all.log .. "/claude.config")
assert(claude_config:find("Bearer " .. SECRETS.claude, 1, true), "claude token not sent")
assert(claude_config:find("anthropic-beta: oauth-2025-04-20", 1, true), "claude beta header")
assert(not claude_config:find("mcp-", 1, true), "an MCP server token was sent to Anthropic")
local codex_config = read(all.log .. "/codex-wham.config")
assert(codex_config:find("Bearer " .. SECRETS.codex, 1, true), "codex token not sent")
assert(codex_config:find("ChatGPT-Account-Id: acct-fixture-1", 1, true), "codex account header")
assert(
  read(all.log .. "/copilot.config"):find(SECRETS.copilot, 1, true),
  "copilot apps.json token not sent"
)
assert(not read(all.log .. "/copilot.config"):find("ghe-", 1, true), "an Enterprise token was sent")
assert(read(all.log .. "/agy-https.config"):find(SECRETS.csrf, 1, true), "agy csrf not sent")
assert(read(all.log .. "/argv"):find("127.0.0.1:41000/", 1, true), "agy port from lsof")
thurbox.runs.quota = answer
local screen = render(pane)
for _, want in ipairs({ "claude", "codex", "copilot", "antigravity", "Opus wk", "33%" }) do
  assert(screen:find(want, 1, true), "screen lacks " .. want .. ":\n" .. screen)
end
print("Claude, Codex, Copilot and Antigravity read from fixtures, no token exposed")

local second = scenario("second", {
  env = { CLAUDE_CODE_OAUTH_TOKEN = SECRETS.claude_env },
  files = {
    [".claude/.credentials.json"] = CLAUDE_FILE,
    [".codex/auth.json"] = CODEX_FILE,
    [".config/gh/hosts.yml"] = GH_HOSTS,
  },
  serve = {
    claude = "claude-legacy.json",
    ["codex-wham"] = { 404, "{}" },
    ["codex-usage"] = "codex.json",
    copilot = "copilot.json",
    ["agy-https"] = { "000" },
    ["agy-http"] = "antigravity.json",
  },
  ps = AGY_PS,
  lsof = AGY_LSOF,
})
answer = kernel_run(asked.quota.program, second)
assert_no_secret(second, answer)
rows = rows_by_provider(quota.parse(answer, os.time(), 30))
expect(rows.claude, "session=25.0,week=70.0,extra usage=75.0", "claude legacy")
assert(read(second.log .. "/claude.config"):find(SECRETS.claude_env, 1, true), "env token wins")
assert(not read(second.log .. "/claude.config"):find(SECRETS.claude, 1, true), "file lost")
expect(rows.codex, "session=33.0,week=45.0,GPT-5-Codex-Spark session=100.0", "codex fallback")
expect(rows.copilot, "premium interactions=42.5", "copilot from gh")
assert(
  read(second.log .. "/copilot.config"):find("Bearer " .. SECRETS.gh .. '"\n', 1, true),
  "gh token not sent unquoted"
)
assert(not read(second.log .. "/copilot.config"):find("other-host", 1, true), "wrong gh host")
expect(rows.antigravity, "Gemini 5-hour=75.0,Gemini weekly=50.0,Claude/GPT weekly=100.0", "http")
print("Second credential sources and fallback endpoints read")

local PI_AUTH = '{"anthropic":{"type":"oauth","access":"pi-anthropic","refresh":"r"},'
  .. '"minimax":{"type":"api_key","key":"'
  .. SECRETS.minimax
  .. '"},"openrouter":{"type":"api_key","key":"'
  .. SECRETS.openrouter
  .. '"},"deepseek":{"type":"api_key","key":"!op read deepseek"},'
  .. '"commandcode":{"type":"api_key","key":"$COMMANDCODE"}}'
local OPENCODE_AUTH = '{"anthropic":{"type":"api","key":"oc-anthropic"},"opencode-go":{"type":"api","key":"'
  .. SECRETS.opencode
  .. '"},"zai":{"type":"api","key":"oc-zai"}}'

local more = scenario("more", {
  env = {
    MIMO_API_KEY = SECRETS.mimo,
    DEEPSEEK_API_KEY = SECRETS.deepseek,
    ELEVENLABS_API_KEY = SECRETS.elevenlabs,
  },
  files = {
    [".pi/agent/auth.json"] = PI_AUTH,
    [".local/share/opencode/auth.json"] = OPENCODE_AUTH,
    [".commandcode/auth.json"] = '{"apiKey":"' .. SECRETS.commandcode .. '","user":"dev"}',
  },
  serve = {
    opencode = "opencode.json",
    minimax = "minimax.json",
    deepseek = "deepseek.json",
    openrouter = "openrouter.json",
    elevenlabs = "elevenlabs.json",
    ["commandcode-whoami"] = "commandcode-whoami.json",
    commandcode = "commandcode.json",
  },
})
answer = kernel_run(asked.quota.program, more)
assert(answer.status == 0, "probe failed: " .. answer.stderr)
assert_no_secret(more, answer)
reading = quota.parse(answer, os.time(), 30)
rows = rows_by_provider(reading)
local at = reading.generated_at
expect(rows.opencode, "session=60.0,week=25.0,month=90.0", "opencode")
assert(rows.opencode.windows[1].resets_at == iso("2026-12-01T05:00:00Z"), "opencode reset")
assert(rows.opencode.windows[2].resets_at == 1796601600, "opencode epoch reset")
assert(rows.opencode.windows[3].resets_at == at + 3600, "opencode relative reset")
expect(rows.minimax, "MiniMax-M2 5h=80.0,MiniMax-M2 7d=35.0", "minimax")
assert(rows.minimax.windows[1].resets_at == 1796101200, "minimax reset in ms")
expect(rows.deepseek, "", "deepseek")
assert(rows.deepseek.note == "12.34 USD left", "deepseek note: " .. tostring(rows.deepseek.note))
expect(rows.openrouter, "spend cap=25.0", "openrouter")
assert(rows.openrouter.windows[1].reset == "monthly", "openrouter reset text")
expect(rows.elevenlabs, "characters=75.0", "elevenlabs")
assert(rows.elevenlabs.windows[1].resets_at == 1798761600, "elevenlabs reset")
expect(rows.commandcode, "5-hour=75.0,week=100.0", "commandcode")
assert(rows.commandcode.windows[1].resets_at == 1796101200, "commandcode reset")
assert(not rows.commandcode.windows[2].resets_at, "an unused window has no reset")
assert(rows.commandcode.note == "1000 credits", "commandcode: " .. tostring(rows.commandcode.note))
expect(rows.mimo, "", "mimo")
assert(rows.mimo.note == "no quota API", "mimo note: " .. tostring(rows.mimo.note))
local function sent(s, key, want)
  assert(read(s.log .. "/" .. key .. ".config"):find(want, 1, true), key .. " did not send its key")
end
sent(more, "opencode", "Bearer " .. SECRETS.opencode .. '"')
sent(more, "minimax", "Bearer " .. SECRETS.minimax .. '"')
sent(more, "deepseek", "Bearer " .. SECRETS.deepseek .. '"')
sent(more, "openrouter", "Bearer " .. SECRETS.openrouter .. '"')
sent(more, "elevenlabs", "xi-api-key: " .. SECRETS.elevenlabs .. '"')
sent(more, "commandcode-whoami", "Bearer " .. SECRETS.commandcode .. '"')
sent(more, "commandcode", "Bearer " .. SECRETS.commandcode .. '"')
assert(not read(more.log .. "/elevenlabs.config"):find("Authorization", 1, true), "xi only")
assert(read(more.log .. "/argv"):find("credits?orgId=org_fixture_9", 1, true), "org credits")
assert(not read(more.log .. "/calls"):find("mimo", 1, true), "MiMo has no quota API to call")
thurbox.runs.quota = answer
screen = render(pane)
for _, want in ipairs({ "opencode", "MiniMax-M2 5h", "12.34 USD left", "spend cap", "1000 credits" }) do
  assert(screen:find(want, 1, true), "screen lacks " .. want .. ":\n" .. screen)
end
assert(screen:find("no quota API", 1, true), "MiMo's key is not shown:\n" .. screen)
print("OpenCode Go, MiniMax, MiMo, DeepSeek, OpenRouter, ElevenLabs and Command Code read")

local more_second = scenario("more-second", {
  env = {
    PI_CODING_AGENT_DIR = "~/pi",
    OPENROUTER_API_KEY = SECRETS.openrouter_env,
    MINIMAX_API_KEY = "!not a literal key",
    COMMAND_CODE_API_KEY = "fixture-commandcode-env-loses",
  },
  files = {
    ["pi/auth.json"] = '{"deepseek":{"type":"api_key","key":"'
      .. SECRETS.deepseek_pi
      .. '"},"openrouter":{"type":"api_key","key":"pi-openrouter-loses"},'
      .. '"commandcode":{"type":"oauth","access":"'
      .. SECRETS.commandcode_pi
      .. '","refresh":"r","expires":1}}',
    [".mmx/config.json"] = '{"region":"cn","oauth":{"access_token":"'
      .. SECRETS.minimax_cli
      .. '","refresh_token":"r"},"api_key":"mmx-key-loses"}',
    [".local/share/opencode/auth.json"] = '{"opencode":{"type":"api","key":"'
      .. SECRETS.opencode
      .. '"}}',
  },
  serve = {
    opencode = "opencode.json",
    ["minimax-cn"] = "minimax.json",
    deepseek = "deepseek.json",
    openrouter = { 200, '{"data":{"label":"k","limit":null,"limit_remaining":null}}' },
    ["commandcode-whoami"] = { 200, '{"data":{"id":"user_1"}}' },
    commandcode = { 200, '{"data":{"windowLimits":{"limited":false}}}' },
  },
})
answer = kernel_run(asked.quota.program, more_second)
assert_no_secret(more_second, answer)
rows = rows_by_provider(quota.parse(answer, os.time(), 30))
expect(rows.opencode, "session=60.0,week=25.0,month=90.0", "opencode entry")
expect(rows.minimax, "MiniMax-M2 5h=80.0,MiniMax-M2 7d=35.0", "minimax cn")
sent(more_second, "minimax-cn", "Bearer " .. SECRETS.minimax_cli .. '"')
sent(more_second, "deepseek", "Bearer " .. SECRETS.deepseek_pi .. '"')
sent(more_second, "openrouter", "Bearer " .. SECRETS.openrouter_env .. '"')
sent(more_second, "commandcode", "Bearer " .. SECRETS.commandcode_pi .. '"')
assert(rows.openrouter.status == "fresh" and rows.openrouter.note == "no spend cap", "unlimited")
assert(rows.commandcode.status == "no quota in: data", "credits: " .. rows.commandcode.status)
assert(read(more_second.log .. "/argv"):find("billing/credits\n", 1, true), "no org, no orgId")
print("Second key sources: env over pi, pi over files, PI_CODING_AGENT_DIR, the China host")

local lookups = scenario("lookups", {
  env = { DEEPSEEK_API_KEY = "   ", ELEVENLABS_API_KEY = "bad\tkey" },
  files = {
    [".pi/agent/auth.json"] = '{"minimax":{"type":"oauth","accessToken":"'
      .. SECRETS.minimax
      .. '"},"xiaomi":{"type":"api_key","token":"not-a-mimo-key"}}',
    [".mmx/config.json"] = '{"oauth":{"access_token":"mmx-oauth-unused"},"oauth_meta":{}}',
    [".commandcode/auth.json"] = '{"apiKey":"' .. SECRETS.commandcode .. '"}',
  },
  serve = {
    minimax = "minimax.json",
    ["commandcode-whoami"] = {
      200,
      '{"data":{"org":{"plan":{"id":"plan_1"},"id":"org_x"},"memberships":[{"org":{"id":"org_other"}}]}}',
    },
    commandcode = "commandcode.json",
  },
})
answer = kernel_run(asked.quota.program, lookups)
assert_no_secret(lookups, answer)
rows = rows_by_provider(quota.parse(answer, os.time(), 30))
sent(lookups, "minimax", "Bearer " .. SECRETS.minimax .. '"')
assert(read(lookups.log .. "/argv"):find("credits?orgId=org_x\n", 1, true), "top-level org id")
assert(not rows.deepseek and not rows.elevenlabs, "a blank or control-byte key is no key")
assert(not rows.mimo, "MiMo reads only a Pi key field")
print("Key lookups take the first entry, its own fields, and skip blank keys")

local mmx = scenario("mmx", {
  files = {
    [".pi/agent/auth.json"] = '{"xiaomi":{"type":"oauth","key":"not-an-api-key"}}',
    [".mmx/config.json"] = '{"oauth":{"access_token":"'
      .. SECRETS.minimax_cli
      .. '"},"oauth_meta":{},"region":"CN","base_url":"https://api.minimax.io"}',
  },
  serve = { minimax = "minimax.json" },
})
answer = kernel_run(asked.quota.program, mmx)
assert_no_secret(mmx, answer)
rows = rows_by_provider(quota.parse(answer, os.time(), 30))
sent(mmx, "minimax", "Bearer " .. SECRETS.minimax_cli .. '"')
assert(not rows.mimo, "a MiMo Pi entry must be an api_key")
local pi_keys = scenario("pi-keys", {
  files = {
    [".pi/agent/auth.json"] = '{"xiaomi":{"type":"api_key","key":"'
      .. SECRETS.mimo
      .. '"},"commandcode":{"type":"oauth","key":"stale-api-key","access":"'
      .. SECRETS.commandcode_pi
      .. '"}}',
  },
  serve = { ["commandcode-whoami"] = "commandcode-whoami.json", commandcode = "commandcode.json" },
})
answer = kernel_run(asked.quota.program, pi_keys)
assert_no_secret(pi_keys, answer)
rows = rows_by_provider(quota.parse(answer, os.time(), 30))
assert(rows.mimo and rows.mimo.note == "no quota API", "a MiMo api_key in Pi is not read")
sent(pi_keys, "commandcode-whoami", "Bearer " .. SECRETS.commandcode_pi .. '"')
assert(
  not read(pi_keys.log .. "/commandcode-whoami.config"):find("stale", 1, true),
  "a Command Code oauth entry sent its key field"
)
local cn = scenario("mmx-cn", {
  files = { [".mmx/config.json"] = '{"region":"Cn","api_key":"' .. SECRETS.minimax_cli .. '"}' },
  serve = { ["minimax-cn"] = "minimax.json" },
})
answer = kernel_run(asked.quota.program, cn)
sent(cn, "minimax-cn", "Bearer " .. SECRETS.minimax_cli .. '"')
print("MiniMax CLI config: its own oauth token, base_url over region, region in any case")

local balance = scenario("balance", {
  env = { MINIMAX_API_KEY = SECRETS.minimax_balance },
  serve = { ["minimax-balance"] = { 200, '{"data":{"available_amount":"42.5"}}' } },
})
answer = kernel_run(asked.quota.program, balance)
assert_no_secret(balance, answer)
rows = rows_by_provider(quota.parse(answer, os.time(), 30))
assert(rows.minimax.note == "42.5 balance", "minimax balance: " .. tostring(rows.minimax.note))

local refused = scenario("refused", {
  env = {
    DEEPSEEK_API_KEY = SECRETS.deepseek,
    ELEVENLABS_API_KEY = SECRETS.elevenlabs,
    OPENROUTER_API_KEY = SECRETS.openrouter,
    MINIMAX_API_KEY = SECRETS.minimax,
    COMMANDCODE_API_KEY = SECRETS.commandcode,
  },
  files = { [".local/share/opencode/auth.json"] = OPENCODE_AUTH },
  serve = {
    deepseek = { 401, '{"error":{"message":"Authentication Fails"}}' },
    elevenlabs = { 403, '{"detail":{"status":"missing_permissions"}}' },
    openrouter = { 500, "oops" },
    minimax = { 200, '{"base_resp":{"status_code":1004,"status_msg":"login fail"}}' },
    ["commandcode-whoami"] = { 401, "{}" },
    opencode = { 200, '{"plan":"free","usage":{}}' },
  },
})
answer = kernel_run(asked.quota.program, refused)
assert_no_secret(refused, answer)
rows = rows_by_provider(quota.parse(answer, os.time(), 30))
assert(rows.deepseek.status == "auth needed", "401: " .. rows.deepseek.status)
assert(rows.elevenlabs.status == "auth needed", "403: " .. rows.elevenlabs.status)
assert(rows.openrouter.status == "http 500", "500: " .. rows.openrouter.status)
assert(rows.minimax.status == "auth needed", "1004: " .. rows.minimax.status)
assert(rows.commandcode.status == "auth needed", "whoami 401: " .. rows.commandcode.status)
assert(not read(refused.log .. "/calls"):find("commandcode\n", 1, true), "credits after a 401")
assert(rows.opencode.status == "no quota in: plan, usage", "keys: " .. rows.opencode.status)
assert(not rows.mimo, "no MiMo key, no MiMo row")
print("New providers: auth needed, http N and the keys found")
local CURSOR_DB = ".config/Cursor/User/globalStorage/state.vscdb"
local KIMI_PI = '{"kimi-coding":{"type":"oauth","access":"'
  .. SECRETS.kimi
  .. '","refresh":"r","expires":1},"kimi":{"type":"api_key","key":"wrong-entry"}}'
local KIMI_TOML = '[providers."managed:kimi-code"]\nbase_url = "https://api.kimi.ai/coding/v1/"\n\n'
  .. '[providers."managed:kimi-code".oauth]\nstorage = "file"\nkey = \'oauth/kimi-intl\'\n'
  .. 'oauth_host = "https://auth.kimi.ai" # region\n'
local DEVIN_TOML = '# devin\nwindsurf_api_key = "'
  .. SECRETS.devin_file
  .. '"\n\n[ui]\nwindsurf_api_key = "section-key-ignored"\n'
local MUSE_AUTH = '{"providers":{"meta":{"access_token":"'
  .. SECRETS.muse
  .. '","refresh_token":"r","storage":"file"}}}'

local tools = scenario("tools", {
  env = { WINDSURF_API_KEY = SECRETS.devin },
  files = {
    [CURSOR_DB] = "SQLite format 3",
    [".pi/agent/auth.json"] = KIMI_PI,
    [".config/muse/auth.json"] = MUSE_AUTH,
  },
  stub_files = {
    ["cursor-token"] = '"' .. SECRETS.cursor .. '"\n',
    ["bl-usage-token-plan.json"] = read(fixtures .. "bl.json"),
    ["higgsfield-account-status.json"] = read(fixtures .. "higgsfield-status.json"),
    ["higgsfield-account-transactions.json"] = read(fixtures .. "higgsfield-transactions.json"),
  },
  tools = { "sqlite3", "bl", "higgsfield" },
  serve = {
    ["cursor-usage"] = "cursor-usage.json",
    ["cursor-sand"] = "cursor-sand.json",
    kimi = "kimi.json",
    devin = "devin.json",
    muse = "muse.json",
  },
})
answer = kernel_run(asked.quota.program, tools)
assert(answer.status == 0, "probe failed: " .. answer.stderr)
assert_no_secret(tools, answer)
assert(not answer.stdout:find("acct_1", 1, true), "Muse's account record was relayed")
reading = quota.parse(answer, os.time(), 30)
rows = rows_by_provider(reading)
expect(
  rows.cursor,
  "included usage=60.0,auto usage=88.0,API usage=30.0,spend limit=75.0,Grok Bot=70.0",
  "cursor"
)
assert(rows.cursor.windows[1].resets_at == 1830672000, "cursor cycle end in ms")
assert(rows.cursor.windows[5].resets_at == iso("2027-12-28T00:00:00Z"), "cursor Grok Bot reset")
expect(rows.kimi, "session=75.0,week=8.0,limit 2=80.0", "kimi")
assert(rows.kimi.windows[2].resets_at == iso("2028-01-04T00:00:00Z"), "kimi week reset")
expect(rows.devin, "week=40.0,day=0.0", "devin")
assert(rows.devin.windows[1].resets_at == 1830600000, "devin week reset")
assert(rows.devin.note == "2.50 USD left", "devin note: " .. tostring(rows.devin.note))
expect(rows.alibaba, "week=65.0,qwen3-coder-plus=80.0,qwen3-max=10.0", "alibaba")
assert(rows.alibaba.windows[1].resets_at == 1830600000, "alibaba reset in ms")
expect(rows.higgsfield, "credits=75.25", "higgsfield")
assert(not rows.higgsfield.windows[1].resets_at, "a credit grant has no reset")
assert(rows.higgsfield.note == "150.5 credits", "higgsfield: " .. tostring(rows.higgsfield.note))
expect(rows.muse, "session=75.0,week=39.5", "muse")
assert(rows.muse.windows[1].resets_at == 1830000000, "muse reset")
local argv = read(tools.log .. "/argv")
assert(argv:find("sqlite3 -readonly " .. tools.home .. "/" .. CURSOR_DB, 1, true), "sqlite3 argv")
assert(argv:find("bl usage token-plan --output json", 1, true), "bl argv")
assert(argv:find("higgsfield account status --json", 1, true), "higgsfield status argv")
assert(argv:find("higgsfield account transactions --json --size 100", 1, true), "transactions")
assert(
  argv:find("from ItemTable where key = 'cursorAuth/accessToken' limit 1;", 1, true),
  "cursor sql"
)
sent(tools, "cursor-usage", "Bearer " .. SECRETS.cursor .. '"')
sent(tools, "cursor-usage", "Connect-Protocol-Version: 1")
sent(tools, "cursor-sand", "Bearer " .. SECRETS.cursor .. '"')
sent(tools, "kimi", "Bearer " .. SECRETS.kimi .. '"')
sent(tools, "devin", '\\"apiKey\\":\\"' .. SECRETS.devin .. '\\"')
assert(not read(tools.log .. "/devin.config"):find("Authorization", 1, true), "devin key in body")
sent(tools, "muse", "Bearer " .. SECRETS.muse .. '"')
sent(tools, "muse", "x-api-version: 1.0.0")
thurbox.runs.quota = answer
screen = render(pane)
for _, want in ipairs({ "cursor", "Grok Bot", "kimi", "devin", "alibaba", "150.5 credits", "muse" }) do
  assert(screen:find(want, 1, true), "screen lacks " .. want .. ":\n" .. screen)
end
local again = kernel_run(asked.quota.program, tools)
assert_no_secret(tools, again)
local _, muse_calls = read(tools.log .. "/calls"):gsub("muse\n", "")
assert(muse_calls == 1, "Muse was asked again within 300 s: " .. muse_calls)
expect(rows_by_provider(quota.parse(again, os.time(), 30)).muse, "session=75.0,week=39.5", "replay")
print("Cursor, Kimi, Devin, Alibaba, Higgsfield and Muse read; Muse's minted key stripped")

local tools_second = scenario("tools-second", {
  env = { WINDSURF_API_KEY = SECRETS.devin, META_API_KEY = SECRETS.muse },
  files = {
    [CURSOR_DB] = "SQLite format 3",
    [".config/cursor/auth.json"] = '{"accessToken":"'
      .. SECRETS.cursor_cli
      .. '","refreshToken":"r"}',
    [".pi/agent/auth.json"] = KIMI_PI,
    [".kimi-code/config.toml"] = KIMI_TOML,
    [".kimi-code/credentials/kimi-intl.json"] = '{"access_token":"'
      .. SECRETS.kimi_cli
      .. '","expires_at":1,"refresh_token":"r"}',
    [".local/share/devin/credentials.toml"] = DEVIN_TOML,
  },
  stub_files = {
    ["cursor-token"] = SECRETS.cursor .. "\n",
    ["cursor-usage.deny"] = SECRETS.cursor,
    ["kimi.deny"] = SECRETS.kimi,
    ["devin.deny"] = SECRETS.devin,
    ["higgsfield-account-status.stderr"] = "Error: Not logged in. Run higgsfield auth login\n",
    ["higgsfield-account-status.exit"] = "1",
    ["bl-usage-token-plan.stderr"] = "boom\n",
    ["bl-usage-token-plan.exit"] = "2",
  },
  tools = { "sqlite3", "bl", "higgsfield" },
  serve = {
    ["cursor-usage"] = "cursor-usage.json",
    ["kimi-ai"] = { 200, '{"usages":{"limit_7d":{"used_ratio":"0.5"}}}' },
    devin = {
      200,
      '{"userStatus":{"planStatus":{}},"planInfo":{"billingStrategy":"BILLING_STRATEGY_CREDITS"}}',
    },
    muse = { 401, '{"error":"bad token","api_key":"' .. SECRETS.muse_minted .. '"}' },
  },
})
answer = kernel_run(asked.quota.program, tools_second)
assert_no_secret(tools_second, answer)
rows = rows_by_provider(quota.parse(answer, os.time(), 30))
expect(rows.cursor, "included usage=60.0,auto usage=88.0,API usage=30.0,spend limit=75.0", "cli")
sent(tools_second, "cursor-usage", "Bearer " .. SECRETS.cursor_cli .. '"')
expect(rows.kimi, "week=50.0", "kimi code")
sent(tools_second, "kimi-ai", "Bearer " .. SECRETS.kimi_cli .. '"')
assert(rows.devin.status == "fresh" and rows.devin.note == "no quota", "devin credits plan")
sent(tools_second, "devin", '\\"apiKey\\":\\"' .. SECRETS.devin_file .. '\\"')
assert(rows.muse.status == "auth needed", "muse 401: " .. rows.muse.status)
assert(rows.higgsfield.status == "auth needed", "higgsfield: " .. rows.higgsfield.status)
assert(rows.alibaba.status == "exit 2", "bl: " .. rows.alibaba.status)
local _, status_runs = read(tools_second.log .. "/calls"):gsub("higgsfield%-account%-status\n", "")
assert(status_runs == 1, "higgsfield account status ran " .. status_runs .. " times")
assert(
  not read(tools_second.log .. "/calls"):find("transactions", 1, true),
  "after a failed status"
)
print("Second sources after a 401, the Kimi .ai region, CLI failures and Muse's refusal")

local notools = scenario("notools", {
  env = { META_API_KEY = SECRETS.muse },
  curl = false,
  files = {
    [CURSOR_DB] = "SQLite format 3",
    [".local/share/devin/credentials.toml"] = DEVIN_TOML,
  },
})
answer = kernel_run(asked.quota.program, notools)
assert_no_secret(notools, answer)
rows = rows_by_provider(quota.parse(answer, os.time(), 30))
assert(rows.cursor.status == "sqlite3 not found", "cursor: " .. rows.cursor.status)
assert(rows.devin.status == "curl not found", "devin: " .. rows.devin.status)
assert(rows.muse.status == "curl not found", "muse: " .. rows.muse.status)
assert(not rows.alibaba and not rows.higgsfield and not rows.kimi, "no CLI or key, no row")
print("A missing sqlite3 or curl is named; no CLI omits Alibaba and Higgsfield")

local edges = scenario("tool-edges", {
  env = { META_API_KEY = SECRETS.muse },
  files = {
    [".kimi-code/config.toml"] = '[providers."managed:kimi-code"]\n'
      .. 'base_url = "https://api.kimi.com/coding/v1"\n'
      .. '[providers."managed:kimi-code".oauth]\nstorage = "file"\nkey = "oauth/kimi-code"\n'
      .. 'oauth_host = "https://auth.kimi.com"\n',
    [".kimi-code/credentials/kimi-code.json"] = '{"access_token":"' .. SECRETS.kimi_cli .. '"}',
    [".config/muse/auth.json"] = MUSE_AUTH,
  },
  stub_files = { ["bl-usage-token-plan.delay"] = "30" },
  tools = { "bl" },
  serve = { kimi = { 200, '{"usages":{"limit_7d":{"used_ratio":0.2}}}' }, muse = { 403, "{}" } },
})
local edges_started = os.time()
answer = kernel_run(asked.quota.program, edges)
assert(
  os.time() - edges_started < 15,
  "a hung CLI held the run for " .. (os.time() - edges_started) .. " s"
)
assert_no_secret(edges, answer)
rows = rows_by_provider(quota.parse(answer, os.time(), 30))
expect(rows.kimi, "week=80.0", "kimi code .com")
sent(edges, "kimi", "Bearer " .. SECRETS.kimi_cli .. '"')
assert(rows.alibaba.status == "timed out", "hung bl: " .. rows.alibaba.status)
assert(rows.muse.status == "auth needed", "muse 403: " .. rows.muse.status)
local _, mints = read(edges.log .. "/calls"):gsub("muse\n", "")
assert(mints == 1, "a 403 is not sign-out evidence; Muse minted " .. mints .. " keys")

local held = scenario("muse-held", {
  env = { META_API_KEY = SECRETS.muse },
  files = { [".cache/thurbox-info-panel/muse.lock"] = os.time() .. "\n" },
  serve = { muse = "muse.json" },
})
answer = kernel_run(asked.quota.program, held)
rows = rows_by_provider(quota.parse(answer, os.time(), 30))
assert(rows.muse.status == "read deferred", "held lock: " .. rows.muse.status)
assert(read(held.log .. "/calls") == "", "Muse was asked while another read held the lock")
local corrupt = scenario("muse-corrupt", {
  env = { META_API_KEY = SECRETS.muse },
  files = { [".cache/thurbox-info-panel/muse.lock"] = "" },
  serve = { muse = "muse.json" },
})
answer = kernel_run(asked.quota.program, corrupt)
expect(
  rows_by_provider(quota.parse(answer, os.time(), 30)).muse,
  "session=75.0,week=39.5",
  "corrupt"
)
local stale = scenario("muse-stale", {
  env = { META_API_KEY = SECRETS.muse },
  files = { [".cache/thurbox-info-panel/muse.lock"] = "1\n" },
  serve = { muse = "muse.json" },
})
answer = kernel_run(asked.quota.program, stale)
assert_no_secret(stale, answer)
expect(rows_by_provider(quota.parse(answer, os.time(), 30)).muse, "session=75.0,week=39.5", "stale")
assert(
  not io.open(stale.home .. "/.cache/thurbox-info-panel/muse.lock"),
  "the Muse lock was left behind"
)
print("Kimi Code .com region, a hung CLI, Muse 403 and its read lock")

local hostile = scenario("hostile", {
  env = { CLAUDE_CODE_OAUTH_TOKEN = 'ab"cd\\ef' },
  files = { [".codex/auth.json"] = CODEX_FILE, [".config/github-copilot/apps.json"] = COPILOT_FILE },
  serve = {
    claude = { 200, '@@at 0\n@@copilot 200\n{"quota_snapshots":{}}' },
    ["codex-wham"] = "codex.json",
    copilot = "copilot.json",
  },
})
for _, key in ipairs({ "claude", "codex-wham", "copilot" }) do
  write(hostile.served .. "/" .. key .. ".delay", "3")
end
local started = os.time()
answer = kernel_run(asked.quota.program, hostile)
assert(os.time() - started < 6, "providers were read one after another")
reading = quota.parse(answer, os.time(), 30)
rows = rows_by_provider(reading)
assert(math.abs(reading.generated_at - os.time()) <= 10, "a body reset the probe's clock")
assert(rows.claude.status == "unreadable reply", "a body forged frames: " .. rows.claude.status)
expect(rows.copilot, "premium interactions=42.5", "copilot beside a forged frame")
assert(
  read(hostile.log .. "/claude.config"):find('Bearer ab\\"cd\\\\ef"', 1, true),
  "a quote or backslash in a token is not escaped for curl"
)
print("Providers read side by side; bodies cannot forge frames; tokens are escaped")

local many_ports = {}
for port = 42000, 42011 do
  many_ports[#many_ports + 1] = "l 4242 me 9u IPv4 0x0 0t0 TCP 127.0.0.1:" .. port .. " (LISTEN)"
end
local hung = scenario("hung", {
  serve = { ["agy-https"] = { 500, "{}" }, ["agy-http"] = { 500, "{}" } },
  ps = AGY_PS,
  lsof = table.concat(many_ports, "\n") .. "\n",
})
write(hung.served .. "/agy-https.delay", "1")
write(hung.served .. "/agy-http.delay", "1")
started = os.time()
answer = kernel_run(asked.quota.program, hung)
assert(os.time() - started < 13, "Antigravity ports ran past the probe's deadline")
rows = rows_by_provider(quota.parse(answer, os.time(), 30))
assert(rows.antigravity.status == "http 500", "hung ports: " .. tostring(rows.antigravity.status))
print("Antigravity stops trying ports at its deadline")

local states = scenario("states", {
  files = {
    [".claude/.credentials.json"] = CLAUDE_FILE,
    [".codex/auth.json"] = CODEX_FILE,
    [".config/github-copilot/apps.json"] = COPILOT_FILE,
  },
  serve = {
    claude = { 401, '{"type":"error","error":{"type":"authentication_error"}}' },
    ["codex-wham"] = { 403, "{}" },
    ["codex-usage"] = { 500, "oops" },
    copilot = { 200, '{"login":"octocat","sku":"free"}' },
  },
  ps = "  4300 /usr/bin/vim notes.txt\n",
})
answer = kernel_run(asked.quota.program, states)
assert_no_secret(states, answer)
rows = rows_by_provider(quota.parse(answer, os.time(), 30))
assert(rows.claude.status == "auth needed", "401: " .. tostring(rows.claude.status))
assert(rows.codex.status == "auth needed", "403 then 500: " .. tostring(rows.codex.status))
assert(rows.copilot.status == "no quota in: login, sku", "keys: " .. tostring(rows.copilot.status))
assert(not rows.antigravity, "Antigravity not running is omitted")
thurbox.runs.quota = answer
screen = render(pane)
assert(screen:find("auth needed", 1, true), "auth state not drawn:\n" .. screen)

local broken = scenario("broken", {
  files = { [".claude/.credentials.json"] = CLAUDE_FILE, [".codex/auth.json"] = CODEX_FILE },
  serve = { claude = { 502, "<html>bad gateway</html>" } },
})
answer = kernel_run(asked.quota.program, broken)
rows = rows_by_provider(quota.parse(answer, os.time(), 30))
assert(rows.claude.status == "http 502", "502: " .. tostring(rows.claude.status))
assert(rows.codex.status == "unreachable", "no answer: " .. tostring(rows.codex.status))
print("auth needed, http N, unreachable, unknown bodies and a stopped Antigravity")

local empty = scenario("empty", {})
answer = kernel_run(asked.quota.program, empty)
assert(read(empty.log .. "/argv") == "", "a provider without a credential was called")
reading = quota.parse(answer, os.time(), 30)
assert(reading.status == "ready" and #reading.rows == 0, "no credential is no row")
thurbox.runs.quota = answer
assert(render(pane):find("no configured providers", 1, true), "empty state")

local nocurl = scenario("nocurl", {
  curl = false,
  env = { DEEPSEEK_API_KEY = SECRETS.deepseek },
  files = {
    [".claude/.credentials.json"] = CLAUDE_FILE,
    [".commandcode/auth.json"] = '{"apiKey":"' .. SECRETS.commandcode .. '"}',
  },
})
answer = kernel_run(asked.quota.program, nocurl)
rows = rows_by_provider(quota.parse(answer, os.time(), 30))
assert(rows.claude.status == "curl not found", "no curl: " .. tostring(rows.claude.status))
assert(rows.deepseek.status == "curl not found", "no curl: " .. tostring(rows.deepseek.status))
assert(rows.commandcode.status == "curl not found", "no curl: " .. rows.commandcode.status)
print("No credential omits the provider; a missing curl is named")

local fake_ssh = scratch .. "/sshbin"
mkdir(fake_ssh)
write(
  fake_ssh .. "/ssh",
  '#!/bin/sh\nprintf "%s\\n" "$@" > "$SSH_ARGS"\n'
    .. 'case "$SSH_MODE" in offline) echo "ssh: connect to host: timed out" >&2; exit 255;; esac\n'
    .. 'HOME="$REMOTE_HOME" exec sh -s\n',
  "+x"
)
local remote_snapshot = snapshot({
  hosts = { { name = "local" }, { name = "mux/devbox" } },
  fleets = {
    { name = "local", transport = "local Fleet", remote = false },
    { name = "devbox", transport = "ssh me@devbox", remote = true },
    { name = "evil", transport = "ssh $(touch${IFS}pwned)", remote = true },
  },
})
pane, asked = pane_with(remote_snapshot)
local key = "quota.host:devbox"
assert(asked[key], "no quota asked for devbox")
assert(asked[key].opts.machine == "local", "a remote host is reached by a local ssh run")
local count = 0
for k in pairs(asked) do
  count = count + 1
  assert(not k:find("evil", 1, true) and not k:find("local", 1, true), "unexpected run " .. k)
end
assert(count == 2, "expected the local run and one de-duplicated host run")
local args_file = scratch .. "/ssh-args"
local function via_ssh(remote, mode)
  return "export SSH_ARGS='"
    .. args_file
    .. "' REMOTE_HOME='"
    .. remote.home
    .. "' SSH_MODE='"
    .. (mode or "")
    .. "' PATH='"
    .. fake_ssh
    .. ":"
    .. remote.bin
    .. "'; "
end
thurbox.runs.quota = kernel_run(asked.quota.program, all)
thurbox.runs[key] = kernel_run(asked[key].program, second, via_ssh(second))
assert_no_secret(second, thurbox.runs[key])
local ssh_args = read(args_file)
assert(ssh_args:find("BatchMode=yes", 1, true), "ssh must not prompt: " .. ssh_args)
assert(ssh_args:find("ConnectTimeout=10", 1, true), "ssh needs a connect timeout: " .. ssh_args)
assert(ssh_args:find("\nme@devbox\n", 1, true), "ssh destination: " .. ssh_args)
screen = render(pane)
assert(screen:find("devbox", 1, true), "remote host not labelled:\n" .. screen)
assert(not screen:find("evil", 1, true), "an unsafe destination became a host:\n" .. screen)
local _, codex = screen:gsub("codex%s+session", "")
assert(codex == 2, "expected local and remote quotas:\n" .. screen)
assert(screen:find("extra usage", 1, true), "the remote HOME's accounts are read:\n" .. screen)
assert(not io.open(scratch .. "/pwned"), "unsafe host name reached the shell")
print("Remote quota runs over ssh sh -s with the same program")

thurbox.runs[key] = kernel_run(asked[key].program, second, via_ssh(second, "offline"))
screen = render(pane)
assert(screen:find("offline", 1, true), "unreachable host not offline:\n" .. screen)
print("An unreachable host reads offline")

local WORK_TOKEN = "fixture-claude-work-SECRET"
local GONE_TOKEN = "fixture-claude-gone-SECRET"
local SIDE_TOKEN = "fixture-codex-side-SECRET"
SECRETS.claude_work, SECRETS.claude_gone, SECRETS.codex_side = WORK_TOKEN, GONE_TOKEN, SIDE_TOKEN
local codex_side_file = (CODEX_FILE:gsub(SECRETS.codex:gsub("%p", "%%%0"), SIDE_TOKEN))
assert(codex_side_file:find(SIDE_TOKEN, 1, true), "the side home holds the side token")
local function claude_file(token)
  return '{"claudeAiOauth":{"accessToken":"' .. token .. '"}}'
end
local accounts = scenario("accounts", {
  files = {
    [".claude/.credentials.json"] = CLAUDE_FILE,
    [".claude-work/.credentials.json"] = claude_file(WORK_TOKEN),
    [".claude-gone/.credentials.json"] = claude_file(GONE_TOKEN),
    [".codex/auth.json"] = CODEX_FILE,
    [".codex-side/auth.json"] = codex_side_file,
  },
  serve = { claude = "claude.json", ["codex-wham"] = "codex.json" },
  stub_files = { ["claude.deny"] = GONE_TOKEN },
})
local home = accounts.home
local function with_accounts(value)
  local world = snapshot()
  world.registry = {
    settings = {
      { plugin = "info", id = "accounts", type = "string", value = value, default = "" },
    },
  }
  return pane_with(world)
end
local declared
for _, setting in ipairs(dofile("info_panel.lua").settings or {}) do
  if setting.id == "accounts" then
    declared = setting
  end
end
assert(
  declared and declared.default == "" and declared.desc,
  "the pane declares an accounts setting"
)
local _, plain = pane_with(snapshot())
local plain_program = plain.quota.program
local _, blank_setting = with_accounts("")
assert(
  blank_setting.quota.program == plain_program,
  "an empty info.accounts must leave the program unchanged"
)
local setting = table.concat({
  "claude:default=" .. home .. "/.claude",
  "claude:work=" .. home .. "/.claude-work",
  " claude:gone=" .. home .. "/.claude-gone ",
  "claude:empty=" .. home .. "/.claude-empty",
  "claude:x$y=" .. home .. "/.claude-work",
  "claude:relative=.claude-work",
  "claude:quoted=" .. home .. '/.claude"x',
  "codex:side=" .. home .. "/.codex-side",
  "copilot:other=" .. home,
  "nonsense",
}, ";")
pane, asked = with_accounts(setting)
local program = asked.quota.program
assert(program ~= plain_program, "info.accounts did not reach the probe")
assert(not program:find("x$y", 1, true), "an unsafe account name reached the program")
assert(not program:find('claude"x', 1, true), "an unsafe home reached the program")
assert(
  program:match('^info_accounts="[^\n]*"\n(.*)$') == plain_program,
  "account lanes must run the panel's own probe behind one info_accounts line"
)
local lanes_answer = kernel_run(program, accounts)
assert_no_secret(accounts, lanes_answer)
local lanes_reading = quota.parse(lanes_answer, os.time(), 30)
assert(lanes_reading.status == "ready", tostring(lanes_reading.reason))
local lanes = {}
for _, row in ipairs(lanes_reading.rows) do
  lanes[#lanes + 1] = row.provider .. "/" .. row.account .. "=" .. tostring(row.status)
end
local got = table.concat(lanes, " ")
assert(
  got:find(
    "claude/default=fresh claude/work=fresh claude/gone=auth needed claude/empty=logged out codex/default=fresh codex/side=fresh",
    1,
    true
  ),
  "account lanes, default first, grouped by provider: " .. got
)
assert(not got:find("relative", 1, true), "a relative home became a lane: " .. got)
assert(
  not got:find("copilot/other", 1, true),
  "a provider with no home variable got a lane: " .. got
)
assert(read(accounts.log .. "/claude.config") ~= "", "the claude endpoint was not asked")
thurbox.runs.quota = lanes_answer
screen = render(pane)
for _, want in ipairs({ "· work", "· gone", "· side", "logged out" }) do
  assert(screen:find(want, 1, true), "screen lacks " .. want .. ":\n" .. screen)
end
print("info.accounts: one lane per extra credential home, default first, read by the panel's probe")

local side_denied = scenario("accounts-side-denied", {
  files = {
    [".codex/auth.json"] = CODEX_FILE,
    [".codex-side/auth.json"] = codex_side_file,
  },
  serve = { ["codex-wham"] = "codex.json" },
  stub_files = { ["codex-wham.deny"] = SIDE_TOKEN },
})
local _, side_asked = with_accounts("codex:side=" .. side_denied.home .. "/.codex-side")
local side_reading = quota.parse(kernel_run(side_asked.quota.program, side_denied), os.time(), 30)
local side_lanes = {}
for _, row in ipairs(side_reading.rows) do
  side_lanes[#side_lanes + 1] = row.provider .. "/" .. row.account .. "=" .. tostring(row.status)
end
assert(
  table.concat(side_lanes, " ") == "codex/default=fresh codex/side=auth needed",
  "the codex side lane must send its own token: " .. table.concat(side_lanes, " ")
)
local long_name = string.rep("n", 33)
local _, limits = with_accounts(table.concat({
  "claude:twice=" .. home .. "/.claude-work",
  "claude:twice=" .. home .. "/.claude-gone",
  "claude:" .. long_name .. "=" .. home .. "/.claude-work",
}, ";"))
local _, twice_count = limits.quota.program:gsub("claude|twice|", "")
assert(twice_count == 1, "a repeated account name must give one lane")
assert(
  not limits.quota.program:find(".claude-gone", 1, true),
  "the first entry of a repeated name wins"
)
assert(
  not limits.quota.program:find(long_name, 1, true),
  "a name over 32 characters must be ignored"
)
print("info.accounts: each home sends its own token; repeated and overlong names are ignored")

os.execute("rm -rf '" .. scratch .. "'")
