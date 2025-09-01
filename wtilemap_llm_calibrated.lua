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

-- ====== LLM FETCH & WRAPPING POLICY ======
local MAX_CHARS_PER_FETCH = 180  -- ~11 lines @ 16 chars; fewer API calls
local PROMPT = [[POKEMON BLUE NPC: WRITE AN IN-UNIVERSE REPLY.
SIMPLE WORDS. NO PUNCTUATION EXCEPT SPACES.
RETURN ABOUT ]]..tostring(MAX_CHARS_PER_FETCH)..[[ CHARACTERS TOTAL.]]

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

-- --- small helpers ---
local function trim_spaces(s)
  return (s:gsub("^%s+",""):gsub("%s+$",""))
end

-- escape for JSON and collapse whitespace
local function json_escape(s)
  -- collapse newlines/tabs to spaces, trim ends
  s = (s or ""):gsub("[%c]", " "):gsub("%s+", " ")
  -- escape backslashes and quotes
  s = s:gsub("\\", "\\\\"):gsub('"', '\\"')
  return s
end

-- word-wrap to 16 cols (greedy, space-aware)
local function wrap16(paragraph)
  local s = (paragraph or ""):upper():gsub("[^A-Z ]"," ")
  s = s:gsub("%s+"," ")        -- collapse spaces
  s = trim_spaces(s)
  if #s == 0 then return {"HELLO TRAINER"} end
  local lines = {}
  local i = 1
  while i <= #s do
    local take = math.min(16, #s - i + 1)
    local chunk = s:sub(i, i + take - 1)
    if #chunk == 16 and i + take <= #s and s:sub(i + take, i + take) ~= " " then
      -- try to break on last space inside the 16-char window
      local lastsp = chunk:match(".*() ")  -- position of last space
      if lastsp and lastsp >= 6 then
        chunk = chunk:sub(1, lastsp - 1)
        take  = lastsp
      end
    end
    lines[#lines+1] = chunk
    i = i + take
    -- skip any immediate spaces at the new start
    while i <= #s and s:sub(i,i) == " " do i = i + 1 end
  end
  return lines
end

-- Groq fetch; 
local function fetch_llm()
  local body = '{"prompt":"' .. json_escape(PROMPT) .. '"}'
  local cmd  = [[curl -sS -w ' HTTP_STATUS:%{http_code}' --fail -X POST http://127.0.0.1:5057/gb_dialog \
    -H 'Content-Type: application/json' \
    --data-binary ']] .. body .. [[']]
  local f = io.popen(cmd, "r"); if not f then return "HELLO TRAINER" end
  local resp = f:read("*a") or ""; f:close()

  -- peel off status for debugging
  local text, status = resp:match("^(.*) HTTP_STATUS:(%d+)$")
  status = tonumber(status or "0")
  if status ~= 200 then
    console.log(string.format("Groq call failed: HTTP %d", status))
    return "HELLO TRAINER"
  end

  local t = (text:match('%"text%":%s*%"(.-)%"') or "HELLO TRAINER")
  t = t:upper():gsub("[^A-Z ]"," "):gsub("%s+"," "):gsub("^%s+",""):gsub("%s+$","")
  if #t > MAX_CHARS_PER_FETCH then t = t:sub(1, MAX_CHARS_PER_FETCH) end
  if #t == 0 then t = "HELLO TRAINER" end
  return t
end

-- ====== line queue ======
local LINES = {}   -- queue of wrapped 16-char lines to display
local function ensure_lines(min_needed)
  if #LINES >= min_needed then return end
  -- fetch a new paragraph and append its wrapped lines
  local para = fetch_llm()
  local wrapped = wrap16(para)
  for _,ln in ipairs(wrapped) do table.insert(LINES, ln) end
end

local function pop_line()
  if #LINES == 0 then return "HELLO TRAINER" end
  local ln = table.remove(LINES, 1)
  return ln
end

-- Run: one short write burst per new textbox
local last_id = memory.read_u8(HTXT) or 0
local burst = 0

console.log(string.format("WTM injector at row %d/%d, col %d", ROW1, ROW2, COL))
while true do
  local cur = memory.read_u8(HTXT) or last_id
  if cur ~= last_id then
    -- need at least 1 line; if you want two lines per box, ask for 2
    ensure_lines(2)
    local l1 = pop_line()
    local l2 = pop_line()   -- comment this if you want only one line per box

    -- stash into locals captured by the burst
    _G.__WBUF_L1 = l1
    _G.__WBUF_L2 = l2

    burst = BURST_FRAMES
    last_id = cur
  end

  if burst > 0 then
    write16_at(ROW1, COL, _G.__WBUF_L1 or "")
    write16_at(ROW2, COL, _G.__WBUF_L2 or "")
    burst = burst - 1
  end

  -- optional prefetch while idle: keep the queue topped up
  if burst == 0 and #LINES < 4 then
    -- non-blocking-ish: you can comment this out if curl stutters on your box
    -- ensure_lines(8)
  end

  emu.frameadvance()
end