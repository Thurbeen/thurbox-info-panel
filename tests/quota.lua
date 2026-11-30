-- The probe's frames, each provider's mapping, and every way a run can fail.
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
-- A frame for a provider this version does not read is left out.
local future = q.parse(done("@@at 1\n@@future 200\n{}\n@@codex 401\n"), 1)
assert(#future.rows == 1 and future.rows[1].provider == "codex")

-- Timestamps: offsets, fractions, bare dates, seconds and milliseconds.
assert(q.epoch("2026-10-07T14:00:00+02:00") == now)
assert(q.epoch("2026-10-07T12:00:00.987654+00:00") == now)
assert(q.epoch("2026-10-07") == now - 12 * 3600)
assert(q.epoch(now) == now and q.epoch(now * 1000) == now)
assert(q.epoch("2026-10-07T12:00:00") == nil, "a time with no zone is ambiguous")
assert(q.epoch("soon") == nil and q.epoch(0 / 0) == nil)

-- Claude: the limits list wins over the fixed windows; extra usage from credits.
local claude = row("claude", read("tests/fixtures/providers/claude.json"))
assert(labels(claude) == "session=80,week=60,Opus week=90", labels(claude))
local legacy = row("claude", read("tests/fixtures/providers/claude-legacy.json"))
assert(labels(legacy) == "session=25,week=70,extra usage=75", labels(legacy))
local unknown_limit = row("claude", '{"limits":[{"kind":"burst","percent":150}]}')
assert(labels(unknown_limit) == "burst=0", "a percent over 100 clamps")

-- Codex: windows named by their length; a relative reset counts from the probe.
local codex = row("codex", read("tests/fixtures/providers/codex.json"))
assert(labels(codex) == "session=33,week=45,GPT-5-Codex-Spark session=100", labels(codex))
local odd = row(
  "codex",
  '{"rate_limits":{"primary_window":{"used_percent":10,"limit_window_seconds":10800,'
    .. '"reset_after_seconds":60}},"code_review_rate_limit":{"primary_window":{"used_percent":5}}}'
)
assert(labels(odd) == "3h window=90,code review session=95", labels(odd))
assert(odd.windows[1].resets_at == now + 60)

-- Copilot: unlimited snapshots carry no number worth a gauge.
local copilot = row("copilot", read("tests/fixtures/providers/copilot.json"))
assert(labels(copilot) == "premium interactions=43", labels(copilot))
assert(copilot.windows[1].resets_at == q.epoch("2026-11-01T00:00:00Z"))

-- Antigravity: families, spans, disabled buckets and nested fractions.
local agy = row("antigravity", read("tests/fixtures/providers/antigravity.json"))
assert(labels(agy) == "Gemini 5-hour=75,Gemini weekly=50,Claude/GPT weekly=100", labels(agy))
local nested = row(
  "antigravity",
  '{"groups":[{"name":"Flash","buckets":[{"id":"f","remaining":{"remainingFraction":0.2},'
    .. '"description":"resets at midnight"}]}]}'
)
assert(labels(nested) == "Flash quota=20", labels(nested))
assert(nested.windows[1].reset == "resets at midnight" and not nested.windows[1].resets_at)

-- The lowest windows bind, every one of them on a tie.
local tie = row(
  "codex",
  '{"rate_limit":{"primary_window":{"used_percent":100},"secondary_window":{"used_percent":100}}}'
)
assert(#tie.bindings == 2 and tie.windows[1].remaining == 0)

-- A frame that is not a reading says what it is instead.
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

-- The decoder refuses nesting past its limit instead of recursing.
assert(q.decode(string.rep("[", 33) .. string.rep("]", 33)) == nil)
assert(q.decode(string.rep("[", 32) .. string.rep("]", 32)) ~= nil)

-- Every way a run can fail says why, rather than a bare "unavailable".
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
print("Quota frame and provider tests passed")

-- Property: whatever a provider sends back, reading it returns a row and never
-- raises. Seeded, so a failure reproduces.
local bodies = {}
for _, name in ipairs({ "claude", "claude-legacy", "codex", "copilot", "antigravity" }) do
  bodies[#bodies + 1] =
    { name:match("^[a-z]+"), read("tests/fixtures/providers/" .. name .. ".json") }
end
local POOL = { "{", "}", "[", "]", '"', ",", ":", "-1", "1e999", "null", "true", "\0", "é", "\\u" }
local function mutate(s)
  local cut = math.random(1, #s)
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
    for _, provider in ipairs({ body[1], "claude", "codex", "copilot", "antigravity" }) do
      local ok, result = pcall(q.row, provider, "200", mutated, now)
      assert(ok, provider .. " raised on " .. mutated .. ": " .. tostring(result))
      assert(type(result.status) == "string", "no status for " .. mutated)
      for _, w in ipairs(result.windows) do
        assert(w.remaining >= 0 and w.remaining <= 100, "out of range on " .. mutated)
      end
    end
    local ok, err = pcall(q.parse, done("@@at 1\n@@" .. body[1] .. " 200\n" .. mutated), 1)
    assert(ok, "parse raised: " .. tostring(err))
  end
end
print("Mutated provider bodies always read as a row")
