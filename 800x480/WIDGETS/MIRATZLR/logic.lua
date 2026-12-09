-- Miratz LR - flight logic (pure functions, no EdgeTX calls).
-- main.lua reads the sensors into a plain table, calls update(), and draws
-- what the formatting functions return. Everything here is tested on the host:
--   cd tools/edgetx && lua5.4 tests/miratzlr_test.lua
--
-- Flight-controller detection (identifyFC / armState and the mode tables) is
-- adapted from GPSQR (github.com/JoelFPV/GPSQR), under its MIT licence:
--
--   Copyright (c) 2026 Joel Conus
--
--   Permission is hereby granted, free of charge, to any person obtaining a copy
--   of this software and associated documentation files (the "Software"), to deal
--   in the Software without restriction, including without limitation the rights
--   to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
--   copies of the Software, and to permit persons to whom the Software is
--   furnished to do so, subject to the following conditions:
--
--   The above copyright notice and this permission notice shall be included in
--   all copies or substantial portions of the Software.
--
--   THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
--   IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
--   FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
--   AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
--   LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
--   OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
--   SOFTWARE.
-- Units: speeds in km/h (GSpd), vertical speeds in m/s (VSpd), distances in m.

local M = {}

local floor, sqrt, sin, cos, atan, rad, deg, abs =
  math.floor, math.sqrt, math.sin, math.cos, math.atan, math.rad, math.deg, math.abs
local fmt = string.format

M.MIN_SATS = 6          -- satellites needed before home is set
M.SAVE_EVERY = 5        -- seconds between position writes
M.SAVE_MOVE = 5         -- metres the position must move to be worth a write
M.ARROW_MIN = 10        -- metres from home before the arrow has a direction
M.TRAVEL_STEP = 5       -- metres: GPS wander below this isn't counted as travel
M.TRAVEL_MAX = 150      -- m/s (540 km/h): a faster jump between fixes is a GPS glitch
-- Speed type setting: 3D (ground speed and vario combined), ground speed, or
-- airspeed (iNAV only, with a real or virtual pitot; nothing else sends it).
M.SPEED_TYPES = { "3D", "Ground", "Air" }

-- The oldest EdgeTX the widget runs on. Before 2.12.6 EdgeTX lost memory every
-- time a Lua widget cleared and rebuilt part of its screen (fixed by PR #7997
-- in 2.12.6 and 2.11.9; on main, so in 3.0, by PR #7996). This widget redraws
-- its numbers that way, so in flight the radio's free memory runs out and the
-- screen freezes after a few minutes (a TX15 on 2.12.0, 2026-12-08).
M.MIN_FW = "2.12.6"
-- maj, minor, rev: getVersion()'s third to fifth values
function M.firmwareOk(maj, minor, rev)
  if type(maj) ~= "number" or type(minor) ~= "number" or type(rev) ~= "number" then return false end
  if maj ~= 2 then return maj > 2 end
  if minor ~= 12 then return minor > 12 end
  return rev >= 6
end

-- ------------------------------------------------------------------ geometry

local R_EARTH = 6371000

function M.validPos(lat, lon)
  if type(lat) ~= "number" or type(lon) ~= "number" then return false end
  if abs(lat) > 90 or abs(lon) > 180 then return false end
  if abs(lat) < 1e-6 and abs(lon) < 1e-6 then return false end   -- 0,0 = no fix
  return true
end

function M.distance(lat1, lon1, lat2, lon2)
  local p1, p2 = rad(lat1), rad(lat2)
  local dp, dl = p2 - p1, rad(lon2 - lon1)
  local a = sin(dp / 2) ^ 2 + cos(p1) * cos(p2) * sin(dl / 2) ^ 2
  return 2 * R_EARTH * atan(sqrt(a), sqrt(1 - a))
end

function M.bearing(lat1, lon1, lat2, lon2)
  local p1, p2, dl = rad(lat1), rad(lat2), rad(lon2 - lon1)
  local y = sin(dl) * cos(p2)
  local x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
  return (deg(atan(y, x)) + 360) % 360
end

local CARDINALS = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
function M.cardinal(d)
  return CARDINALS[floor(((d % 360) + 22.5) / 45) % 8 + 1]
end

-- ------------------------------------------------------------------ formatting

local function round(x) return floor(x + 0.5) end

function M.fmtDist(m)
  if m == nil then return "--" end
  if m < 999.5 then return fmt("%d m", round(m)) end
  local km = m / 1000
  if km < 99.95 then return fmt("%.1f km", km) end
  return fmt("%d km", round(km))
end

-- A distance as number and unit, for the value-over-unit tiles.
function M.splitDist(m)
  if m == nil then return "--", "" end
  if m < 999.5 then return fmt("%d", round(m)), "m" end
  local km = m / 1000
  if km < 99.95 then return fmt("%.1f", km), "km" end
  return fmt("%d", round(km)), "km"
end

-- Each unit is drawn from an image, img/u/<size>_<name>.png.
M.UNIT_FILES = { ["km/h"] = "kmh", ["m/s"] = "ms", m = "m", km = "km", V = "v", mAh = "mah",
                 ["%"] = "pct", dBm = "dbm", min = "min" }

function M.fmtTime(s)
  if s == nil then return "--" end
  s = floor(s)
  return fmt("%d:%02d", s // 60, s % 60)
end

function M.fmtCoords(lat, lon) return fmt("%.5f, %.5f", lat, lon) end
function M.mapsUrl(lat, lon) return fmt("https://maps.google.com/?q=%.6f,%.6f", lat, lon) end

-- Lower is worse. Returns "ok", "warn", "crit", or nil when there is no value.
function M.level(v, warn, crit)
  if v == nil then return nil end
  if v <= crit then return "crit" end
  if v <= warn then return "warn" end
  return "ok"
end

-- ------------------------------------------------------------------ flight mode string
-- Betaflight appends one marker while disarmed: '*' ready, '!' arming blocked,
-- '?' GPS rescue unavailable. iNAV never appends; disarmed it sends only OK,
-- WAIT or !ERR. ArduPilot is recognised by mode names no other firmware sends.

local INAV_DISARMED = { OK = true, WAIT = true, ["!ERR"] = true }
local INAV_ARMED = {
  HRST = true, HOLD = true, CRUZ = true, CRSH = true, WP = true, AH = true,
  ANGH = true, LOTR = true, TURT = true, WRTH = true, GEO = true, LAND = true,
}
local AP_MODES = {
  ALND = true, AROT = true, ATUN = true, AUTO = true, AVOI = true, BRAK = true,
  CIRC = true, CRUS = true, DETE = true, DOCK = true, DRIF = true, FBWA = true,
  FBWB = true, FHLD = true, FLIP = true, FOLL = true, GNGP = true, GUID = true,
  INIT = true, L2QL = true, LOIT = true, PHLD = true, QACO = true, QATN = true,
  QHOV = true, QLND = true, QLOT = true, QRTL = true, QSTB = true, RTL = true,
  ["RTL "] = true, SMPL = true, SPRT = true, SRTL = true, STER = true, STRK = true,
  SURF = true, SYSI = true, THML = true, THRW = true, TKOF = true, TRAN = true,
  TRTL = true, ZIGZ = true,
}

local function marker(fm)
  if fm == "!FS!" then return nil end
  local last = string.sub(fm, -1)
  if last == "*" or last == "!" or last == "?" then return last end
  return nil
end

-- "BF", "INAV", "ARDU", or nil when this one string can't tell.
function M.identifyFC(fm)
  if type(fm) ~= "string" or fm == "" then return nil end
  local mark = marker(fm)
  local base = mark and string.sub(fm, 1, -2) or fm
  if AP_MODES[base] then return "ARDU" end
  if INAV_DISARMED[fm] or INAV_ARMED[fm] then return "INAV" end
  if mark then return "BF" end
  return nil
end

-- Returns state ("armed", "disarmed", "hold" = failsafe, or nil = unknown), warn.
function M.armState(fm, fc, markerSeen)
  if type(fm) ~= "string" or fm == "" then return nil, false end
  if fm == "!FS!" then return "hold", true end
  local mark = marker(fm)
  if mark then
    return "disarmed", mark == "!" or string.sub(fm, 1, -2) == "!ERR"
  end
  if INAV_DISARMED[fm] then return "disarmed", fm == "!ERR" end
  -- ArduPilot's marker is opt-in: without having seen one, no marker means nothing.
  if fc == "ARDU" and not markerSeen then return nil, false end
  return "armed", false
end

function M.modeText(fm)
  if type(fm) ~= "string" then return nil end
  local t = marker(fm) and string.sub(fm, 1, -2) or fm
  t = string.gsub(t, " +$", "")
  if #t > 4 then t = string.sub(t, 1, 4) end
  if t == "" then return nil end
  return t
end

-- ------------------------------------------------------------------ battery and link

-- The cell count is a guess from the voltage, so only make it when exactly
-- one count from 1S to 6S puts the cells between 3.5 and 4.35 V. A 21.6 V pack
-- could be 5S at 4.32 or 6S at 3.6, so it stays unknown until the Cells
-- setting says (a wrong guess would hide a low battery).
M.MAX_AUTO_CELLS = 6
function M.cellCount(volts)
  local found
  for n = 1, M.MAX_AUTO_CELLS do
    local c = volts / n
    if c >= 3.5 and c <= 4.35 then
      if found then return nil end
      found = n
    end
  end
  return found
end

-- ELRS leaves the second antenna's RSSI at 0 on a one-antenna receiver.
function M.bestRssi(r1, r2)
  if r1 == 0 then r1 = nil end
  if r2 == 0 then r2 = nil end
  if r1 and r2 then return (r1 > r2) and r1 or r2 end
  return r1 or r2
end

-- ------------------------------------------------------------------ state

function M.new()
  return {
    link = false, everLink = false,
    fc = nil, markerSeen = false, mode = nil, armKnown = false, warn = false, hold = false,
    armed = false, summary = false, flightStart = nil, flightEnd = nil,
    home = nil, homeGalt = nil,
    lastPos = nil, lastFix = nil, pin = nil,
    sats = nil, gspd = nil, vspd = nil, aspd = nil, alt = nil, dist = nil,
    rxbt = nil, capa = nil, lq = nil, rssi = nil, cellsDetected = nil, cellsTried = false,
    curr = nil, tpwr = nil, snr = nil, txbat = nil,
    lastLinkAt = nil,
    rec = {},
    savedPos = nil, savedAt = nil, dirty = false, dirtySince = nil, urgent = false,
  }
end

local function copyPos(p) return { lat = p.lat, lon = p.lon } end

local function onArm(st, now)
  st.armed, st.summary = true, false
  st.flightStart, st.flightEnd = now, nil
  st.home, st.homeGalt = nil, nil
  st.rec = {}
end

local function onDisarm(st, now)
  st.armed, st.summary = false, true
  st.flightEnd = now
end

local function markDirty(st, now)
  if st.savedPos and M.distance(st.savedPos.lat, st.savedPos.lon,
                                st.lastPos.lat, st.lastPos.lon) < M.SAVE_MOVE then
    return
  end
  if not st.dirty then st.dirty, st.dirtySince = true, now end
end

-- True (3D) speed in km/h from ground speed (km/h) and vertical speed (m/s).
function M.speed3d(gspd, vspd)
  if gspd == nil then return nil end
  local h, v = gspd / 3.6, vspd or 0
  return sqrt(h * h + v * v) * 3.6
end

local function maxOf(a, b) if a == nil or b > a then return b end return a end

-- The live speed of the chosen type (1 = 3D, 2 = ground, 3 = air), km/h.
function M.speedOf(st, kind)
  if kind == 2 then return st.gspd end
  if kind == 3 then return st.aspd end
  return M.speed3d(st.gspd, st.vspd)
end
local TOP_KEY = { "top", "topGnd", "topAir" }
function M.topOf(st, kind) return st.rec[TOP_KEY[kind] or "top"] end

-- This flight's largest vertical speed, up or down, with its sign (m/s).
function M.topVario(st)
  local up, down = st.rec.climb, st.rec.dive
  if up == nil and down == nil then return nil end
  up, down = up or 0, down or 0
  if down > up then return -down end
  return up
end

-- Distance flown this flight, added up from GPS fixes while armed.
local function addTravel(r, pos, now)
  if r.anchor == nil then
    r.anchor, r.anchorAt, r.travel = { lat = pos.lat, lon = pos.lon }, now, r.travel or 0
    return
  end
  local d = M.distance(r.anchor.lat, r.anchor.lon, pos.lat, pos.lon)
  if d < M.TRAVEL_STEP then return end
  local dt = now - r.anchorAt
  if dt <= 0 or d / dt <= M.TRAVEL_MAX then r.travel = r.travel + d end
  r.anchor, r.anchorAt = { lat = pos.lat, lon = pos.lon }, now
end

-- inp: link, fm, gps {lat, lon}, sats, gspd, vspd, aspd, alt, galt, rxbt, capa, lq,
-- rssi1, rssi2, curr, tpwr, snr, txbat. Any field may be nil (no such sensor).
-- now in seconds.
function M.update(st, inp, now)
  st.txbat = inp.txbat   -- the radio's own battery: there with or without a link
  if not inp.link then
    st.link = false
    return
  end
  -- back after a loss: when it went, and a disarmed drone may have a new pack
  local lostSince = (st.everLink and not st.link) and st.lastLinkAt or nil
  if lostSince and not st.armed then st.cellsDetected, st.cellsTried = nil, false end
  st.link, st.everLink, st.lastLinkAt = true, true, now

  -- flight controller and arm state
  local fm = inp.fm
  if type(fm) == "string" and fm ~= "" then
    if st.fc == nil then st.fc = M.identifyFC(fm) end
    if marker(fm) then st.markerSeen = true end
    local state, warn = M.armState(fm, st.fc, st.markerSeen)
    st.mode, st.warn, st.hold, st.armKnown = M.modeText(fm), warn, state == "hold", state ~= nil
    if state == "armed" and not st.armed then onArm(st, now)
    -- a disarm first seen after a link loss happened during it: end the
    -- flight at the last frame before the loss, not on reconnect
    elseif state == "disarmed" and st.armed then onDisarm(st, lostSince or now) end
  else
    st.mode, st.warn, st.hold, st.armKnown = nil, false, false, false
  end

  -- position
  st.sats = inp.sats
  local g = inp.gps
  if type(g) == "table" and M.validPos(g.lat, g.lon) then
    local lp = st.lastPos   -- updated in place (every other keeper copies it): no table per frame
    if lp then lp.lat, lp.lon = g.lat, g.lon else st.lastPos = { lat = g.lat, lon = g.lon } end
    st.lastFix = now
    markDirty(st, now)
    if st.armed then addTravel(st.rec, st.lastPos, now) end
    if st.armed and st.home == nil and (st.sats or 0) >= M.MIN_SATS then
      st.home, st.homeGalt = copyPos(st.lastPos), inp.galt
    end
  end

  -- speeds and altitude
  st.gspd, st.vspd, st.aspd = inp.gspd, inp.vspd, inp.aspd
  if inp.alt ~= nil then
    st.alt = inp.alt
  elseif inp.galt ~= nil and st.homeGalt ~= nil then
    st.alt = inp.galt - st.homeGalt
  else
    st.alt = nil
  end
  if st.home and st.lastPos then
    st.dist = M.distance(st.home.lat, st.home.lon, st.lastPos.lat, st.lastPos.lon)
  else
    st.dist = nil
  end

  -- battery and link
  st.rxbt, st.capa, st.lq = inp.rxbt, inp.capa, inp.lq
  st.curr, st.tpwr, st.snr = inp.curr, inp.tpwr, inp.snr
  st.rssi = M.bestRssi(inp.rssi1, inp.rssi2)
  -- the first voltage of a connection decides; a sagging pack must not re-count
  if not st.cellsTried and type(inp.rxbt) == "number" and inp.rxbt > 0.5 then
    st.cellsDetected, st.cellsTried = M.cellCount(inp.rxbt), true
  end

  -- records, only while armed
  if st.armed then
    local r = st.rec
    if st.gspd then
      r.top = maxOf(r.top, M.speed3d(st.gspd, st.vspd))
      r.topGnd = maxOf(r.topGnd, st.gspd)
    end
    if st.aspd then r.topAir = maxOf(r.topAir, st.aspd) end
    if st.vspd then
      r.climb = maxOf(r.climb, (st.vspd > 0) and st.vspd or 0)
      r.dive = maxOf(r.dive, (st.vspd < 0) and -st.vspd or 0)
    end
    if st.alt then r.maxAlt = maxOf(r.maxAlt, st.alt) end
    if st.dist then r.maxDist = maxOf(r.maxDist, st.dist) end
  end
end

function M.flightTime(st, now)
  if st.armed and st.flightStart then return now - st.flightStart end
  if st.summary and st.flightStart and st.flightEnd then return st.flightEnd - st.flightStart end
  return nil
end

function M.cells(st, cfg)
  if cfg and (cfg.cells or 0) > 0 then return cfg.cells end
  return st.cellsDetected
end

-- ------------------------------------------------------------------ pin and saving

function M.target(st) return st.pin or st.lastPos end

function M.setPin(st)
  if not st.lastPos then return false end
  st.pin, st.urgent = copyPos(st.lastPos), true
  return true
end

function M.clearPin(st)
  st.pin, st.urgent = nil, true
end

function M.restore(st, last, pin)
  if last then st.lastPos, st.savedPos = copyPos(last), copyPos(last) end
  if pin then st.pin = copyPos(pin) end
end

function M.saveDue(st, now)
  if st.urgent then return true end
  if not st.dirty then return false end
  if not st.link then return true end
  local since = st.savedAt or st.dirtySince
  return now - since >= M.SAVE_EVERY
end

function M.saved(st, now)
  st.savedPos = st.lastPos and copyPos(st.lastPos) or nil
  st.savedAt, st.dirty, st.dirtySince, st.urgent = now, false, nil, false
end

function M.encode(last, pin)
  local s = ""
  if last then s = s .. fmt("last=%.7f,%.7f\n", last.lat, last.lon) end
  if pin then s = s .. fmt("pin=%.7f,%.7f\n", pin.lat, pin.lon) end
  return s
end

function M.decode(s)
  local out = {}
  if type(s) ~= "string" then return nil, nil end
  for key, lat, lon in string.gmatch(s, "(%a+)=(%-?[%d%.]+),(%-?[%d%.]+)") do
    lat, lon = tonumber(lat), tonumber(lon)
    if (key == "last" or key == "pin") and M.validPos(lat, lon) then
      out[key] = { lat = lat, lon = lon }
    end
  end
  return out.last, out.pin
end

-- ------------------------------------------------------------------ what the screen shows

-- Saved settings store the position in this list: add new tiles at the end.
M.TILES = {
  "Top speed", "Top vario", "Speed (live)", "Vario (live)", "Distance to home", "Max distance",
  "Altitude", "Max altitude", "Battery (avg cell)", "mAh used", "Link quality", "RSSI", "Satellites",
  "Flight time", "Distance traveled",
}
-- Speed, Traveled, Altitude / Flight time, Battery (avg cell), Vario. The top
-- speed and the distance from home are in the records window and under the map.
M.DEFAULT_TILES = { 3, 15, 7, 14, 9, 4 }

-- The unit sits under the value, smaller. Distances switch between m and km.
local LABELS = {
  "TOP SPEED", "TOP VARIO", "SPEED", "VARIO", "DIST HOME", "MAX DIST", "ALTITUDE",
  "MAX ALT", "AVG CELL", "USED", "LQ", "RSSI", "SATELLITES", "FLIGHT TIME", "TRAVELED",
}
local SPEED_LABEL = { "3D SPEED", "GND SPEED", "AIRSPEED" }
local TOP_LABEL = { "TOP 3D SPD", "TOP GND SPD", "TOP AIRSPD" }
local TOP_NAME = { "Top 3D speed", "Top ground speed", "Top airspeed" }
local UNITS = { "km/h", "m/s", "km/h", "m/s", nil, nil, "m", "m", "V", "mAh", "%", "dBm", "", "min", nil }
-- After disarm, live readouts become that flight's record.
local SUMMARY_SWAP = { [3] = 1, [4] = 2, [5] = 6, [7] = 8 }

local function int(v) if v == nil then return "--" end return fmt("%d", round(v)) end


-- Returns label, text, level ("ok", "warn", "crit" or nil) and unit. The text
-- holds only digits, ".", "-", "+" and ":", which have glyph images.
function M.tile(st, kind, cfg, now)
  if st.summary and SUMMARY_SWAP[kind] then kind = SUMMARY_SWAP[kind] end
  local label, text, level, unit = M.tileRaw(st, kind, cfg, now)
  if text == "--" then unit = "" end
  return label, text, level, unit or UNITS[kind] or ""
end

local function signed(v) if v == nil then return "--" end return fmt("%+.1f", v) end

function M.tileRaw(st, kind, cfg, now)
  local r = st.rec
  local label = LABELS[kind] or "?"
  local sp = (cfg and cfg.speed) or 1
  if kind == 1 then return TOP_LABEL[sp] or label, int(M.topOf(st, sp)), "ok"
  elseif kind == 2 then return label, signed(M.topVario(st)), "ok"
  elseif kind == 3 then return SPEED_LABEL[sp] or label, int(M.speedOf(st, sp)), "ok"
  elseif kind == 4 then
    return label, st.vspd and fmt("%+.1f", st.vspd) or "--", "ok"
  elseif kind == 5 then local n, u = M.splitDist(st.dist); return label, n, "ok", u
  elseif kind == 6 then local n, u = M.splitDist(r.maxDist); return label, n, "ok", u
  elseif kind == 7 then return label, int(st.alt), "ok"
  elseif kind == 8 then return label, int(r.maxAlt), "ok"
  elseif kind == 9 then
    local n = M.cells(st, cfg)
    if st.rxbt == nil then return label, "--", nil end
    if n == nil then return "PACK", fmt("%.1f", st.rxbt), nil end   -- count unknown: set Cells
    local cell = st.rxbt / n
    return label, fmt("%.2f", cell), M.level(cell, cfg.batWarn, cfg.batCrit)
  elseif kind == 10 then
    return label, int(st.capa), "ok"
  elseif kind == 11 then
    return label, int(st.lq), M.level(st.lq, cfg.lqWarn, cfg.lqCrit)
  elseif kind == 12 then
    return label, int(st.rssi), "ok"
  elseif kind == 13 then
    if st.sats == nil then return label, "--", nil end
    return label, fmt("%d", round(st.sats)), (st.sats < M.MIN_SATS) and "warn" or "ok"
  elseif kind == 14 then return label, M.fmtTime(M.flightTime(st, now)), "ok"
  elseif kind == 15 then local n, u = M.splitDist(r.travel); return label, n, "ok", u
  end
  return label, "--", nil
end

-- The records window: a title and { name, value, unit } rows.
function M.records(st, now, cfg)
  local r = st.rec
  local sp = (cfg and cfg.speed) or 1
  local function row(name, v, f, unit)
    if v == nil then return { name, "--", "" } end
    return { name, fmt(f, v), unit }
  end
  local t = M.flightTime(st, now)
  local dn, du = M.splitDist(r.maxDist)
  local tn, tu = M.splitDist(r.travel)
  local top = M.topOf(st, sp)
  local rows = {
    { "Max distance", dn, du },
    { "Traveled", tn, tu },
    row("Max altitude", r.maxAlt and round(r.maxAlt), "%d", "m"),
    row(TOP_NAME[sp] or "Top speed", top and round(top), "%d", "km/h"),
    row("Top vario", M.topVario(st), "%+.1f", "m/s"),
    t and { "Flight time", M.fmtTime(t), "min" } or { "Flight time", "--", "" },
  }
  local title = "RECORDS"
  if st.armed then title = "RECORDS  THIS FLIGHT" elseif st.summary then title = "RECORDS  LAST FLIGHT" end
  return title, rows
end

-- Returns text, level ("ok", "warn", "crit" or "dim").
function M.status(st, now)
  if not st.everLink then return "NO TELEMETRY", "dim" end
  if not st.link then
    if st.lastFix == nil then return "LOST", "crit" end
    local age = floor(now - st.lastFix)
    if age < 60 then return fmt("LOST  last fix %d s", age), "crit" end
    return fmt("LOST  last fix %d min", age // 60), "crit"
  end
  if st.summary then return "SUMMARY  " .. M.fmtTime(M.flightTime(st, now)), "ok" end
  local arm
  if st.hold then arm = "FAILSAFE"
  elseif not st.armKnown then arm = "ARM ?"
  else arm = st.armed and "ARMED" or "DISARMED" end
  local text = fmt("%s  %s  %s", st.fc or "FC ?", st.mode or "--", arm)
  if st.hold then return text, "crit" end
  if st.warn then return text, "warn" end
  return text, "ok"
end

local function clamp01(x) if x < 0 then return 0 elseif x > 1 then return 1 end return x end

-- Returns text, fraction 0..1, level.
function M.linkBar(st, cfg)
  if st.lq == nil then return "LQ --", 0, nil end
  local text = fmt("LQ %d %%", round(st.lq))
  if st.rssi then text = text .. fmt("  %d dBm", round(st.rssi)) end
  return text, clamp01(st.lq / 100), M.level(st.lq, cfg.lqWarn, cfg.lqCrit)
end

function M.batteryBar(st, cfg)
  local n = M.cells(st, cfg)
  if st.rxbt == nil then return "BAT --", 0, nil end
  if n == nil then return fmt("BAT %.1fV Cells?", st.rxbt), 0, nil end
  local cell = st.rxbt / n
  local frac = clamp01((cell - cfg.batCrit) / (4.2 - cfg.batCrit))
  return fmt("BAT %.2f V", cell), frac, M.level(cell, cfg.batWarn, cfg.batCrit)
end

-- North-up home arrow. Returns bearing in degrees and its text, or nil when
-- there is no home yet or the drone is still too close for a direction.
function M.arrow(st)
  if not (st.home and st.lastPos) then return nil end
  local d = M.distance(st.home.lat, st.home.lon, st.lastPos.lat, st.lastPos.lon)
  if d < M.ARROW_MIN then return nil end
  local b = M.bearing(st.home.lat, st.home.lon, st.lastPos.lat, st.lastPos.lon)
  return b, fmt("%s %d\u{B0}  %s", M.cardinal(b), round(b) % 360, M.fmtDist(d))
end

-- ------------------------------------------------------------------ record sounds
-- A sound when this flight's top speed, altitude or distance from home is
-- beaten. Only once the value has dropped back from its peak by `drop`, so a
-- long climb doesn't beep all the way up: you hear it when you pass the old
-- peak. Records under `min` stay quiet (bench, hover, takeoff).
M.REC_SOUND = {
  speed = { min = 40, drop = 10 },    -- km/h, of the chosen speed type
  alt   = { min = 20, drop = 10 },    -- m
  dist  = { min = 200, drop = 50 },   -- m from home
}
local REC_KINDS = { "speed", "alt", "dist" }

-- Call once per update while flying. Returns nil or a list of { kind, value }.
function M.recordEvents(st, cfg)
  if not st.armed then return nil end
  local r = st.rec
  r.ref = r.ref or {}
  local sp = (cfg and cfg.speed) or 1
  local cur = { speed = M.speedOf(st, sp), alt = st.alt, dist = st.dist }
  local best = { speed = M.topOf(st, sp), alt = r.maxAlt, dist = r.maxDist }
  local out
  for _, k in ipairs(REC_KINDS) do
    local c, b, p = cur[k], best[k], M.REC_SOUND[k]
    if c and b and b >= p.min then
      local ref = r.ref[k]
      if ref and c > ref then
        out = out or {}
        out[#out + 1] = { kind = k, value = c }
        r.ref[k] = nil
      elseif ref == nil and c <= b - p.drop then
        r.ref[k] = b     -- a peak to beat
      end
    end
  end
  return out
end

-- ------------------------------------------------------------------ dashboard front
-- The second front, after the Footage Analyzer's telemetry overlay: a speed
-- gauge with the flight time and cell under it, and three groups of four values.
-- Text holds only characters with glyph images (digits . - + : V).
M.GAUGE_FULL = 160   -- km/h at the end of the gauge; a faster top raises it in steps of 40

local INK = { warn = "o", crit = "r" }    -- w white, t teal, o orange, r red
local function ink(level) return INK[level] or "w" end
local function num(v, f) if v == nil then return "--" end return fmt(f, v) end
local function whole(v) if v == nil then return "--" end return fmt("%d", round(v)) end

-- into: the table a previous call returned, filled again in place (main.lua
-- calls this 5 times a second; new tables each time were garbage to collect)
local function row(g, k, label, value, unit, rowInk)
  local r = g[k]
  if not r then r = {}; g[k] = r end
  r[1], r[2], r[3], r[4] = label, value, unit, rowInk
end

function M.dash(st, cfg, now, into)
  local sp = (cfg and cfg.speed) or 1
  local d = into or {}
  d.kind = sp
  local speed, top = M.speedOf(st, sp), M.topOf(st, sp)
  d.speed = speed and fmt("%d", round(speed)) or "-"
  local scale = M.GAUGE_FULL
  if top and top > scale then scale = 40 * math.ceil(top / 40) end
  d.frac = speed and clamp01(speed / scale) or 0
  d.peak = top and clamp01(top / scale) or nil
  -- under the speed: ground speed (for 3D or air), or 3D speed (for ground)
  local second
  if sp == 2 then d.second, second = "3D", M.speed3d(st.gspd, st.vspd)
  else d.second, second = "GROUND", st.gspd end
  d.secondText = second and fmt("%d", round(second)) or "-"
  d.time = M.fmtTime(M.flightTime(st, now))
  local n = M.cells(st, cfg)
  local cell = (st.rxbt and n) and st.rxbt / n or nil
  d.cellText = cell and fmt("%.2fV", cell) or "--"
  d.cellFrac = cell and clamp01((cell - 3.3) / 0.9) or 0
  d.cellInk = cell and ink(M.level(cell, cfg.batWarn, cfg.batCrit)) or "w"
  local climb = st.vspd
  local climbInk = "w"
  if climb and climb >= 0.3 then climbInk = "t" elseif climb and climb <= -0.3 then climbInk = "o" end
  local hn, hu = M.splitDist(st.dist)
  local tn, tu = M.splitDist(st.rec.travel)
  local gs = d.groups
  if not gs then
    gs = { { "FLIGHT", {} }, { "POWER", {} }, { "RADIO", {} } }
    d.groups = gs
  end
  local f, p, r = gs[1][2], gs[2][2], gs[3][2]
  row(f, 1, "CLIMB", num(climb, "%+.1f"), "m/s", climbInk)
  row(f, 2, "ALT", whole(st.alt), "m")
  row(f, 3, "FROM HOME", hn, hu)
  row(f, 4, "TRAVELED", tn, tu)
  row(p, 1, "CURRENT", num(st.curr, "%.1f"), "A")
  row(p, 2, "VOLTAGE", num(st.rxbt, "%.1f"), "V")
  row(p, 3, "USED", whole(st.capa), "mAh")
  row(p, 4, "TX BAT", num(st.txbat, "%.1f"), "V")
  row(r, 1, "LQ", whole(st.lq), "%", ink(M.level(st.lq, cfg.lqWarn, cfg.lqCrit)))
  row(r, 2, "RSSI", whole(st.rssi), "dBm", (st.rssi and st.rssi < -95) and "o" or "w")
  row(r, 3, "TX POWER", whole(st.tpwr), "mW")
  row(r, 4, "SNR", whole(st.snr), "dB")
  for _, g in ipairs(gs) do
    for _, row in ipairs(g[2]) do
      row[4] = row[4] or "w"
      if row[2] == "--" then row[3] = "" end
    end
  end
  return d
end

return M
