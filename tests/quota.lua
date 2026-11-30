local q = dofile("lib/quota.lua")
local function read(path)
  local f = assert(io.open(path))
  local s = f:read("a")
  f:close()
  return s
end
local function done(stdout)
  return { state = "done", status = 0, stdout = stdout }
end
local function labels(row)
  local out = {}
  for _, w in ipairs(row.windows) do
    out[#out + 1] = w.label .. "=" .. tostring(w.remaining and math.floor(w.remaining + 0.5))
  end
  return table.concat(out, ",")
end
local function row(provider, body, at)
  return q.row(provider, "200", body, at or 1791374400)
end

local now = 1791374400
local several = read("tests/fixtures/several.txt")
local model = q.parse(done(several), now)
assert(model.status == "ready" and model.generated_at == now)
assert(#model.rows == 4, "one row per provider frame")
assert(labels(model.rows[1]) == "session=80,week=60,Opus week=90", labels(model.rows[1]))
assert(model.rows[1].windows[2].binding and not model.rows[1].windows[1].binding)
assert(model.rows[1].bindings[1].resets_at == q.epoch("2026-10-12T12:00:00Z"))
assert(q.parse(done(several), now + 301).rows[1].status == "stale")
for _, w in ipairs(q.parse(done(several), now + 301).rows[1].windows) do
  assert(w.remaining == nil and w.status == "stale", "stale is never fresh capacity")
end
local forged = q.parse(done("@@at 1\n@@claude 200\n:@@at junk\n@@codex 401\n:\n"), 1)
assert(forged.status == "ready" and #forged.rows == 2, "a body cannot start a frame")
assert(forged.rows[1].status == "unreadable reply" and forged.generated_at == 1)
local noisy =
  q.row("copilot", "200", '{"quota_snapshots":{"a\\u001b[31m":{"percent_remaining":5}},"x":1}', 1)
assert(not noisy.windows[1].label:find("\27", 1, true), "escape reached the screen")
local future = q.parse(done("@@at 1\n@@future 200\n:{}\n@@codex 401\n:\n"), 1)
assert(#future.rows == 1 and future.rows[1].provider == "codex")

assert(q.epoch("2026-10-07T14:00:00+02:00") == now)
assert(q.epoch("2026-10-07T12:00:00.987654+00:00") == now)
assert(q.epoch("2026-10-07") == now - 12 * 3600)
assert(q.epoch(now) == now and q.epoch(now * 1000) == now)
assert(q.epoch("2026-10-07T12:00:00") == nil, "a time with no zone is ambiguous")
assert(q.epoch("soon") == nil and q.epoch(0 / 0) == nil)
assert(q.epoch(math.huge) == nil and q.epoch(-5) == nil)

local claude = row("claude", read("tests/fixtures/providers/claude.json"))
assert(labels(claude) == "session=80,week=60,Opus week=90", labels(claude))
local legacy = row("claude", read("tests/fixtures/providers/claude-legacy.json"))
assert(labels(legacy) == "session=25,week=70,extra usage=75", labels(legacy))
local unknown_limit = row("claude", '{"limits":[{"kind":"burst","percent":150}]}')
assert(labels(unknown_limit) == "burst=0", "a percent over 100 clamps")

local codex = row("codex", read("tests/fixtures/providers/codex.json"))
assert(labels(codex) == "session=33,week=45,GPT-5-Codex-Spark session=100", labels(codex))
local odd = row(
  "codex",
  '{"rate_limits":{"primary_window":{"used_percent":10,"limit_window_seconds":10800,'
    .. '"reset_after_seconds":60}},"code_review_rate_limit":{"primary_window":{"used_percent":5}}}'
)
assert(labels(odd) == "3h window=90,code review session=95", labels(odd))
assert(odd.windows[1].resets_at == now + 60)

local copilot = row("copilot", read("tests/fixtures/providers/copilot.json"))
assert(labels(copilot) == "premium interactions=43", labels(copilot))
assert(copilot.windows[1].resets_at == q.epoch("2026-11-01T00:00:00Z"))

local agy = row("antigravity", read("tests/fixtures/providers/antigravity.json"))
assert(labels(agy) == "Gemini 5-hour=75,Gemini weekly=50,Claude/GPT weekly=100", labels(agy))
local nested = row(
  "antigravity",
  '{"groups":[{"name":"Flash","buckets":[{"id":"f","remaining":{"remainingFraction":0.2},'
    .. '"description":"resets at midnight"}]}]}'
)
assert(labels(nested) == "Flash quota=20", labels(nested))
assert(nested.windows[1].reset == "resets at midnight" and not nested.windows[1].resets_at)

local tie = row(
  "codex",
  '{"rate_limit":{"primary_window":{"used_percent":100},"secondary_window":{"used_percent":100}}}'
)
assert(#tie.bindings == 2 and tie.windows[1].remaining == 0)

local function status(provider, code, body)
  return q.row(provider, code, body or "", now).status
end
assert(status("claude", "401") == "auth needed" and status("copilot", "403") == "auth needed")
assert(status("codex", "missing curl") == "curl not found")
assert(status("claude", "000") == "unreachable")
assert(status("claude", "500", "oops") == "http 500")
assert(status("claude", "200", "<html>") == "unreadable reply")
assert(status("claude", "200", '{"error":{"type":"x"},"z":1}') == "no quota in: error, z")
assert(
  status("copilot", "200", '{"a":1,"b":2,"c":3,"d":4,"e":5}') == "no quota in: a, b, c, d, …"
)

local opencode = row("opencode", read("tests/fixtures/providers/opencode.json"))
assert(labels(opencode) == "session=60,week=25,month=90", labels(opencode))
assert(opencode.windows[3].resets_at == now + 3600)
local rolling = row("opencode", '{"rolling":{"percent":"10"},"weekly":{"status":"rate-limited"}}')
assert(labels(rolling) == "rolling=90,week=0", labels(rolling))

local minimax = row("minimax", read("tests/fixtures/providers/minimax.json"))
assert(labels(minimax) == "MiniMax-M2 5h=80,MiniMax-M2 7d=35", labels(minimax))
local spent = row(
  "minimax",
  '{"model_remains":[{"model_name":"M","current_interval_status":2,"start_time":1796083200,"end_time":1796090400}]}'
)
assert(labels(spent) == "M 2h=0", labels(spent))
assert(status("minimax", "200", '{"base_resp":{"status_code":1002}}') == "rate limited")
assert(status("minimax", "200", '{"base_resp":{"status_code":7}}') == "refused 7")
assert(row("minimax", '{"data":{"available_amount":3}}').note == "3 balance")

local deepseek = row("deepseek", read("tests/fixtures/providers/deepseek.json"))
assert(deepseek.status == "fresh" and deepseek.note == "12.34 USD left", deepseek.note)
local yuan =
  row("deepseek", '{"is_available":true,"balance_infos":[{"currency":"CNY","total_balance":"9"}]}')
assert(yuan.note == "9 CNY left", yuan.note)
assert(status("deepseek", "200", '{"is_available":false}') == "no quota in: is_available")

local openrouter = row("openrouter", read("tests/fixtures/providers/openrouter.json"))
assert(labels(openrouter) == "spend cap=25" and openrouter.windows[1].reset == "monthly")
assert(row("openrouter", '{"data":{"limit":null}}').note == "no spend cap")
assert(labels(row("openrouter", '{"data":{"limit":0,"limit_remaining":0}}')) == "spend cap=0")
assert(
  status("openrouter", "200", '{"data":{"limit":0,"limit_remaining":3}}') == "no quota in: data"
)

local elevenlabs = row("elevenlabs", read("tests/fixtures/providers/elevenlabs.json"))
assert(labels(elevenlabs) == "characters=75", labels(elevenlabs))
local expired = '{"character_count":1,"character_limit":2,"next_character_count_reset_unix":'
  .. (now - 1)
  .. "}"
assert(#q.row("elevenlabs", "200", expired, now).windows == 0, "a finished cycle is not headroom")

local commandcode = row("commandcode", read("tests/fixtures/providers/commandcode.json"))
assert(labels(commandcode) == "5-hour=75,week=100", labels(commandcode))
assert(commandcode.note == "1000 credits" and not commandcode.windows[2].resets_at)
local partial = row(
  "commandcode",
  '{"monthlyCredits":5,"windowLimits":{"burst":{"label":"Burst","used":1,"cap":4}}}'
)
assert(labels(partial) == "Burst=75" and partial.note == nil, labels(partial))

local big = '{"monthlyCredits":1234567,"purchasedCredits":0.5,"freeCredits":0}'
assert(row("commandcode", big).note == "1234567.50 credits", row("commandcode", big).note)
local opencode_cycle = row("opencode", '{"rolling":{"percent":1,"cycleSeconds":18000}}')
assert(labels(opencode_cycle) == "session=99", labels(opencode_cycle))

local mimo = q.row("mimo", "keyonly", "", now)
assert(mimo.status == "fresh" and mimo.note == "no quota API" and #mimo.windows == 0)
assert(status("mimo", "missing curl") == "curl not found")
assert(
  q.parse(done("@@at 1\n@@deepseek 200\n" .. read("tests/fixtures/providers/deepseek.json")), 302).rows[1].note
    == nil
)

assert(q.decode(string.rep("[", 33) .. string.rep("]", 33)) == nil)
assert(q.decode(string.rep("[", 32) .. string.rep("]", 32)) ~= nil)

local function reason(answer)
  local r = q.parse(answer, now, 30)
  assert(r.status == "unavailable", "want unavailable, got " .. tostring(r.status))
  return r.reason
end
assert(
  reason({ state = "failed", error = "no session  to run it in" }) == "no session to run it in"
)
assert(reason({ state = "done", stdout = "", timed_out = true }) == "timed out after 30s")
assert(reason({ state = "done", status = 0, stdout = "@", truncated = true }) == "output truncated")
assert(reason({ state = "done", stdout = "" }) == "killed by a signal")
assert(
  reason({ state = "done", status = 2, stdout = "", stderr = "\n  bad flag\nusage" })
    == "exit 2: bad flag"
)
assert(reason({ state = "done", status = 3, stdout = "", stderr = "" }) == "exit 3")
assert(
  reason({ state = "done", status = 1, stdout = "", stderr = "\27[31mError:\27[0m boom\n" })
    == "exit 1: Error: boom"
)
assert(
  reason({ state = "done", status = 1, stdout = "", stderr = "\27]0;t\7a\tb \27[38:5:1mc" })
    == "exit 1: a b c"
)
local long = reason({ state = "done", status = 1, stdout = "", stderr = string.rep("x", 5000) })
assert(#long <= 128, "reason must be bounded, got " .. #long)
assert(reason(done("{broken")) == "unreadable output: {broken")
assert(reason(done("")) == "unreadable output: empty")
local no_ssh = q.parse({ state = "done", status = 127, stderr = "sh: 1: ssh: not found" }, now)
assert(no_ssh.reason == "exit 127: sh: 1: ssh: not found", no_ssh.reason)
local kimi_map = row(
  "kimi",
  '{"usages":{"limit_5h":{"used_ratio":0.1,"resetTime":"2026-10-07T17:00:00Z"},"limit_7d":{"used_ratio":"0.5"},'
    .. '"limit_month_total":{"used_ratio":1.2},"limit_month_code":{"used_ratio":0.3}}}'
)
assert(labels(kimi_map) == "session=90,week=50,month=0", labels(kimi_map))
assert(kimi_map.windows[1].resets_at == now + 5 * 3600 and not kimi_map.windows[2].resets_at)
local kimi_counts = row(
  "kimi",
  '{"usage":{"limit":100,"remaining":30,"reset_at":"2026-10-08T00:00:00Z"},"limits":['
    .. '{"window":{"duration":5,"timeUnit":"TIME_UNIT_HOUR"},"detail":{"limit":10,"used":4}},'
    .. '{"window":{"duration":18000,"timeUnit":"TIME_UNIT_SECOND"},"detail":{"limit":10,"used":1}}]}'
)
assert(labels(kimi_counts) == "week=30,session=60,limit 2=90", labels(kimi_counts))
assert(kimi_counts.windows[1].resets_at == q.epoch("2026-10-08T00:00:00Z"))
local kimi_both = row("kimi", read("tests/fixtures/providers/kimi.json"))
assert(labels(kimi_both) == "session=75,week=8,limit 2=80", labels(kimi_both))
local kimi_borrow = row(
  "kimi",
  '{"usages":{"limit_7d":{"used_ratio":0.9}},"usage":{"limit":2,"used":1,"resetAt":"2026-10-08T00:00:00Z"}}'
)
assert(labels(kimi_borrow) == "week=10", labels(kimi_borrow))
assert(kimi_borrow.windows[1].resets_at == q.epoch("2026-10-08T00:00:00Z"), "reset borrowed")
local kimi_empty = row("kimi", '{"usages":{},"limits":[],"goods_version":"v1"}')
assert(kimi_empty.status == "fresh" and kimi_empty.note == "no quota", tostring(kimi_empty.note))
assert(status("kimi", "200", '{"usage":{"limit":0}}') == "no quota in: usage")

local function devin(plan_status, plan_info)
  return row(
    "devin",
    '{"userStatus":{"planStatus":'
      .. plan_status
      .. '},"planInfo":'
      .. (plan_info or '{"billingStrategy":"BILLING_STRATEGY_QUOTA","hideDailyQuota":false}')
      .. "}"
  )
end
local devin_fixture = row("devin", read("tests/fixtures/providers/devin.json"))
assert(labels(devin_fixture) == "week=40,day=0", "an omitted percent with a reset is 0 left")
assert(devin_fixture.note == "2.50 USD left", devin_fixture.note)
local no_reset =
  devin('{"weeklyQuotaRemainingPercent":70}', '{"billingStrategy":"BILLING_STRATEGY_QUOTA"}')
assert(labels(no_reset) == "week=70" and not no_reset.windows[1].resets_at, labels(no_reset))
assert(
  status(
    "devin",
    "200",
    '{"userStatus":{"planStatus":{"weeklyQuotaResetAtUnix":"0"}},'
      .. '"planInfo":{"billingStrategy":"BILLING_STRATEGY_QUOTA"}}'
  ) == "no quota in: planInfo, userStatus",
  "a zero reset with no percent is no window"
)
local finished =
  devin('{"weeklyQuotaRemainingPercent":5,"weeklyQuotaResetAtUnix":' .. (now - 1) .. "}")
assert(#finished.windows == 0, "a finished cycle is no window")
local hidden = devin(
  '{"weeklyQuotaRemainingPercent":5,"dailyQuotaRemainingPercent":9}',
  '{"billingStrategy":"BILLING_STRATEGY_QUOTA","hideDailyQuota":true}'
)
assert(labels(hidden) == "week=5", labels(hidden))
assert(
  labels(devin('{"weeklyQuotaRemainingPercent":40.5,"dailyQuotaRemainingPercent":"9"}')) == "day=9"
)
local credits =
  devin('{"overageBalanceMicros":1000000}', '{"billingStrategy":"BILLING_STRATEGY_CREDITS"}')
assert(credits.status == "fresh" and credits.note == "1.00 USD left", credits.note)
assert(devin("{}", "{}").note == "no quota")

local cursor = q.row(
  "cursor",
  "200",
  '{"usage":' .. read("tests/fixtures/providers/cursor-usage.json") .. ',"sand":null}',
  now
)
assert(
  labels(cursor) == "included usage=60,auto usage=88,API usage=30,spend limit=75",
  labels(cursor)
)
local pooled = row(
  "cursor",
  '{"usage":{"spendLimitUsage":{"individualLimit":400,"individualRemaining":100}},'
    .. '"sand":{"uses_pooled_enterprise_allowance":true,"usage_percent":5}}'
)
assert(labels(pooled) == "spend limit=25", labels(pooled))

local alibaba =
  row("alibaba", '{"per1WeekPercentage":"35","limits":[{"model":"m","quota":{"usedPercent":30}}]}')
assert(labels(alibaba) == "week=65,m=70", labels(alibaba))

local function higgsfield(balance, items)
  return row(
    "higgsfield",
    '{"status":{"credits":' .. balance .. '},"transactions":' .. items .. "}"
  )
end
local GRANT =
  '{"action":"grant","display_name":" Subscription Credits ","created_at":"2026-10-01T00:00:00Z","credits":100}'
local SPEND =
  '{"action":"spend","display_name":"Video","created_at":"2026-10-02T00:00:00Z","credits":-20}'
assert(labels(higgsfield(80, "[" .. GRANT .. "," .. SPEND .. "]")) == "credits=80")
local drifted = higgsfield(70, "[" .. GRANT .. "," .. SPEND .. "]")
assert(
  #drifted.windows == 0 and drifted.note == "70 credits",
  "a balance off the grant is no window"
)
assert(#higgsfield(180, "[" .. GRANT .. "," .. GRANT .. "]").windows == 0, "two grants")
assert(#higgsfield(80, '{"items":[' .. GRANT .. ',{"action":"spend","credits":-20}]}').windows == 0)
assert(#higgsfield(100, "null").windows == 0)
local bare_spend = '{"created_at":"2026-10-02T00:00:00Z","credits":-20}'
assert(
  labels(higgsfield(80, "[" .. GRANT .. "," .. bare_spend .. "]")) == "credits=80",
  "a debit needs no name"
)

local inactive = row("muse", '{"is_subs_active":false,"subs_usage":{"weekly":{"used_percent":1}}}')
assert(inactive.status == "fresh" and inactive.note == "no active subscription")
local muse = row(
  "muse",
  '{"is_subs_active":true,"subs_usage":{"window":{"used_percent":150,"window_duration_mins":90},'
    .. '"weekly":{"used_percent":10,"resets_at":'
    .. (now - 1)
    .. "}}}"
)
assert(labels(muse) == "1.5h window=0", labels(muse))
assert(status("muse", "deferred") == "read deferred" and status("alibaba", "exit 2") == "exit 2")

print("Quota frame and provider tests passed")

local bodies = {}
local FIXTURES = {
  "claude",
  "claude-legacy",
  "codex",
  "copilot",
  "antigravity",
  "opencode",
  "minimax",
  "deepseek",
  "openrouter",
  "elevenlabs",
  "commandcode",
  "commandcode-whoami",
  "cursor-usage",
  "cursor-sand",
  "kimi",
  "devin",
  "bl",
  "higgsfield-status",
  "higgsfield-transactions",
  "muse",
}
for _, name in ipairs(FIXTURES) do
  bodies[#bodies + 1] =
    { name:match("^[a-z]+"), read("tests/fixtures/providers/" .. name .. ".json") }
end
local POOL = { "{", "}", "[", "]", '"', ",", ":", "-1", "1e999", "null", "true", "\0", "é", "\\u" }
local function mutate(s)
  local cut = math.random(1, math.max(1, #s))
  local pick = math.random(1, 4)
  if pick == 1 then
    return s:sub(1, cut)
  elseif pick == 2 then
    return s:sub(1, cut - 1) .. POOL[math.random(#POOL)] .. s:sub(cut + 1)
  elseif pick == 3 then
    return s:sub(1, cut - 1) .. s:sub(cut + math.random(1, 20))
  end
  return (
    s:gsub("%d+%.?%d*", function()
      return POOL[math.random(#POOL)]
    end, math.random(1, 6))
  )
end
math.randomseed(20261130)
for _ = 1, 400 do
  for _, body in ipairs(bodies) do
    local mutated = body[2]
    for _ = 1, math.random(1, 3) do
      mutated = mutate(mutated)
    end
    for provider in pairs(q.PROVIDERS) do
      local ok, result = pcall(q.row, provider, "200", mutated, now)
      assert(ok, provider .. " raised on " .. mutated .. ": " .. tostring(result))
      assert(type(result.status) == "string", "no status for " .. mutated)
      for _, w in ipairs(result.windows) do
        assert(w.remaining >= 0 and w.remaining <= 100, "out of range on " .. mutated)
        assert(w.resets_at == nil or w.resets_at < 1e11, "endless reset on " .. mutated)
      end
    end
    local ok, err = pcall(q.parse, done("@@at 1\n@@" .. body[1] .. " 200\n:" .. mutated), 1)
    assert(ok, "parse raised: " .. tostring(err))
  end
end
print("Mutated provider bodies always read as a row")
