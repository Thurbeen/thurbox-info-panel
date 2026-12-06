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

local function spans_text(spans)
  local out = {}
  for _, span in ipairs(type(spans) == "table" and spans or {}) do
    out[#out + 1] = span.text or ""
  end
  return table.concat(out)
end

local function flatten(node, out, titles)
  if node.frame and node.frame.title then
    titles[#titles + 1] = spans_text(node.frame.title)
  end
  if node.type == "text" and type(node.text) == "table" then
    for _, line in ipairs(node.text) do
      out[#out + 1] = spans_text(line)
    end
  end
  for _, child in ipairs(node.children or {}) do
    flatten(child, out, titles)
  end
  return out, titles
end

local SEVERAL = io.open("tests/fixtures/several.txt"):read("a")

local function snapshot(lean)
  store = { selected = "demo" }
  thurbox = {
    taken_at_ms = 1791374400000,
    registry = {
      settings = {
        { plugin = "info", id = "lean", type = "boolean", value = lean == true, default = false },
      },
      keys = { { key = "f2", action = "info.toggle" } },
    },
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
            lines_added = 7,
            lines_removed = 3,
          },
        },
      },
    },
  }
  thurbox.runs = { quota = { state = "done", status = 0, ok = true, stdout = SEVERAL } }
  run = function() end
  return thurbox
end

local function render(lean, width, height)
  snapshot(lean)
  local pane = dofile("info_panel.lua")
  local tree = pane.render({ width = width, height = height or 200 })
  local lines, titles = flatten(tree, {}, {})
  return lines, titles, tree
end

local function find(lines, pattern)
  for _, line in ipairs(lines) do
    if line:find(pattern) then
      return line
    end
  end
end

local function has_title(titles, pattern)
  for _, title in ipairs(titles) do
    if title:find(pattern) then
      return title
    end
  end
end

local failures = 0
local function check(name, fn)
  local ok, err = pcall(fn)
  run_forget, state = nil, {}
  if not ok then
    failures = failures + 1
    print("FAIL " .. name .. ": " .. tostring(err))
  end
end

for _, width in ipairs({ 38, 44, 56 }) do
  check("session card @" .. width, function()
    local lines, titles = render(nil, width)
    assert(has_title(titles, "fix%-osc52"), "session card titled by the session")
    assert(find(lines, "claude"), "agent inside the session card")
    assert(
      find(lines, "thurbox/fix/osc52") or find(lines, "thurbox"),
      "repo inside the session card"
    )
    assert(find(lines, "%+41 −12"), "diff inside the session card")
  end)
  check("tiles @" .. width, function()
    local _, titles = render(nil, width)
    for _, tile in ipairs({ "ctx", "cost", "tokens" }) do
      assert(has_title(titles, "^ ?" .. tile .. " ?$"), "tile " .. tile)
    end
    assert(has_title(titles, "^ ?cpu ?$") and has_title(titles, "^ ?mem ?$"), "machine tiles")
  end)
  check("one line per quota window @" .. width, function()
    local lines, titles = render(nil, width)
    assert(has_title(titles, "QUOTA"), "quota card")
    assert(find(lines, "claude .*%d+%%"), "provider and its first window on one line")
    local windows = 0
    for _, line in ipairs(lines) do
      if line:find("%d%%") and line:find("[▰▱]") then
        windows = windows + 1
      end
    end
    assert(windows >= 8, "a gauge line per window, got " .. windows)
  end)
end

check("fits a 38x61 column without scrolling", function()
  local _, _, tree = render(nil, 38, 61)
  assert(
    not spans_text(tree.frame.overlay.bottom_right):find("▼", 1, true),
    "needed scrolling at 38x61"
  )
end)

check("lean leaves out what a status line shows", function()
  local lines, titles = render(true, 38)
  assert(not has_title(titles, "^ ?cpu ?$"), "machine tiles in lean")
  assert(not has_title(titles, "^ ?cost ?$"), "cost tile in lean")
  assert(has_title(titles, "^ ?time ?$"), "time takes the cost tile's place")
  assert(not find(lines, "%+41"), "diff in lean")
  assert(find(lines, "2 untracked"), "untracked stays")
  assert(has_title(titles, "QUOTA"), "quota stays")
end)

check("lean is off by default", function()
  local _, titles = render(nil, 38)
  assert(has_title(titles, "^ ?cpu ?$"), "machine tiles hidden without lean")
  local declared
  for _, setting in ipairs(dofile("info_panel.lua").settings or {}) do
    if setting.id == "lean" then
      declared = setting
    end
  end
  assert(
    declared and declared.default == false and declared.desc,
    "the pane declares a lean setting"
  )
end)

local function overflows(node, room, out)
  if node.frame and node.frame.title then
    local title = spans_text(node.frame.title)
    local right = spans_text((node.frame.overlay or {}).top_right)
    if text.width(title) + text.width(right) > room then
      out[#out + 1] = title .. right .. " in " .. room
    end
    room = room - 2
  end
  if node.type == "text" and type(node.text) == "table" then
    for _, line in ipairs(node.text) do
      local s = spans_text(line)
      if text.width(s) > room then
        out[#out + 1] = string.format("%q in %d", s, room)
      end
    end
  end
  local children = node.children or {}
  if node.axis == "horizontal" then
    local left = room
    for i, child in ipairs(children) do
      local cols = child.len or math.floor(left / (#children - i + 1))
      overflows(child, cols, out)
      left = left - cols
    end
  else
    for _, child in ipairs(children) do
      overflows(child, room, out)
    end
  end
  return out
end

check("every line fits its own card at 19-80 columns, big numbers", function()
  for width = 19, 80 do
    for _, lean in ipairs({ false, true }) do
      local world = snapshot(lean)
      local agent = world.metrics.sessions.demo.agent
      agent.input_tokens, agent.output_tokens = 285000, 12000
      agent.lines_added, agent.lines_removed = 1234, 567
      agent.api_duration_ms = 4521000
      world.sessions[1].base_branch = "release/2026-12-hotfix-for-osc52"
      world.automations = {
        { name = "renovate-weekly", schedule = "0 3 * * 1", enabled = true },
        { name = "tick", schedule = "*/10 * * * *", enabled = true },
      }
      local pane = dofile("info_panel.lua")
      local tree = pane.render({ width = width, height = 400 })
      local bad = overflows(tree, width, {})
      assert(#bad == 0, "width " .. width .. ": " .. table.concat(bad, "; "))
    end
  end
end)

check("agent numbers stay whole at narrow widths", function()
  for width = 19, 30 do
    local lines = render(nil, width)
    local at = " @" .. width
    assert(find(lines, "72%%"), "ctx lost" .. at)
    assert(find(lines, "%$0%.42"), "cost lost" .. at)
    assert(find(lines, "12k↓"), "tokens lost" .. at)
    local ctx = find(lines, "72%%")
    assert(not ctx:find("▰") or ctx:find("▱"), "a 72% gauge drawn full" .. at .. ": " .. ctx)
    local added = find(lines, "%+7")
    assert(not added or added:find("−3"), "lines added without removed" .. at .. ": " .. added)
  end
end)

check("no providers and no session fit a 19-column panel", function()
  local world = snapshot(false)
  store = { selected = "none" }
  world.runs.quota.stdout = "@@at 1791374400\n"
  local tree = dofile("info_panel.lua").render({ width = 19, height = 200 })
  local bad = overflows(tree, 19, {})
  assert(#bad == 0, table.concat(bad, "; "))
end)

check("account lanes read by name under their provider at 28-56 columns", function()
  local claude = SEVERAL:match("\n@@claude 200\n(:[^\n]*)")
  local extra = "@@claude@work 200\n" .. claude .. "\n@@claude@spare nologin\n:\n"
  for _, width in ipairs({ 28, 38, 56 }) do
    local world = snapshot(false)
    world.runs.quota.stdout = SEVERAL .. extra
    local lines = flatten(dofile("info_panel.lua").render({ width = width, height = 200 }), {}, {})
    assert(find(lines, "· work"), "the work lane is not named at " .. width)
    local spare = find(lines, "· spare")
    assert(spare, "the spare lane is not named at " .. width)
    assert(spare:find("logged out", 1, true) or find(lines, "logged out"), "spare reads logged out")
  end
end)

local LONG_ACCOUNT = "a-much-longer-account-name"

local function inner_width_of(width)
  return math.max(1, width - 2)
end

local function layout_faults(node, room, out, where)
  if node.frame and node.frame.title then
    room = room - 2
    where = spans_text(node.frame.title)
  end
  if node.type == "text" and type(node.text) == "table" and where then
    for _, spans in ipairs(node.text) do
      local s = spans_text(spans)
      if s:find("^[╭╰]") then
        s = ""
      elseif s:find("^│") then
        for segment in s:gmatch("│([^│]+)") do
          if segment:find("%S") and not segment:find("^ .* $") then
            out[#out + 1] =
              string.format("%s: drawn card line %q has a glyph on a border", where, s)
          end
        end
        s = ""
      end
      if s:find("%S") then
        if s:sub(1, 1) ~= " " then
          out[#out + 1] = string.format("%s: %q has no left margin", where, s)
        end
        if text.width(s) > room - 1 then
          out[#out + 1] = string.format("%s: %q leaves no right margin in %d", where, s, room)
        end
      end
    end
  end
  local children = node.children or {}
  if node.axis == "horizontal" then
    local sum = 0
    for _, child in ipairs(children) do
      sum = sum + (child.len or 0)
    end
    if sum ~= room then
      out[#out + 1] = string.format("a row of tiles spans %d of %d columns", sum, room)
    end
    for _, child in ipairs(children) do
      layout_faults(child, child.len or room, out, where)
    end
  else
    for _, child in ipairs(children) do
      layout_faults(child, room, out, where)
    end
  end
  return out
end

local function cut_words(node, out, inside)
  local title = node.frame and node.frame.title and spans_text(node.frame.title)
  if title and not inside and not title:find("fix-osc52", 1, true) then
    inside = true
    if title:find("…", 1, true) then
      out[#out + 1] = string.format("title %q is cut", title)
    end
  end
  if node.type == "text" and type(node.text) == "table" and inside then
    for _, spans in ipairs(node.text) do
      local s = spans_text(spans):gsub("· [%w-]*…", function(cut)
        return LONG_ACCOUNT:find(cut:sub(4, -4), 1, true) == 1 and "" or cut
      end)
      if s:find("…", 1, true) then
        out[#out + 1] = string.format("%q cuts a word", s)
      end
    end
  end
  for _, child in ipairs(node.children or {}) do
    cut_words(child, out, inside)
  end
  return out
end

local REMOTE = "build-box"
local function layout_world(lean, accounts, remote)
  local world = snapshot(lean)
  if accounts then
    local claude = SEVERAL:match("\n@@claude 200\n(:[^\n]*)")
    world.runs.quota.stdout = SEVERAL
      .. "@@claude@work 200\n"
      .. claude
      .. "\n@@claude@"
      .. LONG_ACCOUNT
      .. " nologin\n:\n"
  end
  if remote then
    world.hosts[#world.hosts + 1] = { name = REMOTE, detail = "ssh build@build-box", backend = "" }
    world.runs["quota.host:" .. REMOTE] =
      { state = "done", status = 0, ok = true, stdout = SEVERAL }
    run_forget = function() end
  else
    run_forget = nil
  end
  local agent = world.metrics.sessions.demo.agent
  agent.input_tokens, agent.output_tokens = 285000, 12000
  agent.lines_added, agent.lines_removed = 1234, 567
  return world
end

check("a remote host card shows its quota rows", function()
  layout_world(false, false, true)
  local lines, titles = flatten(
    dofile("info_panel.lua").render({ width = 38, height = 400 }),
    {},
    {}
  )
  assert(has_title(titles, REMOTE:gsub("%p", "%%%0")), "no card for " .. REMOTE)
  local sessions = 0
  for _, s in ipairs(lines) do
    if s:find("session", 1, true) and s:find("%%") then
      sessions = sessions + 1
    end
  end
  assert(sessions >= 4, "the remote card shows no quota rows: " .. sessions)
  run_forget = nil
end)

check("agent tiles keep titles, numbers, the context size and both diff counts whole", function()
  local bad = {}
  for width = 19, 80 do
    for _, lean in ipairs({ false, true }) do
      for _, two_tiles in ipairs({ false, true }) do
        local world = layout_world(lean, false, false)
        local wants = { "285k↓ 12k↑", "+1234", "−567", "200k", "72%" }
        if two_tiles then
          local agent = world.metrics.sessions.demo.agent
          agent.input_tokens, agent.output_tokens, agent.duration_ms = nil, nil, 300000
          wants = { "200k", "72%" }
        end
        local lines = flatten(
          dofile("info_panel.lua").render({ width = width, height = 400 }),
          {},
          {}
        )
        local all = table.concat(lines, "\n")
        for _, want in ipairs(wants) do
          if not all:find(want, 1, true) then
            bad[#bad + 1] =
              string.format("w%d lean=%s two=%s lost %s", width, lean, two_tiles, want)
          end
        end
      end
    end
  end
  assert(#bad == 0, #bad .. " losses, first: " .. table.concat(bad, "\n", 1, math.min(#bad, 12)))
end)

check("the empty state keeps its margin", function()
  for width = 22, 40 do
    snapshot(false)
    store = { selected = "none" }
    local lines = flatten(dofile("info_panel.lua").render({ width = width, height = 400 }), {}, {})
    local found
    for _, s in ipairs(lines) do
      if s:find("no session", 1, true) then
        found = s
      end
    end
    assert(
      found and text.width(found) <= inner_width_of(width) - 1,
      "w" .. width .. ": " .. tostring(found)
    )
  end
end)

check("every card keeps a blank column on each side at 19-80 columns", function()
  local bad = {}
  for width = 19, 80 do
    for _, lean in ipairs({ false, true }) do
      for _, accounts in ipairs({ false, true }) do
        for _, remote in ipairs({ false, true }) do
          layout_world(lean, accounts, remote)
          local tree = dofile("info_panel.lua").render({ width = width, height = 400 })
          for _, fault in ipairs(layout_faults(tree, width, {})) do
            bad[#bad + 1] =
              string.format("w%d lean=%s acc=%s remote=%s %s", width, lean, accounts, remote, fault)
          end
        end
      end
    end
  end
  assert(#bad == 0, #bad .. " faults, first: " .. table.concat(bad, "\n", 1, math.min(#bad, 12)))
end)

check("no label, title or number is cut mid-word at 28-80 columns", function()
  local bad = {}
  for width = 28, 80 do
    for _, case in ipairs({ { false, false }, { false, true }, { true, true } }) do
      local lean, accounts = case[1], case[2]
      layout_world(lean, accounts, true)
      local tree = dofile("info_panel.lua").render({ width = width, height = 400 })
      for _, fault in ipairs(cut_words(tree, {})) do
        bad[#bad + 1] = string.format("w%d lean=%s %s", width, lean, fault)
      end
    end
  end
  assert(#bad == 0, #bad .. " cuts, first: " .. table.concat(bad, "\n", 1, math.min(#bad, 12)))
end)

check("a short panel scrolls without a card spilling out of its rows", function()
  local bad = {}
  for _, width in ipairs({ 28, 38, 56 }) do
    for height = 8, 40, 4 do
      layout_world(false, true, true)
      state = {}
      local pane = dofile("info_panel.lua")
      local seen = 0
      while true do
        local tree = pane.render({ width = width, height = height })
        local body = tree.body or (tree.children and tree.children[1]) or tree
        local rows = 0
        for _, row in ipairs(body.children or {}) do
          rows = rows + (row.len or 0)
        end
        if rows > height - 2 then
          bad[#bad + 1] = string.format(
            "w%d h%d offset %d: %d rows in %d",
            width,
            height,
            state.info_scroll or 0,
            rows,
            height - 2
          )
        end
        for _, fault in ipairs(layout_faults(tree, width, {})) do
          bad[#bad + 1] =
            string.format("w%d h%d offset %d %s", width, height, state.info_scroll or 0, fault)
        end
        for _, row in ipairs(body.children or {}) do
          local cropped = row.type == "text" and type(row.text) == "table" and row.text or {}
          for _, spans in ipairs(cropped) do
            local s = spans_text(spans)
            if
              s ~= ""
              and not s:find("^ no session")
              and text.width(s) ~= inner_width_of(width)
            then
              bad[#bad + 1] = string.format(
                "w%d h%d offset %d: cropped card line %q is not %d wide",
                width,
                height,
                state.info_scroll or 0,
                s,
                inner_width_of(width)
              )
            end
          end
        end
        local before = state.info_scroll or 0
        pane.on_scroll({ up = false })
        seen = seen + 1
        if (state.info_scroll or 0) == before or seen > 200 then
          break
        end
      end
    end
  end
  assert(#bad == 0, #bad .. " faults, first: " .. table.concat(bad, "\n", 1, math.min(#bad, 12)))
end)

local function row_cards(row)
  if row.axis then
    return row.children
  end
  return row.frame and { row } or {}
end

local function visible_rows(width, height, offset)
  state = { info_scroll = offset }
  local tree = dofile("info_panel.lua").render({ width = width, height = height })
  return tree.children[1].children
end

local function first_line(row)
  return spans_text(row and row.text and row.text[1] or {}), row and row.text and row.text[1]
end

check("a card cut by scrolling keeps its corners, bottom border and overlay", function()
  local bad = {}
  for _, width in ipairs({ 28, 38, 56 }) do
    layout_world(false, true, true)
    local start, total, full = 0, 0, visible_rows(width, 1000, 0)
    for _, row in ipairs(full) do
      total = total + (row.len or 0)
    end
    for _, row in ipairs(full) do
      local cards = row_cards(row)
      local reachable = start + (row.len or 0) - 1 <= total - (12 - 2)
      if #cards > 0 and (row.len or 0) > 2 and reachable then
        local bottom = first_line(visible_rows(width, 12, start + row.len - 1)[1])
        if not bottom:find("^╰") or select(2, bottom:gsub("╯", "")) ~= #cards then
          bad[#bad + 1] = string.format("w%d: last line of a cut card reads %q", width, bottom)
        end
        local top, spans = first_line(visible_rows(width, 3, start)[1])
        if not top:find("^╭") or select(2, top:gsub("╮", "")) ~= #cards then
          bad[#bad + 1] = string.format("w%d: first line of a cut card reads %q", width, top)
        end
        for _, card in ipairs(cards) do
          local want = spans_text(card.frame.title)
            .. spans_text((card.frame.overlay or {}).top_right)
          for piece in want:gmatch("%S+") do
            if not top:find(piece, 1, true) then
              bad[#bad + 1] = string.format("w%d: %q lacks %q", width, top, piece)
            end
          end
        end
        if not (spans and spans[1] and spans[1].style) then
          bad[#bad + 1] = string.format("w%d: a cut card border has no colour", width)
        end
      end
      start = start + (row.len or 0)
    end
  end
  state = {}
  assert(#bad == 0, #bad .. " faults, first: " .. table.concat(bad, "\n", 1, math.min(#bad, 8)))
end)

check("the provider column fits the names beside it, not one on its own line", function()
  layout_world(false, true, false)
  local lines = flatten(dofile("info_panel.lua").render({ width = 50, height = 400 }), {}, {})
  for _, s in ipairs(lines) do
    if s:find("^ claude ") and s:find("session", 1, true) then
      local at = s:find("session", 1, true)
      assert(at <= 1 + #"antigravity" + 2, "the provider column is too wide: " .. s)
      return
    end
  end
  error("no inline claude row at 50 columns")
end)

check("key hint on the bottom border", function()
  local _, _, tree = render(nil, 38)
  assert(spans_text(tree.frame.overlay.bottom_left):find("F2 hide", 1, true), "no F2 hint")
end)

assert(failures == 0, failures .. " look cases failed")
print("Look cases passed: session card, tiles, one line per window, fits 38x61, lean")
