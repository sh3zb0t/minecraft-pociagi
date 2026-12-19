-- ALL-IN-ONE board node (ACC Lua function): downloads AND formats, no inputs needed.
-- Output `result` (List): lines for the Display Link Output node's `Lines`.
-- Wire:  <any trigger> -> Display Link Output,   board_acc.result -> Lines.
--
-- Downloads at most once per REFRESH_S seconds IF this environment keeps memory
-- between runs; otherwise it downloads on every run. With DEBUG = true the last
-- line says which happened ("HTTP" = downloaded now, "cache 42s" = reused).

local STATION   = "rzeszow_glowny"   -- or "przemysl_glowny"
local BASE      = "https://raw.githubusercontent.com/sh3zb0t/minecraft-pociagi/main/data/"
local WIDTH     = 40      -- characters per line on your display board
local ROWS      = 6       -- timetable rows (one title line is added)
local PAGE_S    = 10      -- seconds per page (departures / arrivals)
local SHOW_TRACK = false  -- true: "2/1" (platform/track), false: "2"
local REFRESH_S = 300     -- re-download interval when memory is kept
local DEBUG     = true    -- add a last line showing data source / age

local function pad(s, n) s = tostring(s or ""); return (s .. string.rep(" ", n)):sub(1, n) end
local function fail(msg) outputs.result = { "Brak danych", msg } end

if not (http and http.get and textutils and textutils.unserialiseJSON and os and os.epoch) then
  fail("ERR:no http/json"); return
end

local now = os.epoch("utc") / 1000

-- ---- get the document (cached when the environment keeps globals) ----
local store = nil
do
  local ok, g = pcall(function()
    _G.__pociagi = _G.__pociagi or {}
    return _G.__pociagi
  end)
  if ok then store = g end
end

local doc, src
local key = STATION
if store and store[key] and (now - store[key].at) < REFRESH_S then
  doc = store[key].doc
  src = "cache " .. math.floor(now - store[key].at) .. "s"
else
  local ok, res = pcall(http.get, BASE .. STATION .. ".json")
  if ok and res then
    local body = res.readAll(); res.close()
    local ok2, parsed = pcall(textutils.unserialiseJSON, body)
    if ok2 and type(parsed) == "table" and type(parsed.dep) == "table" and type(parsed.arr) == "table" then
      doc = parsed
      src = "HTTP"
      if store then store[key] = { doc = parsed, at = now } end
    end
  end
  if not doc and store and store[key] then      -- download failed: keep showing old data
    doc = store[key].doc
    src = "old " .. math.floor(now - store[key].at) .. "s"
  end
end
if not doc then fail("ERR:download"); return end

-- ---- format ----
local kind  = (math.floor(now / PAGE_S) % 2 == 0) and "dep" or "arr"
local title = (kind == "dep" and "ODJAZDY " or "PRZYJAZDY ") .. tostring(doc.station)

-- columns: time(5) train(11) name(rest) platform(2 or 6) eta(6), single-space separated
local platW = SHOW_TRACK and 6 or 2
local nameW = math.max(4, WIDTH - (5 + 1 + 11 + 1 + 1 + platW + 1 + 6))

local out = { title:sub(1, WIDTH) }
for _, t in ipairs(doc[kind]) do
  local eta = math.floor(((tonumber(t.ts) or 0) - now) / 60)
  if eta >= -1 then
    local etaStr
    if eta <= 0 then etaStr = "TERAZ"
    elseif eta >= 100 then etaStr = math.floor(eta / 60) .. "h" .. string.format("%02d", eta % 60)
    else etaStr = eta .. " min" end

    local train = tostring(t.train):match("^(%S+ %S+)") or tostring(t.train)
    local plat  = SHOW_TRACK and (tostring(t.plat) .. "/" .. tostring(t.track)) or tostring(t.plat)
    out[#out + 1] = (tostring(t.time) .. " " .. pad(train, 11) .. " "
                     .. pad(kind == "dep" and t.dest or t.from, nameW)
                     .. " " .. pad(plat, platW) .. " " .. etaStr):sub(1, WIDTH)
    if #out > ROWS then break end
  end
end

if #out == 1 then out[2] = "Brak pociagow" end
if DEBUG then out[#out + 1] = ("src: " .. src):sub(1, WIDTH) end
outputs.result = out
