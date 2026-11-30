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
  https://127.0.0.1:*) key=agy-https ;;
  http://127.0.0.1:*) key=agy-http ;;
  *) key=unknown ;;
esac
printf "%s\n" "$*" >> "$STUB_LOG/argv"
cat > "$STUB_LOG/$key.config"
printf "%s\n" "$key" >> "$STUB_LOG/calls"
[ -f "$STUB_FIXTURES/$key.delay" ] && sleep "$(cat "$STUB_FIXTURES/$key.delay")"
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
  local stubs = { ps = STUB_PS, lsof = STUB_LSOF }
  if spec.curl ~= false then
    stubs.curl = STUB_CURL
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
  local seen = { argv = read(s.log .. "/argv"), ps = read(s.log .. "/ps") }
  seen.stdout, seen.stderr = answer.stdout, answer.stderr
  for where, content in pairs(seen) do
    for name, secret in pairs(SECRETS) do
      assert(not content:find(secret, 1, true), name .. " token leaked into " .. where)
    end
  end
end

local function flatten(node, lines)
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
assert(not asked.quota.program:find("quota-axi", 1, true), "the program still runs quota-axi")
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
for _, want in ipairs({ "claude", "codex", "copilot", "antigravity", "Opus week", "33%" }) do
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
  files = { [".claude/.credentials.json"] = CLAUDE_FILE },
})
answer = kernel_run(asked.quota.program, nocurl)
rows = rows_by_provider(quota.parse(answer, os.time(), 30))
assert(rows.claude.status == "curl not found", "no curl: " .. tostring(rows.claude.status))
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
local _, codex = screen:gsub("codex", "")
assert(codex == 2, "expected local and remote quotas:\n" .. screen)
assert(screen:find("extra usage", 1, true), "the remote HOME's accounts are read:\n" .. screen)
assert(not io.open(scratch .. "/pwned"), "unsafe host name reached the shell")
print("Remote quota runs over ssh sh -s with the same program")

thurbox.runs[key] = kernel_run(asked[key].program, second, via_ssh(second, "offline"))
screen = render(pane)
assert(screen:find("offline", 1, true), "unreachable host not offline:\n" .. screen)
print("An unreachable host reads offline")

os.execute("rm -rf '" .. scratch .. "'")
