-- FETCH node (ACC Lua function) - runs rarely (every few minutes is plenty).
-- Downloads the station JSON and returns a compact copy as TEXT in `result`.
-- On failure it returns "ERR:<reason>" so the board can show what went wrong.

local STATION = "rzeszow_glowny"   -- or "przemysl_glowny"
local BASE    = "https://raw.githubusercontent.com/sh3zb0t/minecraft-pociagi/main/data/"
local KEEP    = 14                 -- rows kept per page (departures / arrivals)

if not (http and textutils and textutils.unserialiseJSON and os and os.epoch) then
  outputs.result = "ERR:no http/json"
  return
end

local now = os.epoch("utc") / 1000

local function trim(list)
  local out = {}
  for _, t in ipairs(list) do
    if t.ts >= now - 120 then          -- drop trains that already left
      out[#out + 1] = t
      if #out >= KEEP then break end
    end
  end
  return out
end

local ok, res = pcall(http.get, BASE .. STATION .. ".json")
if not (ok and res) then
  outputs.result = "ERR:download"
  return
end
local body = res.readAll()
res.close()

local doc = textutils.unserialiseJSON(body)
if type(doc) ~= "table" or not doc.dep or not doc.arr then
  outputs.result = "ERR:bad data"
  return
end

local small = { station = doc.station, dep = trim(doc.dep), arr = trim(doc.arr) }
if textutils.serialiseJSON then
  outputs.result = textutils.serialiseJSON(small)
else
  outputs.result = body                -- fallback: pass the full text through
end
