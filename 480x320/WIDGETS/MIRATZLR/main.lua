-- Miratz LR - long-range flight widget for EdgeTX 2.12.6 or newer (LVGL), built for the
-- RadioMaster TX16S MK3 (800x480). Put it on an App-mode screen; long-press it
-- for the LOCK POS, UNLOCK and big-QR controls.
--
-- This file only reads sensors, saves the position and draws. All the flight
-- logic is in logic.lua, which has host tests (tools/edgetx/tests/).

local DIR = "/WIDGETS/MIRATZLR/"
local L = loadScript(DIR .. "logic.lua")()
-- Numbers and units are drawn in Orbitron, the cyber font, from PNG glyphs
-- (fontgen/make_glyphs.py), as Lua widgets can only use the built-in fonts.
local G = loadScript(DIR .. "glyphs.lua")()
-- The pictures are packed into a few sheets, img/<sheet>.png, so a copy to the
-- radio is a handful of files (tools/edgetx/package.py). sheets.lua says where
-- each one sits: AT[group][name] = sheet * 2^20 + y * 1024 + x; its size is
-- in glyphs.lua. A package for a smaller screen carries only the pictures that
-- screen uses, so a missing group means a set that isn't there.
local SH = loadScript(DIR .. "sheets.lua")()
local AT = SH.at
local SHEET, SW, SHT = {}, SH.w, SH.h
for i, f in ipairs(SH.f) do SHEET[i] = DIR .. "img/" .. f .. ".png" end
local function sheetOf(group)   -- the sheet a group's pictures are on
  for _, p in pairs(AT[group] or {}) do return p // 1048576 end
end
local SIZE_ORDER = {}   -- value sizes on the card, largest first
for _, k in ipairs({ "L", "M", "S" }) do
  if AT["w" .. k] then SIZE_ORDER[#SIZE_ORDER + 1] = k end
end
local S_VALUES = sheetOf("w" .. (SIZE_ORDER[1] or "L"))   -- values and units, every size and ink
-- text sizes: main text (white, every character) and small text (dim)
local TEXT_MAIN = { A = AT.xAw ~= nil, B = AT.xBw ~= nil }
local TEXT_SMALL = AT.xBd ~= nil
local DASH_ON_CARD = {}
for _, u in ipairs({ 16, 14 }) do DASH_ON_CARD[u] = AT["d" .. u] ~= nil end

-- A picture: an empty image exactly its size (it shows nothing itself and
-- takes no taps, so it can sit over a button) holding the whole sheet, moved
-- so the picture shows through: LVGL clips children to their parent. The
-- sheet is decoded once and stays in LVGL's image cache while it is drawn.
local function pic(p, x, y, w, h, visible)
  local s = p // 1048576
  return { type = "image", x = x, y = y, w = w, h = h, visible = visible,
    children = { { type = "image", x = -(p % 1024), y = -(p // 1024 % 1024), w = SW[s], h = SHT[s],
      file = SHEET[s] } } }
end
local OFF = -400
local REC_ROWS = 6   -- rows in the records window (L.records)
local MIN_W, MIN_H = 440, 250   -- the smallest zone the layout fits (480 x 272 in App mode)

-- ------------------------------------------------------------------ settings

-- Shown in this order in the widget settings. Models store the values by
-- position, not by name, so a model set up with an older order gets mixed
-- values after an update: set the widget up again (see the CHANGELOG).
local options = {
  { "Display", CHOICE, 1, { "Cards", "Dashboard" } },
  { "Theme",   CHOICE, 1, { "House", "Cyber", "Amber" } },
  { "Cells",   VALUE, 0,   0,   14 },    -- 0 = detect from the voltage
  { "Speed",   CHOICE, 1, L.SPEED_TYPES },
  { "RecSound", CHOICE, 2, { "Off", "Tones", "Tones + voice" } },
  { "Tile1", CHOICE, L.DEFAULT_TILES[1], L.TILES },
  { "Tile2", CHOICE, L.DEFAULT_TILES[2], L.TILES },
  { "Tile3", CHOICE, L.DEFAULT_TILES[3], L.TILES },
  { "Tile4", CHOICE, L.DEFAULT_TILES[4], L.TILES },
  { "Tile5", CHOICE, L.DEFAULT_TILES[5], L.TILES },
  { "Tile6", CHOICE, L.DEFAULT_TILES[6], L.TILES },
  { "BatWarn", VALUE, 350, 300, 420 },   -- volts per cell x100
  { "BatCrit", VALUE, 330, 280, 400 },
  { "LqWarn",  VALUE, 70,  1,   100 },   -- from 1: a stored 0 would switch LQ warnings off
  { "LqCrit",  VALUE, 50,  1,   100 },
}

local NAMES = {
  Display = "Display", Theme = "Theme", Cells = "Cells (0 = auto)",
  Speed = "Speed type", RecSound = "Record sounds",
  Tile1 = "Tile 1 (top left)", Tile2 = "Tile 2 (top middle)", Tile3 = "Tile 3 (top right)",
  Tile4 = "Tile 4 (bottom left)", Tile5 = "Tile 5 (bottom middle)", Tile6 = "Tile 6 (bottom right)",
  BatWarn = "Battery amber (V/cell x100)", BatCrit = "Battery red (V/cell x100)",
  LqWarn = "LQ amber (%)", LqCrit = "LQ red (%)",
}
local function translate(name) return NAMES[name] or name end

-- A setting outside its range (for example 0 from a model file written by
-- hand, or by an older version of this widget) falls back to its default.
local function opt(o, name, default, min, max)
  local v = o[name]
  if type(v) ~= "number" or v < min or v > max then return default end
  return v
end

local function readConfig(o)
  local tiles = {}
  for i = 1, 6 do tiles[i] = opt(o, "Tile" .. i, L.DEFAULT_TILES[i], 1, #L.TILES) end
  return {
    tiles = tiles,
    cells = opt(o, "Cells", 0, 0, 14),
    batWarn = opt(o, "BatWarn", 350, 300, 420) / 100,
    batCrit = opt(o, "BatCrit", 330, 280, 400) / 100,
    lqWarn = opt(o, "LqWarn", 70, 1, 100),
    lqCrit = opt(o, "LqCrit", 50, 1, 100),
    colours = opt(o, "Theme", 1, 1, 3),
    speed = opt(o, "Speed", 1, 1, #L.SPEED_TYPES),
    layout = opt(o, "Display", 1, 1, 2),
    recSound = opt(o, "RecSound", 2, 1, 3),
  }
end

-- ------------------------------------------------------------------ colours

-- Values stay white, warnings amber and critical red in every palette, so a
-- warning never depends on the palette. The palette only colours the frame:
-- tile labels, lines, the home arrow, buttons and the bars when all is well.
-- House, Cyber and Amber are the shirt shop's colourways.
-- Picked from six backgrounds in a design critique (2026-12-07): near-black
-- with slightly lighter cards. Cards group the values without lines, and
-- white stays about 17:1 on them.
local BG   = { 8, 8, 9 }      -- screen background
local CARD = { 26, 26, 29 }   -- card colour (tiles, map column, bars), or nil for divider lines
local SLIM_BARS = true        -- slim rounded bars, or the old outlined blocks
local C_BG    = lcd.RGB(BG[1], BG[2], BG[3])
local C_CARD  = CARD and lcd.RGB(CARD[1], CARD[2], CARD[3])
local C_TEXT  = WHITE
local C_DIM   = lcd.RGB(100, 100, 100)
local C_WARN  = lcd.RGB(255, 170, 0)
local C_CRIT  = lcd.RGB(255, 45, 45)
local TR = CARD or BG
local C_POPUP = lcd.RGB(TR[1] + 14, TR[2] + 14, TR[3] + 14)
local C_TRACK = lcd.RGB(TR[1] + 24, TR[2] + 24, TR[3] + 24)   -- empty part of a bar

local PALETTES = {
  -- ink: the tile titles' Orbitron images in the accent colour (fontgen: o orange, m magenta)
  { accent = { 0xFF, 0x5A, 0x1F }, second = { 0x12, 0xB5, 0xA6 }, ok = { 0x12, 0xB5, 0xA6 }, ink = "o", arrowInk = "t" },  -- House: orange, teal
  { accent = { 0xFF, 0x2A, 0x6D }, second = { 0xE8, 0xFF, 0x3A }, ok = { 0xE8, 0xFF, 0x3A }, ink = "m", arrowInk = "l" },  -- Cyber: magenta, lime
  -- Amber: magenta, amber. Its amber is the warning colour, so the bars show
  -- white, not amber, when all is well.
  { accent = { 0xFF, 0x2A, 0x6D }, second = { 0xFF, 0xC2, 0x1A }, ok = { 0xFF, 0xFF, 0xFF }, ink = "m", arrowInk = "y" },
}

local LEVEL_COLOUR = { ok = C_TEXT, warn = C_WARN, crit = C_CRIT, dim = C_DIM }

-- The dashboard front: the Footage Analyzer overlay's colours. Its panel is
-- the colour fontgen flattened the grey label images onto.
local PANEL = { 20, 20, 22 }
local C_PANEL = lcd.RGB(PANEL[1], PANEL[2], PANEL[3])
local C_ORANGE = lcd.RGB(255, 90, 31)               -- a cell warning (fontgen's c set, ink o)
local C_UNLIT = lcd.RGB(36, 36, 38)                 -- white at 7 % on the panel
local C_NAME = lcd.RGB(98, 98, 98)                  -- the craft name, white at 35 %

local function rgb(c, f)
  f = f or 1
  return lcd.RGB(math.floor(c[1] * f), math.floor(c[2] * f), math.floor(c[3] * f))
end

local function palette(n)
  local p = PALETTES[n] or PALETTES[1]
  local pal = {
    label = rgb(p.accent),          -- tile labels, N
    line  = rgb(p.accent, 0.35),    -- dividers, arrow circle, bar outlines
    btn   = rgb(p.accent, 0.30),    -- a button while it is held
    arrow = rgb(p.second),          -- home arrow and its text
    ok    = rgb(p.ok),              -- bar fill when all is well
    ink   = p.ink,                  -- tile title images
  }
  pal.bar = { ok = pal.ok, warn = C_WARN, crit = C_CRIT }
  -- the Orbitron text's ink for each colour it is drawn in (glyphs.lua X)
  pal.inks = { [C_TEXT] = "w", [C_DIM] = "d", [C_NAME] = "d", [C_WARN] = "k", [C_CRIT] = "r",
               [pal.arrow] = p.arrowInk, [pal.label] = p.ink }
  -- the Dashboard: its coloured pictures in the second colour (FLIGHT, KM/H,
  -- a rising climb) and the accent (units), by the same ink letters
  pal.inkS, pal.inkA = p.arrowInk, p.ink
  local function onPanel(c, a)   -- c at opacity a on the panel (images and shapes can't fade)
    return lcd.RGB(math.floor(PANEL[1] + (c[1] - PANEL[1]) * a + 0.5), math.floor(PANEL[2] + (c[2] - PANEL[2]) * a + 0.5),
                   math.floor(PANEL[3] + (c[3] - PANEL[3]) * a + 0.5))
  end
  pal.rule = onPanel(p.second, 0.35)   -- group rules, the arrow's circle
  pal.blocks = { w = pal.ok, o = C_ORANGE, r = C_CRIT }   -- cell blocks by the cell's ink
  -- the speed gauge's segments, from the second colour to the accent
  pal.gauge = function(f)
    local a, b = p.second, p.accent
    return lcd.RGB(math.floor(a[1] + (b[1] - a[1]) * f + 0.5), math.floor(a[2] + (b[2] - a[2]) * f + 0.5),
                   math.floor(a[3] + (b[3] - a[3]) * f + 0.5))
  end
  return pal
end

-- ------------------------------------------------------------------ sensors

local SENSORS = { "FM", "GPS", "Sats", "GSpd", "VSpd", "Alt", "GAlt", "RxBt", "Capa",
                  "RQly", "1RSS", "2RSS", "ASpd", "Curr", "TPWR", "RSNR", "tx-voltage" }

local function resolveFields(wgt)
  local ids = {}
  for _, name in ipairs(SENSORS) do
    local fi = getFieldInfo(name)
    if fi then ids[name] = fi.id end
  end
  wgt.ids = ids
end

local function num(v) if type(v) == "number" then return v end return nil end

local function sensor(ids, name)
  local id = ids[name]
  if id == nil then return nil end
  return getValue(id)
end

-- One table, filled again each frame (logic.lua copies what it needs): no
-- new table or function per frame for the garbage collector.
local INP = {}
local function readInputs(wgt)
  local ids, inp = wgt.ids, INP
  local lq = num(sensor(ids, "RQly"))
  local r1, r2 = num(sensor(ids, "1RSS")), num(sensor(ids, "2RSS"))
  local link
  if lq ~= nil then link = lq > 0 else link = (r1 or 0) ~= 0 or (r2 or 0) ~= 0 end
  inp.link, inp.txbat = link, num(sensor(ids, "tx-voltage"))   -- the radio's own battery
  inp.lq, inp.rssi1, inp.rssi2 = lq, r1, r2
  if not link then
    inp.fm, inp.gps, inp.sats, inp.gspd, inp.vspd, inp.aspd, inp.alt, inp.galt = nil, nil, nil, nil, nil, nil, nil, nil
    inp.rxbt, inp.capa, inp.curr, inp.tpwr, inp.snr = nil, nil, nil, nil, nil
    return inp
  end
  local fm = sensor(ids, "FM")
  inp.fm = (type(fm) == "string") and fm or nil
  inp.gps, inp.sats = sensor(ids, "GPS"), num(sensor(ids, "Sats"))
  inp.gspd, inp.vspd, inp.aspd = num(sensor(ids, "GSpd")), num(sensor(ids, "VSpd")), num(sensor(ids, "ASpd"))
  inp.alt, inp.galt = num(sensor(ids, "Alt")), num(sensor(ids, "GAlt"))
  inp.rxbt, inp.capa = num(sensor(ids, "RxBt")), num(sensor(ids, "Capa"))
  inp.curr, inp.tpwr, inp.snr = num(sensor(ids, "Curr")), num(sensor(ids, "TPWR")), num(sensor(ids, "RSNR"))
  return inp
end

-- ------------------------------------------------------------------ saved position (per model)

local function modelKey()
  local info = model.getInfo()
  local f = info.filename
  if f == nil or f == "" then f = info.name or "model" end
  f = string.gsub(f, "%.yml$", "")
  f = string.gsub(f, "[^%w_%-]", "_")
  return f
end

local function loadSaved(wgt)
  local f = io.open(DIR .. wgt.key .. ".pos", "r")
  if f == nil then return end
  local s = io.read(f, 200)
  io.close(f)
  local last, pin = L.decode(s)
  L.restore(wgt.st, last, pin)
end

local function writeSaved(wgt)
  local f = io.open(DIR .. wgt.key .. ".pos", "w")
  if f == nil then return end
  io.write(f, L.encode(wgt.st.lastPos, wgt.st.pin))
  io.close(f)
end

local function startModel(wgt, key)
  wgt.key = key
  wgt.st = L.new()
  resolveFields(wgt)
  loadSaved(wgt)
  wgt.qrPos = nil
end

-- ------------------------------------------------------------------ per-frame work

local function now() return getTime() / 100 end

-- Everything the screen shows, worked out once per frame so the LVGL
-- callbacks only look values up.
-- Lays text out as glyph images: the largest size class from `first` down
-- that fits maxW, its bottom on `bottom`, from x (or ending at x if right).
local function runWidth(text, gs)
  local w = 0
  for i = 1, #text do w = w + (gs.w[string.sub(text, i, i)] or 0) end
  return w
end

-- into: the caller's previous run, reused in place (no new tables) and left
-- as it is when nothing it depends on changed.
local function layoutRun(text, first, maxW, x, bottom, ink, right, into)
  if into and into.text == text and into.first == first and into.maxW == maxW and into.x0 == x
     and into.bottom == bottom and into.ink == ink and into.right == right then
    return into
  end
  local key = SIZE_ORDER[#SIZE_ORDER]
  local started = false
  for _, k in ipairs(SIZE_ORDER) do
    if k == first then started = true end
    if started and runWidth(text, G[k]) <= maxW then key = k; break end
  end
  local gs = G[key]
  local r = into or { pk = {}, xs = {}, ws = {} }
  r.n, r.h, r.y = 0, gs.h, bottom - gs.h
  r.text, r.first, r.maxW, r.x0, r.bottom, r.ink, r.right = text, first, maxW, x, bottom, ink, right
  local cx = right and (x - runWidth(text, gs)) or x
  local at = AT[ink .. key]
  for i = 1, #text do
    local ch = string.sub(text, i, i)
    local f = G.files[ch]
    if f then
      r.n = r.n + 1
      r.pk[r.n] = at[f]
      r.xs[r.n], r.ws[r.n] = cx, gs.w[ch]
      cx = cx + gs.w[ch]
    end
  end
  for i = r.n + 1, #r.pk do r.pk[i], r.xs[i], r.ws[i] = nil, nil, nil end
  return r
end

-- where a unit's picture sits (nil: none)
local function unitPk(key, unit, folder)
  local f = L.UNIT_FILES[unit]
  return f and AT[(folder or "u") .. key][f] or nil
end

-- The dashboard's glyph runs: set s (speed), v (values), c (cell), g (grey),
-- in ink w, t, o or r; x is the left edge, the centre (align "c") or the right
-- edge (align "r"); base is the baseline.
-- into: that place's previous run. It is kept while the text, ink, place and
-- dashboard build stay the same (most of the 18 values don't change every
-- frame) and otherwise filled again in place: no new tables, no id strings.
local function dashWidth(dg, key, text)
  local set = G.D[dg.u][key]
  local w = 0
  for i = 1, #text do w = w + (set.w[string.sub(text, i, i)] or 0) end
  return w
end

local function dashRun(dg, key, ink, text, x, base, align, into)
  if into and into.dg == dg and into.key == key and into.ink == ink and into.text == text
     and into.x0 == x and into.base == base and into.align == align then
    return into
  end
  local set = G.D[dg.u][key]
  local w = dashWidth(dg, key, text)
  local x0 = x
  if align == "c" then x = x - math.floor(w / 2) elseif align == "r" then x = x - w end
  local r = into or { pk = {}, xs = {}, ws = {} }
  r.n, r.h, r.y, r.w = 0, set.h, base - set.h, w
  r.dg, r.key, r.ink, r.text, r.x0, r.base, r.align = dg, key, ink, text, x0, base, align
  for i = 1, #text do
    local ch = string.sub(text, i, i)
    local cw = set.w[ch]
    if cw then
      r.n = r.n + 1
      r.pk[r.n] = dg.at[key .. ink .. G.dfiles[ch]]
      r.xs[r.n], r.ws[r.n] = x, cw
      x = x + cw
    end
  end
  for i = r.n + 1, #r.pk do r.pk[i], r.xs[i], r.ws[i] = nil, nil, nil end
  return r
end

-- A Dashboard word's picture. FLIGHT, KM/H and the units come in each
-- scheme's colour (glyphs.lua: f has %s for the ink, c says which colour,
-- s second or a accent); the lookup is kept per build.
local function wordAt(dg, wd)
  if not wd.c then return dg.at[wd.f] end
  local pk = dg.wpk[wd]
  if not pk then
    pk = dg.at[string.format(wd.f, wd.c == "s" and dg.inkS or dg.inkA)]
    dg.wpk[wd] = pk
  end
  return pk
end

local KMH_WORD = { "KM/H 3D", "KM/H GND", "KM/H AIR" }
local DASH_LABELS = {   -- as logic.lua's dash() lists them
  { "CLIMB", "ALT", "FROM HOME", "TRAVELED" }, { "CURRENT", "VOLTAGE", "USED", "TX BAT" },
  { "LQ", "RSSI", "TX POWER", "SNR" },
}

local function computeDash(wgt, t)
  local dg, v = wgt.dg, wgt.view
  local d = L.dash(wgt.st, wgt.cfg, t, dg.data)
  dg.data = d
  local words = G.D[dg.u].words
  local dv, pal = v.dash, wgt.pal
  dv.speed = dashRun(dg, "s", "", d.speed, dg.cx, dg.speedBase, "c", dv.speed)
  dv.lit = math.floor(d.frac * dg.segs + 0.5)
  if d.peak then
    local a = math.floor(dg.a0 + dg.sweep * d.peak + 0.5)
    dv.tickA, dv.tickB = (a - 1) % 360, (a + 2) % 360
  else
    dv.tickA = nil
  end
  dv.kmh = words[KMH_WORD[d.kind] or KMH_WORD[1]]
  -- "GROUND 142" centred under the speed: the word, a space, the digits
  local sw = words[d.second]
  local left = dg.cx - math.floor((sw.w + dg.space + dashWidth(dg, "g", d.secondText)) / 2)
  dv.secondWord, dv.secondX = sw, left
  dv.second = dashRun(dg, "g", "", d.secondText, left + sw.w + dg.space, dg.secondBase, "l", dv.second)
  dv.time = dashRun(dg, "v", "w", d.time, dg.cx, dg.timeBase, "c", dv.time)
  dv.blocks = math.floor(d.cellFrac * 8 + 0.5)
  dv.blockColour = pal.blocks[d.cellInk] or pal.ok
  dv.cell = dashRun(dg, "c", d.cellInk, d.cellText, dg.cellX, dg.cellBase, "l", dv.cell)
  for gi, grp in ipairs(d.groups) do
    for k, row in ipairs(grp[2]) do
      local rv = dv.rows[(gi - 1) * 4 + k]
      local x, base = dg.gx[gi], dg.valueBase[k]
      local ink = row[4] == "t" and dg.inkS or row[4]   -- a rising climb: the scheme's second colour
      rv.run = dashRun(dg, "v", ink, row[2], x, base, "l", rv.run)
      local wd = row[3] ~= "" and words[row[3]] or nil
      if wd then
        rv.unitPk, rv.unitW, rv.unitH = wordAt(dg, wd), wd.w, wd.h
        rv.unitX, rv.unitY = x + rv.run.w + dg.unitGap, base - wd.asc
      else
        rv.unitPk = nil
      end
    end
  end
end

-- One record sound at a time, at most every 2 s: a short rising pair of
-- tones, high for speed, middle for height, low for distance, and the value
-- spoken after it with "Tones + voice" (needs the radio's voice pack).
local REC_TONES = { speed = { 1400, 2100 }, alt = { 1000, 1500 }, dist = { 700, 1050 } }

local function recordSound(wgt, ev, t)
  if t - (wgt.recSoundAt or -10) < 2 then return end
  wgt.recSoundAt = t
  local f = REC_TONES[ev.kind]
  playTone(f[1], 70, 20, 0)
  playTone(f[2], 160, 0, 0)
  if wgt.cfg.recSound ~= 3 or playNumber == nil then return end
  local n = math.floor(ev.value + 0.5)
  if ev.kind == "speed" and UNIT_KMH then playNumber(n, UNIT_KMH)
  elseif ev.kind == "dist" and n >= 1000 and UNIT_KM and PREC1 then
    playNumber(math.floor(ev.value / 100 + 0.5), UNIT_KM, PREC1)
  elseif UNIT_METERS then playNumber(n, UNIT_METERS) end
end

-- ------------------------------------------------------------------ text in Orbitron
-- The lines of text (top bar, bars, arrow, buttons, records window, lost box)
-- as Orbitron glyph images too: glyphs.lua X, size A (body) or B (small), one
-- ink per colour (wgt.pal.inks). Only on screens 700 px wide or more; smaller
-- ones keep the radio's font. A changing line is registered in wgt.texts and
-- laid out after each computeView and rebuilt in its area when it changes.
local KEPT_RUNS = {}
-- Inks with only a few characters (glyphs.lua `only`), as sets
local ONLY = {}
for sz, set in pairs(G.X) do
  for ink, chars in pairs(set.only or {}) do
    local t = {}
    for i = 1, #chars do t[string.sub(chars, i, i)] = true end
    ONLY[sz .. ink] = t
  end
end

local NO_RUN = { n = 0, pk = {}, xs = {}, ws = {}, h = 1, y = 0, w = 0 }

-- keep: a line that never changes, kept apart so the changing ones (a new
-- run for every new position) don't push it out
-- into: a changing line's own run, filled in place (no new tables) and only
-- when its text or ink changed; the second result says whether it did.
local function textRun(sz, ink, text, x, base, align, keep, into)
  local id
  if into then
    if into.text == text and into.ink == ink then return into, false end
  else
    id = sz .. ink .. text .. "|" .. x .. "|" .. base .. align
    local r = KEPT_RUNS[id]
    if r then return r, false end
  end
  local inkIn = ink
  local set = G.X[sz]
  if not string.find(set.inks, ink, 1, true) then ink = string.sub(set.inks, 1, 1) end
  local only = ONLY[sz .. ink]   -- nil: this ink has every character
  local s = string.find(text, "\194\176", 1, true) and string.gsub(text, "\194\176", "@") or text   -- the degree sign
  local r = into or { pk = {}, xs = {}, ws = {} }
  local w, n, pk, xs, ws = 0, 0, r.pk, r.xs, r.ws
  local at = AT["x" .. sz .. ink]
  for i = 1, #s do
    local ch = string.sub(s, i, i)
    local cw = set.w[ch]
    if cw and only and not only[ch] then cw = nil end
    if cw then
      n = n + 1
      pk[n], xs[n], ws[n] = at[G.xfiles[ch]], w, cw
      w = w + cw
    else
      w = w + set.space
    end
  end
  if align == "c" then x = x - w // 2 elseif align == "r" then x = x - w end
  for i = 1, n do xs[i] = xs[i] + x end
  for i = n + 1, #pk do pk[i], xs[i], ws[i] = nil, nil, nil end
  r.n, r.h, r.y, r.w, r.text, r.ink = n, set.h, base - set.asc, w, text, inkIn
  if id then KEPT_RUNS[id] = r end
  return r, true
end

local function val(f) if type(f) == "function" then return f() end return f end

-- Changing lines are laid out at most twice a second each. Each sits in its
-- own area (an empty image: it takes no taps, so it can sit over a button)
-- and is rebuilt there as pictures when it changes, so a frame in which
-- nothing changed costs nothing. A title (wgt.pics) is rebuilt the same way.
-- At most REBUILD pictures are built a frame; the rest wait for the next.
local TEXT_EVERY = 0.5
local REBUILD = 32

-- A changing line keeps its glyph pictures (frame + sheet, as pic() makes)
-- in its area and moves them with lvgl.set when the text changes: nothing is
-- deleted or created, so EdgeTX allocates no memory for it. Building and
-- deleting LVGL objects many times a second made the Lua garbage collection
-- take seconds on the radio (EdgeTX 2.12.6 on SDRAM radios uses newlib-nano's
-- malloc, whose free() walks the whole free list). Slots are per sheet, added
-- when a text needs more than it has, and moved off the zone when unused.
local SETF, SETI = { x = 0, y = 0, w = 1, h = 1 }, { x = 0, y = 0 }
local function placeRun(t, area, r)
  local pools, used = t.pools, t.used
  if not pools then pools, used = {}, {}; t.pools, t.used = pools, used end
  for s in pairs(used) do used[s] = 0 end
  local bx, by = t.bx, t.by
  for i = 1, r.n do
    local p = r.pk[i]
    local s = p // 1048576
    local pool = pools[s]
    if not pool then pool = {}; pools[s] = pool end
    local k = (used[s] or 0) + 1
    used[s] = k
    if not pool[k] then   -- one more slot on this sheet
      local refs = lvgl.build(area, { { type = "image", name = "f", x = OFF, y = 0, w = 1, h = 1,
        children = { { type = "image", name = "i", x = 0, y = 0, w = SW[s], h = SHT[s], file = SHEET[s] } } } })
      pool[k] = { f = refs.f, i = refs.i }
    end
    local sl = pool[k]
    local x, y, w = r.xs[i] - bx, r.y - by, r.ws[i]
    if sl.x ~= x or sl.y ~= y or sl.w ~= w or sl.h ~= r.h then
      sl.x, sl.y, sl.w, sl.h = x, y, w, r.h
      SETF.x, SETF.y, SETF.w, SETF.h = x, y, w, r.h
      lvgl.set(sl.f, SETF)
    end
    if sl.p ~= p then
      sl.p = p
      SETI.x, SETI.y = -(p % 1024), -(p // 1024 % 1024)
      lvgl.set(sl.i, SETI)
    end
  end
  for s, pool in pairs(pools) do
    for k = (used[s] or 0) + 1, #pool do
      local sl = pool[k]
      if sl.x ~= OFF then
        sl.x = OFF
        SETF.x, SETF.y, SETF.w, SETF.h = OFF, 0, sl.w or 1, sl.h or 1
        lvgl.set(sl.f, SETF)
      end
    end
  end
end

local function drawTexts(wgt, now)
  local inks, built = wgt.pal.inks, 0
  for _, a in ipairs(wgt.pics or {}) do
    local p, w, h = a.get()
    if p ~= a.p then
      local area = wgt.ui and wgt.ui[a.name]
      if area and built < REBUILD then
        built = built + 1
        lvgl.clear(area)
        if p then lvgl.build(area, { pic(p, 0, 0, w, h) }) end
        a.p = p
      end
    end
  end
  for _, t in ipairs(wgt.texts or {}) do
    if now >= (t.due or 0) then
      local area = wgt.ui and wgt.ui[t.area]
      if area then                      -- not built yet: try next frame
        local text, ink = val(t.get) or "", inks[val(t.col)] or "w"
        local r = t.run
        if not (r and r.text == text and r.ink == ink) then
          if built > 0 and built + #text > REBUILD then break end
          r = textRun(t.sz, ink, text, t.x, t.base, t.align, false, r or { pk = {}, xs = {}, ws = {} })
          t.run = r
          built = built + r.n
          placeRun(t, area, r)
        end
        t.due = now + TEXT_EVERY
      end
    end
  end
end

-- where a line sits: o.x and o.w as a label's; align "l", "c" or "r"; o.base
-- the baseline, or o.mid the middle of the capitals
local function anchor(o, set)
  local x = o.x
  if o.align == "c" then x = o.x + o.w // 2 elseif o.align == "r" then x = o.x + o.w end
  return x, o.base or (o.mid + set.cap // 2)
end
local ALIGN = { c = CENTER, r = RIGHT }

-- Glyph slots: n pictures showing a run's characters, every one from sheet s.
-- A slot is a frame as big as its glyph (pos and size functions) holding the
-- sheet, moved by a third function; past the run's end the frame goes off
-- the zone, so no visible function is needed. These run every frame.
-- With fw and h (the dashboard's digits) the frame is fw x h, the set's
-- widest glyph: the sheet leaves each of them a cell that wide, transparent
-- right of the glyph (package.py), so there is no size function to run.
local function glyphSlots(ui, getRun, n, s, fw, h)
  local sw, sh, file = SW[s], SHT[s], SHEET[s]
  for i = 1, n do
    local o = { type = "image", x = OFF, y = 0, w = fw or 1, h = h or 1,
      pos = function()
        local r = getRun()
        local x = r and r.xs[i]
        if x then return x, r.y end
        return OFF, 0
      end,
      children = { { type = "image", x = 0, y = 0, w = sw, h = sh, file = file,
        pos = function()
          local r = getRun()
          local p = r and r.pk[i]
          if p then return -(p % 1024), -(p // 1024 % 1024) end
          return 0, 0
        end } } }
    if not fw then
      o.size = function() local r = getRun(); return (r and r.ws[i]) or 1, (r and r.h) or 1 end
    end
    ui[#ui + 1] = o
  end
end

-- the widest glyph of a set: the frame of its slots
local function frameW(set)
  if not set.fw then
    local m = 0
    for _, w in pairs(set.w) do if w > m then m = w end end
    set.fw = m
  end
  return set.fw
end

-- One changing picture from sheet s: get() gives where it sits in the sheet,
-- x, y, w and h, or nothing when there is none.
local function picSlot(ui, s, get)
  ui[#ui + 1] = { type = "image", x = OFF, y = 0, w = 1, h = 1,
    pos = function()
      local p, x, y = get()
      if p then return x, y end
      return OFF, 0
    end,
    size = function()
      local p, _, _, w, h = get()
      if p then return w, h end
      return 1, 1
    end,
    children = { { type = "image", x = 0, y = 0, w = SW[s], h = SHT[s], file = SHEET[s],
      pos = function()
        local p = get()
        if p then return -(p % 1024), -(p // 1024 % 1024) end
        return 0, 0
      end } } }
end

-- A picture that changes now and then (a tile's title): rebuilt in an area of
-- its own when get() gives another; get() returns where it sits, w and h.
local function picArea(wgt, ui, x, y, w, h, get)
  local a = { name = "pic" .. (#wgt.pics + 1), get = get }
  wgt.pics[#wgt.pics + 1] = a
  ui[#ui + 1] = { type = "image", name = a.name, x = x, y = y, w = w, h = h, children = {} }
end

-- a line that changes: o.get and o.col give the text and its colour; o.y and
-- o.font only for the radio's font
local function textLine(wgt, ui, o)
  if not wgt.geo.orb then
    ui[#ui + 1] = { type = "label", x = o.x, y = o.y, w = o.w, text = o.get, color = o.col, font = o.font,
      align = ALIGN[o.align or "l"] }
    return
  end
  local sz = o.sz or wgt.geo.txt
  local set = G.X[sz]
  local x, base = anchor(o, set)
  local t = { get = o.get, col = o.col, sz = sz, x = x, base = base, align = o.align or "l" }
  wgt.texts[#wgt.texts + 1] = t
  t.area, t.bx, t.by = "text" .. #wgt.texts, o.x, base - set.asc
  ui[#ui + 1] = { type = "image", name = t.area, x = t.bx, y = t.by, w = o.w, h = set.h, children = {} }
end

-- a line that never changes: plain pictures, no functions to run each frame
local function staticText(wgt, ui, text, colour, o)
  if not wgt.geo.orb then
    ui[#ui + 1] = { type = "label", x = o.x, y = o.y, w = o.w, text = text, color = colour, font = o.font,
      align = ALIGN[o.align or "l"] }
    return
  end
  local sz = o.sz or wgt.geo.txt
  local x, base = anchor(o, G.X[sz])
  local r = textRun(sz, wgt.pal.inks[colour] or "w", text, x, base, o.align or "l", true)
  for i = 1, r.n do
    ui[#ui + 1] = pic(r.pk[i], r.xs[i], r.y, r.ws[i], r.h, o.visible)
  end
end

-- the largest title size, from the tiles' own size down, that fits the tile;
-- nil when none does (the label then falls back to the radio's font)
local function titleSize(g, label)
  g.tsz = g.tsz or {}
  local k = g.tsz[label]
  if k == nil then
    k, g.tsz[label] = false, false
    local room, started = g.tileW - 2 * g.inset - 4, false
    for _, s in ipairs(SIZE_ORDER) do
      if s == g.size then started = true end
      local w = started and G.T[s] and G.T[s].w[label]
      if w and w <= room then k = s; break end
    end
    g.tsz[label] = k
  end
  return k or nil
end

local function titleFits(g, s, label)
  local w = G.T[s] and G.T[s].w[label]
  return w ~= nil and w <= g.tileW - 2 * g.inset - 4
end

-- one size for all six titles: the smallest of their own sizes (a title that
-- fits at no size keeps the radio's font and doesn't count)
local function titleSizeAll(g, tiles)
  local rank, best = {}, nil
  for i, k in ipairs(SIZE_ORDER) do rank[k] = i end
  for i = 1, 6 do
    local k = titleSize(g, tiles[i].label)
    if k and (best == nil or rank[k] > rank[best]) then best = k end
  end
  return best
end

-- the records window's rows: only while it is open, and like the values at
-- most 5 times a second
local function recordsView(wgt, t)
  local g, v, st, cfg = wgt.geo, wgt.view, wgt.st, wgt.cfg
  if wgt.recordsOpen and g and g.pop and t - (wgt.recAt or -1) >= 0.2 then
    wgt.recAt = t
    local title, rows = L.records(st, t, cfg)
    v.recTitle = title
    v.recRows = v.recRows or {}
    local pop = g.pop
    for i, r in ipairs(rows) do
      local rr = v.recRows[i] or {}
      v.recRows[i] = rr
      rr.name = r[1]
      local up = unitPk(pop.size, r[3])
      local uw = up and G[pop.size].unitW[r[3]] or 0
      rr.unitPk, rr.unitW = up, math.max(uw, 1)
      rr.unitX = pop.unitX
      rr.run = layoutRun(r[2], pop.size, pop.valueW, pop.unitX - 12, pop.rowY[i] + G[pop.size].h, "w", true, rr.run)
    end
  end
end

local function levelColour(dim, level)
  if dim then return C_DIM end
  return LEVEL_COLOUR[level or "ok"] or C_TEXT
end

local function computeView(wgt, t)
  local st, cfg, v, g = wgt.st, wgt.cfg, wgt.view, wgt.geo
  local stale = st.everLink and not st.link
  local P = wgt.pal
  local BAR_COLOUR = P.bar
  local dim = stale or not st.everLink
  v.dim = dim
  -- Values change their glyph images at most 5 times a second: each new
  -- image is read from the SD card, and a calmer number is easier to read.
  v.lost = stale
  local fresh = t - (wgt.valuesAt or -1) >= 0.2 or wgt.valuesBuilt ~= wgt.buildCount
  if fresh and wgt.dg then
    wgt.valuesAt, wgt.valuesBuilt = t, wgt.buildCount
    computeDash(wgt, t)
  elseif fresh and g then
    wgt.valuesAt, wgt.valuesBuilt = t, wgt.buildCount
    -- the labels first: every title is drawn at one size, the largest at which
    -- all six fit (a summary swaps some labels, so it is worked out again then)
    local key = ""
    for i = 1, 6 do
      local tv = v.tiles[i]
      tv.label, tv.text, tv.level, tv.unit = L.tile(st, cfg.tiles[i] or L.DEFAULT_TILES[i], cfg, t)
      key = key .. tv.label .. "|"
    end
    if key ~= g.titleKey then g.titleKey, g.titleSz = key, titleSizeAll(g, v.tiles) end
    for i = 1, 6 do
      local tv = v.tiles[i]
      local label, text, level, unit = tv.label, tv.text, tv.level, tv.unit
      -- A warning or critical value sits on a filled box, so it never depends
      -- on the palette's colours to stand out.
      -- A warning turns the whole card amber, critical red, with the label,
      -- value and unit in black (on amber) or white (on red).
      local c = levelColour(dim, level)
      tv.box, tv.labelColour = nil, P.label
      local ink, uink, tink = "w", "u", P.ink
      if c == C_WARN then tv.box, ink, uink, tink, tv.labelColour = C_WARN, "k", "uk", "k", BLACK
      elseif c == C_CRIT then tv.box, uink, tink, tv.labelColour = C_CRIT, "uw", "w", WHITE end
      -- the title in Orbitron; a title with no image falls back to the radio's font
      local slug, tsz = G.tslug[label], g.titleSz
      if tsz and not titleFits(g, tsz, label) then tsz = titleSize(g, label) end
      local tset = slug and tsz and AT["t" .. tsz .. tink]
      tv.titlePk = tset and tset[slug] or nil
      tv.titleW, tv.titleH = tsz and G.T[tsz].w[label] or 1, tsz and G.T[tsz].h or 1
      local col, row = (i - 1) % 3, (i - 1) // 3
      local x = col * g.tileW + g.inset
      local bottom = g.topH + row * g.tileH + g.valueBottom
      tv.run = layoutRun(text, g.size, g.tileW - 2 * g.inset, x, bottom, ink, nil, tv.run)
      tv.unitPk = unitPk(g.size, unit, uink)
      tv.unitW = tv.unitPk and G[g.size].unitW[unit] or 1
    end
  end
  -- The text lines with the values, 5 times a second (and at once when the
  -- link drops or comes back): drawTexts reads them only twice a second, and
  -- formatting them every frame was a steady source of garbage.
  if not (fresh or stale ~= wgt.viewStale) then
    recordsView(wgt, t)
    return
  end
  wgt.viewStale = stale
  local s, slevel = L.status(st, t)
  v.status, v.statusColour = s, LEVEL_COLOUR[slevel] or C_TEXT

  local target = L.target(st)
  if target then
    v.coords = L.fmtCoords(target.lat, target.lon) .. (st.pin and "  LOCKED" or "")
  else
    v.coords = "NO POSITION"
  end
  -- grey like the rest while there's no position or no live link
  v.coordsColour = (stale or not target) and C_DIM or (st.pin and P.arrow or C_TEXT)
  v.sats = st.sats and string.format("SAT %d", st.sats) or "SAT --"
  v.satsColour = levelColour(dim, (st.sats or 0) < L.MIN_SATS and "warn" or "ok")

  local lt, lf, ll = L.linkBar(st, cfg)
  v.linkText, v.linkFrac, v.linkColour = lt, lf, stale and C_DIM or (BAR_COLOUR[ll] or C_DIM)
  local bt, bf, bl = L.batteryBar(st, cfg)
  v.batText, v.batFrac, v.batColour = bt, bf, stale and C_DIM or (BAR_COLOUR[bl] or C_DIM)

  local b, at = L.arrow(st)
  v.bearing = b
  if at then v.arrowText = at
  elseif st.home then v.arrowText = "AT HOME"
  else v.arrowText = "NO HOME" end
  -- grey without a home (NO HOME), like the other empty values
  v.arrowColour = (stale or not st.home) and C_DIM or P.arrow

  recordsView(wgt, t)
end

local buildUi -- forward

-- noView: the caller builds the screen next, and buildUi works the view out
-- itself. One frame has 20,000 Lua instructions for refresh() and every
-- function property together (widgets.cpp, 2.12.6), so work isn't done twice.
local function tick(wgt, noView)
  local t = now()
  if t - (wgt.modelCheck or -10) >= 1 then
    wgt.modelCheck = t
    local key = modelKey()
    if key ~= wgt.key then startModel(wgt, key) end
  end
  if t - (wgt.fieldCheck or 0) >= 5 then   -- pick up newly discovered sensors
    wgt.fieldCheck = t
    resolveFields(wgt)
  end
  L.update(wgt.st, readInputs(wgt), t)
  if wgt.cfg.recSound > 1 then
    local ev = L.recordEvents(wgt.st, wgt.cfg)
    if ev then recordSound(wgt, ev[1], t) end
  end
  if L.saveDue(wgt.st, t) then
    writeSaved(wgt)
    L.saved(wgt.st, t)
  end
  if not noView then
    computeView(wgt, t)
    drawTexts(wgt, t)
  end
end

-- ------------------------------------------------------------------ layout

local function arrowPoints(wgt)
  local g = wgt.arrowGeo or wgt.geo
  local b = wgt.view.bearing or 0
  local r = g.ar - 4
  local a = math.rad(b)
  local s, c = math.sin(a), math.cos(a)
  local function pt(dx, dy)   -- rotate (dx, dy) clockwise by the bearing; y grows down
    return { math.floor(g.acx + dx * c - dy * s + 0.5), math.floor(g.acy + dx * s + dy * c + 0.5) }
  end
  return { pt(0, -r), pt(r * 0.55, r * 0.7), pt(-r * 0.55, r * 0.7) }
end

local function geometry(W, H)
  local g = { W = W, H = H, pad = 6, narrow = W < 700 }
  -- text in Orbitron (see textRun): the large set on wide screens, the small
  -- one on narrow screens; nil = the radio's own font
  g.txt = (not g.narrow and TEXT_MAIN.A and "A") or (TEXT_MAIN.B and "B") or (TEXT_MAIN.A and "A") or nil
  g.small = TEXT_SMALL and "B" or g.txt
  g.orb = g.txt ~= nil
  g.inset = g.narrow and 6 or 14    -- text inside a card: 4 px gutter + padding
  -- App mode draws EdgeTX's menu button (its logo) in the top-left corner:
  -- keep the top line tall enough and start the coordinates to its right.
  local logo = math.floor(math.min(W, H) * 0.145)
  g.topH = math.max(math.floor(H * 0.09), logo)
  -- the logo is about 45 px wide on 480 x 272 too (V16 simulator), so the
  -- coordinates start at least 46 px in
  g.logo = math.max(logo, 46)
  g.botH = math.floor(H * 0.14)
  if g.narrow then
    -- two rows of text up top, and each bar's text above its bar
    if g.orb then g.topH = math.max(g.topH, 2 * G.X[g.txt].h + 6) end
    g.botH = math.max(g.botH, 40)
  end
  g.textY = math.floor((g.topH - 26) / 2)
  -- interactive mode's coordinates button: as wide as the longest coordinates
  g.coordsBtnW = math.floor(W * 0.46) - g.pad
  if g.narrow and g.orb then
    local cw = 0
    for _, ch in ipairs({ "-", "4", "3", ".", "5", "3", "2", "8", "3", ",", " ", "-", "1", "6", ".", "4", "7", "0", "3", "0", " ", " ", "L", "O", "C", "K", "E", "D" }) do
      cw = cw + (G.X[g.txt].w[ch] or G.X[g.txt].space)
    end
    g.coordsBtnW = math.min(cw + 20, W - 2 * g.pad)
  end
  g.rightW = math.floor(W * 0.29)
  g.gridW = W - g.rightW
  g.gridH = H - g.topH - g.botH
  g.tileW = math.floor(g.gridW / 3)
  g.tileH = math.floor(g.gridH / 2)
  -- the value's size class: the largest whose value and unit fit the tile
  -- under its label; the value's bottom and the unit sit below
  g.size = SIZE_ORDER[#SIZE_ORDER]
  for _, k in ipairs(SIZE_ORDER) do
    if 30 + G[k].h + 8 + G[k].unitH + 2 * g.pad <= g.tileH then g.size = k; break end
  end
  local gs = G[g.size]
  local block = gs.h + 8 + gs.unitH
  g.valueBottom = 30 + math.floor((g.tileH - 30 - block) / 2) + gs.h
  g.unitY = g.valueBottom + 8
  local qrOuter = math.min(g.rightW - 2 * g.pad, math.floor(g.gridH * 0.66))
  -- short screens (272): a slightly smaller QR, and the N beside the arrow
  -- instead of above it, so the arrow and MAX keep a usable size
  g.compact = g.gridH - qrOuter - 2 * g.pad < 84
  if g.compact then qrOuter = math.min(qrOuter, g.gridH - 2 * g.pad - 72) end
  g.qrOuter = qrOuter
  g.qrX = g.gridW + math.floor((g.rightW - qrOuter) / 2)
  g.qrY = g.topH + g.pad
  -- under the QR: the home arrow on the left, the MAX block on the right,
  -- the arrow's bearing and distance across the bottom
  local below = g.gridH - qrOuter - 2 * g.pad
  if g.compact then
    g.ar = math.max(10, math.floor((below - 28) / 2))
    g.acx = g.gridW + g.pad + 14 + g.ar
    g.acy = g.qrY + qrOuter + g.pad + g.ar
    g.nX, g.nY = g.acx - g.ar - 13, g.acy - g.ar - 2
  else
    g.ar = math.max(10, math.min(36, math.floor((below - 48) / 2)))
    g.nY = g.qrY + qrOuter + g.pad - 2
    g.acx = g.gridW + math.floor(g.rightW / 4) + 4
    g.acy = g.nY + 16 + g.ar
    g.nX = g.acx - 6
  end
  g.atY = g.acy + g.ar + 3
  g.maxX = g.gridW + math.floor(g.rightW / 2)
  g.maxW = g.rightW - math.floor(g.rightW / 2) - g.pad
  -- records window
  -- on short screens (272, 320) the window takes nearly all the height so six rows fit
  local tall = H >= 400
  local pw, ph = math.min(W - 40, math.max(math.floor(W * 0.56), 440)), tall and math.floor(H * 0.8) or (H - 16)
  local pop = { w = pw, h = ph, x = math.floor((W - pw) / 2), y = math.floor((H - ph) / 2) }
  pop.size = g.size   -- one size down from the tiles, if the card has it
  for i, k in ipairs(SIZE_ORDER) do
    if k == g.size and SIZE_ORDER[i + 1] then pop.size = SIZE_ORDER[i + 1] end
  end
  pop.right = pop.x + pw - 24
  -- units in their own column, so the numbers line up on their right edge
  local uw = 0
  for _, w in pairs(G[pop.size].unitW) do uw = math.max(uw, w) end
  pop.unitX = pop.right - uw
  pop.valueW = math.floor(pw * 0.45)
  local top, bottom = tall and 62 or 44, tall and 48 or 32   -- title above the rows, "tap to close" below
  pop.titleY, pop.footY = pop.y + (tall and 18 or 10), pop.y + ph - (tall and 36 or 24)
  pop.rowH = math.floor((ph - top - bottom) / REC_ROWS)
  pop.rowY = {}
  for i = 1, REC_ROWS do pop.rowY[i] = pop.y + top + (i - 1) * pop.rowH end
  g.pop = pop
  return g
end

local function qrChildren(wgt, size)
  local st = wgt.st
  local target = L.target(st)
  if target == nil then
    local kids, g, mid = {}, wgt.geo, math.floor(size / 2)
    -- on one line if it fits the box, else on two (480 x 272): an image past
    -- the box's edge gives it a scrollbar
    if g.orb and textRun(g.txt, "w", "NO POSITION", 0, 0, "l").w > size - 8 then
      local dy = math.floor(G.X[g.txt].h / 2) + 2
      staticText(wgt, kids, "NO", C_DIM, { x = 0, w = size, align = "c", mid = mid - dy })
      staticText(wgt, kids, "POSITION", C_DIM, { x = 0, w = size, align = "c", mid = mid + dy })
    else
      staticText(wgt, kids, "NO POSITION", C_DIM, { x = 0, y = mid - 10, w = size, align = "c", mid = mid })
    end
    return kids
  end
  return { { type = "qrcode", x = 8, y = 8, w = size - 16, data = L.mapsUrl(target.lat, target.lon),
             color = BLACK, bgColor = WHITE } }
end

local function rebuildQr(wgt)
  wgt.qrPos = L.target(wgt.st)
  wgt.qrBuilt = now()
  if wgt.ui and wgt.ui.qrBox then
    lvgl.clear(wgt.ui.qrBox)
    lvgl.build(wgt.ui.qrBox, qrChildren(wgt, wgt.qrSize))
  end
end

local function pinNow(wgt)
  if L.setPin(wgt.st) then
    playTone(1800, 120, 0, PLAY_NOW)
    rebuildQr(wgt)
  end
end

local function clearPinAsk(wgt)
  if wgt.st.pin == nil then return end
  lvgl.confirm({
    title = "Unlock position",
    message = "Unlock the position? The QR code follows the drone's last known position again.",
    confirm = function()
      L.clearPin(wgt.st)
      playTone(700, 120, 0, PLAY_NOW)
      rebuildQr(wgt)
    end,
  })
end

local NO_ROW = { name = "", unitW = 1 }   -- a records row before the window first opens

-- Buttons are drawn like the cards: the card colour, a thin outline in the
-- accent at 35 %, and the accent tint while a finger is on it. EdgeTX's own
-- Lua buttons always get the radio theme's 2 px border and, on the selected
-- one, a focus outline, which no Lua property removes (etx_btn_style, 2.12.6).
-- So a button here is shapes plus an entry in wgt.keys, and refresh() works
-- out which one a touch is on (onTouch). A tap counts when the finger lifts,
-- however long it was down.
local C_KEY = C_CARD or C_POPUP

local function addKey(wgt, name, o)
  local k = { name = name, x = o.x, y = o.y, w = o.w, h = o.h, press = o.press, active = o.active,
              visible = o.visible }
  wgt.keys[#wgt.keys + 1] = k
  return k
end

-- the button's shapes; k (its key) makes it light up while held
local function keyShape(wgt, ui, o, k, name)
  local P = wgt.pal
  ui[#ui + 1] = { type = "rectangle", name = name, x = o.x, y = o.y, w = o.w, h = o.h, filled = true,
    rounded = o.round or 8, color = k and function() return wgt.held == k and P.btn or C_KEY end or C_KEY }
  ui[#ui + 1] = { type = "rectangle", x = o.x, y = o.y, w = o.w, h = o.h, thickness = 1,
    rounded = o.round or 8, color = P.line }
end

-- a button with its label in Orbitron (or EdgeTX's font where a package has
-- no text pictures); named by its label for the tests and lvgl.build's refs
local function textButton(wgt, ui, o, label)
  local name = o.name or label
  local k = wgt.full and addKey(wgt, name, o) or nil
  keyShape(wgt, ui, o, k, name)
  local at = { x = o.x, y = o.y, w = o.w, align = "c", mid = o.y + o.h // 2 }
  if not wgt.geo.orb then
    ui[#ui + 1] = { type = "label", x = o.x, y = o.y + (o.h - 24) // 2, w = o.w, align = CENTER, color = C_TEXT,
      text = o.text or label }
  elseif o.text then   -- a changing label
    at.get, at.col = o.text, C_TEXT
    textLine(wgt, ui, at)
  else
    staticText(wgt, ui, label, C_TEXT, at)
  end
  if o.active then   -- greyed while it can't be used (images can't be tinted)
    ui[#ui + 1] = { type = "rectangle", x = o.x, y = o.y, w = o.w, h = o.h, filled = true, rounded = 8,
      color = C_KEY, opacity = 160, visible = function() return not o.active() end }
  end
end

-- A touch: which button it is on, the topmost shown one. Touches come from
-- a clear box over the whole screen (touchLayer): EdgeTX gives a touch's x
-- and y from the object that was pressed (lua_widget.cpp, 2.12.6), so with
-- that box on top they are screen positions.
local function keyAt(wgt, x, y)
  local keys = wgt.keys
  for i = #keys, 1, -1 do
    local k = keys[i]
    if x >= k.x and x < k.x + k.w and y >= k.y and y < k.y + k.h and (k.visible == nil or k.visible()) then
      return k
    end
  end
end

local function onTouch(wgt, event, ts)
  if event == EVT_TOUCH_FIRST then
    local k = ts and keyAt(wgt, ts.x, ts.y)
    wgt.held = k and (k.active == nil or k.active()) and k or nil
  elseif event == EVT_TOUCH_SLIDE then   -- slid off the button: no tap
    if wgt.held and ts and keyAt(wgt, ts.x, ts.y) ~= wgt.held then wgt.held = nil end
  elseif event == EVT_TOUCH_BREAK then
    local k = wgt.held
    wgt.held = nil
    if k then k.press() end
  end
end

local function touchLayer(wgt)
  wgt.touchReady = true
  return { type = "box", name = "touch", x = 0, y = 0, w = wgt.geo.W, h = wgt.geo.H, children = {} }
end

-- records window over everything, built once with the full-screen view and
-- shown or hidden. (Rebuilding the screen to open and close it left the 2.12.6
-- simulator running the wrong button's tap: BACK opened the records.) While
-- it is open, a tap anywhere closes it: its keys are over all the others.
local function recordsBox(wgt, ui)
  local g, v, W, H = wgt.geo, wgt.view, wgt.geo.W, wgt.geo.H
  local C_LABEL = wgt.pal.label
  local pop = g.pop
  local ps = G[pop.size]
  local function close() wgt.recordsOpen = false end
  local kids = {}
  -- a backdrop over the whole screen: the window is all there is to see, and
  -- a tap outside it closes it too instead of reaching LOCK POS or BACK
  kids[#kids + 1] = { type = "rectangle", name = "backdrop", x = 0, y = 0, w = W, h = H, filled = true,
    color = C_BG }
  kids[#kids + 1] = { type = "rectangle", name = "popup", x = pop.x, y = pop.y, w = pop.w, h = pop.h,
    filled = true, rounded = 10, color = C_POPUP }
  local shown = function() return wgt.recordsOpen == true end
  addKey(wgt, "backdrop", { x = 0, y = 0, w = W, h = H, press = close, visible = shown })
  addKey(wgt, "popup", { x = pop.x, y = pop.y, w = pop.w, h = pop.h, press = close, visible = shown })
  local title = { x = pop.x + 24, y = pop.titleY, w = pop.w - 48, mid = pop.titleY + 13 }
  if g.orb then
    -- "RECORDS", then THIS FLIGHT or LAST FLIGHT shown by the title
    -- (logic.lua's records()): plain images, switched by a visible function
    staticText(wgt, kids, "RECORDS", C_LABEL, title)
    local sx = title.x + textRun(g.txt, "w", "RECORDS  ", 0, 0, "l").w
    for _, which in ipairs({ "THIS FLIGHT", "LAST FLIGHT" }) do
      local whole = "RECORDS  " .. which
      staticText(wgt, kids, which, C_LABEL, { x = sx, mid = title.mid,
        visible = function() return v.recTitle == whole end })
    end
  else
    textLine(wgt, kids, { x = title.x, y = title.y, w = title.w, col = C_LABEL,
      get = function() return v.recTitle or "" end })
  end
  ui[#ui + 1] = { type = "box", name = "records", x = 0, y = 0, w = W, h = H,
    visible = function() return wgt.recordsOpen == true end, children = kids }
  -- The rows are built into a layer of their own over the window when it
  -- opens, in a frame of their own, and cleared when it closes (see refresh):
  -- built with the window in one frame, they went over the CPU budget in the
  -- tests, and while it is closed they cost nothing. An image layer takes no
  -- touches, so taps reach the window.
  ui[#ui + 1] = { type = "image", name = "recRows", x = 0, y = 0, w = W, h = H, children = {} }
  wgt.recRowsFn = function()
    local rows = {}
    -- the row names don't change while the screen stands (a new speed type rebuilds it)
    local _, names = L.records(wgt.st, now(), wgt.cfg)
    for i = 1, REC_ROWS do
      local function rr() return (v.recRows and v.recRows[i]) or NO_ROW end
      staticText(wgt, rows, names[i][1], C_TEXT, { x = pop.x + 24, y = pop.rowY[i] + ps.h - 22,
        w = math.floor(pop.w * 0.45), base = pop.rowY[i] + ps.h })
      glyphSlots(rows, function() return rr().run end, 5, S_VALUES)
      local unitY = pop.rowY[i] + ps.h - ps.unitH + 4
      picSlot(rows, S_VALUES, function()
        local r = rr()
        return r.unitPk, r.unitX or pop.unitX, unitY, r.unitW, ps.unitH
      end)
    end
    staticText(wgt, rows, "tap to close", C_DIM, { x = pop.x + 24, y = pop.footY, w = pop.w - 48, align = "c",
      sz = wgt.geo.small, mid = pop.footY + 8, font = SMLSIZE })
    return rows
  end
end

-- the top bar: coordinates (outside interactive mode, where they are a
-- button), satellites and status
local function topTexts(wgt, ui, full)
  local g, v = wgt.geo, wgt.view
  local W, pad, mid = g.W, g.pad, g.topH // 2
  if g.narrow and g.orb then
    -- row 1: coordinates (a button in interactive mode) and satellites;
    -- row 2: the status, under the coordinates, or right of the button
    local r1, r2, satW = math.floor(g.topH * 0.3), math.floor(g.topH * 0.74), 64
    if not full then
      textLine(wgt, ui, { x = g.logo + 4, y = g.textY, w = W - g.logo - 4 - satW - 2 * pad, mid = r1, n = 26,
        get = function() return v.coords end, col = function() return v.coordsColour end })
    end
    textLine(wgt, ui, { x = W - pad - satW, y = g.textY, w = satW, mid = r1, n = 7, align = "r",
      get = function() return v.sats end, col = function() return v.satsColour end })
    local left = full and (g.coordsBtnW + 2 * pad) or (g.logo + 4)   -- a gap after EdgeTX's logo
    if W - left - pad >= 120 then
      textLine(wgt, ui, { x = left, y = g.textY, w = W - left - pad, mid = r2, n = 26,
        align = full and "r" or "l", get = function() return v.status end, col = function() return v.statusColour end })
    end
    return
  end
  if not full then
    -- room for "-43.53283, -16.47030  LOCKED" (345 px at 800)
    textLine(wgt, ui, { x = g.logo, y = g.textY, w = math.floor(W * 0.53) - g.logo, mid = mid, n = 26,
      get = function() return v.coords end, col = function() return v.coordsColour end })
  end
  textLine(wgt, ui, { x = math.floor(W * 0.53), y = g.textY, w = math.floor(W * 0.10), mid = mid, n = 7,
    get = function() return v.sats end, col = function() return v.satsColour end })
  textLine(wgt, ui, { x = math.floor(W * 0.63), y = g.textY, w = math.floor(W * 0.37) - pad, mid = mid, n = 26,
    align = "r", get = function() return v.status end, col = function() return v.statusColour end })
end


local function mainScreen(wgt, full)
  local g, v, P = wgt.geo, wgt.view, wgt.pal
  local C_LINE, C_LABEL = P.line, P.label
  local W, H, pad = g.W, g.H, g.pad
  local ui = {
    { type = "rectangle", x = 0, y = 0, w = W, h = H, filled = true, color = C_BG },
  }
  topTexts(wgt, ui, full)
  if C_CARD then
    -- cards: the map column and the two bars sit on cards like the tiles
    ui[#ui + 1] = { type = "rectangle", x = g.gridW + 4, y = g.topH + 4, w = g.rightW - 8, h = g.gridH - 8,
      filled = true, rounded = 8, color = C_CARD }
    if not full then
      local half = math.floor(W / 2)
      for k = 0, 1 do
        ui[#ui + 1] = { type = "rectangle", x = k * half + 4, y = H - g.botH + 4, w = half - 8, h = g.botH - 8,
          filled = true, rounded = 8, color = C_CARD }
      end
    end
  else
    ui[#ui + 1] = { type = "hline", x = 0, y = g.topH - 1, w = W, h = 1, color = C_LINE }
    ui[#ui + 1] = { type = "hline", x = 0, y = H - g.botH, w = W, h = 1, color = C_LINE }
    ui[#ui + 1] = { type = "vline", x = g.gridW, y = g.topH, h = g.gridH, w = 1, color = C_LINE }
  end
  -- coordinates: plain text, or a button that opens the big QR in interactive mode
  if full then
    -- full screen has no App-mode logo, so the button starts at the edge
    textButton(wgt, ui, { name = "coordsBtn", x = pad, y = 4, w = g.coordsBtnW, h = g.topH - 8,
      text = function() return v.coords end,
      press = function() wgt.bigQr = true; wgt.needBuild = true end })
  end
  -- tiles: label, then the value in Orbitron glyphs with its unit under it
  local gs = G[g.size]
  for i = 1, 6 do
    local col, row = (i - 1) % 3, (i - 1) // 3
    local x, y = col * g.tileW, g.topH + row * g.tileH
    local tv = v.tiles[i]
    if C_CARD then
      ui[#ui + 1] = { type = "rectangle", x = x + 4, y = y + 4, w = g.tileW - 8, h = g.tileH - 8,
        filled = true, rounded = 8, color = C_CARD }
    end
    ui[#ui + 1] = { type = "rectangle", x = x + 4, y = y + 4, w = g.tileW - 8, h = g.tileH - 8,
      filled = true, rounded = 8,
      color = function() return tv.box or C_BG end, visible = function() return tv.box ~= nil end }
    picArea(wgt, ui, x + g.inset, y + pad + 6, g.tileW - 2 * g.inset, G.T[g.size].h,
      function() return tv.titlePk, tv.titleW, tv.titleH end)
    ui[#ui + 1] = { type = "label", x = x + g.inset, y = y + pad + 4, w = g.tileW - 2 * g.inset,
      text = function() return tv.label end, color = function() return tv.labelColour or C_LABEL end,
      visible = function() return tv.titlePk == nil end }
    glyphSlots(ui, function() return tv.run end, 5, S_VALUES)
    local ux, uy = x + g.inset, y + g.unitY
    picSlot(ui, S_VALUES, function() return tv.unitPk, ux, uy, tv.unitW, gs.unitH end)
    -- no telemetry, or lost: a see-through panel greys the value and unit
    -- (EdgeTX images can't be tinted)
    ui[#ui + 1] = { type = "rectangle", x = x + pad, y = y + g.valueBottom - gs.h - 8,
      w = g.tileW - 2 * pad, h = g.unitY - g.valueBottom + gs.h + gs.unitH + 12, filled = true,
      color = C_CARD or C_BG, opacity = 150, visible = function() return v.dim end }
    if col > 0 and not C_CARD then
      ui[#ui + 1] = { type = "vline", x = x, y = g.topH + pad, h = g.gridH - 2 * pad, w = 1, color = C_LINE }
    end
  end
  if not C_CARD then
    ui[#ui + 1] = { type = "hline", x = pad, y = g.topH + g.tileH, w = g.gridW - 2 * pad, h = 1, color = C_LINE }
  end
  -- QR with a white quiet zone, rebuilt when the target moves
  ui[#ui + 1] = { type = "rectangle", x = g.qrX, y = g.qrY, w = g.qrOuter, h = g.qrOuter,
    filled = true, color = WHITE, visible = function() return L.target(wgt.st) ~= nil end }
  ui[#ui + 1] = { type = "box", name = "qrBox", x = g.qrX, y = g.qrY, w = g.qrOuter, h = g.qrOuter,
    children = {} }
  -- home arrow, north up
  ui[#ui + 1] = { type = "circle", x = g.acx, y = g.acy, radius = g.ar, thickness = 2, color = C_LINE }
  staticText(wgt, ui, "N", C_LABEL, { x = g.nX, y = g.nY, w = 12, align = "c", sz = wgt.geo.small, mid = g.nY + 8,
    font = SMLSIZE })
  ui[#ui + 1] = { type = "triangle", pts = function() return arrowPoints(wgt) end,
    color = function() return v.arrowColour end,
    -- EdgeTX 2.12.6 deletes and recreates a triangle whenever its points
    -- change, which puts it on top of everything, the records window too
    visible = function() return v.bearing ~= nil and not wgt.recordsOpen end }
  textLine(wgt, ui, { x = g.gridW + pad, y = g.atY, w = g.rightW - 2 * pad, align = "c", mid = g.atY + 11, n = 20,
    get = function() return v.arrowText end, col = function() return v.arrowColour end })
  -- MAX: in interactive mode a tap opens the records window. In App mode it
  -- is drawn the same but can't be tapped (EdgeTX gives widgets touch only
  -- full screen). The Orbitron word sits on top.
  local mw, mh = math.min(g.maxW, 120), math.max(g.compact and 2 * g.ar or 44, 2 * g.ar - 8)
  local mx, my = g.maxX + math.floor((g.maxW - mw) / 2), g.acy - math.floor(mh / 2)
  local mo = { x = mx, y = my, w = mw, h = mh, press = function() wgt.recordsOpen, wgt.recAt = true, nil end }
  keyShape(wgt, ui, mo, full and addKey(wgt, "maxBtn", mo) or nil, "maxBtn")
  local ww = gs.wordW["MAX"]
  ui[#ui + 1] = pic(AT["u" .. g.size].max, mx + math.floor((mw - ww) / 2), my + math.floor((mh - gs.unitH) / 2),
    ww, gs.unitH)
  -- bottom: bars, or the controls in interactive mode
  local by = H - g.botH
  if full then
    local bw = math.floor((W - 4 * pad) / 3)
    local bh = g.botH - 2 * pad
    textButton(wgt, ui, { x = pad, y = by + pad, w = bw, h = bh,
      active = function() return wgt.st.lastPos ~= nil end, press = function() pinNow(wgt) end }, "LOCK POS")
    textButton(wgt, ui, { x = 2 * pad + bw, y = by + pad, w = bw, h = bh,
      active = function() return wgt.st.pin ~= nil end, press = function() clearPinAsk(wgt) end }, "UNLOCK")
    textButton(wgt, ui, { x = 3 * pad + 2 * bw, y = by + pad, w = bw, h = bh,
      press = function() lvgl.exitFullScreen() end }, "BACK")
  else
    local half = math.floor(W / 2)
    local textW = math.floor(W * 0.24)
    local barW = half - 2 * pad - textW
    local textY = by + math.floor((g.botH - 26) / 2)
    local stacked = g.narrow and g.orb   -- the text above a thin bar
    for k = 0, 1 do
      local x0 = k * half + pad + (C_CARD and 8 or 0)
      local tx = (k == 0) and function() return v.linkText end or function() return v.batText end
      local fr = (k == 0) and function() return v.linkFrac end or function() return v.batFrac end
      local cl = (k == 0) and function() return v.linkColour end or function() return v.batColour end
      local bx = x0 + textW
      local bw = barW - (C_CARD and 12 or 0)
      if stacked then
        local fullW = half - 2 * pad - (C_CARD and 16 or 0)
        local bh = 6
        local barY = by + g.botH - bh - (C_CARD and 10 or 6)
        textLine(wgt, ui, { x = x0, y = textY, w = fullW, mid = by + math.floor(g.botH * 0.36), n = 20, get = tx, col = C_TEXT })
        ui[#ui + 1] = { type = "rectangle", x = x0, y = barY, w = fullW, h = bh, filled = true, rounded = 3, color = C_TRACK }
        ui[#ui + 1] = { type = "rectangle", x = x0, y = barY, h = bh, filled = true, rounded = 3, color = cl,
          w = bh, size = function() return math.max(bh, math.floor(fullW * fr())), bh end }
      else
      textLine(wgt, ui, { x = x0, y = textY, w = textW, mid = by + g.botH // 2, n = 20, get = tx, col = C_TEXT })
      if SLIM_BARS then
        local bh = 12
        local barY = by + math.floor((g.botH - bh) / 2)
        ui[#ui + 1] = { type = "rectangle", x = bx, y = barY, w = bw, h = bh, filled = true, rounded = 6, color = C_TRACK }
        ui[#ui + 1] = { type = "rectangle", x = bx, y = barY, h = bh, filled = true, rounded = 6, color = cl,
          w = bh, size = function() return math.max(bh, math.floor(bw * fr())), bh end }   -- a dot stays visible at 0
      else
        local barY, barH = by + math.floor(g.botH * 0.3), math.floor(g.botH * 0.4)
        ui[#ui + 1] = { type = "rectangle", x = bx, y = barY, w = bw, h = barH, thickness = 1, color = C_LINE }
        ui[#ui + 1] = { type = "rectangle", x = bx + 2, y = barY + 2, h = barH - 4, filled = true, color = cl,
          w = 2, size = function() return math.max(6, math.floor((bw - 4) * fr())), barH - 4 end }
      end
      end
    end
  end
  -- the records window is put together and built in the next frame (see buildUi)
  local function rec()
    local list = {}
    recordsBox(wgt, list)
    return list
  end
  return ui, full and { rec } or nil
end


-- ------------------------------------------------------------------ dashboard front
-- The Footage Analyzer's telemetry overlay (its dashboard box) on the radio, in
-- its own unit u: 16 px fills an 800x480 App-mode screen, 14 px a zone with
-- EdgeTX's top bar. Smaller zones keep the Cards front.
local DASH_U = { 16, 14 }

local function dashScale(W, H)
  local topH = math.max(math.floor(H * 0.09), math.floor(math.min(W, H) * 0.145))
  for _, u in ipairs(DASH_U) do
    if DASH_ON_CARD[u] and 48.2 * u <= W - 8 and 25.4 * u <= H - topH - 1 then return u, topH end
  end
end

local function dashGeometry(W, H, u, topH)
  local function U(x) return math.floor(x * u + 0.5) end
  local d = { u = u, at = AT["d" .. u], s = sheetOf("d" .. u), topH = topH, wpk = {} }
  d.w, d.h, d.cut = U(48.2), U(25.4), U(2.4)
  d.x0 = math.floor((W - d.w) / 2)
  d.y0 = topH + math.floor((H - topH - d.h) / 2)
  -- the speed gauge: 30 LED segments from 142 deg round 256 deg (0 = east, clockwise)
  d.cx, d.cy = d.x0 + U(8.2), d.y0 + U(9.6)
  d.segs, d.a0, d.sweep = 30, 142.2, 255.6
  d.rOut, d.th = U(6.4 + 0.65), U(1.3)
  d.tickOut, d.tickTh = U(6.4 + 1.8), U(0.9)
  d.speedBase, d.kmhBase, d.secondBase = d.cy + U(1.6), d.cy + U(3.3), d.cy + U(5)
  d.space = U(0.4)
  -- under it: the flight time, then 8 cell blocks and the cell voltage
  d.timeBase = d.y0 + d.h - U(5.6)
  d.blockY, d.blockW, d.blockStep, d.blockH = d.y0 + d.h - U(3.1), U(0.7), U(0.92), U(1.1)
  d.bx = d.cx - U(6.6)
  d.cellX, d.cellBase = d.bx + 8 * d.blockStep + U(0.4), d.blockY + d.blockH
  -- three groups of four: a heading, then each label small above its value
  d.gx = {}
  for i = 1, 3 do d.gx[i] = d.x0 + U(18) + (i - 1) * U(10.2) end
  d.gy = d.y0 + U(2.2)
  d.headBase, d.ruleY, d.ruleW, d.ruleH = d.gy + U(1.1), d.gy + U(1.7), U(10.2 - 1.6), math.max(2, U(0.12))
  d.labelBase, d.valueBase = {}, {}
  for k = 1, 4 do
    d.labelBase[k] = d.gy + U(2.4) + U(0.9) + (k - 1) * U(4.6)
    d.valueBase[k] = d.labelBase[k] + U(2.2)
  end
  d.unitGap = U(0.4)
  -- link lost: the groups give way to the QR code and the way home
  d.lx, d.ly = d.x0 + U(17.2), d.y0 + d.cut
  d.lw, d.lh = d.x0 + d.w - d.lx, d.h - d.cut
  d.q = math.min(300, d.lh - 2 * U(1.2))
  d.qx, d.qy = U(0.8), math.floor((d.lh - d.q) / 2)
  local colX = d.qx + d.q + U(1.2)
  local colW = d.lw - colX - U(0.8)
  d.col = { x = colX, w = colW }
  d.arrow = { ar = math.min(44, math.floor(colW / 2) - 8) }
  d.arrow.acx, d.arrow.acy = colX + math.floor(colW / 2), math.floor(d.lh * 0.45)
  return d
end

local function wordImage(ui, dg, word, x, base)
  local wd = G.D[dg.u].words[word]
  ui[#ui + 1] = pic(wordAt(dg, wd), x, base - wd.asc, wd.w, wd.h)
end

local function dashTopBar(wgt, ui, full)
  local g, v, P = wgt.geo, wgt.view, wgt.pal
  local W, pad, h = g.W, g.pad, wgt.dg.topH
  if not full then
    topTexts(wgt, ui, false)
    return
  end
  -- interactive mode: the coordinates open the big QR; LOCK POS, UNLOCK, MAX, BACK beside them
  -- the buttons as wide as their words, the coordinates get the rest
  -- ("-43.53283, -16.47030  LOCKED" is 345 px)
  local labels, bws, sum = { "LOCK POS", "UNLOCK", "MAX", "BACK" }, {}, 0
  for i, l in ipairs(labels) do
    bws[i] = g.orb and math.max(72, textRun(g.txt, "w", l, 0, 0, "l").w + 24) or math.floor(W * 0.165)
    sum = sum + bws[i]
  end
  local cw = W - sum - 6 * pad
  local bh = h - 2 * pad
  textButton(wgt, ui, { name = "coordsBtn", x = pad, y = pad, w = cw, h = bh,
    text = function() return v.coords end, press = function() wgt.bigQr = true; wgt.needBuild = true end })
  local x = 2 * pad + cw
  local k = 0
  local function btn(text, name, press, active)
    k = k + 1
    textButton(wgt, ui, { name = name, x = x, y = pad, w = bws[k], h = bh, press = press,
      active = active }, text)
    x = x + bws[k] + pad
  end
  btn("LOCK POS", nil, function() pinNow(wgt) end, function() return wgt.st.lastPos ~= nil end)
  btn("UNLOCK", nil, function() clearPinAsk(wgt) end, function() return wgt.st.pin ~= nil end)
  btn("MAX", "maxBtn", function() wgt.recordsOpen, wgt.recAt = true, nil end)
  btn("BACK", nil, function() lvgl.exitFullScreen() end)
end

local function dashScreen(wgt, full)
  local g, dg, v = wgt.geo, wgt.dg, wgt.view
  local W, H = g.W, g.H
  local dv = v.dash
  local ui = { { type = "rectangle", x = 0, y = 0, w = W, h = H, filled = true, color = C_BG } }
  dashTopBar(wgt, ui, full)
  -- the panel, its top right corner cut off like the overlay's
  local x0, y0 = dg.x0, dg.y0
  ui[#ui + 1] = { type = "rectangle", x = x0, y = y0, w = dg.w, h = dg.h, filled = true, color = C_PANEL }
  ui[#ui + 1] = { type = "triangle", color = C_BG,
    pts = { { x0 + dg.w - dg.cut, y0 }, { x0 + dg.w, y0 }, { x0 + dg.w, y0 + dg.cut } } }
  -- speed gauge: segment k lights from the second colour to the accent
  -- (House: teal to orange) as the speed passes it
  for k = 0, dg.segs - 1 do
    local lit = wgt.pal.gauge(k / (dg.segs - 1))
    local a = math.floor(dg.a0 + dg.sweep * (k + 0.14) / dg.segs + 0.5) % 360
    local b = math.floor(dg.a0 + dg.sweep * (k + 0.86) / dg.segs + 0.5) % 360
    ui[#ui + 1] = { type = "arc", x = dg.cx, y = dg.cy, radius = dg.rOut, thickness = dg.th,
      startAngle = a, endAngle = b, color = function() return (k < (dv.lit or 0)) and lit or C_UNLIT end }
  end
  -- this flight's top speed: a white tick outside the ring (no number; that's in MAX)
  ui[#ui + 1] = { type = "arc", x = dg.cx, y = dg.cy, radius = dg.tickOut, thickness = dg.tickTh, color = C_TEXT,
    startAngle = function() return dv.tickA or 0 end, endAngle = function() return dv.tickB or 1 end,
    visible = function() return dv.tickA ~= nil end }
  local DS = G.D[dg.u]
  glyphSlots(ui, function() return dv.speed end, 3, dg.s, frameW(DS.s), DS.s.h)
  local function word(get, base, x)
    picSlot(ui, dg.s, function()
      local wd = get()
      return wordAt(dg, wd), x(wd), base - wd.asc, wd.w, wd.h
    end)
  end
  word(function() return dv.kmh end, dg.kmhBase, function(wd) return dg.cx - math.floor(wd.w / 2) end)
  word(function() return dv.secondWord end, dg.secondBase, function() return dv.secondX end)
  glyphSlots(ui, function() return dv.second end, 3, dg.s, frameW(DS.g), DS.g.h)
  glyphSlots(ui, function() return dv.time end, 5, dg.s, frameW(DS.v), DS.v.h)
  for k = 1, 8 do
    ui[#ui + 1] = { type = "rectangle", x = dg.bx + (k - 1) * dg.blockStep, y = dg.blockY, w = dg.blockW,
      h = dg.blockH, filled = true,
      color = function() return (k <= (dv.blocks or 0)) and dv.blockColour or C_UNLIT end }
  end
  glyphSlots(ui, function() return dv.cell end, 5, dg.s, frameW(DS.c), DS.c.h)
  -- the rest is put together and built in later frames (see buildUi): the
  -- groups, the dim overlays and the link-lost box, then the records window
  local first = ui
  local function part2()
    local ui = {}
    -- the groups
    for gi, title in ipairs({ "FLIGHT", "POWER", "RADIO" }) do
      local gx = dg.gx[gi]
      wordImage(ui, dg, title, gx, dg.headBase)
      ui[#ui + 1] = { type = "rectangle", x = gx, y = dg.ruleY, w = dg.ruleW, h = dg.ruleH, filled = true, color = wgt.pal.rule }
      for k = 1, 4 do
        local rv = dv.rows[(gi - 1) * 4 + k]
        wordImage(ui, dg, DASH_LABELS[gi][k], gx, dg.labelBase[k])
        glyphSlots(ui, function() return rv.run end, 6, dg.s, frameW(DS.v), DS.v.h)
        picSlot(ui, dg.s, function() return rv.unitPk, rv.unitX, rv.unitY, rv.unitW, rv.unitH end)
      end
    end
    staticText(wgt, ui, wgt.modelName or "", C_NAME, { x = x0 + dg.w - 260, y = y0 + dg.h - 26,
      w = 260 - math.floor(dg.u * 1.2), align = "r", sz = wgt.geo.small, mid = y0 + dg.h - 18, font = SMLSIZE })
    -- no telemetry yet, or lost: the panel's values greyed (images can't be tinted)
    local function dim() return v.dim end
    ui[#ui + 1] = { type = "rectangle", x = x0, y = y0, w = dg.w - dg.cut, h = dg.cut, filled = true,
      color = C_PANEL, opacity = 150, visible = dim }
    ui[#ui + 1] = { type = "rectangle", x = x0, y = y0 + dg.cut, w = dg.w, h = dg.h - dg.cut, filled = true,
      color = C_PANEL, opacity = 150, visible = dim }
    -- link lost: over the groups, the QR code of the last position and the way home
    local col, a = dg.col, dg.arrow
    wgt.arrowGeo = a
    local kids = {
      { type = "rectangle", x = 0, y = 0, w = dg.lw, h = dg.lh, filled = true, color = C_PANEL },
      { type = "rectangle", x = dg.qx, y = dg.qy, w = dg.q, h = dg.q, filled = true, color = WHITE,
        visible = function() return L.target(wgt.st) ~= nil end },
      { type = "box", name = "qrBox", x = dg.qx, y = dg.qy, w = dg.q, h = dg.q, children = {} },
    }
    staticText(wgt, kids, "LINK LOST", C_CRIT, { x = col.x, y = dg.qy, w = col.w, align = "c", mid = dg.qy + 12 })
    kids[#kids + 1] = { type = "circle", x = a.acx, y = a.acy, radius = a.ar, thickness = 2, color = wgt.pal.rule }
    staticText(wgt, kids, "N", wgt.pal.label, { x = a.acx - 6, y = a.acy - a.ar - 20, w = 12, align = "c", sz = wgt.geo.small,
      mid = a.acy - a.ar - 12, font = SMLSIZE })
    kids[#kids + 1] = { type = "triangle", pts = function() return arrowPoints(wgt) end,
      color = function() return v.arrowColour end,
      visible = function() return v.bearing ~= nil and not wgt.recordsOpen end }
    textLine(wgt, kids, { x = col.x, y = a.acy + a.ar + 8, w = col.w, font = SMLSIZE, align = "c", sz = wgt.geo.small,
      mid = a.acy + a.ar + 16, n = 20, get = function() return v.arrowText end, col = function() return v.arrowColour end })
    ui[#ui + 1] = { type = "box", x = dg.lx, y = dg.ly, w = dg.lw, h = dg.lh,
      visible = function() return v.lost == true end, children = kids }
    return ui
  end
  local function part3()
    local rec = {}
    recordsBox(wgt, rec)
    return rec
  end
  local later = { part2 }
  if full then later[2] = part3 end
  return first, later
end

local function bigQrScreen(wgt)
  local g, v = wgt.geo, wgt.view
  local W, H = g.W, g.H
  local size = math.min(W, H) - 70
  wgt.qrSize = size
  local ui = {
    { type = "rectangle", x = 0, y = 0, w = W, h = H, filled = true, color = C_BG },
    { type = "rectangle", x = math.floor((W - size) / 2), y = 8, w = size, h = size, filled = true,
      color = WHITE, visible = function() return L.target(wgt.st) ~= nil end },
    { type = "box", name = "qrBox", x = math.floor((W - size) / 2), y = 8, w = size, h = size, children = {} },
  }
  textLine(wgt, ui, { x = 10, y = size + 22, w = math.floor(W * 0.6), mid = size + 35, n = 26,
    get = function() return v.coords end, col = function() return v.coordsColour end })
  textButton(wgt, ui, { x = W - 170, y = H - 58, w = 160, h = 50,
    press = function() wgt.bigQr = false; wgt.needBuild = true end }, "CLOSE")
  return ui
end

buildUi = function(wgt)
  wgt.full = lvgl.isFullScreen()
  wgt.texts, wgt.pics, wgt.recBuilt = {}, {}, false
  wgt.keys, wgt.held, wgt.touchReady = {}, nil, false
  if not wgt.full then wgt.bigQr, wgt.recordsOpen = false, false end
  wgt.geo = geometry(wgt.zone.w, wgt.zone.h)
  local u, topH
  if wgt.cfg.layout == 2 then u, topH = dashScale(wgt.zone.w, wgt.zone.h) end
  wgt.dg = u and dashGeometry(wgt.zone.w, wgt.zone.h, u, topH) or nil
  if wgt.dg then wgt.dg.inkS, wgt.dg.inkA = wgt.pal.inkS, wgt.pal.inkA end
  wgt.arrowGeo = nil
  wgt.builtColours, wgt.builtLayout, wgt.builtSpeed = wgt.cfg.colours, wgt.cfg.layout, wgt.cfg.speed
  wgt.buildCount = (wgt.buildCount or 0) + 1
  -- lay the values out for this geometry, unless only interactive mode changed
  -- (same size and front): then the view from the last frame still fits
  local viewKey = wgt.zone.w .. "x" .. wgt.zone.h .. "/" .. tostring(u) .. "/" .. wgt.cfg.colours
  if viewKey ~= wgt.viewKey then
    computeView(wgt, now())
    wgt.viewKey = viewKey
  end
  lvgl.clear()
  -- EdgeTX older than 2.12.6 leaks memory on every redraw (logic.lua, MIN_FW):
  -- show one still note and never redraw, so the screen can't freeze.
  if not wgt.fwOk then
    wgt.qrSize, wgt.later = nil, nil
    wgt.ui = lvgl.build({
      { type = "rectangle", x = 0, y = 0, w = wgt.zone.w, h = wgt.zone.h, filled = true, color = C_BG },
      { type = "label", x = 6, y = 6, w = wgt.zone.w - 12, color = C_TEXT, font = SMLSIZE,
        text = "Miratz LR needs EdgeTX " .. L.MIN_FW .. " or newer. This radio runs " .. wgt.fwName
          .. ".\nOlder EdgeTX loses memory each time the numbers change, and the screen"
          .. " can freeze in flight.\nUpdate EdgeTX, and this screen will work." },
    })
    wgt.needBuild = false
    return
  end
  -- Smaller than the smallest layout (480 x 272 radios with the top bar on,
  -- 320 x 240 screens, a zone of a split screen): say how to make room
  -- instead of drawing an unreadable screen. Flights are still tracked.
  if wgt.zone.w < MIN_W or wgt.zone.h < MIN_H then
    wgt.qrSize, wgt.later = nil, nil
    wgt.ui = lvgl.build({
      { type = "rectangle", x = 0, y = 0, w = wgt.zone.w, h = wgt.zone.h, filled = true, color = C_BG },
      { type = "label", x = 6, y = 6, w = wgt.zone.w - 12, color = C_TEXT, font = SMLSIZE,
        text = "Miratz LR needs a screen of its own, at least " .. MIN_W .. " x " .. MIN_H
          .. ".\nUse a full screen layout with App mode on, or the top bar off." },
    })
    wgt.needBuild = false
    return
  end
  -- A screen is built over up to three frames: the first part now, the rest
  -- one list a frame (buildLater), each on top of the one before. In one frame
  -- the Dashboard went over the 20,000 instruction limit when interactive mode
  -- opened (2.12.6 simulator): lvgl.build runs each new object's functions,
  -- and the frame runs them all again after refresh().
  local ui, later
  if wgt.bigQr then
    ui = bigQrScreen(wgt)
  elseif wgt.dg then
    wgt.qrSize = wgt.dg.q
    ui, later = dashScreen(wgt, wgt.full)    -- then the groups and lost box, then the records
  else
    wgt.qrSize = wgt.geo.qrOuter
    ui, later = mainScreen(wgt, wgt.full)    -- then the records window, then its rows
  end
  -- interactive mode: the touch layer over everything, so with the last part
  if wgt.full then
    if later then
      local last = later[#later]
      later[#later] = function() local l = last(); l[#l + 1] = touchLayer(wgt); return l end
    else
      ui[#ui + 1] = touchLayer(wgt)
    end
  end
  wgt.later = later
  wgt.ui = lvgl.build(ui)
  wgt.needBuild = false
  if not wgt.later then rebuildQr(wgt) end
end

-- the next part of a screen, added on top of what is built
local function buildLater(wgt)
  local refs = lvgl.build(table.remove(wgt.later, 1)())
  for k, o in pairs(refs) do wgt.ui[k] = o end
  if #wgt.later == 0 then
    wgt.later = nil
    rebuildQr(wgt)
  end
end

-- ------------------------------------------------------------------ widget entry points

local function create(zone, opts)
  local wgt = { zone = zone, options = opts, cfg = readConfig(opts), view = { tiles = {} } }
  local ver, _, maj, minor, rev = getVersion()
  wgt.fwOk, wgt.fwName = L.firmwareOk(maj, minor, rev), tostring(ver)
  wgt.pal = palette(wgt.cfg.colours)
  for i = 1, 6 do wgt.view.tiles[i] = { label = "" } end
  wgt.view.dash = { rows = {} }
  for i = 1, 12 do wgt.view.dash.rows[i] = {} end
  wgt.modelName = model.getInfo().name
  wgt.geo = geometry(zone.w, zone.h)
  startModel(wgt, modelKey())
  tick(wgt, true)
  buildUi(wgt)
  return wgt
end

-- Settings changes need no rebuild, as the tiles read wgt.cfg every frame.
-- Only a new zone size or a new palette does. (Rebuilding here straight after create() left part
-- of the screen blank in the 2.12.6 simulator.)
local function update(wgt, opts)
  wgt.options, wgt.cfg = opts, readConfig(opts)
  wgt.pal = palette(wgt.cfg.colours)
  local resized = wgt.geo and (wgt.geo.W ~= wgt.zone.w or wgt.geo.H ~= wgt.zone.h)
  tick(wgt)
  if resized or wgt.cfg.colours ~= wgt.builtColours or wgt.cfg.layout ~= wgt.builtLayout
     or wgt.cfg.speed ~= wgt.builtSpeed then
    wgt.needBuild = true
  end
end

local function background(wgt)
  tick(wgt, not wgt.fwOk)
end

local function refresh(wgt, event, touchState)
  -- a touch counts only once the touch layer is on top (see touchLayer)
  if event and event ~= 0 and wgt.full and wgt.touchReady then onTouch(wgt, event, touchState) end
  -- a frame that builds the screen does nothing else: the telemetry is read
  -- again next frame (building the Dashboard in interactive mode plus a tick
  -- went over the CPU limit in the simulator)
  if wgt.needBuild or lvgl.isFullScreen() ~= wgt.full then
    buildUi(wgt)
    return
  end
  -- too old an EdgeTX: the note stands still; the flight and the saved
  -- position are still tracked, nothing is drawn
  if not wgt.fwOk then
    tick(wgt, true)
    return
  end
  if wgt.later then
    buildLater(wgt)
    return
  end
  -- The records rows: built when the window opens, cleared when it closes.
  -- Their values come first, in a frame of their own, then the rows: both in
  -- one frame went over the CPU budget in the tests.
  if wgt.ui.recRows and (wgt.recordsOpen == true) ~= wgt.recBuilt then
    if not wgt.recordsOpen then
      wgt.recBuilt = false
      lvgl.clear(wgt.ui.recRows)
    elseif wgt.recAt == nil then
      recordsView(wgt, now())
    else
      wgt.recBuilt = true
      lvgl.build(wgt.ui.recRows, wgt.recRowsFn())
    end
    return
  end
  tick(wgt)
  -- move the QR code when the target has moved 10 m, at most every 3 s
  local target = L.target(wgt.st)
  local moved
  if target == nil or wgt.qrPos == nil then
    moved = (target ~= nil) ~= (wgt.qrPos ~= nil)
  else
    moved = L.distance(target.lat, target.lon, wgt.qrPos.lat, wgt.qrPos.lon) >= 10
  end
  if moved and now() - (wgt.qrBuilt or 0) >= 3 then rebuildQr(wgt) end
end

return {
  name = "Miratz LR",
  options = options,
  translate = translate,
  create = create,
  update = update,
  refresh = refresh,
  background = background,
  useLvgl = true,
}
