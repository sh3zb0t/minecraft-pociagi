-- ALL-IN-ONE board node (ACC Lua function): downloads AND formats, no inputs needed.
-- Output `result` (List): lines for the Display Link Output node's `Lines`.
-- Wire:  <trigger> -> Display Link Output,   board_acc.result -> Lines.
-- Downloads on every run, so trigger it sparingly (e.g. every 30-60 s).

local STATION    = "rzeszow_glowny"   -- or "przemysl_glowny"
local BASE       = "https://raw.githubusercontent.com/sh3zb0t/minecraft-pociagi/main/data/"
local WIDTH      = 40      -- characters per line on your display board
local ROWS       = 6       -- timetable rows (one title line is added)
local PAGE_S     = 10      -- seconds per page (departures / arrivals)
local SHOW_TRACK = false   -- true: "2/1" (platform/track), false: "2"

local function pad(s, n) s = tostring(s or ""); return (s .. string.rep(" ", n)):sub(1, n) end

if not (http and textutils and textutils.unserialiseJSON and os and os.epoch) then
  outputs.result = { "Brak danych", "ERR:no http/json" }
  return
end

local now = os.epoch("utc") / 1000

local ok, res = pcall(http.get, BASE .. STATION .. ".json")
if not (ok and res) then
  outputs.result = { "Brak danych", "ERR:download" }
  return
end
local body = res.readAll()
res.close()

local doc = textutils.unserialiseJSON(body)
if type(doc) ~= "table" or type(doc.dep) ~= "table" or type(doc.arr) ~= "table" then
  outputs.result = { "Brak danych", "ERR:bad data" }
  return
end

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
    out[#out + 1] = (tostring(t.time) .. " " .. pad(train, 11) .. " " .. pad(kind == "dep" and t.dest or t.from, nameW)
                     .. " " .. pad(plat, platW) .. " " .. etaStr):sub(1, WIDTH)
    if #out > ROWS then break end
  end
end

if #out == 1 then out[2] = "Brak pociagow" end
outputs.result = out
