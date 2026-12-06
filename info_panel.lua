local format = require("thurbox-info-panel.lib.format")
local quota = require("thurbox-info-panel.lib.quota")
local host_quota = require("thurbox-info-panel.lib.host_quota")
local host_model = host_quota.new()
local scroll_limit, viewport = 0, 1
local panels = require("lib.panels")
local theme = require("lib.theme")
local ui = require("lib.ui")
local widgets = require("lib.widgets")

local NAME = "info"
local MODELINE = "modeline"

local LABEL = 10
local INDENT = "  "
local BORDERS = 2
local COMPACT_VALUE_MIN = 22
local AUTOMATION_ROWS = 5
local RESET_GLYPH = "↻"
local RULE_TINT = 0.35
local HINT_MARGIN = 2
local BUSY_RATIO = 0.7
local FULL_RATIO = 0.9

local HINTS = {
  { action = NAME .. ".toggle", label = "hide" },
}

local function inner_width(width)
  return math.max(1, (width or 0) - BORDERS)
end

local function compact(width)
  return inner_width(width) - #INDENT - LABEL < COMPACT_VALUE_MIN
end

local function shape(label, width)
  local prefix
  if compact(width) then
    prefix = (label == "") and (INDENT .. " ") or (INDENT .. label .. " ")
  else
    prefix = INDENT .. widgets.pad(label, LABEL)
  end
  local used = widgets.len(prefix)
  return prefix, string.rep(" ", used), math.max(1, inner_width(width) - used)
end

local function modeline_shown()
  for _, mod in ipairs((thurbox and thurbox.mods) or {}) do
    if mod.name == MODELINE and not mod.error then
      return true
    end
  end
  return false
end

local function human_bytes(bytes)
  local GB = 1073741824
  local MB = 1048576
  local KB = 1024
  if bytes >= GB then
    return bytes / GB, GB, "GB"
  elseif bytes >= MB then
    return bytes / MB, MB, "MB"
  end
  return bytes / KB, KB, "KB"
end

local function format_bytes(bytes)
  local value, _, unit = human_bytes(bytes)
  return string.format("%.1f %s", value, unit)
end

local function format_bytes_pair(used, total)
  local total_value, divisor, unit = human_bytes(total)
  return string.format("%.1f/%.1f %s", used / divisor, total_value, unit)
end

local function format_cost(usd)
  if usd >= 1 then
    return string.format("$%.2f", usd)
  end
  return string.format("$%.4f", usd)
end

local function format_duration(ms)
  if ms < 1000 then
    return string.format("%dms", ms)
  elseif ms < 60000 then
    return string.format("%ds", math.floor(ms / 1000))
  end
  return format.duration(ms / 1000)
end

local function format_tokens(count)
  if count >= 1000000 then
    return string.format("%.1fM", count / 1000000)
  elseif count >= 1000 then
    return string.format("%.1fk", count / 1000)
  end
  return string.format("%d", count)
end

local function chunks(word, width)
  local out, parts, used = {}, {}, 0
  for _, code in utf8.codes(word) do
    local char = utf8.char(code)
    local columns = widgets.len(char)
    if used + columns > width and #parts > 0 then
      out[#out + 1] = table.concat(parts)
      parts, used = {}, 0
    end
    if columns > width then
      char, columns = "…", 1
    end
    parts[#parts + 1], used = char, used + columns
  end
  if #parts > 0 then
    out[#out + 1] = table.concat(parts)
  end
  return out
end

local function wrap_text(text, width)
  if width <= 0 then
    return { text }
  end
  local lines = {}
  local line = ""
  local function flush()
    if line ~= "" then
      lines[#lines + 1] = line
      line = ""
    end
  end
  for word in text:gmatch("%S+") do
    if widgets.len(word) > width then
      flush()
      local parts = chunks(word, width)
      for index = 1, #parts - 1 do
        lines[#lines + 1] = parts[index]
      end
      line = parts[#parts] or ""
    else
      local candidate = (line == "") and word or (line .. " " .. word)
      if widgets.len(candidate) <= width then
        line = candidate
      else
        flush()
        line = word
      end
    end
  end
  flush()
  if #lines == 0 then
    lines[1] = ""
  end
  return lines
end

local function fit_columns(text, room)
  if widgets.len(text) <= room then
    return text
  end
  return (chunks(text, math.max(1, room - 1))[1] or "") .. "…"
end

local function field(label, value, style, width)
  local prefix, cont, room = shape(label, width)
  local lines = wrap_text(tostring(value), room)
  local out = {}
  for index = 1, #lines do
    out[index] = {
      { text = (index == 1) and prefix or cont, style = { fg = theme.muted } },
      { text = lines[index], style = style },
    }
  end
  return { type = "text", len = #out, text = out }
end

local function clip(spans, room)
  local out = {}
  local used = 0
  for _, span in ipairs(spans) do
    local text = span.text or ""
    local len = widgets.len(text)
    if used + len <= room then
      out[#out + 1] = span
      used = used + len
    else
      if used == 0 and room > 0 then
        out[#out + 1] = { text = widgets.truncate(text, room), style = span.style }
      end
      break
    end
  end
  while #out > 1 and (out[#out].text or ""):match("^[%s/·]*$") do
    out[#out] = nil
  end
  return out
end

local function field_more(label, value, style, width)
  local _, cont, room = shape(label, width)
  local lines = wrap_text(tostring(value), room)
  local out = {}
  for index = 1, #lines do
    out[index] = { { text = cont }, { text = lines[index], style = style } }
  end
  return { type = "text", len = #out, text = out }
end

local function spans_field(label, spans, width)
  local prefix, _, room = shape(label, width)
  local line = { { text = prefix, style = { fg = theme.muted } } }
  for _, span in ipairs(clip(spans, room)) do
    line[#line + 1] = span
  end
  return { type = "text", len = 1, text = { line } }
end

local function plain_row(spans, width)
  local line = { { text = INDENT } }
  for _, span in ipairs(clip(spans, inner_width(width) - #INDENT)) do
    line[#line + 1] = span
  end
  return { type = "text", len = 1, text = { line } }
end

local function blank()
  return { type = "text", len = 1, text = "" }
end

local function rule_colour(colour)
  return theme.tint(colour, RULE_TINT) or theme.muted
end

local function section(rows, titles, width, note, colour)
  local inner = inner_width(width)
  titles = type(titles) == "table" and titles or { titles }
  colour = colour or theme.accent
  local room = inner - #INDENT - 1
  if note and room - widgets.len(note) - 2 >= widgets.len(titles[#titles]) then
    room = room - widgets.len(note) - 2
  else
    note = nil
  end
  local title = fit_columns(titles[#titles], math.max(1, room))
  for _, candidate in ipairs(titles) do
    if widgets.len(candidate) <= room then
      title = candidate
      break
    end
  end
  local head = INDENT .. title .. " "
  local tail = note and (" " .. note) or ""
  local rule = math.max(0, inner - widgets.len(head) - widgets.len(tail))
  local line = {
    { text = head, style = { fg = colour, bold = true } },
    { text = string.rep("─", rule), style = { fg = rule_colour(colour) } },
  }
  if note then
    line[#line + 1] = { text = tail, style = { fg = theme.warn } }
  end
  if #rows > 0 then
    rows[#rows + 1] = blank()
  end
  rows[#rows + 1] = { type = "text", len = 1, text = { line } }
end

local BAR_FULL, BAR_EMPTY = "━", "─"
local PCT = 6
local GAP = 2
local MAX_BAR = 24
local USEFUL_BAR = 8

local function pressure(ratio)
  if ratio >= FULL_RATIO then
    return theme.bad
  elseif ratio >= BUSY_RATIO then
    return theme.warn
  end
  return theme.ok
end

local function group_bar(labels, details, width)
  local label_width = LABEL
  if compact(width) then
    local longest_label = 0
    for _, label in ipairs(labels) do
      longest_label = math.max(longest_label, widgets.len(label))
    end
    label_width = math.max(1, math.min(LABEL, longest_label + 1))
  end

  local longest = 0
  for _, detail in ipairs(details) do
    if detail ~= "" then
      longest = math.max(longest, GAP + widgets.len(detail))
    end
  end
  local room = inner_width(width) - #INDENT - label_width - PCT
  local bars_only = math.max(0, math.min(room, MAX_BAR))

  if longest == 0 or room < longest then
    return bars_only, false, label_width
  end
  if room - longest < USEFUL_BAR then
    return 0, true, label_width
  end
  return math.min(room - longest, MAX_BAR), true, label_width
end

local function meter(label, ratio, detail, bar, label_width)
  ratio = math.max(0, math.min(ratio or 0, 1))
  bar = bar or 0
  local tone = pressure(ratio)
  local spans = {
    { text = INDENT .. widgets.pad(label, label_width or LABEL), style = { fg = theme.muted } },
  }
  if bar > 0 then
    local filled = math.floor(ratio * bar + 0.5)
    spans[#spans + 1] = { text = string.rep(BAR_FULL, filled), style = { fg = tone } }
    spans[#spans + 1] =
      { text = string.rep(BAR_EMPTY, bar - filled), style = { fg = rule_colour(theme.muted) } }
  end
  spans[#spans + 1] = {
    text = string.format(" %3d%%", math.floor(ratio * 100 + 0.5)),
    style = { fg = ratio >= BUSY_RATIO and tone or theme.text, bold = true },
  }
  if detail then
    spans[#spans + 1] = { text = string.rep(" ", GAP) .. detail, style = { fg = theme.muted } }
  end
  return { type = "text", len = 1, text = { spans } }
end

local function places_of(fleet_name)
  for _, fleet in ipairs(thurbox.fleets or {}) do
    if fleet.name == fleet_name then
      return fleet.places or {}
    end
  end
  return thurbox.hosts or {}
end

local function place_row(places, name)
  for _, place in ipairs(places) do
    if place.name == name then
      return place
    end
  end
end

local function place_detail(session)
  local places = places_of(session.fleet)
  local row = place_row(places, session.place)
  if not row and session.place:match("^[^/]+/local$") then
    row = place_row(places, "local")
  end
  return row and row.detail or session.place
end

local function push_session(rows, session, parent_name, width)
  local status = session.status or "idle"
  local spec = theme.status(status)
  local name = session.name or ""
  section(
    rows,
    { spec.glyph .. " " .. name .. " · " .. status, spec.glyph .. " " .. name },
    width,
    nil,
    spec.color
  )

  rows[#rows + 1] = field("agent", session.agent or "", { fg = theme.accent, bold = true }, width)
  if parent_name then
    rows[#rows + 1] = field("parent", parent_name, { fg = theme.secondary }, width)
  end
  if session.host then
    rows[#rows + 1] = field("host", "⇅ " .. session.host, { fg = theme.accent }, width)
  end
  if session.place then
    rows[#rows + 1] = field("place", place_detail(session), { fg = theme.secondary }, width)
  end
  if session.attach_error then
    rows[#rows + 1] = field("detached", session.attach_error, { fg = theme.bad }, width)
  end
  if session.activity then
    rows[#rows + 1] = field("activity", session.activity, { fg = theme.secondary }, width)
  end
  if session.notification then
    local style = (status == "blocked") and { fg = spec.color } or { fg = theme.muted }
    rows[#rows + 1] = field("signal", session.notification, style, width)
  end
end

local function primary_repo(session)
  local repo, branch = session.repo, session.branch
  if repo and branch then
    return repo .. "/" .. branch
  end
  return repo or branch
end

local function push_repos(rows, session, width, beside_modeline)
  local extra = {}
  if not beside_modeline then
    extra[1] = primary_repo(session)
  end
  for index = 2, #(session.repos or {}) do
    extra[#extra + 1] = session.repos[index]
  end
  for index, repo in ipairs(extra) do
    local row = index == 1 and field or field_more
    rows[#rows + 1] = row("repo", repo, { fg = theme.branch }, width)
  end
  if session.base_branch and session.base_branch ~= session.branch then
    rows[#rows + 1] = field("base", session.base_branch, { fg = theme.muted }, width)
  end
end

local function untracked_spans(git)
  local spans = {}
  if git.dirty and git.files == 0 then
    spans[#spans + 1] = { text = "dirty", style = { fg = theme.warn } }
  end
  if (git.untracked or 0) > 0 then
    spans[#spans + 1] = {
      text = (#spans > 0 and "  " or "") .. string.format("%d untracked", git.untracked),
      style = { fg = theme.muted },
    }
  end
  return spans
end

local function diff_spans(added, removed)
  return {
    { text = string.format("+%d", added), style = { fg = theme.role("diff_added") or theme.ok } },
    {
      text = string.format(" −%d", removed),
      style = { fg = theme.role("diff_removed") or theme.bad },
    },
  }
end

local function push_git(rows, git, width, beside_modeline)
  if beside_modeline then
    local spans = untracked_spans(git)
    if #spans > 0 then
      rows[#rows + 1] = spans_field("diff", spans, width)
    end
    return
  end
  if git.files > 0 or git.dirty then
    local spans = diff_spans(git.insertions, git.deletions)
    local files = (git.files == 1) and "1 file" or string.format("%d files", git.files)
    spans[#spans + 1] = { text = "  " .. files, style = { fg = theme.text } }
    for _, span in ipairs(untracked_spans(git)) do
      span.text = "  " .. span.text:gsub("^%s+", "")
      spans[#spans + 1] = span
    end
    rows[#rows + 1] = spans_field("diff", spans, width)
  end
  if git.ahead > 0 or git.behind > 0 then
    rows[#rows + 1] = spans_field("sync", {
      { text = string.format("↑%d", git.ahead), style = { fg = theme.info } },
      { text = " " },
      { text = string.format("↓%d", git.behind), style = { fg = theme.warn } },
    }, width)
  end
end

local function push_session_resources(rows, m, width)
  local cpu = m.cpu_percent or 0
  local memory = m.memory_bytes or 0
  if cpu <= 0 and memory <= 0 then
    return
  end

  local percent = string.format("%.0f%%", cpu)
  local spans = { { text = percent, style = { fg = theme.text } } }
  if cpu > 100 then
    local hint = string.format("  %.1f cores", cpu / 100)
    local _, _, room = shape("cpu", width)
    if widgets.len(percent) + widgets.len(hint) <= room then
      spans[#spans + 1] = { text = hint, style = { fg = theme.muted } }
    end
  end
  rows[#rows + 1] = spans_field("cpu", spans, width)
  rows[#rows + 1] = field("mem", format_bytes(memory), { fg = theme.text }, width)
end

local function agent_heading(m, beside_modeline)
  local model = not beside_modeline and m.model or nil
  local version = m.cli_version
  local titles = {}
  if model and version then
    titles[#titles + 1] = string.format("AGENT · %s v%s", model, version)
  end
  if model then
    titles[#titles + 1] = string.format("AGENT · %s", model)
  elseif version then
    titles[#titles + 1] = string.format("AGENT · v%s", version)
  end
  titles[#titles + 1] = "AGENT"
  return titles
end

local function push_agent(rows, m, width, beside_modeline)
  section(rows, agent_heading(m, beside_modeline), width)

  if m.cost_usd and m.cost_usd > 0 and not beside_modeline then
    rows[#rows + 1] = field("cost", format_cost(m.cost_usd), { fg = theme.accent }, width)
  end

  if m.duration_ms then
    local spans = { { text = format_duration(m.duration_ms), style = { fg = theme.text } } }
    if m.api_duration_ms and m.api_duration_ms > 0 then
      spans[#spans + 1] = {
        text = string.format("  api %s", format_duration(m.api_duration_ms)),
        style = { fg = theme.muted },
      }
    end
    rows[#rows + 1] = spans_field("time", spans, width)
  end

  if m.input_tokens or m.output_tokens then
    local function shown(value)
      return value and format_tokens(value) or "-"
    end
    rows[#rows + 1] = field(
      "tokens",
      string.format("%s in / %s out", shown(m.input_tokens), shown(m.output_tokens)),
      { fg = theme.text },
      width
    )
  end

  if m.context_used_percent then
    local detail = nil
    if m.context_window then
      local consumed = math.floor(m.context_window * m.context_used_percent / 100 + 0.5)
      detail = string.format("%s/%s", format_tokens(consumed), format_tokens(m.context_window))
    end
    local bar, keep, label_width = group_bar({ "ctx" }, { detail or "" }, width)
    rows[#rows + 1] =
      meter("ctx", m.context_used_percent / 100, keep and detail or nil, bar, label_width)
  end

  if m.lines_added or m.lines_removed then
    rows[#rows + 1] =
      spans_field("lines", diff_spans(m.lines_added or 0, m.lines_removed or 0), width)
  end

  local read, created = m.cache_read_tokens or 0, m.cache_creation_tokens or 0
  if read > 0 or created > 0 then
    rows[#rows + 1] = field(
      "cache",
      string.format("%s read / %s created", format_tokens(read), format_tokens(created)),
      { fg = theme.text },
      width
    )
  end
end

local parsed_stdout, parsed_stderr, parsed_key, parsed_at, parsed
local QUOTA_TIMEOUT = 30
local NOT_ON_WINDOWS = "not read on Windows yet"

local function on_windows()
  return ((thurbox or {}).platform or {}).os == "windows"
end

local function host_run(target)
  if target.legacy then
    return target.platform ~= "windows" and host_quota.PROBE or nil, "host:" .. target.name
  end
  return not on_windows() and host_quota.ssh_command(target.destination) or nil, "local"
end

local function local_session()
  local sessions = (thurbox and thurbox.sessions) or {}
  for _, session in ipairs(sessions) do
    if session.id == store.selected and not session.host and session.cwd then
      return session
    end
  end
  for _, session in ipairs(sessions) do
    if not session.host and session.cwd then
      return session
    end
  end
  return nil
end

local function refresh_quota()
  if not run then
    return
  end
  if type(run_forget) == "function" then
    local configured = host_quota.targets(thurbox)
    host_model:reconcile(configured, run_forget, thurbox.runs or {})
    if not on_windows() then
      run("quota", host_quota.PROBE, { machine = "local", ttl = 60, timeout = QUOTA_TIMEOUT })
    end
    for _, host in ipairs(configured) do
      local program, machine = host_run(host)
      if program then
        run(host_quota.key(host.name), program, {
          machine = machine,
          ttl = 60,
          timeout = QUOTA_TIMEOUT,
        })
      end
    end
  else
    local session = local_session()
    if session and not on_windows() then
      run("quota", host_quota.PROBE, { session = session.id, ttl = 60, timeout = QUOTA_TIMEOUT })
    end
  end
end

local function quota_reading()
  if not run then
    return { status = "untrusted", rows = {} }
  end
  if on_windows() then
    return { status = "unavailable", reason = NOT_ON_WINDOWS, rows = {} }
  end
  local now = math.floor((thurbox.taken_at_ms or 0) / 1000)
  local answer = (thurbox.runs or {}).quota
  if not answer and not local_session() and type(run_forget) ~= "function" then
    return { status = "unavailable", reason = "needs a local session", rows = {} }
  end
  local stdout = answer and answer.stdout
  local minute = math.floor(now / 60)
  local key = answer
      and table.concat({
        answer.state or "",
        tostring(answer.status),
        tostring(answer.timed_out),
        tostring(answer.truncated),
        tostring(answer.error),
      }, ":")
    or "pending"
  local stderr = answer and answer.stderr
  if
    parsed_key ~= key
    or parsed_stdout ~= stdout
    or parsed_stderr ~= stderr
    or parsed_at ~= minute
    or not parsed
  then
    parsed = quota.parse(answer, now, QUOTA_TIMEOUT)
    parsed_key, parsed_stdout, parsed_stderr, parsed_at = key, stdout, stderr, minute
  end
  return parsed
end

local function quota_field(value, style, width)
  local lines = {}
  for _, line in ipairs(wrap_text(value, math.max(1, inner_width(width) - #INDENT))) do
    lines[#lines + 1] = { { text = INDENT .. line, style = style } }
  end
  return { type = "text", len = #lines, text = lines }
end

local QUOTA_RESERVE = 15
local QUOTA_WARN = 40
local QUOTA_LABEL_MAX = 16
local QUOTA_BAR_MIN = 8
local QUOTA_BAR_MAX = 24
local QUOTA_NUMBER = 4
local QUOTA_SUB = INDENT .. "  "
local QUOTA_RESET = 4 + format.WIDEST

local function quota_tone(remaining)
  if remaining <= QUOTA_RESERVE then
    return theme.bad
  elseif remaining <= QUOTA_WARN then
    return theme.warn
  end
  return theme.ok
end

local function gauge_spans(spans, remaining, cells)
  local filled = math.max(0, math.min(cells, math.floor(remaining / 100 * cells + 0.5)))
  local tone = quota_tone(remaining)
  spans[#spans + 1] = { text = string.rep(BAR_FULL, filled), style = { fg = tone } }
  spans[#spans + 1] =
    { text = string.rep(BAR_EMPTY, cells - filled), style = { fg = rule_colour(theme.muted) } }
  spans[#spans + 1] = {
    text = string.format(" %3d%%", math.floor(remaining + 0.5)),
    style = { fg = tone, bold = true },
  }
end

local function account_label(row)
  if row.account == "default" then
    return row.provider
  end
  return row.provider .. " · " .. row.account
end

local function reset_text(window, now)
  if window.resets_at and now > 0 then
    return RESET_GLYPH .. " " .. format.duration(window.resets_at - now)
  elseif window.reset then
    return RESET_GLYPH .. " " .. window.reset
  end
  return nil
end

local function with_note(spans, note, style, edge)
  local used = 0
  for _, span in ipairs(spans) do
    used = used + widgets.len(span.text)
  end
  if note and edge - used - widgets.len(note) >= 1 then
    spans[#spans + 1] =
      { text = string.rep(" ", edge - used - widgets.len(note)) .. note, style = style }
  end
  return { type = "text", len = 1, text = { spans } }
end

local function push_quota(rows, width, reading, titles, state)
  reading = reading or quota_reading()
  local now = math.floor((thurbox.taken_at_ms or 0) / 1000)
  local age
  if reading.generated_at and now - reading.generated_at > 90 then
    age = format.duration(now - reading.generated_at) .. " ago"
  end
  section(rows, titles or { "QUOTA LEFT · LOCAL", "QUOTA LEFT", "QUOTA" }, width, state or age)
  if state and reading.status ~= "ready" then
    local why = reading.reason
    if why then
      local room = math.max(1, inner_width(width) - #INDENT)
      rows[#rows + 1] = plain_row(
        { { text = widgets.truncate((why:gsub("%c", " ")), room), style = { fg = theme.muted } } },
        width
      )
    end
    return
  end
  if reading.status ~= "ready" then
    local messages = {
      untrusted = "trust run in Interface settings",
      loading = "loading",
      unavailable = "unavailable",
    }
    local message = messages[reading.status] or "unavailable"
    if reading.reason then
      message = message .. " · " .. reading.reason
    end
    rows[#rows + 1] = quota_field(message, { fg = theme.muted }, width)
    return
  end
  if #reading.rows == 0 then
    rows[#rows + 1] = quota_field("no configured providers", { fg = theme.muted }, width)
    return
  end

  local inner = inner_width(width)
  local label_width = 1
  for _, row in ipairs(reading.rows) do
    for _, window in ipairs(row.status == "fresh" and row.windows or {}) do
      label_width = math.max(label_width, widgets.len(window.label))
    end
  end
  label_width = math.min(label_width, QUOTA_LABEL_MAX)
  local bar = inner - #QUOTA_SUB - label_width - 1 - QUOTA_NUMBER - 1 - QUOTA_RESET
  local one_line = bar >= QUOTA_BAR_MIN
  if not one_line then
    bar = inner - #QUOTA_SUB - 1 - QUOTA_NUMBER
  end
  bar = math.max(1, math.min(bar, QUOTA_BAR_MAX))
  local gauge_at = #QUOTA_SUB + (one_line and label_width + 1 or 0)
  local number_end = gauge_at + bar + 1 + QUOTA_NUMBER
  local edge = one_line and number_end + QUOTA_RESET or number_end

  for _, row in ipairs(reading.rows) do
    local note = row.status ~= "fresh" and row.status or row.note
    local name = widgets.truncate(account_label(row), math.max(1, inner - #INDENT))
    local note_style = { fg = row.status == "fresh" and theme.muted or theme.warn }
    local name_line = { { text = INDENT .. name, style = { fg = theme.text, bold = true } } }
    if note and #INDENT + widgets.len(name) + 1 + widgets.len(note) > math.min(edge, inner) then
      rows[#rows + 1] = with_note(name_line, nil, nil, inner)
      name_line = { { text = QUOTA_SUB } }
      note = widgets.truncate(note, math.max(1, inner - #QUOTA_SUB))
      name_line[2] = { text = note, style = note_style }
      note = nil
    end
    rows[#rows + 1] = with_note(name_line, note, note_style, math.min(edge, inner))

    for _, window in ipairs(row.status == "fresh" and row.windows or {}) do
      local label_style = window.binding and { fg = theme.accent, bold = true }
        or { fg = theme.muted }
      local reset = window.remaining and reset_text(window, now)
      local gauge = { { text = QUOTA_SUB } }
      if one_line then
        gauge[2] = {
          text = widgets.pad(widgets.truncate(window.label, label_width), label_width) .. " ",
          style = label_style,
        }
      else
        local head = { { text = QUOTA_SUB } }
        if reset then
          local left = edge - #QUOTA_SUB - widgets.len(window.label) - 1
          reset = widgets.truncate(reset, math.max(QUOTA_RESET - 2, left))
        end
        local room = math.max(1, edge - #QUOTA_SUB - (reset and widgets.len(reset) + 1 or 0))
        head[2] = { text = widgets.truncate(window.label, room), style = label_style }
        rows[#rows + 1] = with_note(head, reset, { fg = theme.muted }, edge)
      end
      if window.remaining then
        gauge_spans(gauge, window.remaining, bar)
      else
        gauge[#gauge + 1] = {
          text = widgets.truncate(window.status, math.max(1, edge - gauge_at)),
          style = { fg = theme.warn },
        }
      end
      if one_line and reset then
        local used = 0
        for _, span in ipairs(gauge) do
          used = used + widgets.len(span.text)
        end
        gauge[#gauge + 1] = {
          text = "  " .. widgets.truncate(reset, math.max(1, inner - used - 2)),
          style = { fg = theme.muted },
        }
      end
      rows[#rows + 1] = { type = "text", len = 1, text = { clip(gauge, inner) } }
    end
  end
end

local function push_system(rows, system, width)
  section(rows, "SYSTEM", width)
  local used, total = system.memory_used or 0, system.memory_total or 0
  local ratio = (total > 0) and (used / total) or 0
  local pair = format_bytes_pair(used, total)
  local bar, keep, label_width = group_bar({ "cpu", "mem" }, { pair }, width)

  rows[#rows + 1] = meter("cpu", (system.cpu_percent or 0) / 100, nil, bar, label_width)
  rows[#rows + 1] = meter("mem", ratio, keep and pair or nil, bar, label_width)
end

local function push_automations(rows, automations, width)
  local live = {}
  for _, entry in ipairs(automations) do
    if entry.enabled then
      live[#live + 1] = entry
    end
  end
  if #live == 0 then
    return
  end

  section(rows, { "AUTOMATIONS · " .. #live, "AUTOMATIONS" }, width)
  for index = 1, math.min(#live, AUTOMATION_ROWS) do
    local entry = live[index]
    local outcome = entry.last_outcome
    local style = { fg = theme.muted }
    if outcome == "failed" or outcome == "error" then
      style = { fg = theme.bad }
    elseif outcome == "ok" or outcome == "success" then
      style = { fg = theme.ok }
    end
    local room = inner_width(width) - #INDENT
    local schedule = widgets.len(entry.schedule or "")
    local tail = outcome and 2 + widgets.len(outcome) or 0
    local spans = {
      {
        text = widgets.truncate(entry.name or "?", math.max(8, room - 2 - schedule - tail)),
        style = { fg = theme.secondary },
      },
    }
    if outcome then
      spans[#spans + 1] = { text = "  " .. outcome, style = style }
    end
    spans[#spans + 1] = { text = "  " .. (entry.schedule or ""), style = { fg = theme.muted } }
    rows[#rows + 1] = plain_row(spans, width)
  end
  if #live > AUTOMATION_ROWS then
    local more = string.format("+%d more", #live - AUTOMATION_ROWS)
    rows[#rows + 1] = plain_row({ { text = more, style = { fg = theme.muted } } }, width)
  end
end

local function selected_session()
  local id = store.selected
  if not id then
    return nil
  end
  for _, session in ipairs((thurbox and thurbox.sessions) or {}) do
    if session.id == id then
      return session
    end
  end
  return nil
end

local function name_of(id)
  if not id then
    return nil
  end
  for _, session in ipairs((thurbox and thurbox.sessions) or {}) do
    if session.id == id then
      return session.name
    end
  end
  return nil
end

local function scroll(lines)
  local offset = math.min(state.info_scroll or 0, scroll_limit)
  state.info_scroll = math.max(0, math.min(scroll_limit, offset + lines))
end

local function cols(spans)
  local total = 0
  for _, span in ipairs(spans) do
    total = total + widgets.len(span.text or "")
  end
  return total
end

local function hints(width)
  local spans = {}
  for _, entry in ipairs(HINTS) do
    local chord = ui.chord(entry.action)
    if chord then
      local hint = {
        { text = " " .. ui.short_chord(chord), style = { fg = theme.hint } },
        { text = " " .. entry.label, style = { fg = theme.muted } },
      }
      if cols(spans) + cols(hint) + 1 > width - HINT_MARGIN then
        break
      end
      spans[#spans + 1] = hint[1]
      spans[#spans + 1] = hint[2]
    end
  end
  if #spans == 0 then
    return nil
  end
  spans[#spans + 1] = { text = " " }
  return spans
end

local function panel(rows, above, below, width)
  local frame = ui.panel({
    title = "Info",
    focused = false,
    body = { type = "box", children = rows, above = above, below = below },
  })
  -- The kernel offers a wheel tick only to a hit target; an id makes this unfocusable pane one.
  frame.id = NAME
  frame.frame.overlay.bottom_left = hints(width)
  return frame
end

local function body(width)
  local snapshot = thurbox or {}
  local beside_modeline = modeline_shown()

  local session = selected_session()
  local metrics = snapshot.metrics or {}
  local system = metrics.system
  local own = session and (metrics.sessions or {})[session.id] or nil

  local rows = {}

  if session then
    push_session(rows, session, name_of(session.parent), width)
    push_repos(rows, session, width, beside_modeline)
    if session.git then
      push_git(rows, session.git, width, beside_modeline)
    end
    if own then
      push_session_resources(rows, own, width)
    end
    if own and own.agent then
      push_agent(rows, own.agent, width, beside_modeline)
    end
  else
    rows[#rows + 1] =
      plain_row({ { text = "no session selected", style = { fg = theme.muted } } }, width)
  end

  push_quota(rows, width)
  local configured = host_quota.targets(snapshot)
  local groups = host_model:read(
    configured,
    snapshot.runs or {},
    math.floor((snapshot.taken_at_ms or 0) / 1000),
    run ~= nil
  )
  for _, group in ipairs(groups) do
    if run and type(run_forget) ~= "function" then
      group.drawn = { status = "unavailable", reason = "host quota API unavailable", rows = {} }
      group.state = "unsupported"
    elseif run and not host_run(group.host) then
      local reason = on_windows() and "remote quota needs thurbox on a POSIX machine"
        or group.host.platform == "windows" and NOT_ON_WINDOWS
        or "host name cannot be reached by ssh"
      group.drawn = { status = "unavailable", reason = reason, rows = {} }
      group.state = "unsupported"
    end
    local label = group.host.name:gsub("%c", " ")
    push_quota(
      rows,
      width,
      group.drawn,
      { "QUOTA LEFT · " .. label, "QUOTA · " .. label, label },
      group.state
    )
  end

  -- The kernel publishes a zeroed machine table before its first sample.
  if not beside_modeline and system and (system.memory_total or 0) > 0 then
    push_system(rows, system, width)
  end
  push_automations(rows, snapshot.automations or {}, width)

  rows[#rows + 1] = blank()
  rows[#rows].len = nil

  return rows
end

return {
  name = NAME,
  capabilities = { "run" },
  pure = true,
  events = { "interface.reloaded", "session.created" },
  on_event = function()
    refresh_quota()
  end,
  commands = {
    { action = NAME .. ".toggle", desc = "show or hide the info panel" },
    { action = NAME .. ".quota.refresh", desc = "refresh account quotas on all hosts" },
    { action = NAME .. ".scroll.down", desc = "scroll the info panel down a page" },
    { action = NAME .. ".scroll.up", desc = "scroll the info panel up a page" },
  },

  slot = "info",
  order = 30,
  focusable = false,

  pills = {
    { action = NAME .. ".toggle", label = "info", priority = 30 },
  },

  keys = {
    {
      key = "f2",
      action = NAME .. ".toggle",
      desc = "show or hide the info panel",
      scope = "global",
      group = "Panels",
    },
  },

  render = function(ctx)
    local width = ctx.width or 0
    local rows = body(width)
    local height = math.max(1, (ctx.height or 80) - BORDERS)
    local count = 0
    for _, row in ipairs(rows) do
      count = count + (row.len or 0)
    end
    scroll_limit, viewport = math.max(0, count - height), height
    local offset = math.max(0, math.min(state.info_scroll or 0, scroll_limit))
    local visible, at = {}, 0
    for _, row in ipairs(rows) do
      local length = row.len or 0
      if length > 0 and at + length > offset and at < offset + height then
        if length > 1 and row.type == "text" and type(row.text) == "table" then
          local lines = {}
          for i = math.max(1, offset - at + 1), math.min(length, offset + height - at) do
            lines[#lines + 1] = row.text[i]
          end
          visible[#visible + 1] = { type = "text", len = #lines, text = lines }
        else
          visible[#visible + 1] = row
        end
      end
      at = at + length
    end
    visible[#visible + 1] = { type = "text", text = "" }
    return panel(visible, offset, scroll_limit - offset, width)
  end,

  on_scroll = function(wheel)
    scroll(wheel.up and -1 or 1)
    return true
  end,

  on_action = function(action)
    if action == NAME .. ".scroll.down" or action == NAME .. ".scroll.up" then
      local page = math.max(1, viewport - 1)
      scroll(action == NAME .. ".scroll.down" and page or -page)
      return true
    elseif action == NAME .. ".quota.refresh" then
      refresh_quota()
      return true
    elseif action == NAME .. ".toggle" then
      refresh_quota()
      panels.toggle(NAME)
      return true
    end
    return false
  end,
}
