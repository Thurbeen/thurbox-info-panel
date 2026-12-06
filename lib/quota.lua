-- JSON decoder adapted from thurbox-auto-continue (MIT).
local quota = {}
quota.MAX_DEPTH = 32

local ESCAPES =
  { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

--- Decode one JSON document. `null` reads as absent (nil), which is how every
--- caller here treats it. Returns nil and a reason for anything that is not
--- exactly one JSON value.
function quota.decode(text)
  if type(text) ~= "string" then
    return nil, "no output"
  end
  local pos, depth = 1, 0
  local function fail(what)
    error({ json = what .. " at byte " .. pos }, 0)
  end
  local function skip()
    pos = text:find("[^ \t\r\n]", pos) or (#text + 1)
  end
  local value
  local function str()
    local out = {}
    pos = pos + 1
    while true do
      local c = text:sub(pos, pos)
      if c == "" then
        fail("unterminated string")
      elseif c == '"' then
        pos = pos + 1
        return table.concat(out)
      elseif c == "\\" then
        local e = text:sub(pos + 1, pos + 1)
        if e == "u" then
          local hex = text:sub(pos + 2, pos + 5)
          local code = tonumber(hex, 16)
          if not code or #hex ~= 4 then
            fail("bad \\u escape")
          end
          pos = pos + 6
          -- A surrogate pair is one character.
          if code >= 0xD800 and code <= 0xDBFF and text:sub(pos, pos + 1) == "\\u" then
            local low = tonumber(text:sub(pos + 2, pos + 5), 16)
            if low and low >= 0xDC00 and low <= 0xDFFF then
              code = 0x10000 + (code - 0xD800) * 0x400 + (low - 0xDC00)
              pos = pos + 6
            end
          end
          out[#out + 1] = utf8.char(code)
        elseif ESCAPES[e] then
          out[#out + 1] = ESCAPES[e]
          pos = pos + 2
        else
          fail("bad escape")
        end
      else
        local stop = text:find('["\\]', pos) or (#text + 1)
        out[#out + 1] = text:sub(pos, stop - 1)
        pos = stop
      end
    end
  end
  value = function()
    skip()
    local c = text:sub(pos, pos)
    if c == "{" or c == "[" then
      depth = depth + 1
      if depth > quota.MAX_DEPTH then
        fail("nested too deep")
      end
    end
    if c == "{" then
      local obj = {}
      pos = pos + 1
      skip()
      if text:sub(pos, pos) == "}" then
        pos = pos + 1
        depth = depth - 1
        return obj
      end
      while true do
        skip()
        if text:sub(pos, pos) ~= '"' then
          fail("expected a key")
        end
        local key = str()
        skip()
        if text:sub(pos, pos) ~= ":" then
          fail("expected :")
        end
        pos = pos + 1
        obj[key] = value()
        skip()
        local d = text:sub(pos, pos)
        pos = pos + 1
        if d == "}" then
          depth = depth - 1
          return obj
        elseif d ~= "," then
          fail("expected , or }")
        end
      end
    elseif c == "[" then
      local arr, n = {}, 0
      pos = pos + 1
      skip()
      if text:sub(pos, pos) == "]" then
        pos = pos + 1
        depth = depth - 1
        return arr
      end
      while true do
        n = n + 1
        arr[n] = value()
        skip()
        local d = text:sub(pos, pos)
        pos = pos + 1
        if d == "]" then
          depth = depth - 1
          return arr
        elseif d ~= "," then
          fail("expected , or ]")
        end
      end
    elseif c == '"' then
      return str()
    elseif text:sub(pos, pos + 3) == "true" then
      pos = pos + 4
      return true
    elseif text:sub(pos, pos + 4) == "false" then
      pos = pos + 5
      return false
    elseif text:sub(pos, pos + 3) == "null" then
      pos = pos + 4
      return nil
    else
      local num = text:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
      if not num or num == "" or num == "-" then
        fail("unexpected character")
      end
      pos = pos + #num
      return tonumber(num) or fail("bad number")
    end
  end
  local ok, result = pcall(function()
    local v = value()
    skip()
    if pos <= #text then
      fail("trailing characters")
    end
    return v
  end)
  if not ok then
    return nil, type(result) == "table" and result.json or tostring(result)
  end
  if result == nil then
    return nil, "null"
  end
  return result
end

--- Epoch seconds from an ISO timestamp (`Z`, an offset, or a bare date at UTC
--- midnight), or from a number of seconds or milliseconds. Nil otherwise.
function quota.epoch(s)
  if type(s) == "number" then
    local seconds = s > 1e12 and s / 1000 or s
    if not (seconds > 0 and seconds < 1e11) then
      return nil
    end
    return math.floor(seconds)
  end
  if type(s) ~= "string" then
    return nil
  end
  local y, m, d = s:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)")
  if not y then
    return nil
  end
  local h, minute, sec = s:match("^%d%d%d%d%-%d%d%-%d%dT(%d%d):(%d%d):(%d%d)")
  local offset = 0
  if h then
    local sign, oh, om = s:match("([+-])(%d%d):(%d%d)$")
    if sign then
      offset = (tonumber(oh) * 3600 + tonumber(om) * 60) * (sign == "-" and -1 or 1)
    elseif not s:match("Z$") then
      return nil
    end
  elseif #s ~= 10 then
    return nil
  end
  y, m, d = tonumber(y), tonumber(m), tonumber(d)
  y = y - (m <= 2 and 1 or 0)
  local era = math.floor(y / 400)
  local yo = y - era * 400
  local mp = m + (m > 2 and -3 or 9)
  local days = era * 146097
    + yo * 365
    + math.floor(yo / 4)
    - math.floor(yo / 100)
    + math.floor((153 * mp + 2) / 5)
    + d
    - 1
    - 719468
  return days * 86400
    + tonumber(h or 0) * 3600
    + tonumber(minute or 0) * 60
    + tonumber(sec or 0)
    - offset
end

local function unavailable(reason)
  return { status = "unavailable", reason = reason, rows = {} }
end

local function first_line(s)
  if type(s) ~= "string" then
    return nil
  end
  s = s:gsub("\27%][^\7\27]*\7", "")
    :gsub("\27%][^\7\27]*\27\\", "")
    :gsub("\27%[[0-?]*[ -/]*[@-~]", "")
  for raw in s:gmatch("[^\r\n]+") do
    local line = raw:gsub("%c", " "):gsub("%s+", " "):match("^ ?(.-) ?$")
    if line ~= "" then
      if #line > 120 then
        line = line:sub(1, 117):gsub("[\128-\191]*$", ""):gsub("[\192-\255]$", "") .. "..."
      end
      return line
    end
  end
  return nil
end

local function object(value)
  return type(value) == "table" and value or {}
end

local function text(value)
  return type(value) == "string" and value ~= "" and value or nil
end

local function number(value)
  return type(value) == "number" and value == value and value or nil
end

local function percent(value)
  return math.max(0.0, math.min(100.0, value + 0.0))
end

local function shown(s)
  s = s:gsub("%c", " ")
  return #s > 40 and s:sub(1, 40):gsub("[\192-\255][\128-\191]*$", "") .. "…" or s
end

local function window(label, remaining, resets_at, reset)
  return {
    label = shown(label),
    remaining = percent(remaining),
    resets_at = resets_at,
    reset = not resets_at and text(reset) and shown(reset) or nil,
    status = "fresh",
  }
end

local function used_window(label, used, resets_at)
  used = number(used)
  return used and window(label, 100 - percent(used), resets_at)
end

local function claude(data)
  local windows = {}
  for _, raw in ipairs(object(data.limits)) do
    local entry = object(raw)
    local model = object(object(entry.scope).model)
    local group = entry.group
    local label = text(model.display_name) and model.display_name .. " week"
      or group == "session" and "session"
      or group == "weekly" and "week"
      or text(entry.kind)
      or "limit"
    windows[#windows + 1] = used_window(label, entry.percent, quota.epoch(entry.resets_at))
  end
  if #windows == 0 then
    for _, fixed in ipairs({
      { "five_hour", "session" },
      { "seven_day", "week" },
      { "seven_day_opus", "opus week" },
    }) do
      local raw = object(data[fixed[1]])
      windows[#windows + 1] = used_window(fixed[2], raw.utilization, quota.epoch(raw.resets_at))
    end
  end
  local extra = object(data.extra_usage)
  if extra.is_enabled == true then
    local used = number(extra.utilization)
    local spent, limit = number(extra.used_credits), number(extra.monthly_limit)
    if not used and spent and limit and limit > 0 then
      used = spent / limit * 100
    end
    windows[#windows + 1] = used_window("extra usage", used)
  end
  return windows
end

local CODEX_WINDOWS = { [18000] = "session", [604800] = "week" }

local function codex(data, at)
  local windows = {}
  local function pair(container, prefix)
    container = object(container)
    for index, key in ipairs({ "primary_window", "secondary_window" }) do
      local raw = object(container[key])
      local seconds = number(raw.limit_window_seconds)
      local label = seconds and CODEX_WINDOWS[seconds]
        or seconds and string.format("%gh window", seconds / 3600)
        or (index == 1 and "session" or "week")
      local after = number(raw.reset_after_seconds)
      local relative = after and after >= 0 and after < 1e10 and at
      local resets_at = quota.epoch(raw.reset_at) or (relative and at + math.floor(after))
      windows[#windows + 1] = used_window(prefix .. label, raw.used_percent, resets_at)
    end
  end
  pair(data.rate_limit or data.rate_limits or data, "")
  pair(data.code_review_rate_limit, "code review ")
  for _, raw in ipairs(object(data.additional_rate_limits)) do
    local item = object(raw)
    local name = text(item.limit_name) or text(item.metered_feature)
    if name then
      pair(item.rate_limit, name .. " ")
    end
  end
  return windows
end

local function copilot(data)
  local snapshots, ids = object(data.quota_snapshots), {}
  for id in pairs(snapshots) do
    ids[#ids + 1] = type(id) == "string" and id or nil
  end
  table.sort(ids)
  local windows = {}
  for _, id in ipairs(ids) do
    local item = object(snapshots[id])
    local remaining = number(item.percent_remaining)
    if remaining and item.unlimited ~= true then
      local resets_at = quota.epoch(item.quota_reset_at) or quota.epoch(data.quota_reset_date_utc)
      windows[#windows + 1] = window((id:gsub("_", " ")), remaining, resets_at)
    end
  end
  return windows
end

local function agy_fraction(bucket)
  local remaining = bucket.remaining
  local nested = object(remaining)
  return number(bucket.remainingFraction)
    or number(bucket.remaining_fraction)
    or number(remaining)
    or number(nested.remainingFraction)
    or number(nested.remaining_fraction)
end

local function agy_span(bucket)
  for _, key in ipairs({ "window", "bucketId", "bucket_id", "displayName" }) do
    local name = type(bucket[key]) == "string" and bucket[key]:lower() or ""
    if name:find("5h", 1, true) or name:find("5%-hour") or name:find("five[ _-]hour") then
      return "5-hour"
    elseif name:find("weekly", 1, true) then
      return "weekly"
    end
  end
  return "quota"
end

local function antigravity(data)
  local payload = data.response or data.summary or data
  local windows = {}
  for _, raw in ipairs(object(object(payload).groups)) do
    local group = object(raw)
    local name = text(group.displayName) or text(group.name) or "Quota"
    for _, raw_bucket in ipairs(object(group.buckets)) do
      local bucket = object(raw_bucket)
      local id = text(bucket.bucketId) or text(bucket.bucket_id) or text(bucket.id)
      local fraction = agy_fraction(bucket)
      if id and fraction and bucket.disabled ~= true then
        local family = (name .. " " .. id):lower()
        local label = family:find("gemini", 1, true) and "Gemini"
          or (family:find("claude", 1, true) or family:find("gpt", 1, true) or family:find(
            "3p",
            1,
            true
          )) and "Claude/GPT"
          or name
        local resets_at = quota.epoch(bucket.resetTime) or quota.epoch(bucket.reset_time)
        local f = math.max(0, math.min(1, fraction))
        windows[#windows + 1] =
          window(label .. " " .. agy_span(bucket), f * 100, resets_at, bucket.description)
      end
    end
  end
  return windows
end

local function amount(value)
  if type(value) == "string" and value:match("^%s*-?%d+%.?%d*%s*$") then
    return tonumber(value)
  end
  return number(value)
end

local function first(record, keys, read)
  for _, key in ipairs(keys) do
    local value = (read or amount)(record[key])
    if value then
      return value
    end
  end
end

local function any_epoch(value)
  return quota.epoch(amount(value) or value)
end

local OPENCODE_WINDOWS = {
  { { "rollingUsage", "rolling" }, "rolling" },
  { { "weeklyUsage", "weekly" }, "week" },
  { { "monthlyUsage", "monthly" }, "month" },
}

local OPENCODE_SPANS = {
  "windowSeconds",
  "window_seconds",
  "cycleSeconds",
  "cycle_seconds",
  "durationSeconds",
  "duration_seconds",
  "periodSeconds",
  "period_seconds",
}

local function opencode(data, at)
  local usage = object(data.usage)
  local windows = {}
  for _, spec in ipairs(OPENCODE_WINDOWS) do
    local record
    for _, key in ipairs(spec[1]) do
      record = record
        or (type(usage[key]) == "table" and usage[key])
        or (type(data[key]) == "table" and data[key])
    end
    record = object(record)
    local remaining = first(record, { "percentRemaining", "remainingPercent" })
    local used = first(record, { "percent", "percentUsed", "usedPercent", "usagePercent" })
    remaining = remaining
      or used and 100 - percent(used)
      or (text(record.status) or ""):lower() == "rate-limited" and 0
      or nil
    if remaining then
      local seconds = first(record, OPENCODE_SPANS)
      local label = spec[2] == "rolling" and seconds == 18000 and "session" or spec[2]
      local after = first(record, { "resetInSec", "reset_in_sec" })
      local resets_at = any_epoch(
        record.resetsAt or record.resetAt or record.reset_at or record.nextResetTime
      ) or (after and after >= 0 and after < 1e10 and at and at + math.floor(after)) or nil
      windows[#windows + 1] = window(label, remaining, resets_at)
    end
  end
  return windows
end

local MINIMAX_SPANS = { [18000] = "5h", [604800] = "7d" }

local function minimax_span(seconds, prefix)
  if seconds and seconds > 0 then
    if MINIMAX_SPANS[seconds] then
      return MINIMAX_SPANS[seconds]
    end
    for _, unit in ipairs({ { 86400, "d" }, { 3600, "h" }, { 60, "m" } }) do
      if seconds % unit[1] == 0 then
        return string.format("%d%s", math.floor(seconds / unit[1]), unit[2])
      end
    end
    return string.format("%ds", seconds)
  end
  return prefix == "current_weekly" and "weekly" or "current interval"
end

local MINIMAX_REFUSALS = { [1004] = "auth needed", [2049] = "auth needed", [1002] = "rate limited" }

local function minimax(data)
  local code = amount(object(data.base_resp).status_code)
  if code and code ~= 0 then
    return {}, nil, MINIMAX_REFUSALS[code] or string.format("refused %g", code)
  end
  local root = type(data.data) == "table" and data.data or data
  local balance = amount(root.available_amount)
  if balance then
    return {}, string.format("%g balance", balance)
  end
  local windows = {}
  for _, raw in ipairs(object(root.model_remains)) do
    local row = object(raw)
    local name = text(row.model_name)
    for _, prefix in ipairs(name and { "current_interval", "current_weekly" } or {}) do
      local status = amount(row[prefix .. "_status"])
      local total = amount(row[prefix .. "_total_count"])
      local left = amount(row[prefix .. "_usage_count"])
      local weekly = prefix == "current_weekly"
      local starts = any_epoch(row[weekly and "weekly_start_time" or "start_time"])
      local ends = any_epoch(row[weekly and "weekly_end_time" or "end_time"])
      local remaining = amount(row[prefix .. "_remaining_percent"])
        or total and left and total > 0 and left >= 0 and left <= total and left / total * 100
        or status == 2 and 0
        or nil
      if remaining and not (status == 3 and total == 0 and left == 0) then
        local span = minimax_span(starts and ends and ends - starts, prefix)
        windows[#windows + 1] = window(name .. " " .. span, remaining, ends)
      end
    end
  end
  return windows
end

local DEEPSEEK_CURRENCIES = { "USD", "CNY" }

local function deepseek(data)
  local totals = {}
  for _, raw in ipairs(object(data.balance_infos)) do
    local info = object(raw)
    if text(info.currency) and amount(info.total_balance) then
      totals[info.currency] = info.total_balance
    end
  end
  for _, currency in ipairs(DEEPSEEK_CURRENCIES) do
    if totals[currency] then
      return {}, string.format("%s %s left", totals[currency], currency)
    end
  end
  return {}
end

local function openrouter(data)
  local key = object(data.data)
  if type(data.data) ~= "table" then
    return {}
  end
  local limit, left = number(key.limit), number(key.limit_remaining)
  if key.limit == nil then
    return {}, "no spend cap"
  end
  if not (limit and limit >= 0 and left) then
    return {}
  end
  local remaining = limit > 0 and 100 - percent(math.max(0, limit - left) / limit * 100)
    or left <= 0 and 0
    or nil
  if not remaining then
    return {}
  end
  return { window("spend cap", remaining, nil, key.limit_reset) }
end

local function elevenlabs(data, at)
  local used, limit = number(data.character_count), number(data.character_limit)
  if not (used and limit and used >= 0 and limit > 0) then
    return {}
  end
  local reset = number(data.next_character_count_reset_unix)
  local resets_at = reset and reset >= 1e9 and quota.epoch(reset) or nil
  if resets_at and at and resets_at <= at then
    return {}
  end
  return { window("characters", math.max(0, (limit - used) / limit * 100), resets_at) }
end

local function commandcode_window(label, raw)
  local entry = object(raw)
  local used, cap = number(entry.used), number(entry.cap)
  if not (used and cap and used >= 0 and cap > 0) then
    return nil
  end
  local reset = entry.resetAt or entry.resetTime or entry.reset_at or entry.reset_time
  local resets_at = any_epoch(reset)
  resets_at = resets_at and resets_at >= 1e9 and resets_at or nil
  return window(label, 100 - percent(used / cap * 100), resets_at)
end

local function commandcode(data)
  local root = type(data.data) == "table" and data.data or data
  local windows = {}
  local limits = object(root.windowLimits)
  if limits.limited ~= false then
    windows[#windows + 1] = commandcode_window("5-hour", limits.fiveHour)
    windows[#windows + 1] = commandcode_window("week", limits.weekly)
    local others = {}
    for key, raw in pairs(limits) do
      if type(key) == "string" and key ~= "limited" and key ~= "fiveHour" and key ~= "weekly" then
        others[#others + 1] = { key, raw }
      end
    end
    table.sort(others, function(a, b)
      return a[1] < b[1]
    end)
    for _, other in ipairs(others) do
      local label = text(object(other[2]).label) or other[1]
      windows[#windows + 1] = commandcode_window(label, other[2])
    end
  end
  local parts = {}
  for _, key in ipairs({ "monthlyCredits", "purchasedCredits", "freeCredits" }) do
    local value = number(root[key])
    parts[#parts + 1] = value and value >= 0 and value or nil
  end
  local total = #parts == 3 and parts[1] + parts[2] + parts[3]
  local credits = total
    and string.format(total % 1 == 0 and "%.0f credits" or "%.2f credits", total)
  return windows, credits or nil
end

local function rounded(value)
  return value and math.floor(value + 0.5)
end

local CURSOR_PLAN = {
  { "totalPercentUsed", "included usage" },
  { "autoPercentUsed", "auto usage" },
  { "apiPercentUsed", "API usage" },
}

local function cursor(data)
  local usage = object(data.usage)
  local resets_at = any_epoch(usage.billingCycleEnd)
  local plan = object(usage.planUsage)
  local windows = {}
  for _, spec in ipairs(CURSOR_PLAN) do
    windows[#windows + 1] = used_window(spec[2], rounded(amount(plan[spec[1]])), resets_at)
  end
  local spend = object(usage.spendLimitUsage)
  local limit = amount(spend.individualLimit)
  local left = amount(spend.individualRemaining)
  local used = amount(spend.individualUsed) or limit and left and limit - left
  if limit and limit > 0 and used then
    windows[#windows + 1] = used_window("spend limit", rounded(used / limit * 100), resets_at)
  end
  local sand = object(data.sand)
  local pooled = sand.usesPooledEnterpriseAllowance or sand.uses_pooled_enterprise_allowance
  if pooled ~= true then
    local reset = any_epoch(sand.nextResetTimestampUtc or sand.next_reset_timestamp_utc)
    local share = amount(sand.usagePercent) or amount(sand.usage_percent)
    windows[#windows + 1] = used_window("Grok Bot", rounded(share), reset)
  end
  return windows
end

local function share_used(value)
  value = amount(value)
  return value and (value <= 1 and value * 100 or value)
end

local function alibaba_epoch(value)
  value = amount(value) or value
  if type(value) == "number" then
    return quota.epoch(value > 1e11 and value / 1000 or value)
  end
  return quota.epoch(value)
end

local ALIBABA_NESTED = { "limit", "quota", "modelLimit", "model_limit" }
local ALIBABA_RESETS = { "resetsAt", "resetAt", "reset_at", "per1WeekResetTime", "nextResetTime" }

local function alibaba_limit(raw)
  local merged = {}
  for key, value in pairs(object(raw)) do
    merged[key] = value
  end
  for _, key in ipairs(ALIBABA_NESTED) do
    if type(merged[key]) == "table" then
      for k, v in pairs(merged[key]) do
        merged[k] = v
      end
      break
    end
  end
  local name = text(merged.model) or text(merged.modelName) or text(merged.model_name)
  local remaining = first(merged, { "percentRemaining", "remainingPercent" })
  local used = share_used(merged.per1WeekPercentage)
    or first(merged, { "percentUsed", "usedPercent", "usagePercent", "percentage", "percent" })
  remaining = remaining or used and 100 - percent(used)
  if not (name and remaining) then
    return nil
  end
  local reset
  for _, key in ipairs(ALIBABA_RESETS) do
    reset = reset or merged[key]
  end
  return window(name, remaining, alibaba_epoch(reset))
end

local function alibaba(data)
  local windows = {}
  local week = share_used(data.per1WeekPercentage)
  if week then
    windows[1] = window("week", 100 - percent(week), alibaba_epoch(data.per1WeekResetTime))
  end
  for _, raw in ipairs(object(data.limits)) do
    windows[#windows + 1] = alibaba_limit(raw)
  end
  return windows
end

local function higgsfield_grant(items, remaining)
  local grant
  for _, raw in ipairs(items) do
    local item = object(raw)
    local credits, at = amount(item.credits), quota.epoch(item.created_at)
    if not (credits and at) then
      return nil
    end
    if credits > 0 then
      local name = (text(item.display_name) or ""):lower():match("^%s*(.-)%s*$")
      if grant or item.action ~= "grant" or name ~= "subscription credits" then
        return nil
      end
      grant = { limit = credits, at = at }
    end
  end
  if not grant then
    return nil
  end
  local expected = grant.limit
  for _, raw in ipairs(items) do
    if quota.epoch(raw.created_at) > grant.at then
      expected = expected + amount(raw.credits)
    end
  end
  return math.abs(remaining - expected) <= 0.01 and grant.limit or nil
end

local function higgsfield(data)
  local remaining = amount(object(data.status).credits)
  if not remaining then
    return {}
  end
  local spent = object(data.transactions)
  local items = type(spent.items) == "table" and spent.items or spent
  local limit = higgsfield_grant(items, remaining)
  local windows = { limit and window("credits", remaining / limit * 100) }
  return windows, string.format("%g credits", remaining)
end

local MUSE_WINDOWS = { { "window" }, { "weekly", "week" } }

local function muse_label(minutes)
  if minutes == 300 then
    return "session"
  elseif minutes and minutes > 0 then
    return string.format("%gh window", math.floor(minutes / 60 * 100 + 0.5) / 100)
  end
  return "window"
end

local function muse(data, at)
  if data.is_subs_active == false then
    return {}, "no active subscription"
  end
  local usage = object(data.subs_usage)
  local windows = {}
  for _, spec in ipairs(MUSE_WINDOWS) do
    local raw = object(usage[spec[1]])
    local used, reset = number(raw.used_percent), number(raw.resets_at)
    local resets_at = reset and reset >= 1e9 and reset < 1e11 and math.floor(reset) or nil
    local finished = resets_at and at and resets_at <= at
    if used and used >= 0 and not finished then
      local label = spec[2] or muse_label(number(raw.window_duration_mins))
      windows[#windows + 1] = used_window(label, math.min(100, used), resets_at)
    end
  end
  return windows
end

local KIMI_USAGES = {
  { "limit_5h", "five_hour", "session" },
  { "limit_7d", "weekly", "week" },
  { "limit_month_total", "month_total", "month" },
}

local KIMI_UNITS = {
  TIME_UNIT_SECOND = 1,
  TIME_UNIT_MINUTE = 60,
  TIME_UNIT_HOUR = 3600,
  TIME_UNIT_DAY = 86400,
}

local function kimi_reset(record)
  for _, key in ipairs({ "resetTime", "resetAt", "reset_time", "reset_at" }) do
    local value = type(record[key]) == "string" and quota.epoch(record[key])
    if value then
      return value
    end
  end
end

local function kimi_detail(raw)
  local detail = object(raw)
  local limit = amount(detail.limit)
  if not (limit and limit > 0) then
    return nil
  end
  local used, left = amount(detail.used), amount(detail.remaining)
  used = used and used >= 0 and used or left and math.max(0, limit - left)
  return used and { used = percent(used / limit * 100), resets_at = kimi_reset(detail) }
end

local function kimi(data)
  local found, order = {}, {}
  local function offer(id, label, used, resets_at)
    local seen = found[id]
    if not seen then
      found[id] = { label = label, used = used, resets_at = resets_at }
      order[#order + 1] = id
    elseif used > seen.used then
      seen.used, seen.resets_at = used, resets_at or seen.resets_at
    else
      seen.resets_at = seen.resets_at or resets_at
    end
  end
  local usages = object(data.usages)
  for _, spec in ipairs(KIMI_USAGES) do
    local record = object(usages[spec[1]])
    local ratio = amount(record.used_ratio)
    if ratio and ratio >= 0 then
      offer(spec[2], spec[3], percent(ratio * 100), kimi_reset(record))
    end
  end
  local weekly = kimi_detail(data.usage)
  if weekly then
    offer("weekly", "week", weekly.used, weekly.resets_at)
  end
  local session_taken = false
  for index, raw in ipairs(object(data.limits)) do
    local entry = object(raw)
    local span = object(entry.window)
    local seconds = (amount(span.duration) or 0) * (KIMI_UNITS[span.timeUnit] or 0)
    local detail = kimi_detail(entry.detail)
    if detail and seconds == 18000 and not session_taken then
      session_taken = true
      offer("five_hour", "session", detail.used, detail.resets_at)
    elseif detail then
      offer("limit:" .. index, "limit " .. index, detail.used, detail.resets_at)
    end
  end
  local windows = {}
  for _, id in ipairs(order) do
    local w = found[id]
    windows[#windows + 1] = window(w.label, 100 - w.used, w.resets_at)
  end
  if #windows == 0 then
    for key in pairs(data) do
      if key ~= "goods_version" and key ~= "boosterWallet" and next(object(data[key])) then
        return {}
      end
    end
    return {}, "no quota"
  end
  return windows
end

local function integer(value)
  if type(value) == "string" and value:match("^%-?%d+$") then
    value = tonumber(value)
  end
  return math.type(value) == "integer" and value
    or number(value) and value % 1 == 0 and math.abs(value) < 2 ^ 53 and value
    or nil
end

local function devin_window(label, status, keys, at)
  local has_percent, has_reset = status[keys[1]] ~= nil, status[keys[2]] ~= nil
  local remaining, reset = integer(status[keys[1]]), integer(status[keys[2]])
  local resets_at = reset and reset > 0 and quota.epoch(reset) or nil
  if not (has_percent or has_reset) or resets_at and at and resets_at <= at then
    return nil
  elseif has_percent and not (remaining and remaining >= 0 and remaining <= 100) then
    return nil
  elseif not has_percent and not resets_at then
    return nil
  end
  return window(label, remaining or 0, resets_at)
end

local function devin(data, at)
  if type(data.userStatus) ~= "table" then
    return {}
  end
  local status = object(data.userStatus.planStatus)
  local plan = object(data.planInfo)
  local micros = integer(status.overageBalanceMicros)
  local note = micros and micros >= 0 and string.format("%.2f USD left", micros / 1e6) or nil
  if plan.billingStrategy ~= "BILLING_STRATEGY_QUOTA" then
    return {}, note or "no quota"
  end
  local windows = {
    devin_window("week", status, { "weeklyQuotaRemainingPercent", "weeklyQuotaResetAtUnix" }, at),
  }
  if plan.hideDailyQuota == false then
    windows[#windows + 1] =
      devin_window("day", status, { "dailyQuotaRemainingPercent", "dailyQuotaResetAtUnix" }, at)
  end
  return windows, note
end

quota.PROVIDERS = {
  claude = claude,
  codex = codex,
  copilot = copilot,
  antigravity = antigravity,
  opencode = opencode,
  minimax = minimax,
  mimo = function()
    return {}
  end,
  deepseek = deepseek,
  openrouter = openrouter,
  elevenlabs = elevenlabs,
  commandcode = commandcode,
  cursor = cursor,
  alibaba = alibaba,
  higgsfield = higgsfield,
  muse = muse,
  kimi = kimi,
  devin = devin,
}

local function keys_of(data)
  local keys = {}
  for key in pairs(data) do
    keys[#keys + 1] = shown(tostring(key))
  end
  table.sort(keys)
  if #keys > 4 then
    keys = { keys[1], keys[2], keys[3], keys[4], "…" }
  end
  return #keys > 0 and table.concat(keys, ", ") or "nothing"
end

local function frame_status(status)
  local tool = status:match("^missing (%S+)$")
  if tool then
    return tool .. " not found"
  elseif status == "000" then
    return "unreachable"
  elseif status == "401" or status == "403" then
    return "auth needed"
  elseif status == "timeout" then
    return "timed out"
  elseif status == "deferred" then
    return "read deferred"
  elseif status == "nologin" then
    return "logged out"
  elseif status:match("^exit %d+$") then
    return status
  end
  return "http " .. status
end

--- One provider's row from its frame: its windows when the body names any,
--- else what went wrong. `at` is when the probe ran, for relative resets.
function quota.row(provider, status, body, at)
  local row = { provider = provider, account = "default", windows = {}, bindings = {} }
  if status == "keyonly" then
    row.status, row.note = "fresh", "no quota API"
    return row
  end
  if status ~= "200" then
    row.status = frame_status(status)
    return row
  end
  local data = quota.decode(body)
  if type(data) ~= "table" then
    row.status = "unreadable reply"
    return row
  end
  local windows, note, refusal = quota.PROVIDERS[provider](data, at)
  if refusal then
    row.status = refusal
    return row
  end
  row.note = note
  if #windows == 0 and note then
    row.status = "fresh"
    return row
  end
  if #windows == 0 then
    row.status = "no quota in: " .. keys_of(data)
    return row
  end
  local lowest = math.huge
  for _, w in ipairs(windows) do
    lowest = math.min(lowest, w.remaining)
  end
  for _, w in ipairs(windows) do
    w.binding = w.remaining == lowest
    row.bindings[#row.bindings + 1] = w.binding and w or nil
  end
  row.status, row.windows = "fresh", windows
  return row
end

--- The probe's output as `at` and a list of `{ provider, status, body }`,
--- unknown providers left out.
function quota.frames(stdout)
  local at, frames, current = nil, {}, nil
  local body = {}
  local function close()
    if current then
      current.body = table.concat(body, "\n")
      frames[#frames + 1] = current
    end
    current, body = nil, {}
  end
  for line in (stdout .. "\n"):gmatch("([^\n]*)\n") do
    local name, account, status = line:match("^@@(%w+)@([%w._%-]+) (.*)$")
    if not name then
      name, status = line:match("^@@(%w+) (.*)$")
    end
    if name == "at" then
      close()
      at = tonumber(status)
    elseif name then
      close()
      if quota.PROVIDERS[name] then
        current = { provider = name, account = account or "default", status = status }
      end
    elseif current and #body == 0 and line:sub(1, 1) == ":" then
      body[1] = line:sub(2)
    end
  end
  close()
  return at, frames
end

local function beside_their_provider(rows)
  local order, groups = {}, {}
  for _, row in ipairs(rows) do
    if not groups[row.provider] then
      groups[row.provider] = {}
      order[#order + 1] = row.provider
    end
    local group = groups[row.provider]
    if row.account == "default" then
      table.insert(group, 1, row)
    else
      group[#group + 1] = row
    end
  end
  local out = {}
  for _, provider in ipairs(order) do
    for _, row in ipairs(groups[provider]) do
      out[#out + 1] = row
    end
  end
  return out
end

--- `timeout` is the one the run was asked with, so a timeout can say how long.
function quota.parse(answer, now, timeout)
  if not answer or answer.state == "pending" then
    return { status = "loading", rows = {} }
  end
  if answer.state ~= "done" then
    -- Thurbox's own reason; it names an empty session id with a double space.
    local why = type(answer.error) == "string" and answer.error:gsub("%s+", " ") or nil
    return unavailable(why or "not finished")
  end
  if answer.timed_out then
    return unavailable(timeout and ("timed out after " .. timeout .. "s") or "timed out")
  end
  if answer.truncated then
    return unavailable("output truncated")
  end
  if answer.status == nil then
    return unavailable("killed by a signal")
  end
  if answer.status ~= 0 then
    local line = first_line(answer.stderr) or first_line(answer.stdout)
    return unavailable("exit " .. answer.status .. (line and (": " .. line) or ""))
  end
  local at, frames = quota.frames(type(answer.stdout) == "string" and answer.stdout or "")
  if not at then
    return unavailable("unreadable output: " .. (first_line(answer.stdout) or "empty"))
  end
  local aged = now and now - at > 300
  local rows = {}
  for _, frame in ipairs(frames) do
    local row = quota.row(frame.provider, frame.status, frame.body, at)
    row.account = frame.account
    if aged and row.status == "fresh" then
      row.status, row.bindings, row.note = "stale", {}, nil
      for _, w in ipairs(row.windows) do
        w.remaining, w.status, w.binding = nil, "stale", false
      end
    end
    rows[#rows + 1] = row
  end
  return { status = "ready", rows = beside_their_provider(rows), generated_at = at }
end
return quota
