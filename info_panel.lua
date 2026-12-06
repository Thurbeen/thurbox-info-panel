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

local BORDERS = 2
local AUTOMATION_ROWS = 5
local RULE_TINT = 0.35
local HINT_MARGIN = 2
local CENTS_SHOWN_FROM = 0.1
local BUSY_RATIO = 0.7
local FULL_RATIO = 0.9

local HINTS = {
  { action = NAME .. ".toggle", label = "hide" },
}

local function inner_width(width)
  return math.max(1, (width or 0) - BORDERS)
end

local function setting(id, fallback)
  for _, entry in ipairs((thurbox and thurbox.registry or {}).settings or {}) do
    if entry.plugin == NAME and entry.id == id and type(entry.value) == type(fallback) then
      return entry.value
    end
  end
  return fallback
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

local function format_cost(usd)
  if usd >= CENTS_SHOWN_FROM then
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

local function blank()
  return { type = "text", len = 1, text = "" }
end

local function rule_colour(colour)
  return theme.tint(colour, RULE_TINT) or theme.muted
end

local function pressure(ratio)
  if ratio >= FULL_RATIO then
    return theme.bad
  elseif ratio >= BUSY_RATIO then
    return theme.warn
  end
  return theme.ok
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

local function primary_repo(session)
  local repo, branch = session.repo, session.branch
  if repo and branch then
    return repo .. "/" .. branch
  end
  return repo or branch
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

local ACCOUNT_HOMES = { claude = true, codex = true }
local ACCOUNT_NAME_COLS = 32

local function extra_accounts(value)
  local words, seen = {}, {}
  for entry in value:gmatch("[^;]+") do
    local provider, name, home = entry:match("^%s*(%w+):([%w._%-]+)=(%S+)%s*$")
    if
      provider
      and ACCOUNT_HOMES[provider]
      and name ~= "default"
      and #name <= ACCOUNT_NAME_COLS
      and home:match("^/[%w/._+@%-]+$")
      and not seen[provider .. ":" .. name]
    then
      seen[provider .. ":" .. name] = true
      words[#words + 1] = provider .. "|" .. name .. "|" .. home
    end
  end
  return words
end

local function local_probe()
  local words = extra_accounts(setting("accounts", ""))
  if #words == 0 then
    return host_quota.PROBE
  end
  return 'info_accounts="' .. table.concat(words, " ") .. '"\n' .. host_quota.PROBE
end

local function refresh_quota()
  if not run then
    return
  end
  if type(run_forget) == "function" then
    local configured = host_quota.targets(thurbox)
    host_model:reconcile(configured, run_forget, thurbox.runs or {})
    if not on_windows() then
      run("quota", local_probe(), { machine = "local", ttl = 60, timeout = QUOTA_TIMEOUT })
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
      run("quota", local_probe(), { session = session.id, ttl = 60, timeout = QUOTA_TIMEOUT })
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

local QUOTA_RESERVE = 15
local QUOTA_WARN = 40

local function quota_tone(remaining)
  if remaining <= QUOTA_RESERVE then
    return theme.bad
  elseif remaining <= QUOTA_WARN then
    return theme.warn
  end
  return theme.ok
end

local function account_label(row)
  if row.account == "default" then
    return row.provider
  end
  return row.provider .. " · " .. row.account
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

local CARD_BORDERS = 2
local RIGHT_MARGIN = 1
local PROVIDER_COLS = 7
local WINDOW_COLS = 8
local PERCENT_COLS = 5
local RESET_COLS = 4
local BAR_MIN = 3
local BAR_ROOMY = 8
local OVERLAY_GAPS = 6
local STACKED_INDENT = 2
local WORDS = {
  ["5-hour"] = "5h",
  week = "wk",
  weekly = "wkly",
  premium = "prem",
  interactions = "int",
  completions = "compl",
  Gemini = "Gem",
}

local function line(spans)
  return { type = "text", len = 1, text = { spans } }
end

local function card_width(width)
  return inner_width(width) - CARD_BORDERS - RIGHT_MARGIN
end

local function card(title, colour, lines, right, cols)
  local children = {}
  for _, spans in ipairs(lines) do
    children[#children + 1] = line(spans)
  end
  return {
    type = "box",
    len = cols or (#lines + CARD_BORDERS),
    frame = {
      title = { { text = " " .. title .. " ", style = { fg = colour, bold = true } } },
      border_type = "rounded",
      border_style = { fg = rule_colour(colour) },
      overlay = right and {
        top_right = { { text = " " .. right.text .. " ", style = right.style } },
      } or nil,
    },
    children = children,
  }
end

local function bar(ratio, cells, tone)
  ratio = math.max(0, math.min(ratio or 0, 1))
  cells = math.max(0, cells)
  local filled = math.floor(ratio * cells + 0.5)
  return {
    { text = string.rep("▰", filled), style = { fg = tone } },
    { text = string.rep("▱", cells - filled), style = { fg = rule_colour(theme.muted) } },
  }
end

local function joined(...)
  local out = {}
  for _, spans in ipairs({ ... }) do
    for _, span in ipairs(spans) do
      out[#out + 1] = span
    end
  end
  return out
end

local function wrapped(text, style, room, out)
  for _, piece in ipairs(wrap_text(text, room)) do
    out[#out + 1] = { { text = " " .. piece, style = style } }
  end
end

local function compact_tokens(count)
  if not count then
    return "-"
  elseif count >= 1000000 then
    return string.format("%.1fM", count / 1000000)
  elseif count >= 1000 then
    return string.format("%.0fk", count / 1000)
  end
  return string.format("%d", count)
end

local function cols(spans)
  local total = 0
  for _, span in ipairs(spans) do
    total = total + widgets.len(span.text or "")
  end
  return total
end

local function session_lines(session, own, room, lean)
  local status = session.status or "idle"
  local spec = theme.status(status)
  local lines = {}
  local who =
    { { text = " " .. (session.agent or ""), style = { fg = theme.accent, bold = true } } }
  local place = session.place
    and { text = " · " .. place_detail(session), style = { fg = theme.secondary } }
  if place and cols(who) + widgets.len(place.text) <= room then
    who[#who + 1] = place
    place = nil
  end
  lines[#lines + 1] = clip(who, room)
  if place then
    lines[#lines + 1] = clip({ place }, room)
  end
  local agent = own and own.agent or {}
  local model = not lean and agent.model or nil
  if model or agent.cli_version then
    lines[#lines + 1] = clip({
      { text = " " .. (model or ""), style = { fg = theme.accent } },
      {
        text = agent.cli_version and ((model and " v" or "v") .. agent.cli_version) or "",
        style = { fg = theme.muted },
      },
    }, room)
  end
  local parent = name_of(session.parent)
  if parent then
    lines[#lines + 1] =
      clip({ { text = " ↳ " .. parent, style = { fg = theme.secondary } } }, room)
  end
  if session.host then
    lines[#lines + 1] =
      clip({ { text = " ⇅ " .. session.host, style = { fg = theme.accent } } }, room)
  end
  local repos = {}
  if not lean then
    repos[1] = primary_repo(session)
  end
  for index = 2, #(session.repos or {}) do
    repos[#repos + 1] = session.repos[index]
  end
  for _, repo in ipairs(repos) do
    lines[#lines + 1] = clip({ { text = " " .. repo, style = { fg = theme.branch } } }, room)
  end
  if session.base_branch and session.base_branch ~= session.branch then
    lines[#lines + 1] =
      clip({ { text = " base " .. session.base_branch, style = { fg = theme.muted } } }, room)
  end
  local git = session.git
  if git then
    local spans = {}
    if not lean and (git.files > 0 or git.dirty) then
      spans = joined({ { text = " " } }, diff_spans(git.insertions, git.deletions))
      local files = (git.files == 1) and "1 file" or string.format("%d files", git.files)
      spans[#spans + 1] = { text = "  " .. files, style = { fg = theme.text } }
    end
    if not lean and (git.ahead > 0 or git.behind > 0) then
      spans[#spans + 1] = {
        text = string.format("  ↑%d ↓%d", git.ahead, git.behind),
        style = { fg = theme.info },
      }
    end
    for _, span in ipairs(untracked_spans(git)) do
      span.text = (#spans == 0 and " " or "  ") .. span.text:gsub("^%s+", "")
      spans[#spans + 1] = span
    end
    if #spans > 0 then
      lines[#lines + 1] = clip(spans, room)
    end
  end
  if own and ((own.cpu_percent or 0) > 0 or (own.memory_bytes or 0) > 0) then
    lines[#lines + 1] = clip({
      { text = string.format(" cpu %.0f%%", own.cpu_percent or 0), style = { fg = theme.muted } },
      { text = "  mem " .. format_bytes(own.memory_bytes or 0), style = { fg = theme.muted } },
    }, room)
  end
  if session.attach_error then
    wrapped(session.attach_error, { fg = theme.bad }, room - 1, lines)
  end
  if session.activity then
    wrapped(session.activity, { fg = theme.secondary }, room - 1, lines)
  end
  if session.notification then
    local style = (status == "blocked") and { fg = spec.color } or { fg = theme.muted }
    wrapped(session.notification, style, room - 1, lines)
  end
  return lines
end

local function session_card(session, own, width, lean)
  local room = card_width(width)
  local status = session.status or "idle"
  local spec = theme.status(status)
  local title = spec.glyph .. " " .. (session.name or "")
  local right = { text = status, style = { fg = theme.muted } }
  if widgets.len(title) + widgets.len(status) + OVERLAY_GAPS > room then
    right = nil
  end
  title = fit_columns(title, room - 2)
  return card(title, spec.color, session_lines(session, own, room, lean), right)
end

local function tile(label, value, detail, cols)
  local room = cols - CARD_BORDERS - RIGHT_MARGIN
  local lines = {
    clip({ { text = " " .. value.text, style = value.style } }, room),
    detail and clip(joined({ { text = " " } }, detail), room) or { { text = "" } },
  }
  return card(fit_columns(label, room - 2), theme.muted, lines, nil, cols)
end

local function tiles_card(tiles, width)
  local room = card_width(width)
  local lines = {}
  for _, entry in ipairs(tiles) do
    local value = { text = entry.value.text, style = entry.value.style }
    local label = { text = " " .. entry.label .. " ", style = { fg = theme.muted } }
    if cols({ label, value }) > room then
      label.text = " "
    end
    lines[#lines + 1] = clip({ label, value }, room)
    local detail = entry.detail and entry.detail(room - STACKED_INDENT) or {}
    if #detail > 0 then
      lines[#lines + 1] = clip(joined({ { text = string.rep(" ", STACKED_INDENT) } }, detail), room)
    end
  end
  return card("agent", theme.muted, lines)
end

local function tile_widths(count, width)
  local room = inner_width(width)
  local each = math.floor(room / count)
  local widths = {}
  for index = 1, count do
    widths[index] = (index == count) and (room - each * (count - 1)) or each
  end
  return widths
end

local function tiles_row(tiles, width)
  if #tiles == 0 then
    return nil
  end
  local widths = tile_widths(#tiles, width)
  local children = {}
  for index, entry in ipairs(tiles) do
    local cols = widths[index]
    children[#children + 1] = tile(
      entry.label,
      entry.value,
      entry.detail and entry.detail(cols - CARD_BORDERS - RIGHT_MARGIN - 1),
      cols
    )
  end
  return { type = "box", axis = "horizontal", len = 4, children = children }
end

local function tiles_fit(tiles, width)
  local widths = tile_widths(#tiles, width)
  for index, entry in ipairs(tiles) do
    local room = widths[index] - CARD_BORDERS - RIGHT_MARGIN
    local detail = entry.detail and entry.detail(room - 1) or {}
    if
      widgets.len(entry.label) + 2 > room
      or widgets.len(entry.value.text) + 1 > room
      or cols(detail) + 1 > room
    then
      return false
    end
  end
  return true
end

local function agent_tiles(m, width, lean)
  local tiles = {}
  if m.context_used_percent then
    local ratio = m.context_used_percent / 100
    local tone = pressure(ratio)
    tiles[#tiles + 1] = {
      label = "ctx",
      value = {
        text = string.format("%d%%", math.floor(m.context_used_percent + 0.5)),
        style = { fg = tone, bold = true },
      },
      detail = function(room)
        local size = m.context_window and compact_tokens(m.context_window) or nil
        local cells = room - (size and widgets.len(size) + 1 or 0)
        local spans = bar(ratio, math.max(1, cells), tone)
        if size then
          spans[#spans + 1] = { text = " " .. size, style = { fg = theme.muted } }
        end
        return spans
      end,
    }
  end
  if m.cost_usd and m.cost_usd > 0 and not lean then
    tiles[#tiles + 1] = {
      label = "cost",
      value = { text = format_cost(m.cost_usd), style = { fg = theme.accent, bold = true } },
      detail = m.duration_ms and function()
        return { { text = format_duration(m.duration_ms), style = { fg = theme.muted } } }
      end,
    }
  elseif m.duration_ms then
    tiles[#tiles + 1] = {
      label = "time",
      value = { text = format_duration(m.duration_ms), style = { fg = theme.text, bold = true } },
      detail = m.api_duration_ms
        and function()
          return {
            { text = "api " .. format_duration(m.api_duration_ms), style = { fg = theme.muted } },
          }
        end,
    }
  end
  if m.input_tokens or m.output_tokens then
    tiles[#tiles + 1] = {
      label = "tokens",
      value = {
        text = compact_tokens(m.input_tokens) .. "↓ " .. compact_tokens(m.output_tokens) .. "↑",
        style = { fg = theme.text, bold = true },
      },
      detail = function()
        local spans = {}
        if m.lines_added or m.lines_removed then
          spans = diff_spans(m.lines_added or 0, m.lines_removed or 0)
        end
        return spans
      end,
    }
  end
  if #tiles > 0 and not tiles_fit(tiles, width) then
    return tiles_card(tiles, width)
  end
  return tiles_row(tiles, width)
end

local function system_tiles(system, width)
  local cpu = (system.cpu_percent or 0) / 100
  local used, total = system.memory_used or 0, system.memory_total or 0
  local mem = total > 0 and used / total or 0
  local function gauge(ratio, label, detail)
    local tone = pressure(ratio)
    return {
      label = label,
      value = {
        text = string.format("%d%%", math.floor(ratio * 100 + 0.5)),
        style = { fg = ratio >= BUSY_RATIO and tone or theme.text, bold = true },
      },
      detail = function(room)
        local extra = detail and (" " .. detail) or ""
        if widgets.len(extra) > room - 3 then
          extra = ""
        end
        return joined(
          bar(ratio, room - widgets.len(extra), tone),
          { { text = extra, style = { fg = theme.muted } } }
        )
      end,
    }
  end
  local _, divisor, unit = human_bytes(total)
  local pair = string.format("%.1f/%.1f%s", used / divisor, total / divisor, unit:sub(1, 1))
  return tiles_row({ gauge(cpu, "cpu"), gauge(mem, "mem", pair) }, width)
end

local function window_label(label, cols)
  local words = {}
  for word in label:gmatch("%S+") do
    words[#words + 1] = WORDS[word] or word
  end
  return fit_columns(table.concat(words, " "), cols)
end

local function reset_in(window, now, whole)
  if window.resets_at and now > 0 then
    local left = format.duration(window.resets_at - now)
    return whole and left or (left:gsub(" .*", ""))
  end
  return ""
end

local function lowest_window(reading)
  local low
  for _, row in ipairs(reading.rows or {}) do
    for _, window in ipairs(row.status == "fresh" and row.windows or {}) do
      if window.remaining and (not low or window.remaining < low.remaining) then
        low = { remaining = window.remaining, provider = row.provider }
      end
    end
  end
  return low
end

local function quota_lines(reading, room, now)
  if reading.status ~= "ready" then
    local messages = {
      untrusted = "trust run in Interface settings",
      loading = "loading",
      unavailable = "unavailable",
    }
    local message = messages[reading.status] or "unavailable"
    if reading.reason then
      message = message .. " · " .. reading.reason:gsub("%c", " ")
    end
    local lines = {}
    wrapped(message, { fg = theme.muted }, room - 1, lines)
    return lines
  end
  if #reading.rows == 0 then
    local lines = {}
    wrapped("no configured providers", { fg = theme.muted }, room - 1, lines)
    return lines
  end
  local numbers = PERCENT_COLS + RESET_COLS
  local inline = room - (PROVIDER_COLS + 2) - (WINDOW_COLS + 1) - numbers >= BAR_MIN
  local longest_provider, longest_label = 0, 0
  local labels, previous = {}, nil
  for index, row in ipairs(reading.rows) do
    labels[index] = (row.account ~= "default" and row.provider == previous)
        and ("· " .. row.account)
      or account_label(row)
    previous = row.provider
    for _, window in ipairs(row.windows or {}) do
      longest_label = math.max(longest_label, widgets.len(window_label(window.label, room)))
    end
  end
  local provider_cap = room - 2 - (WINDOW_COLS + 1) - numbers - BAR_ROOMY
  for _, label in ipairs(labels) do
    if widgets.len(label) <= provider_cap then
      longest_provider = math.max(longest_provider, widgets.len(label))
    end
  end
  local provider_cols = math.max(PROVIDER_COLS, longest_provider)
  local indent = inline and provider_cols + 2 or STACKED_INDENT
  local label_cols = math.max(1, math.min(WINDOW_COLS, room - indent - 1 - numbers))
  if inline then
    label_cols =
      math.max(label_cols, math.min(longest_label, room - indent - 1 - numbers - BAR_ROOMY))
  end
  local cells = room - indent - (label_cols + 1) - numbers
  local whole_resets = cells - (format.WIDEST + 1 - RESET_COLS) >= BAR_ROOMY
  if whole_resets then
    cells = cells - (format.WIDEST + 1 - RESET_COLS)
  end
  if cells < BAR_MIN then
    cells = 0
  end
  local lines = {}
  for index, row in ipairs(reading.rows) do
    local label = inline and labels[index] or account_label(row)
    local beside = inline and widgets.len(label) <= provider_cols
    local provider = fit_columns(label, beside and provider_cols or room - 1)
    local name = {
      text = " " .. widgets.pad(provider, beside and provider_cols + 1 or 0),
      style = { fg = theme.text, bold = true },
    }
    local first = beside
    if not beside then
      lines[#lines + 1] = { name }
    end
    local note = row.status ~= "fresh" and row.status or row.note
    if note then
      lines[#lines + 1] = clip({
        first and name or { text = string.rep(" ", indent) },
        { text = note, style = { fg = row.status == "fresh" and theme.muted or theme.warn } },
      }, room)
      first = false
    end
    for _, window in ipairs(row.status == "fresh" and row.windows or {}) do
      local spans = { first and name or { text = string.rep(" ", indent) } }
      first = false
      spans[#spans + 1] = {
        text = widgets.pad(window_label(window.label, label_cols), label_cols + 1),
        style = window.binding and { fg = theme.accent, bold = true } or { fg = theme.muted },
      }
      if window.remaining then
        local tone = quota_tone(window.remaining)
        spans = joined(spans, bar(window.remaining / 100, cells, tone))
        spans[#spans + 1] = {
          text = string.format(" %3d%%", math.floor(window.remaining + 0.5)),
          style = { fg = tone, bold = true },
        }
        spans[#spans + 1] =
          { text = " " .. reset_in(window, now, whole_resets), style = { fg = theme.muted } }
      else
        spans[#spans + 1] = { text = window.status or "", style = { fg = theme.warn } }
      end
      lines[#lines + 1] = clip(spans, room)
      if window.reset and not window.resets_at then
        lines[#lines + 1] = clip({
          {
            text = string.rep(" ", indent) .. "↻ " .. window.reset,
            style = { fg = theme.muted },
          },
        }, room)
      end
    end
  end
  return lines
end

local function quota_card(reading, width, title, state)
  local room = card_width(width)
  local now = math.floor((thurbox.taken_at_ms or 0) / 1000)
  local right
  if state then
    right = { text = state, style = { fg = state == "ok" and theme.muted or theme.warn } }
  elseif reading.generated_at and now - reading.generated_at > 90 then
    right =
      { text = format.duration(now - reading.generated_at) .. " ago", style = { fg = theme.warn } }
  elseif reading.status == "ready" then
    local low = lowest_window(reading)
    if low and low.remaining <= QUOTA_WARN then
      right = {
        text = string.format("low %s %d%%", low.provider, math.floor(low.remaining + 0.5)),
        style = { fg = quota_tone(low.remaining) },
      }
    end
  end
  local lead
  if right and widgets.len(right.text) + widgets.len(title) + OVERLAY_GAPS > room then
    lead, right = right, nil
  end
  local lines
  if state and reading.status ~= "ready" then
    lines = {}
    wrapped(reading.reason or state, { fg = theme.muted }, room - 1, lines)
  else
    lines = quota_lines(reading, room, now)
  end
  if lead then
    table.insert(
      lines,
      1,
      { { text = " " .. fit_columns(lead.text, room - 1), style = lead.style } }
    )
  end
  return card(fit_columns(title, room - 2), theme.accent, lines, right)
end

local function automations_card(automations, width)
  local live = {}
  for _, entry in ipairs(automations) do
    if entry.enabled then
      live[#live + 1] = entry
    end
  end
  if #live == 0 then
    return nil
  end
  local room = card_width(width)
  local lines = {}
  for index = 1, math.min(#live, AUTOMATION_ROWS) do
    local entry = live[index]
    local outcome = entry.last_outcome
    local style = { fg = theme.muted }
    if outcome == "failed" or outcome == "error" then
      style = { fg = theme.bad }
    elseif outcome == "ok" or outcome == "success" then
      style = { fg = theme.ok }
    end
    local schedule = widgets.len(entry.schedule or "")
    local tail = outcome and 2 + widgets.len(outcome) or 0
    local spans = {
      {
        text = " " .. widgets.truncate(entry.name or "?", math.max(8, room - 3 - schedule - tail)),
        style = { fg = theme.secondary },
      },
    }
    if outcome then
      spans[#spans + 1] = { text = "  " .. outcome, style = style }
    end
    spans[#spans + 1] = { text = "  " .. (entry.schedule or ""), style = { fg = theme.muted } }
    lines[#lines + 1] = clip(spans, room)
  end
  if #live > AUTOMATION_ROWS then
    lines[#lines + 1] = {
      { text = string.format(" +%d more", #live - AUTOMATION_ROWS), style = { fg = theme.muted } },
    }
  end
  return card(fit_columns("AUTOMATIONS · " .. #live, room - 2), theme.accent, lines)
end

local function scroll(lines)
  local offset = math.min(state.info_scroll or 0, scroll_limit)
  state.info_scroll = math.max(0, math.min(scroll_limit, offset + lines))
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

local function card_line(node, at, width, height)
  local style = node.frame.border_style
  if at == 1 then
    local title = node.frame.title
    local right = (node.frame.overlay or {}).top_right or {}
    local rule = string.rep("─", math.max(0, width - 2 - cols(title) - cols(right)))
    return joined(
      { { text = "╭", style = style } },
      title,
      { { text = rule, style = style } },
      right,
      { { text = "╮", style = style } }
    )
  end
  if at == height then
    return { { text = "╰" .. string.rep("─", math.max(0, width - 2)) .. "╯", style = style } }
  end
  local inner = node.children[at - 1]
  local spans = inner and inner.text[1] or {}
  return joined(
    { { text = "│", style = style } },
    spans,
    { { text = string.rep(" ", math.max(0, width - 2 - cols(spans))) .. "│", style = style } }
  )
end

local function card_row(node, at, width)
  if not node.axis then
    return card_line(node, at, width, node.len)
  end
  local spans = {}
  for _, child in ipairs(node.children) do
    spans = joined(spans, card_line(child, at, child.len, node.len))
  end
  return spans
end

local function crop(row, from, to, width)
  local keep = to - from + 1
  if row.type == "text" and type(row.text) == "table" then
    local lines = {}
    for i = from, to do
      lines[#lines + 1] = row.text[i]
    end
    return { type = "text", len = keep, text = lines }
  end
  if row.axis or from > 1 or keep <= CARD_BORDERS then
    local lines = {}
    for at = from, to do
      lines[#lines + 1] = card_row(row, at, width)
    end
    return { type = "text", len = keep, text = lines }
  end
  local children = {}
  for i = 1, keep - CARD_BORDERS do
    children[#children + 1] = row.children[i]
  end
  local cropped = {}
  for key, value in pairs(row) do
    cropped[key] = value
  end
  cropped.children, cropped.len = children, keep
  return cropped
end

local function body(width)
  local snapshot = thurbox or {}
  local lean = setting("lean", false)
  local session = selected_session()
  local metrics = snapshot.metrics or {}
  local system = metrics.system
  local own = session and (metrics.sessions or {})[session.id] or nil

  local rows = {}
  local function add(node)
    if node then
      rows[#rows + 1] = node
    end
  end

  if session then
    add(session_card(session, own, width, lean))
    if own and own.agent then
      add(agent_tiles(own.agent, width, lean))
    end
  else
    add(
      line(
        clip(
          { { text = " no session selected", style = { fg = theme.muted } } },
          inner_width(width) - RIGHT_MARGIN
        )
      )
    )
  end

  add(quota_card(quota_reading(), width, "QUOTA"))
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
    add(quota_card(group.drawn, width, "⇅ " .. label, group.state))
  end

  -- The kernel publishes a zeroed machine table before its first sample.
  if not lean and system and (system.memory_total or 0) > 0 then
    add(system_tiles(system, width))
  end
  add(automations_card(snapshot.automations or {}, width))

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
  settings = {
    {
      id = "lean",
      desc = "leave out machine load, cost, model, main repository, diff numbers and ahead/behind",
      default = false,
    },
    {
      id = "accounts",
      desc = "extra quota accounts: claude:work=/home/me/.claude-work; codex:side=/home/me/.codex-side",
      default = "",
    },
  },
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
        local from = math.max(1, offset - at + 1)
        local to = math.min(length, offset + height - at)
        visible[#visible + 1] = (from == 1 and to == length) and row
          or crop(row, from, to, inner_width(width))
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
