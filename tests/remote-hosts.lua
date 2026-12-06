-- Regression: configured hosts must be visible independently of session sharing.
-- Uses the real pane and installed interface libraries; no provider/network access.
local UI = assert(arg[1], "pass a Thurbox ui/ directory")
local PANE = arg[2] or "info_panel.lua"
package.path = UI .. "/?.lua;./?.lua;" .. package.path
for _, name in ipairs({ "quota", "format", "probe" }) do
  package.preload["thurbox-info-panel.lib." .. name] = function()
    return dofile("lib/" .. name .. ".lua")
  end
end
package.preload["thurbox-info-panel.lib.host_quota"] = function()
  return dofile("lib/host_quota.lua")
end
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
local function flatten(node, lines, width)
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
  if node.type == "text" then
    if type(node.text) == "string" then
      lines[#lines + 1] = node.text
    else
      for _, line in ipairs(node.text or {}) do
        local parts = {}
        for _, span in ipairs(line) do
          parts[#parts + 1] = span.text or ""
        end
        local value = table.concat(parts)
        assert(text.width(value) <= width - 2, "row exceeds panel width")
        lines[#lines + 1] = value
      end
    end
  end
  for _, child in ipairs(node.children or {}) do
    flatten(child, lines, width)
  end
end
local fixture = assert(io.open("tests/fixtures/several.txt"))
local report = fixture:read("a")
fixture:close()
for _, width in ipairs({ 28, 44, 80 }) do
  store = { selected = "local-session" }
  state = {}
  thurbox = {
    taken_at_ms = 1791374400000,
    sessions = {
      { id = "local-session", name = "local", status = "idle", cwd = "/work" },
      { id = "remote-session", name = "remote", host = "remote-active", cwd = "/work" },
    },
    -- Both a host with a session and hosts without any session must be listed.
    -- Session sharing is deliberately irrelevant to the configured host list.
    hosts = {
      { name = "remote-active", backend = "ssh:remote-active", platform = "posix" },
      { name = "remote-private", backend = "ssh:remote-private", platform = "windows" },
      { name = "remote-offline", backend = "ssh:remote-offline", platform = "posix" },
    },
    registry = { settings = {} },
    theme = { roles = {} },
    metrics = {},
    platform = { os = "linux" },
    runs = { quota = { state = "done", status = 0, stdout = report } },
  }
  local requests = 0
  run = function()
    requests = requests + 1
  end
  command = function() end
  local pane = dofile(PANE)
  local lines = {}
  flatten(pane.render({ width = width, height = 80 }), lines, width)
  local rendered = table.concat(lines, "\n")
  assert(rendered:find("codex", 1, true), "local quotas must be retained")
  assert(requests == 0, "render must never request work")
  for _, host in ipairs(thurbox.hosts) do
    assert(
      rendered:find(host.name, 1, true),
      "configured host missing from quota panel: " .. host.name .. " at width " .. width
    )
  end
end
print("Configured remote hosts appear at all panel widths")

-- Regression: a host configured after three others must not hide behind a
-- palette-only page. The panel scrolls, so every host's reading is in it.
state = {}
thurbox.hosts = {
  { name = "first", platform = "posix" },
  { name = "second", platform = "windows" },
  { name = "third", platform = "posix" },
  { name = "fourth", platform = "posix" },
}
for _, host in ipairs({ "first", "second", "third" }) do
  thurbox.runs["quota.host:" .. host] = { state = "failed", error = "fixture host offline" }
end
thurbox.runs["quota.host:fourth"] = {
  state = "done",
  status = 0,
  stdout = report:gsub('"percent":20', '"percent":39', 1),
}
run_forget = function() end
local later_lines = {}
flatten(dofile(PANE).render({ width = 44, height = 400 }), later_lines, 44)
local later = table.concat(later_lines, "\n")
assert(later:find("fourth", 1, true), "the fourth host is not in the panel")
assert(later:find("61%", 1, true), "the fourth host shows no quota")
run_forget = nil
print("Every configured host's quota is in the panel without paging")

-- Old cores must report a missing API honestly, even if a report with the
-- mod's future remote key happens to be present in the snapshot.
run_forget = nil
thurbox.hosts = { { name = "unsupported", platform = "posix" } }
thurbox.runs["quota.host:unsupported"] = thurbox.runs.quota
state = {}
local unsupported_lines = {}
flatten(dofile(PANE).render({ width = 80, height = 200 }), unsupported_lines, 80)
local unsupported = table.concat(unsupported_lines, "\n")
assert(unsupported:find("host quota API unavailable", 1, true), "missing core API looked available")
assert(not unsupported:find("loading", 1, true), "unsupported API pretended to fetch")
run_forget = function()
  error("render must never forget work")
end

-- Drive the actual pane's viewport with a healthy remote, stale cache,
-- missing tool, malformed report and timeout, without invoking any transport.
local host_quota = require("thurbox-info-panel.lib.host_quota")
for _, width in ipairs({ 28, 44, 80 }) do
  state = {}
  store = {}
  local function done(stdout)
    return { state = "done", status = 0, stdout = stdout }
  end
  local hosts = {
    { name = "healthy", platform = "posix" },
    { name = "offline", platform = "posix" },
    { name = "windows", platform = "windows" },
    { name = "missing", platform = "posix" },
    { name = "malformed", platform = "posix" },
    { name = "stale", platform = "posix" },
  }
  local stale_report = report:gsub("@@at 1791374400", "@@at 1791363600")
  thurbox = {
    taken_at_ms = 1791374400000,
    sessions = {},
    hosts = hosts,
    registry = { settings = {} },
    theme = { roles = {} },
    metrics = {},
    runs = {
      quota = done(report),
      [host_quota.key("healthy")] = done(report),
      [host_quota.key("offline")] = { state = "done", status = 1, timed_out = true },
      [host_quota.key("missing")] = {
        state = "done",
        status = 127,
        stderr = "sh: 1: ssh: not found",
      },
      [host_quota.key("malformed")] = done("{broken"),
      [host_quota.key("stale")] = done(stale_report),
    },
  }
  run = function()
    error("viewport operations must not ask for work")
  end
  local pane = dofile(PANE)
  local captured = {}
  for _ = 1, 200 do
    local lines = {}
    flatten(pane.render({ width = width, height = 14 }), lines, width)
    assert(#lines <= 1 + 12 + 1, "the panel title, 12 rows and the spacer exceed height 14")
    captured[#captured + 1] = table.concat(lines, "\n")
    pane.on_scroll({ up = false })
  end
  -- Repeated downward wheel ticks at the bottom must not accumulate overshoot.
  for _ = 1, 200 do
    pane.on_scroll({ up = false })
    pane.render({ width = width, height = 14 })
  end
  local bottom = {}
  flatten(pane.render({ width = width, height = 14 }), bottom, width)
  pane.on_scroll({ up = true })
  local above = {}
  flatten(pane.render({ width = width, height = 14 }), above, width)
  assert(
    table.concat(bottom, "\n") ~= table.concat(above, "\n"),
    "scroll stuck after bottom overshoot"
  )
  local all = table.concat(captured, "\n"):gsub("%s*\n%s*", " ")
  for _, want in ipairs({
    "healthy",
    "offline",
    "missing",
    "malformed",
    "stale",
    "timed out",
    "not read on Windows yet",
    "unreadable",
    "exit 127",
    "codex",
    "antigravity",
    "Opus",
    "80%",
    "90%",
    "% 3h",
  }) do
    assert(all:find(want, 1, true), "scrolled quota panel missing " .. want)
  end
  assert(not all:find("0% left", 1, true), "unknown host capacity became zero")
  -- Local and remote reports retain separate provider/account lanes.
  local _, count = all:gsub("claude", "")
  assert(count > 1, "provider identity was collapsed across hosts")
  assert(pane.pure == true)
end
print("Remote quota viewport fixtures passed: narrow scrolling, accounts, failures and stale cache")

-- The real pane must request each configured host through the core selector,
-- independently of selected/visible sessions, then render each answer identity.
state = {}
store = { selected = "remote-session" }
local configured = {
  { name = "local", platform = "posix" },
  { name = "mux/box", platform = "posix" },
  { name = "mux/session", platform = "posix" },
  { name = "mux/offline", platform = "posix" },
  { name = "mux/pending", platform = "posix" },
  { name = "vm/elsewhere", platform = "posix" },
}
local remote_report = report:gsub('"percent":20', '"percent":23', 1)
thurbox = {
  taken_at_ms = 1791374400000,
  sessions = {},
  hosts = configured,
  fleets = { { name = "local", transport = "local Fleet", remote = false } },
  runs = { [host_quota.key("retired")] = { state = "pending" } },
  registry = { settings = {} },
  theme = { roles = {} },
  metrics = {},
  platform = { os = "linux" },
}
local requested, order = {}, {}
run_forget = function(key)
  order[#order + 1] = "forget:" .. key
  thurbox.runs[key] = nil
end
run = function(key, program, opts)
  assert(
    program:find("@@at", 1, true) and not program:find("quota-axi", 1, true),
    "quota refresh runs the probe"
  )
  assert(opts.session == nil, "machine quotas must not depend on a live session")
  assert(opts.machine == "local", "Thurbox runs mod programs on this machine only")
  assert(opts.ttl >= 60 and opts.timeout <= 30)
  local host = key:match("^quota%.host:(.+)$")
  if host then
    assert(
      program:find("| ssh -o BatchMode=yes -o ConnectTimeout=10 '" .. host .. "' sh -s", 1, true),
      "a host is reached over ssh"
    )
  end
  requested[key] = host or "local"
  order[#order + 1] = "run:" .. key
  if not host then
    thurbox.runs[key] = { state = "done", status = 0, stdout = report }
  elseif host == "box" or host == "session" then
    thurbox.runs[key] = { state = "done", status = 0, stdout = remote_report }
  elseif host == "offline" then
    thurbox.runs[key] = { state = "done", status = 255, stderr = "ssh: connect to host offline" }
  elseif host == "pending" then
    thurbox.runs[key] = { state = "pending" }
  else
    error("unexpected host " .. host)
  end
end
local adapter_pane = dofile(PANE)
adapter_pane.on_action("info.quota.refresh")
assert(requested.quota == "local", "local quota fetch missing without sessions")
assert(not requested[host_quota.key("local")], "the local place is not a remote host")
assert(not requested[host_quota.key("elsewhere")], "only mux places are reached over ssh")
for _, host in ipairs({ "box", "session", "offline", "pending" }) do
  assert(requested[host_quota.key(host)] == host, "configured host was not fetched: " .. host)
end
assert(
  order[1] == "forget:" .. host_quota.key("retired"),
  "retired snapshot keys must be forgotten before asks"
)
local combined = {}
for _ = 1, 200 do
  local lines = {}
  flatten(adapter_pane.render({ width = 44, height = 14 }), lines, 44)
  combined[#combined + 1] = table.concat(lines, "\n")
  adapter_pane.on_scroll({ up = false })
end
local result = table.concat(combined, "\n"):gsub("%s*\n%s*", " ")
assert(
  result:find("77%", 1, true) and result:find("80%", 1, true),
  "host readings were substituted or pooled"
)
assert(result:find("offline", 1, true) and result:find("checking", 1, true))
-- A VM rebuild loses private state; queued and cached obsolete answers still retire.
thurbox.hosts = { configured[1], configured[2] }
requested, order = {}, {}
adapter_pane = dofile(PANE)
adapter_pane.on_event("interface.reloaded")
assert(not thurbox.runs[host_quota.key("pending")], "reload leaked an obsolete pending host key")
assert(not thurbox.runs[host_quota.key("session")], "reload leaked an obsolete cached host key")
assert(requested.quota == "local" and requested[host_quota.key("box")] == "box")
-- On a core with the selector the local quota needs no session: with none
-- open and no answer yet it is loading, never "needs a local session".
thurbox.sessions, thurbox.runs, store = {}, {}, {}
local sessionless = {}
flatten(dofile(PANE).render({ width = 44, height = 200 }), sessionless, 44)
local sessionless_text = table.concat(sessionless, "\n")
assert(
  not sessionless_text:find("needs a local session", 1, true),
  "the selector core still demanded a local session"
)
assert(sessionless_text:find("loading", 1, true), "sessionless local quota was not pending")
-- A core from before Fleet keeps its own host transport.
thurbox.fleets = nil
thurbox.hosts = {
  { name = "wsl-box", platform = "posix" },
  { name = "win-box", platform = "windows" },
}
local legacy = {}
run = function(key, program, opts)
  legacy[key] = { program = program, machine = opts.machine }
end
dofile(PANE).on_action("info.quota.refresh")
local posix_host = legacy[host_quota.key("wsl-box")]
assert(posix_host.machine == "host:wsl-box", "a pre-Fleet host keeps the core transport")
assert(posix_host.program == host_quota.PROBE, "a pre-Fleet POSIX host runs the probe")
assert(not legacy[host_quota.key("win-box")], "a Windows host is not read until its probe exists")
print("Panel host adapter passed: ssh per host, no sessions, distinct readings, reload retirement")
