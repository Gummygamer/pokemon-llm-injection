-- wtilemap_llm_calibrated.lua — Pokémon Blue (BizHawk + GBHawk)
-- Write into BG wTileMap (0xC3A0). Tune ROW1/ROW2/COL to place text inside the box.

memory.usememorydomain("System Bus")

local WTM  = 0xC3A0         -- wTileMap base
local HTXT = 0xFF8C         -- hTextID (textbox change detector)

-- === ADJUST THESE ===
local ROW1 = 10              -- first line row in wTileMap (0..31). You reported 8 works.
local ROW2 = 11              -- second line row (usually ROW1+1)
local COL  = 1              -- left column (0..31-16). Try 2 or 3 to clear the border.
local BURST_FRAMES = 6      -- small safety burst so we win any race with the engine

-- Gen I tiles: A..Z + space (safe). Add digits if you want.
local function enc16(s)
  s = (s or ""):upper():gsub("[^A-Z ]","")
  if #s > 16 then s = s:sub(1,16) end
  local out = {}
  for i=1,16 do
    local ch = s:sub(i,i); if ch=="" then ch=" " end
    out[i] = (ch==" ") and 0x7F or (0x80 + (string.byte(ch)-65))
  end
  return out
end

local function write16_at(row, col, text)
  local base = WTM + row*32 + col
  local b = enc16(text)
  for i=1,16 do memory.write_u8(base + (i-1), b[i]) end
end

-- (Optional) Groq fetch; keep <=16 chars
local function fetch_llm()
  local p = io.popen([[curl -sS --fail -X POST http://127.0.0.1:5057/gb_dialog \
    -H "Content-Type: application/json" \
    --data '{"prompt":"POKEMON BLUE MOM: <=32 CHARS, IN-UNIVERSE."}']], "r")
  local resp = p and p:read("*a") or ""; if p then p:close() end
  local t = resp:match('%"text%":%s*%"(.-)%"') or "HELLO TRAINER"
  t = t:upper():gsub("[^A-Z ]",""); if #t==0 then t="HELLO TRAINER" end
  if #t > 16 then t = t:sub(1,16) end
  return t
end

-- Run: one short write burst per new textbox
local last = memory.read_u8(HTXT) or 0
local burst = 0
local payload = "HELLO THERE MOM"   -- change or replace with fetch_llm() below

console.log(string.format("WTM injector at row %d/%d, col %d", ROW1, ROW2, COL))
while true do
  local cur = memory.read_u8(HTXT) or last
  if cur ~= last then
    payload = fetch_llm()         -- <- use this to enable Groq
    burst = BURST_FRAMES
    last = cur
  end
  if burst > 0 then
    write16_at(ROW1, COL, payload)
    -- write16_at(ROW2, COL, "")    -- <- enable for 2nd line (empty here)
    burst = burst - 1
  end
  emu.frameadvance()
end
