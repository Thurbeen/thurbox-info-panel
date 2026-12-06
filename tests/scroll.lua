-- Regression: the WHOLE panel scrolls, so every section stays reachable in a
-- short or narrow column. Uses the real pane and installed interface libraries.
local UI = assert(arg[1], "pass a Thurbox ui/ directory")
local PANE = arg[2] or "info_panel.lua"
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
    if utf8.len(s) <= n then
      return s
    end
    return s:sub(1, (utf8.offset(s, math.max(1, n)) or 1) - 1) .. "…"
  end,
  pad = function(s, n)
    return s .. string.rep(" ", math.max(0, n - utf8.len(s)))
  end,
}

local function flatten(node, lines)
  if node.frame and type(node.frame.title) == "table" then
    local parts = {}
    for _, span in ipairs(node.frame.title) do
      parts[#parts + 1] = span.text or ""
    end
    lines[#lines + 1] = "[" .. table.concat(parts) .. "]"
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
        lines[#lines + 1] = table.concat(parts)
      end
    end
  end
  for _, child in ipairs(node.children or {}) do
    flatten(child, lines)
  end
  return lines
end

local function body_of(node)
  if node.type == "box" and node.above ~= nil then
    return node
  end
  for _, child in ipairs(node.children or {}) do
    local found = body_of(child)
    if found then
      return found
    end
  end
end

local function read(path)
  local file = assert(io.open(path))
  local body = file:read("a")
  file:close()
  return body
end
local report = read("tests/fixtures/several.txt")
local function done(stdout)
  return { state = "done", status = 0, stdout = stdout }
end

local SESSION = "s1"
local function snapshot()
  return {
    taken_at_ms = 1791374400000,
    registry = { settings = {} },
    theme = { roles = {} },
    platform = { os = "linux" },
    sessions = {
      {
        id = SESSION,
        name = "fix-osc52-tmux",
        agent = "claude",
        status = "working",
        repo = "thurbox",
        branch = "fix/osc52",
        base_branch = "main",
        repos = { "thurbox", "website", "docs-site" },
        activity = "Editing src/agent/transport.rs and running the control-mode probe",
        notification = "Claude needs approval to run a push",
        git = {
          files = 7,
          insertions = 214,
          deletions = 38,
          untracked = 3,
          dirty = true,
          ahead = 2,
          behind = 1,
        },
      },
    },
    metrics = {
      system = { cpu_percent = 63.4, memory_used = 15603 * 1048576, memory_total = 32017 * 1048576 },
      sessions = {
        [SESSION] = {
          cpu_percent = 187.5,
          memory_bytes = 812 * 1048576,
          agent = {
            model = "Opus 5",
            cost_usd = 0.83,
            context_window = 200000,
            context_used_percent = 71,
          },
        },
      },
    },
    hosts = {
      { name = "first-host", platform = "posix" },
      { name = "second-host", platform = "windows" },
      { name = "third-host", platform = "posix" },
    },
    runs = {
      quota = done(report),
      ["quota.host:first-host"] = done(report),
      ["quota.host:second-host"] = { state = "failed", error = "fixture host unavailable" },
      ["quota.host:third-host"] = done(report),
    },
    automations = {
      {
        id = 1,
        name = "shepherd-tick",
        schedule = "*/10 * * * *",
        enabled = true,
        last_outcome = "ok",
        runs = {},
      },
      { id = 2, name = "last-automation", schedule = "0 3 * * 1", enabled = true, runs = {} },
    },
  }
end

run = function()
  error("viewport operations must not ask for work")
end
run_forget = function()
  error("viewport operations must not forget work")
end
command = function() end

local function content(pane, width, height)
  local rows, lines = 0, {}
  for _, child in ipairs(body_of(pane.render({ width = width, height = height })).children) do
    rows = rows + (child.len or 0)
    flatten(child, lines)
  end
  while #lines > 0 and lines[#lines]:match("^%s*$") do
    lines[#lines] = nil
  end
  return lines, rows
end

local function frame(pane, width, height)
  local lines, rows = content(pane, width, height)
  assert(rows <= height - 2, "viewport drew " .. rows .. " rows at height " .. height)
  return lines
end

local function unframed(line)
  line = line:gsub("^%[(.*)%]$", "%1"):gsub("[╭╮╰╯│]", " "):gsub("─+", " ")
  return (line:match("^%s*(.-)%s*$"))
end

local function sweep(pane, width, height, down, up, label)
  local all = content(pane, width, 10000)
  local seen, previous, steady = {}, nil, 0
  for _ = 1, #all * 4 + 10 do
    local lines = frame(pane, width, height)
    for _, line in ipairs(lines) do
      seen[#seen + 1] = unframed(line)
    end
    local key = table.concat(lines, "\n")
    steady = key == previous and steady + 1 or 0
    if steady >= 2 then
      break
    end
    previous = key
    down()
  end
  for i, line in ipairs(all) do
    assert(
      table.concat(seen, "\n"):find(unframed(line):match("^%s*(.-)%s*$"), 1, true),
      string.format("%s skipped line %d/%d at %dx%d: %q", label, i, #all, width, height, line)
    )
  end
  frame(pane, width, height)
  local body = body_of(pane.render({ width = width, height = height }))
  assert(body.below == 0, label .. " never reached the last component")
  local bottom = frame(pane, width, height)
  assert(
    height < 5 or unframed(bottom[#bottom]) == unframed(all[#all]),
    label .. " never drew the last line"
  )
  for _ = 1, #all * 4 + 10 do
    up()
  end
  local top = frame(pane, width, height)
  assert(
    unframed(top[1]):find(unframed(all[1]), 1, true) == 1,
    label .. " never returned to the first component"
  )
  return all
end

for _, width in ipairs({ 28, 36, 44 }) do
  for _, height in ipairs({ 3, 4, 6, 9, 14 }) do
    thurbox, store, state = snapshot(), { selected = SESSION }, {}
    local pane = dofile(PANE)
    local all = sweep(pane, width, height, function()
      assert(pane.on_scroll({ up = false }) == true, "wheel down was declined")
    end, function()
      assert(pane.on_scroll({ up = true }) == true, "wheel up was declined")
    end, "wheel")
    local cards = 0
    for _, line in ipairs(all) do
      cards = cards + (line:find("^%[") and 1 or 0)
    end
    assert(cards >= 5, "cards vanished from the panel: " .. cards)
    for _, want in ipairs({ "fix-osc52-tmux", "QUOTA", "third-host", "AUTOMATIONS" }) do
      assert(
        table.concat(all, "\n"):find(want, 1, true),
        "mixed content lacks " .. want .. " at width " .. width
      )
    end

    -- Without a mouse: palette actions page through the same content.
    state = {}
    pane = dofile(PANE)
    sweep(pane, width, height, function()
      assert(pane.on_action("info.scroll.down") == true, "scroll down action missing")
    end, function()
      assert(pane.on_action("info.scroll.up") == true, "scroll up action missing")
    end, "keyboard")
  end
end
print("Whole-panel scroll passed: wheel and actions reach every line at 28-44 columns, 3-14 rows")

-- The actions are palette commands, never default global keys.
thurbox, store, state = snapshot(), { selected = SESSION }, {}
local pane = dofile(PANE)
local declared = {}
for _, entry in ipairs(pane.commands) do
  declared[entry.action] = true
end
assert(
  declared["info.scroll.down"] and declared["info.scroll.up"],
  "scroll actions not in the palette"
)
for _, key in ipairs(pane.keys) do
  assert(not key.action:find("scroll", 1, true), "scroll took a global key: " .. key.key)
end
assert(pane.focusable == false, "scrolling must not make the readout take focus")
-- One palette page moves by the viewport less one line of context, measured
-- by the render before it, at every short height.
local function at(subject, width, height)
  return body_of(subject.render({ width = width, height = height }))
end
for _, h in ipairs({ 5, 8, 14 }) do
  state = {}
  local before = at(pane, 36, h).above
  pane.on_action("info.scroll.down")
  local after = at(pane, 36, h).above
  assert(
    after - before == h - 3,
    string.format("a page at height %d moved %d lines", h, after - before)
  )
end
-- The kernel offers the wheel only to a hit target. A pane that cannot take
-- focus is not one by its rect alone, so its body must carry an identity.
assert(pane.render({ width = 36, height = 8 }).id, "the wheel cannot find an unidentified pane")

-- Clamp: at the bottom, content that shrinks must still fill the viewport
-- with its own last lines instead of leaving it blank or stale.
local width, height = 36, 8
for _ = 1, 500 do
  pane.on_scroll({ up = false })
  pane.render({ width = width, height = height })
end
thurbox.hosts = { thurbox.hosts[1] }
thurbox.automations = {}
local _, total = content(pane, width, 10000)
local _, rows = content(pane, width, height)
assert(rows == height - 2, "shrunk content left the viewport partly blank")
assert(at(pane, width, height).below == 0, "shrunk content did not clamp to its new end")
local last_offset = at(pane, width, height).above
pane.on_scroll({ up = true })
assert(
  at(pane, width, height).above == last_offset - 1,
  "scroll kept overshoot from the longer content"
)
local _, tall = content(pane, width, 20)
assert(tall == math.min(18, total), "taller viewport did not fill")
assert(at(pane, width, 10000).above == 0, "content that fits did not start at the top")

local function counts(h)
  local overlay = pane.render({ width = width, height = h }).frame.overlay
  local function joined(spans)
    local out = ""
    for _, span in ipairs(spans or {}) do
      out = out .. span.text
    end
    return out
  end
  return joined(overlay.top_right), joined(overlay.bottom_right)
end
local function marks(h)
  local top, bottom = counts(h)
  return top:find("▲", 1, true) ~= nil, bottom:find("▼", 1, true) ~= nil
end
local up, down = marks(10000)
assert(not up and not down, "content that fits gained a scroll marker")
pane.on_scroll({ up = true })
state.info_scroll = 0
up, down = marks(height)
assert(not up and down, "top of long content lacks the more-below count")
pane.on_scroll({ up = false })
up, down = marks(height)
assert(up and down, "middle of long content lacks both counts")
for _ = 1, 500 do
  pane.on_scroll({ up = false })
end
up, down = marks(height)
assert(up and not down, "bottom of long content lacks the more-above count")

-- Empty state at the smallest height: still renders, and scrolling is inert.
thurbox, store, state = { taken_at_ms = 0, sessions = {}, metrics = {}, runs = {} }, {}, {}
pane = dofile(PANE)
for _, h in ipairs({ 1, 2, 3 }) do
  pane.render({ width = 28, height = h })
  pane.on_scroll({ up = false })
  pane.on_action("info.scroll.down")
end
print("Whole-panel scroll clamp passed: shrink, overshoot, grow, fit, empty and minimal heights")
