local UI = assert(arg[1], "pass a Thurbox ui/ directory")
state = {}
package.path = UI .. "/?.lua;./?.lua;" .. package.path
for _, name in ipairs({ "quota", "format", "host_quota", "probe" }) do
  package.preload["thurbox-info-panel.lib." .. name] = function()
    return dofile("lib/" .. name .. ".lua")
  end
end
text = {
  width = function(s)
    return utf8.len(s)
  end,
  truncate = function(s, n)
    return utf8.len(s) <= n and s or s:sub(1, utf8.offset(s, n) - 1) .. "…"
  end,
  pad = function(s, n)
    return s .. string.rep(" ", math.max(0, n - utf8.len(s)))
  end,
}

local function flatten(node, out)
  if node.type == "text" and type(node.text) == "table" then
    for _, line in ipairs(node.text) do
      local parts = {}
      for _, span in ipairs(line) do
        parts[#parts + 1] = span.text or ""
      end
      out[#out + 1] = table.concat(parts)
    end
  end
  for _, child in ipairs(node.children or {}) do
    flatten(child, out)
  end
  return out
end

local function snapshot(mods)
  store = { selected = "demo" }
  thurbox = {
    taken_at_ms = 1791374400000,
    mods = mods,
    registry = { settings = {}, keys = { { key = "f2", action = "info.toggle" } } },
    theme = { roles = {} },
    hosts = { { name = "local", detail = "this machine (mux)", backend = "" } },
    sessions = {
      {
        id = "demo",
        name = "fix-osc52",
        agent = "claude",
        status = "working",
        place = "local",
        cwd = "/w",
        repo = "thurbox",
        branch = "fix/osc52",
        repos = { "/w/thurbox", "/w/website" },
        base_branch = "main",
        activity = "Editing src/osc.rs",
        git = {
          files = 4,
          insertions = 41,
          deletions = 12,
          dirty = true,
          untracked = 2,
          ahead = 1,
          behind = 0,
        },
      },
    },
    metrics = {
      system = { cpu_percent = 37, memory_used = 14 * 2 ^ 30, memory_total = 31 * 2 ^ 30 },
      sessions = {
        demo = {
          cpu_percent = 188,
          memory_bytes = 412 * 2 ^ 20,
          agent = {
            model = "opus",
            cli_version = "2.1.3",
            cost_usd = 0.42,
            duration_ms = 720000,
            input_tokens = 12000,
            output_tokens = 3000,
            context_used_percent = 72,
            context_window = 200000,
            lines_added = 41,
            lines_removed = 12,
          },
        },
      },
    },
  }
  run = nil
end

local LABELS = {
  "agent",
  "place",
  "activity",
  "repo",
  "base",
  "diff",
  "sync",
  "cpu",
  "mem",
  "cost",
  "time",
  "tokens",
  "ctx",
  "lines",
}

local function render(mods, width)
  snapshot(mods)
  local tree = dofile("info_panel.lua").render({ width = width, height = 200 })
  return flatten(tree, {}), tree
end

local function find(lines, pattern)
  for _, line in ipairs(lines) do
    if line:find(pattern) then
      return line
    end
  end
end

local failures = 0
local function check(name, fn)
  local ok, err = pcall(fn)
  if not ok then
    failures = failures + 1
    print("FAIL " .. name .. ": " .. tostring(err))
  end
end

for _, width in ipairs({ 44, 60, 80 }) do
  check("labels align @" .. width, function()
    local lines = render({}, width)
    for _, label in ipairs(LABELS) do
      local line = assert(find(lines, "^  " .. label .. " "), "missing row " .. label)
      local value = line:find("%S", #label + 3)
      assert(value == 13, label .. " value starts at column " .. value .. ": " .. line)
    end
  end)
  check("headers @" .. width, function()
    local lines = render({}, width)
    assert(find(lines, "^  %S+ fix%-osc52 · working ─"), "session header with its state")
    assert(find(lines, "^  AGENT · opus v2%.1%.3 ─"), "agent header")
    assert(find(lines, "^  SYSTEM ─"), "system header")
    assert(find(lines, "^  QUOTA LEFT"), "quota header")
  end)
end

check("what the modeline shows steps aside", function()
  local lines = render({ { name = "modeline", state = "drawn" } }, 60)
  assert(not find(lines, "SYSTEM"), "system section beside a modeline")
  assert(not find(lines, "^  cost "), "cost beside a modeline")
  assert(not find(lines, "^  sync "), "ahead/behind beside a modeline")
  assert(not find(lines, "fix/osc52"), "primary repo and branch beside a modeline")
  assert(not find(lines, "opus"), "model beside a modeline")
  assert(find(lines, "^  AGENT · v2%.1%.3 ─"), "version stays in the agent header")
  assert(find(lines, "^  repo +/w/website"), "extra repositories stay")
  assert(find(lines, "^  diff +2 untracked"), "untracked files stay")
  assert(find(lines, "^  ctx .* 72%%  144%.0k/200%.0k"), "context detail stays")
  assert(find(lines, "^  place +this machine"), "place detail stays")
  assert(find(lines, "^  cpu +188%%  1%.9 cores"), "the session's own cpu stays")
end)

check("a failed modeline does not hide anything", function()
  local lines = render({ { name = "modeline", state = "failed", error = "boom" } }, 60)
  assert(find(lines, "^  SYSTEM ─"), "system section hidden by a broken modeline")
end)

check("key hint on the bottom border", function()
  local _, tree = render({}, 60)
  local hint = assert(tree.frame.overlay.bottom_left, "no hint")
  local textual = ""
  for _, span in ipairs(hint) do
    textual = textual .. span.text
  end
  assert(textual:find("F2 hide", 1, true), textual)
end)

assert(failures == 0, failures .. " look cases failed")
print("Look cases passed: aligned labels, headers, modeline hand-off, key hint")
