-- FORMAT node (ACC Lua function) - runs often (every ~1-2 s).
-- Input  `doc` or `value` (String): the text stored by the Fetch node's graph variable.
-- Output `result` (List) : lines for the Display Link Output node's `Lines`.
-- Keeps no memory between runs: everything comes from `doc` and the clock.

local WIDTH      = 40      -- characters per line on your display board
local ROWS       = 6       -- timetable rows (one title line is added)
local PAGE_S     = 10      -- seconds per page (departures / arrivals)
local SHOW_TRACK = false   -- true: "2/1" (platform/track), false: "2"

local function pad(s, n) s = tostring(s or ""); return (s .. string.rep(" ", n)):sub(1, n) end

local raw = inputs.doc
if raw == nil then raw = inputs.value end   -- accept either input name

-- ACC may hand over the JSON as text OR already parsed into a table: accept both.
local doc
if type(raw) == "table" then
  doc = raw
elseif type(raw) == "string" and raw ~= "" then
  if raw:sub(1, 4) == "ERR:" then
    outputs.result = { "Brak danych", raw:sub(5) }
    return
  end
  local ok, parsed = pcall(textutils.unserialiseJSON, raw)
  if ok then doc = parsed end
end

if type(doc) ~= "table" or type(doc.dep) ~= "table" or type(doc.arr) ~= "table" then
  -- show exactly what arrived, so a wiring/type problem is visible on the board
  local what = type(raw)
  if what == "string" then what = what .. " len " .. #raw end
  outputs.result = { "Brak danych", "wejscie: " .. what }
  return
end

local now   = os.epoch("utc") / 1000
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

    local train = tostring(t.train):match("^(%S+ %S+)") or tostring(t.train)  -- "IC 38112/3 Szkuner" -> "IC 38112/3"
    local plat  = SHOW_TRACK and (tostring(t.plat) .. "/" .. tostring(t.track)) or tostring(t.plat)
    out[#out + 1] = (tostring(t.time) .. " " .. pad(train, 11) .. " " .. pad(kind == "dep" and t.dest or t.from, nameW)
                     .. " " .. pad(plat, platW) .. " " .. etaStr):sub(1, WIDTH)
    if #out > ROWS then break end
  end
end

if #out == 1 then out[2] = "Brak pociagow" end
outputs.result = out
