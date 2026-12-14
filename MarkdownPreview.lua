-- MarkdownPreview.lua - Far Manager 3 macro (LuaMacro).
-- https://github.com/PiotrPolewczak/far-markdown-preview - MIT license
--
-- Alt+F3 in the editor on a .md file (or on a .md file in a panel) opens
-- a rendered, read-only preview of the file:
--   * inline markup is interpreted: **strong**, *em*, `code`, ~~strike~~,
--     [links](url) lose their markers and are shown in color instead,
--   * paragraphs and list items are reflowed to the window width,
--     bullets become  •  ◦  ▪, task items  ☐ / ☑, quotes get a  ▌  bar,
--     horizontal rules become a line,
--   * GFM tables are drawn with box characters, columns aligned and cells
--     wrapped (then with a line between rows),
--   * headings lose their "#" marks: H1/H2 become colored bands, H3 yellow,
--     H4-6 white; fenced code blocks stay as they are, so FarColorer still
--     highlights code by language.
-- Not Ctrl+Shift+V: Windows Terminal takes that key for paste. On a .md
-- file in a panel Alt+F3 replaces the alternative viewer.
--
-- The preview is a temporary *.mdpv file (FarColorer type "mdpreview" from
-- mdpreview.hrc colors its block structure); the inline colors are added by
-- this macro (editor.AddColor) from a palette matching the FarColorer console
-- style (blue / black / white, see PALETTES). The file is deleted when its
-- editor closes.
--
-- Install: copy to %FARPROFILE%\Macros\scripts\ and restart Far
-- (or run "lm:load" in the command line).
--
-- Note: LuaFAR makes s:match() etc. UTF-8 aware; this file calls string.*
-- explicitly everywhere so the byte-level patterns behave the same inside
-- and outside Far (the renderer is tested outside Far).

local M = {}

local sfind, ssub, sgsub, smatch, srep, sbyte, sgmatch =
  string.find, string.sub, string.gsub, string.match, string.rep, string.byte, string.gmatch
local concat = table.concat

---------------------------------------------------------------- labels

-- Words the preview adds. The language follows Far's interface language
-- (Polish, Russian, else English); the MDPREVIEW_LANG environment
-- variable (en / pl / ru) overrides it.
local TEXT = {
  en = { image = "image", NOTE = "Note", TIP = "Tip", IMPORTANT = "Important",
         WARNING = "Warning", CAUTION = "Caution" },
  pl = { image = "obraz", NOTE = "Notatka", TIP = "Wskazówka", IMPORTANT = "Ważne",
         WARNING = "Ostrzeżenie", CAUTION = "Uwaga!" },
  ru = { image = "изображение", NOTE = "Примечание", TIP = "Совет", IMPORTANT = "Важно",
         WARNING = "Предупреждение", CAUTION = "Осторожно" },
}
local function pick_lang()
  local env = os.getenv("MDPREVIEW_LANG")
  if env and TEXT[string.lower(env)] then return string.lower(env) end
  if type(Far) == "table" and Far.Cfg_Get then
    local ok, v = pcall(Far.Cfg_Get, "Language", "Main")
    if ok and type(v) == "string" then
      v = string.lower(v)
      if sfind(v, "polish", 1, true) then return "pl" end
      if sfind(v, "russian", 1, true) then return "ru" end
    end
  end
  return "en"
end
local T = TEXT[pick_lang()]
local IMG = "[" .. T.image .. ": "

---------------------------------------------------------------- widths

local CHAR = "[%z\1-\127\194-\244][\128-\191]*"

local function cp_of(ch)
  local c = sbyte(ch, 1)
  if c < 0x80 then return c end
  local b2, b3, b4 = (sbyte(ch, 2) or 0x80) - 0x80, (sbyte(ch, 3) or 0x80) - 0x80, (sbyte(ch, 4) or 0x80) - 0x80
  if c < 0xE0 then return (c - 0xC0) * 64 + b2 end
  if c < 0xF0 then return ((c - 0xE0) * 64 + b2) * 64 + b3 end
  return (((c - 0xF0) * 64 + b2) * 64 + b3) * 64 + b4
end

local WIDE = {
  {0x1100, 0x115F}, {0x2E80, 0x303E}, {0x3041, 0x33FF}, {0x3400, 0x4DBF},
  {0x4E00, 0x9FFF}, {0xA000, 0xA4CF}, {0xAC00, 0xD7A3}, {0xF900, 0xFAFF},
  {0xFE30, 0xFE4F}, {0xFF00, 0xFF60}, {0xFFE0, 0xFFE6}, {0x1F300, 0x1F64F},
  {0x1F680, 0x1F6FF}, {0x1F7E0, 0x1F7FF}, {0x1F900, 0x1FAFF}, {0x20000, 0x3FFFD},
  {0x23E9, 0x23EC}, {0x2614, 0x2615}, {0x26AA, 0x26AB}, {0x2795, 0x2797},
}
local WIDE1 = { [0x2705] = true, [0x274C] = true, [0x2B50] = true, [0x23F0] = true,
                [0x231B] = true, [0x2753] = true, [0x2757] = true, [0x274E] = true,
                [0x23F3] = true, [0x267F] = true, [0x2693] = true, [0x26A1] = true,
                [0x26BD] = true, [0x26D4] = true, [0x26EA] = true, [0x26F5] = true,
                [0x26FD] = true, [0x27B0] = true, [0x27BF] = true, [0x2B1B] = true,
                [0x2B1C] = true, [0x2B55] = true, [0x1F004] = true, [0x1F0CF] = true }

local function cwidth(cp)
  if cp == 0xFE0F or cp == 0x200B or cp == 0x200D or (cp >= 0x300 and cp <= 0x36F) then return 0 end
  if WIDE1[cp] then return 2 end
  if cp >= 0x1100 then
    for i = 1, #WIDE do
      local r = WIDE[i]
      if cp >= r[1] and cp <= r[2] then return 2 end
    end
  end
  return 1
end

local function dwidth(s)
  local w = 0
  for ch in sgmatch(s, CHAR) do w = w + cwidth(cp_of(ch)) end
  return w
end
M.dwidth = dwidth

-- length in UTF-16 code units = positions in the Far editor line
local function u16(s)
  local n = 0
  for ch in sgmatch(s, CHAR) do n = n + (#ch == 4 and 2 or 1) end
  return n
end

-- head (display width <= w, at least one char) and the rest
local function split_width(s, w)
  local acc, pos = 0, 1
  for ch in sgmatch(s, CHAR) do
    local cw = cwidth(cp_of(ch))
    if acc + cw > w and pos > 1 then break end
    acc = acc + cw
    pos = pos + #ch
  end
  return ssub(s, 1, pos - 1), ssub(s, pos)
end

local function trim(s) return smatch(s, "^%s*(.-)%s*$") end
local function blank(s) return not sfind(s, "%S") end

---------------------------------------------------------------- inline

-- A text becomes a list of runs {t = text, s = style}; style is nil (plain)
-- or one of: strong em code link url strike dim task done

local function push(runs, t, s)
  if t == "" then return end
  local r = runs[#runs]
  if r and r.s == s then r.t = r.t .. t else runs[#runs + 1] = { t = t, s = s } end
end

-- next closing delimiter d (made of char c) at or after from
local function find_closer(s, from, d, c)
  local p = from
  while true do
    local a = sfind(s, d, p, true)
    if not a then return nil end
    local prev, nxt = ssub(s, a - 1, a - 1), ssub(s, a + #d, a + #d)
    local ok = a > from and not sfind(prev, "%s") and prev ~= "\\"
    if ok and #d == 1 and (nxt == c or prev == c) then ok = false end
    if ok and c == "_" and nxt ~= "" and sfind(nxt, "%w") then ok = false end
    if ok then
      local _, bt = sgsub(ssub(s, from, a - 1), "`", "")
      if bt % 2 == 1 then ok = false end
    end
    if ok then return a end
    p = a + 1
  end
end

local function find_bracket(s, o)
  local depth, p, n = 0, o, #s
  while p <= n do
    local ch = ssub(s, p, p)
    if ch == "\\" then
      p = p + 1
    elseif ch == "`" then
      local run = smatch(s, "^`+", p)
      local j = sfind(s, run, p + #run, true)
      if j then p = j + #run - 1 end
    elseif ch == "[" then
      depth = depth + 1
    elseif ch == "]" then
      depth = depth - 1
      if depth == 0 then return p end
    end
    p = p + 1
  end
end

local function find_paren(s, o) -- s[o] == "("
  local depth, p, n = 0, o, #s
  while p <= n do
    local ch = ssub(s, p, p)
    if ch == "\\" then p = p + 1
    elseif ch == "(" then depth = depth + 1
    elseif ch == ")" then
      depth = depth - 1
      if depth == 0 then return p end
    end
    p = p + 1
  end
end

-- UTF-8 encoding of a code point
local function utf8c(cp)
  if cp < 0x80 then return string.char(cp) end
  if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64) end
  if cp < 0x10000 then
    return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
  end
  return string.char(0xF0 + math.floor(cp / 262144), 0x80 + math.floor(cp / 4096) % 64,
                     0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
end

local ENT = { amp = 38, lt = 60, gt = 62, quot = 34, apos = 39, nbsp = 160, ensp = 32,
  emsp = 32, thinsp = 32, mdash = 0x2014, ndash = 0x2013, hellip = 0x2026, copy = 0xA9,
  reg = 0xAE, trade = 0x2122, times = 0xD7, divide = 0xF7, rarr = 0x2192, larr = 0x2190,
  uarr = 0x2191, darr = 0x2193, harr = 0x2194, rArr = 0x21D2, lArr = 0x21D0,
  laquo = 0xAB, raquo = 0xBB, bdquo = 0x201E, ldquo = 0x201C, rdquo = 0x201D,
  lsquo = 0x2018, rsquo = 0x2019, bull = 0x2022, middot = 0xB7, deg = 0xB0,
  plusmn = 0xB1, ne = 0x2260, le = 0x2264, ge = 0x2265, check = 0x2713, euro = 0x20AC,
  sect = 0xA7, para = 0xB6, micro = 0xB5, shy = 0 }

-- "&name;" / "&#123;" / "&#x1F;" at s[i] -> replacement text, length
local function entity_at(s, i)
  local e = smatch(s, "^&(#?[xX]?%w+);", i)
  if not e then return nil end
  local cp
  if sfind(e, "^#[xX]%x+$") then cp = tonumber(ssub(e, 3), 16)
  elseif sfind(e, "^#%d+$") then cp = tonumber(ssub(e, 2))
  else cp = ENT[e] end
  if not cp or cp > 0x10FFFF then return nil end
  return cp == 0 and "" or utf8c(cp), #e + 2
end

local function html_attr(tag, name)
  return smatch(tag, "%s" .. name .. "%s*=%s*\"([^\"]*)\"") or smatch(tag, "%s" .. name .. "%s*=%s*'([^']*)'")
      or smatch(tag, "%s" .. name .. "%s*=%s*([^%s>]+)")
end

local PUNCT = "^[%!%\"%#%$%%%&%'%(%)%*%+%,%-%.%/%:%;%<%=%>%?%@%[%\\%]%^%_%`%{%|%}%~]"

local function parse(s, style, runs)
  local buf = {}
  local function flush()
    if #buf > 0 then push(runs, concat(buf), style); buf = {} end
  end
  local i, n = 1, #s
  while i <= n do
    local c = ssub(s, i, i)
    if c == "\\" and i < n and sfind(ssub(s, i + 1, i + 1), PUNCT) then
      buf[#buf + 1] = ssub(s, i + 1, i + 1)
      i = i + 2
    elseif c == "`" then
      local run = smatch(s, "^`+", i)
      local j = sfind(s, run, i + #run, true)
      while j and ssub(s, j + #run, j + #run) == "`" do
        j = sfind(s, run, j + #run + 1, true)
      end
      if j then
        flush()
        local code = ssub(s, i + #run, j - 1)
        if #code > 2 and ssub(code, 1, 1) == " " and ssub(code, -1) == " " then code = ssub(code, 2, -2) end
        push(runs, code, "code")
        i = j + #run
      else
        buf[#buf + 1] = run
        i = i + #run
      end
    elseif c == "*" or c == "_" then
      local run = smatch(s, "^%" .. c .. "+", i)
      local k = #run
      local prev = i > 1 and ssub(s, i - 1, i - 1) or " "
      local nxt = ssub(s, i + k, i + k)
      local done = false
      -- opens only when left-flanking: not before a space, and not
      -- between a letter and punctuation (egl*, ...)
      if nxt ~= "" and not sfind(nxt, "%s") and not (c == "_" and sfind(prev, "%w"))
         and not (sfind(nxt, "%p") and sfind(prev, "%w")) then
        local d = k >= 3 and srep(c, 3) or (k == 2 and (c .. c) or c)
        local j = find_closer(s, i + #d, d, c)
        if not j and #d == 3 then
          d = c .. c
          j = find_closer(s, i + #d, d, c)
        end
        if j then
          flush()
          local inner = d == c and ((style == "strong") and "strong" or "em") or "strong"
          parse(ssub(s, i + #d, j - 1), inner, runs)
          i = j + #d
          done = true
        end
      end
      if not done then
        buf[#buf + 1] = run
        i = i + k
      end
    elseif c == "~" and ssub(s, i + 1, i + 1) == "~" then
      local j = sfind(s, "~~", i + 2, true)
      if j and j > i + 2 then
        flush()
        parse(ssub(s, i + 2, j - 1), "strike", runs)
        i = j + 2
      else
        buf[#buf + 1] = "~~"
        i = i + 2
      end
    elseif c == "[" or (c == "!" and ssub(s, i + 1, i + 1) == "[") then
      local img = c == "!"
      local o = img and i + 1 or i
      local close = find_bracket(s, o)
      local after = close and ssub(s, close + 1, close + 1) or ""
      local text = close and ssub(s, o + 1, close - 1) or ""
      if close and after == "(" and find_paren(s, close + 1) then
        local pe = find_paren(s, close + 1)
        local url = trim(ssub(s, close + 2, pe - 1))
        url = sgsub(url, "%s+[\"'(].*$", "")
        url = sgsub(url, "^<(.*)>$", "%1")
        flush()
        if img then
          -- image: alt text only (the file name when there is no alt)
          if not sfind(text, "%S") then text = smatch(url, "([^/]+)$") or url end
          push(runs, IMG, "dim")
          parse(text, "dim", runs)
          push(runs, "]", "dim")
        else
          parse(text, "link", runs)
          -- the url is shown unless it repeats the text, is an #anchor or
          -- the link is a badge (its text is an image)
          if url ~= "" and url ~= text and not sfind(url, "^#") and not sfind(text, "^%s*!%[") then
            push(runs, " (" .. url .. ")", "url")
          end
        end
        i = pe + 1
      elseif close and not img and smatch(text, "^%^[^%s%]]+$") then
        -- footnote reference [^x]
        flush()
        push(runs, "[" .. ssub(text, 2) .. "]", "url")
        i = close + 1
      elseif close and after == "[" and sfind(s, "]", close + 2, true) and text ~= "" then
        local re = sfind(s, "]", close + 2, true)
        flush()
        parse(text, "link", runs)
        i = re + 1
      else
        buf[#buf + 1] = c
        i = i + 1
      end
    elseif c == "<" then
      local url = smatch(s, "^<(%a[%w%+%.%-]*:[^%s<>]+)>", i) or smatch(s, "^<([^%s<>@]+@[^%s<>]+)>", i)
      if url then
        flush()
        push(runs, url, "link")
        i = i + #url + 2
      else
        local tag = smatch(s, "^</?%a[%w%-]*[^<>]*>", i)
        if tag then
          flush()
          if sfind(tag, "^<[bB][rR]") then push(runs, " ", style)
          elseif sfind(tag, "^<[iI][mM][gG][%s/>]") then
            push(runs, IMG .. (html_attr(tag, "alt") or html_attr(tag, "src") or "") .. "]", "dim")
          else push(runs, tag, "dim") end
          i = i + #tag
        else
          buf[#buf + 1] = c
          i = i + 1
        end
      end
    elseif c == "&" and entity_at(s, i) then
      local t, len = entity_at(s, i)
      buf[#buf + 1] = t
      i = i + len
    else
      local j = sfind(s, "[\\`%*_~%[!<&]", i)
      if j == i then j = i + 1 end
      local stop = j and j - 1 or n
      buf[#buf + 1] = ssub(s, i, stop)
      i = stop + 1
    end
  end
  flush()
  return runs
end

local function inline(s, style) return parse(s, style, {}) end
M.inline = inline

---------------------------------------------------------------- wrapping

-- words: {segs = {{t, s}...}, w = width, gap = style of the space after}
local function runs_to_words(runs)
  local words, cur = {}, nil
  for _, r in ipairs(runs) do
    local t = sgsub(r.t, "\t", " ")
    local p = 1
    while p <= #t do
      local a, b = sfind(t, "^%s+", p)
      if a then
        if cur then
          cur.gap = r.s
          words[#words + 1] = cur
          cur = nil
        end
        p = b + 1
      else
        local a2, b2 = sfind(t, "^%S+", p)
        local piece = ssub(t, a2, b2)
        if not cur then cur = { segs = {}, w = 0 } end
        cur.segs[#cur.segs + 1] = { t = piece, s = r.s }
        cur.w = cur.w + dwidth(piece)
        p = b2 + 1
      end
    end
  end
  if cur then words[#words + 1] = cur end
  return words
end

local function word_chunks(wd, W)
  if wd.w <= W then return { wd } end
  local chunks, cur = {}, { segs = {}, w = 0 }
  for _, sg in ipairs(wd.segs) do
    local rest = sg.t
    while rest ~= "" do
      local room = W - cur.w
      if room <= 0 then
        chunks[#chunks + 1] = cur
        cur = { segs = {}, w = 0 }
        room = W
      end
      local h, t = split_width(rest, room)
      cur.segs[#cur.segs + 1] = { t = h, s = sg.s }
      cur.w = cur.w + dwidth(h)
      rest = t
    end
  end
  if cur.w > 0 then chunks[#chunks + 1] = cur end
  chunks[#chunks].gap = wd.gap
  return chunks
end

-- a wrapped line must not start with something the preview colors as a
-- block (heading, list number, bullet, quote bar, table, fence)
local function risky(t)
  return sfind(t, "^#") or sfind(t, "^%d+[%.%)]$") or sfind(t, "^```") or sfind(t, "^~~~")
      or sfind(t, "^\226\128\162") or sfind(t, "^\226\150\140") or sfind(t, "^\226\148")
end

-- greedy wrap; with guard, a word the preview would color as a block
-- start never begins a line: the word before it moves down with it
local function wrap_runs(runs, W, guard)
  if W < 4 then W = 4 end
  local lines, cur, prevgap = {}, nil, nil
  local function start_line(wd)
    cur = { segs = {}, w = wd.w, marks = { { 1, 0 } } }
    for _, sg in ipairs(wd.segs) do cur.segs[#cur.segs + 1] = sg end
  end
  local function append(wd, gs)
    cur.marks[#cur.marks + 1] = { #cur.segs + 2, cur.w + 1 }
    cur.segs[#cur.segs + 1] = { t = " ", s = gs }
    for _, sg in ipairs(wd.segs) do cur.segs[#cur.segs + 1] = sg end
    cur.w = cur.w + 1 + wd.w
  end
  for _, wd0 in ipairs(runs_to_words(runs)) do
    for _, wd in ipairs(word_chunks(wd0, W)) do
      local first = wd.segs[1]
      local gs = (prevgap ~= nil and prevgap == first.s) and prevgap or nil
      if cur and cur.w + 1 + wd.w <= W then
        append(wd, gs)
      elseif cur and guard and first.s == nil and risky(first.t) and #cur.marks >= 2 then
        -- move the last word of this line down together with wd
        local m = cur.marks[#cur.marks]
        local moved = { segs = {}, w = cur.w - m[2] }
        for k = m[1], #cur.segs do moved.segs[#moved.segs + 1] = cur.segs[k] end
        for k = #cur.segs, m[1] - 1, -1 do cur.segs[k] = nil end
        cur.w = m[2] - 1
        cur.marks[#cur.marks] = nil
        lines[#lines + 1] = cur
        start_line(moved)
        append(wd, gs)
      else
        if cur then lines[#lines + 1] = cur end
        start_line(wd)
      end
      prevgap = wd.gap
    end
  end
  if cur then lines[#lines + 1] = cur end
  if #lines == 0 then lines[1] = { segs = {}, w = 0 } end
  return lines
end

---------------------------------------------------------------- output

-- Colors: console attributes (background * 16 + foreground). One palette
-- per FarColorer console style family; the palette follows the style chosen
-- in FarColorer (HrdName), and MDPREVIEW_THEME (blue / black / white)
-- overrides it. Edit a palette here to change the preview colors.
--   bg        text background (as def:Text of the style)
--   fg        inline styles on that background
--   code      inline code (full attribute)
--   h1..h4    heading lines; h1/h2 are bands across the window
--   band      background of h2 band and table header row text color (fg)
--   th, pipe  table header row: text and its │ separators
--   frame     table borders and the │ of the other rows
--   alert     GitHub alert labels;  comment  HTML comment lines
local PALETTES = {
  blue = { bg = 0x1,
           fg = { strong = 0xF, em = 0xD, link = 0xA, url = 0x3, strike = 0x8, dim = 0x3,
                  task = 0xE, done = 0xA },
           code = 0x0E, h1 = 0xB0, h2 = 0x3F, h3 = 0x1E, h4 = 0x1F,
           band = { h2 = 0x3 }, th = 0x9F, pipe = 0x97, frame = 0x13,
           alert = { NOTE = 0x1A, TIP = 0x1A, IMPORTANT = 0x1D, WARNING = 0x1E, CAUTION = 0x1C },
           comment = 0x13 },
  black = { bg = 0x0,
           fg = { strong = 0xF, em = 0xD, link = 0xA, url = 0x3, strike = 0x8, dim = 0x8,
                  task = 0xE, done = 0x2 },
           code = 0x1E, h1 = 0xB0, h2 = 0x3F, h3 = 0x0E, h4 = 0x0F,
           band = { h2 = 0x3 }, th = 0x1F, pipe = 0x17, frame = 0x08,
           alert = { NOTE = 0x0B, TIP = 0x0A, IMPORTANT = 0x0D, WARNING = 0x0E, CAUTION = 0x0C },
           comment = 0x08 },
  white = { bg = 0xF,
           fg = { strong = 0x0, em = 0x5, link = 0x2, url = 0x3, strike = 0x7, dim = 0x7,
                  task = 0x6, done = 0x2 },
           code = 0x71, h1 = 0x1F, h2 = 0x3F, h3 = 0xF1, h4 = 0xF0,
           band = { h2 = 0x3 }, th = 0x70, pipe = 0x78, frame = 0xF8,
           alert = { NOTE = 0xF1, TIP = 0xF2, IMPORTANT = 0xF5, WARNING = 0xF6, CAUTION = 0xF4 },
           comment = 0xF7 },
}
-- FarColorer console styles -> palette (others use "blue")
local STYLE_PALETTE = { black = "black", hack = "black", mirror = "black",
                        white = "white", gray = "white" }
local FARCOLORER = "D2F36B62-A470-418D-83A3-ED7A3710E5B5"

local function pick_palette()
  local env = os.getenv("MDPREVIEW_THEME")
  if env and PALETTES[string.lower(env)] then return PALETTES[string.lower(env)] end
  if type(far) == "table" and far.CreateSettings and type(F) == "table" then
    local ok, name = pcall(function()
      local st = far.CreateSettings(FARCOLORER)
      if not st then return nil end
      local v = st:Get(0, "HrdName", F.FST_STRING)
      st:Free()
      return v
    end)
    if ok and type(name) == "string" then
      return PALETTES[STYLE_PALETTE[string.lower(name)] or "blue"]
    end
  end
  return PALETTES.blue
end
local P = pick_palette()

local function attr(style, kind)
  if style == "code" then return P.code end
  if kind == "h1" then return nil end
  local fg = P.fg[style]
  if not fg then return nil end
  local bg = P.band[kind]
  if kind == "th" then bg = math.floor(P.th / 16) end
  return (bg or P.bg) * 16 + fg
end

local function new_doc() return { lines = {}, spans = {}, kinds = {} } end

-- line made of segments; spans as {start, end, attr} in UTF-16 positions
local function build(segs, kind, prefix, pos0)
  local parts, spans, pos = { prefix or "" }, {}, pos0 or u16(prefix or "")
  for _, sg in ipairs(segs) do
    if sg.t ~= "" then
      local l = u16(sg.t)
      local a = sg.s and attr(sg.s, kind)
      if a then
        local last = spans[#spans]
        if last and last[3] == a and last[2] == pos then last[2] = pos + l
        else spans[#spans + 1] = { pos + 1, pos + l, a } end
      end
      parts[#parts + 1] = sg.t
      pos = pos + l
    end
  end
  return concat(parts), spans, pos
end

-- headings: the "#" marks are dropped; the line gets the heading color
-- (H1/H2 as a band across the window), inline code keeps its own color
local HEAD = { h1 = P.h1, h2 = P.h2, h3 = P.h3, h4 = P.h4 }
local function heading_line(segs, kind, W)
  local text, sp = build(segs, kind, "")
  if kind == "h1" or kind == "h2" then
    text = " " .. text
    for _, x in ipairs(sp) do x[1], x[2] = x[1] + 1, x[2] + 1 end
    text = text .. srep(" ", math.max(1, W - dwidth(text)))
  end
  local base, full, pos = HEAD[kind], {}, 1
  for _, x in ipairs(sp) do
    if x[1] > pos then full[#full + 1] = { pos, x[1] - 1, base } end
    full[#full + 1] = x
    pos = x[2] + 1
  end
  local len = u16(text)
  if pos <= len then full[#full + 1] = { pos, len, base } end
  return text, full
end

local function emit(D, text, spans, kind)
  local k = #D.lines + 1
  D.lines[k] = text
  if spans and #spans > 0 then D.spans[k] = spans end
  D.kinds[k] = kind
end

local function emit_heading(D, runs, kind, W)
  local rr = {}
  for _, r in ipairs(runs) do push(rr, r.t, r.s == "code" and "code" or nil) end
  local band = kind == "h1" or kind == "h2"
  for _, l in ipairs(wrap_runs(rr, W - (band and 2 or 0))) do
    local text, spans = heading_line(l.segs, kind, W)
    emit(D, text, spans, kind)
  end
end

local function emit_wrapped(D, runs, W, first, cont, kind)
  local lines = wrap_runs(runs, W - dwidth(first), true)
  for k, l in ipairs(lines) do
    local text, spans = build(l.segs, kind, k == 1 and first or cont)
    emit(D, text, spans, kind)
  end
end

---------------------------------------------------------------- tables

local function split_cells(line)
  local s = trim(line)
  if ssub(s, 1, 1) == "|" then s = ssub(s, 2) end
  if ssub(s, -1) == "|" and ssub(s, -2, -2) ~= "\\" then s = ssub(s, 1, -2) end
  local cells, buf, i, n = {}, {}, 1, #s
  while i <= n do
    local c = ssub(s, i, i)
    if c == "\\" and ssub(s, i + 1, i + 1) == "|" then
      buf[#buf + 1] = "|"
      i = i + 2
    elseif c == "`" then
      local run = smatch(s, "^`+", i)
      local j = sfind(s, run, i + #run, true)
      if j then
        buf[#buf + 1] = sgsub(ssub(s, i, j + #run - 1), "\\|", "|")
        i = j + #run
      else
        buf[#buf + 1] = run
        i = i + #run
      end
    elseif c == "|" then
      cells[#cells + 1] = trim(concat(buf))
      buf = {}
      i = i + 1
    else
      buf[#buf + 1] = c
      i = i + 1
    end
  end
  cells[#cells + 1] = trim(concat(buf))
  return cells
end

local function delim_aligns(line)
  local s = trim(line)
  if not sfind(s, "^[|:%-%s]+$") or not sfind(s, "-", 1, true) then return nil end
  local al = {}
  for _, c in ipairs(split_cells(s)) do
    if not sfind(c, "^:?%-+:?$") then return nil end
    local l, r = ssub(c, 1, 1) == ":", ssub(c, -1) == ":"
    al[#al + 1] = (l and r) and "c" or (r and "r" or "l")
  end
  return al
end

-- split avail between the columns: a column that fits in its share keeps
-- its natural width, the rest share what is left in proportion to the
-- amount of text they hold (tot); mins = per-column minimum
local function layout(nat, tot, mins, avail)
  local n, w, total = #nat, {}, 0
  for i = 1, n do total = total + nat[i] end
  if total <= avail then
    for i = 1, n do w[i] = nat[i] end
    return w
  end
  local summin = 0
  for i = 1, n do summin = summin + mins[i] end
  if summin > avail then
    local m2 = {}
    for i = 1, n do m2[i] = math.min(mins[i], math.max(4, math.floor(mins[i] * avail / summin))) end
    mins = m2
  end
  local fixed, left, changed = {}, avail, true
  while changed do
    changed = false
    local sum = 0
    for i = 1, n do if not fixed[i] then sum = sum + tot[i] end end
    if sum == 0 then break end
    for i = 1, n do
      if not fixed[i] and nat[i] <= math.max(mins[i], left * tot[i] / sum) then
        fixed[i], w[i] = true, nat[i]
        left, changed = left - nat[i], true
      end
    end
  end
  local sum, used, free = 0, 0, {}
  for i = 1, n do if not fixed[i] then sum = sum + tot[i]; free[#free + 1] = i end end
  for _, i in ipairs(free) do
    w[i] = math.max(mins[i], math.floor(left * tot[i] / sum))
    used = used + w[i]
  end
  local k = 1
  while used < left and #free > 0 do
    local i = free[(k - 1) % #free + 1]
    w[i], used, k = w[i] + 1, used + 1, k + 1
  end
  local sumw = 0
  for i = 1, n do sumw = sumw + w[i] end
  for pass = 1, 2 do
    while sumw > avail do
      local best
      for i = 1, n do
        local floor = pass == 1 and mins[i] or 4
        if w[i] > floor and (not best or w[i] > w[best]) then best = i end
      end
      if not best then break end
      w[best], sumw = w[best] - 1, sumw - 1
    end
  end
  return w
end

local function border(w, l, fill, mid, r)
  local parts = {}
  for i = 1, #w do parts[i] = srep(fill, w[i] + 2) end
  return l .. concat(parts, mid) .. r
end

local function runs_text(runs)
  local t = {}
  for _, r in ipairs(runs) do t[#t + 1] = r.t end
  return concat(t)
end

-- color a whole line: base attr everywhere (nil: no base), box pipes in
-- their own attr, the given spans on top; returns non-overlapping spans
local function fill_line(text, spans, base, pipe)
  local at, n = {}, 0
  for ch in sgmatch(text, CHAR) do
    local a = (ch == "│") and pipe or base
    for _ = 1, u16(ch) do n = n + 1; at[n] = a end
  end
  for _, sp in ipairs(spans) do
    for i = sp[1], math.min(sp[2], n) do at[i] = sp[3] end
  end
  local out = {}
  for i = 1, n do
    if at[i] then
      local last = out[#out]
      if last and last[3] == at[i] and last[2] == i - 1 then last[2] = i
      else out[#out + 1] = { i, i, at[i] } end
    end
  end
  return out
end

local function render_table(D, src, first, last, W)
  local indent = smatch(src[first], "^(%s*)")
  local header, aligns, rows = nil, {}, {}
  local i = first
  if first < last then
    local al = delim_aligns(src[first + 1])
    if al then header, aligns, i = split_cells(src[first]), al, first + 2 end
  end
  for k = i, last do
    if not delim_aligns(src[k]) then rows[#rows + 1] = split_cells(src[k]) end
  end
  local ncol = header and #header or 0
  for _, r in ipairs(rows) do if #r > ncol then ncol = #r end end
  local all = {}
  if header then all[1] = header end
  for _, r in ipairs(rows) do all[#all + 1] = r end
  -- cells -> runs
  for _, r in ipairs(all) do
    for c = 1, ncol do r[c] = inline(r[c] or "") end
  end
  local nat, tot, mins = {}, {}, {}
  for c = 1, ncol do
    local m, t, lw = 1, 1, 1
    for _, r in ipairs(all) do
      local txt = runs_text(r[c])
      local d = dwidth(txt)
      if d > m then m = d end
      t = t + d
      for wd in sgmatch(txt, "%S+") do
        local x = dwidth(wd)
        if x > lw then lw = x end
      end
    end
    nat[c], tot[c], mins[c] = m, t, math.min(m, math.max(6, math.min(lw, 20)))
  end
  local avail = W - dwidth(indent) - (3 * ncol + 1)
  if avail < 4 * ncol then avail = 4 * ncol end
  local w = layout(nat, tot, mins, avail)

  -- wrap every cell first: lines between body rows only when a row wraps
  local function wrap_row(r)
    local cl, h = {}, 1
    for c = 1, ncol do
      cl[c] = wrap_runs(r[c], w[c])
      if #cl[c] > h then h = #cl[c] end
    end
    return { cl = cl, h = h }
  end
  local wrapped, tall = {}, false
  for k, r in ipairs(rows) do
    wrapped[k] = wrap_row(r)
    if wrapped[k].h > 1 then tall = true end
  end

  local function frame(line) emit(D, line, { { 1, u16(line), P.frame } }) end

  local function emit_row(wr, kind)
    local cl, h = wr.cl, wr.h
    for k = 1, h do
      local parts, spans = { indent .. "│ " }, {}
      local pos = u16(parts[1])
      for c = 1, ncol do
        local l = cl[c][k] or { segs = {}, w = 0 }
        local text, sp, endpos = build(l.segs, kind, "", pos)
        for _, s in ipairs(sp) do spans[#spans + 1] = s end
        local gap = w[c] - dwidth(text)
        local al = aligns[c] or "l"
        local lpad = al == "r" and gap or (al == "c" and math.floor(gap / 2) or 0)
        if lpad > 0 then
          for _, s in ipairs(sp) do s[1], s[2] = s[1] + lpad, s[2] + lpad end
          text = srep(" ", lpad) .. text
        end
        text = text .. srep(" ", math.max(0, gap - lpad))
        local sep = c < ncol and " │ " or " │"
        parts[#parts + 1] = text .. sep
        pos = endpos + math.max(0, gap) + 3
      end
      local line = concat(parts)
      -- header row: a band like the heading bands; the │ in the frame color
      if kind == "th" then spans = fill_line(line, spans, P.th, P.pipe)
      else spans = fill_line(line, spans, nil, P.frame) end
      emit(D, line, spans, kind)
    end
  end

  if #D.lines > 0 and not blank(D.lines[#D.lines]) then emit(D, "") end
  if header then
    frame(indent .. border(w, "╒", "═", "╤", "╕"))
    emit_row(wrap_row(header), "th")
    frame(indent .. border(w, "╞", "═", "╪", "╡"))
  else
    frame(indent .. border(w, "┌", "─", "┬", "┐"))
  end
  for k = 1, #rows do
    if k > 1 and tall then frame(indent .. border(w, "├", "─", "┼", "┤")) end
    emit_row(wrapped[k], nil)
  end
  frame(indent .. border(w, "└", "─", "┴", "┘"))
end

---------------------------------------------------------------- blocks

local function list_item(l)
  local ind, mark, rest = smatch(l, "^(%s*)([%-%*%+])%s+(.*)$")
  if not ind then ind, mark, rest = smatch(l, "^(%s*)(%d+[%.%)])%s+(.*)$") end
  if ind and #ind <= 12 then return ind, mark, rest end
end

local function is_hr(l)
  return sfind(l, "^ ? ? ?%-%s*%-%s*%-[%s%-]*$") or sfind(l, "^ ? ? ?%*%s*%*%s*%*[%s%*]*$")
      or sfind(l, "^ ? ? ?_%s*_%s*_[%s_]*$")
end

local function fence_of(l) return smatch(l, "^%s*(```+)") or smatch(l, "^%s*(~~~+)") end

local function is_heading(l) return sfind(l, "^ ? ? ?#+%s") or sfind(l, "^ ? ? ?#+$") end

-- a table starts at src[i]: a "|" line followed by a delimiter row or
-- another "|" line (a lone "|..." line just continues the paragraph)
local function table_at(src, i)
  local nx = src[i + 1]
  return sfind(src[i], "^ ? ? ?|") and nx and (sfind(nx, "^ ? ? ?|") or delim_aligns(nx)) and true
end

local function refdef(l) return smatch(l, "^ ? ? ?%[([^%]]+)%]:%s*(.*)$") end

-- HTML block: a line starting with a block-level tag (not "<N>" text)
local HTML_BLOCK = {}
for t in sgmatch("p div details summary table thead tbody tr td th center section article "
    .. "h1 h2 h3 h4 h5 h6 ul ol li dl dt dd hr br img picture source figure figcaption "
    .. "video audio iframe nav header footer aside main blockquote", "%S+") do HTML_BLOCK[t] = true end
local function html_start(l)
  local t = smatch(l, "^ ? ? ?</?(%a[%w%-]*)[%s/>]") or smatch(l, "^ ? ? ?</?(%a[%w%-]*)$")
  return t and HTML_BLOCK[string.lower(t)]
end

-- does text leave a `code span open (it then goes on in the next line)?
local function open_code(t)
  local open, i = nil, 1
  while true do
    local a, b = sfind(t, "`+", i)
    if not a then return open ~= nil end
    if not open then open = b - a + 1 elseif open == b - a + 1 then open = nil end
    i = b + 1
  end
end

local function starts_block(src, i, sofar)
  local l = src[i]
  if blank(l) then return true end
  if sofar and open_code(sofar) then return false end
  return is_heading(l) or fence_of(l) or sfind(l, "^ ? ? ?>") or table_at(src, i)
      or list_item(l) or is_hr(l) or sfind(l, "^%s*<!%-%-")
end

local BULLETS = { "•", "◦", "▪" }
local ALERTS = {}
for k, a in pairs(P.alert) do ALERTS[k] = { T[k], a } end
local QBAR = "▌ "

local function hard_break(l) return sfind(l, "  $") or sfind(l, "\\$") end

-- join lines of one paragraph; hard breaks split it into parts
local function para_parts(lines)
  local parts, cur = {}, {}
  for _, l in ipairs(lines) do
    local t = trim(l)
    if sfind(l, "\\$") then t = sgsub(t, "\\$", "") end
    cur[#cur + 1] = t
    if hard_break(l) then parts[#parts + 1] = concat(cur, " "); cur = {} end
  end
  if #cur > 0 then parts[#parts + 1] = concat(cur, " ") end
  return parts
end

function M.render(src, W, D)
  D = D or new_doc()
  local n, i = #src, 1
  if n > 0 then src[1] = sgsub(src[1], "^\239\187\191", "") end
  while i <= n do
    local l = sgsub(src[i], "\t", "    ")
    local f = fence_of(l)
    if blank(l) then
      if #D.lines > 0 and not blank(D.lines[#D.lines]) then emit(D, "") end
      i = i + 1
    elseif f then
      -- fenced code: verbatim (FarColorer highlights it by language)
      emit(D, src[i], nil, "code")
      i = i + 1
      while i <= n do
        local x = src[i]
        emit(D, x, nil, "code")
        i = i + 1
        local r = smatch(x, "^%s*([`~]+)%s*$")
        if r and ssub(r, 1, 1) == ssub(f, 1, 1) and #r >= #f then break end
      end
    elseif table_at(src, i) then
      local j = i
      while j <= n and sfind(src[j], "^ ? ? ?|") do j = j + 1 end
      render_table(D, src, i, j - 1, W)
      i = j
    elseif is_heading(l) then
      local h, txt = smatch(l, "^ ? ? ?(#+)%s*(.-)%s*$")
      txt = sgsub(txt, "%s+#+$", "")
      local kind = "h" .. math.min(#h, 4)
      if #D.lines > 0 and not blank(D.lines[#D.lines]) and kind ~= "h1" then emit(D, "") end
      emit_heading(D, inline(txt), kind, W)
      i = i + 1
    elseif is_hr(l) then
      emit(D, srep("─", W), nil, "hr")
      i = i + 1
    elseif sfind(l, "^ ? ? ?>") then
      local inner = {}
      while i <= n and sfind(src[i], "^ ? ? ?>") do
        inner[#inner + 1] = sgsub(src[i], "^ ? ? ?> ?", "", 1)
        i = i + 1
      end
      local alert = smatch(inner[1] or "", "^%s*%[!(%a+)%]%s*$")
      alert = alert and ALERTS[string.upper(alert)]
      if alert then
        table.remove(inner, 1)
        emit(D, QBAR .. alert[1], { { 3, 2 + u16(alert[1]), alert[2] } }, "q")
      end
      local Q = M.render(inner, W - u16(QBAR))
      for k, t in ipairs(Q.lines) do
        local sp = Q.spans[k]
        if sp then for _, s in ipairs(sp) do s[1], s[2] = s[1] + 2, s[2] + 2 end end
        emit(D, QBAR .. t, sp, "q")
      end
    elseif sfind(l, "^%s*<!%-%-") then
      while i <= n do
        local x = src[i]
        emit(D, x, { { 1, u16(x), P.comment } }, "dim")
        i = i + 1
        if sfind(x, "%-%->") then break end
      end
    elseif refdef(l) then
      local label, rest = refdef(l)
      if ssub(label, 1, 1) == "^" then
        -- footnote: "[x] text", continuation lines indented
        local body = { rest }
        i = i + 1
        while i <= n and sfind(src[i], "^%s%s") and not blank(src[i]) do
          body[#body + 1] = src[i]
          i = i + 1
        end
        local runs = {}
        push(runs, "[" .. ssub(label, 2) .. "] ", "url")
        parse(concat(body, " "), nil, runs)
        emit_wrapped(D, runs, W, "", "    ", nil)
      else
        -- link reference definition: shown dim, one per line
        emit(D, l, { { 1, u16(l), attr("dim") } }, nil)
        i = i + 1
      end
    elseif html_start(l) then
      -- HTML block (up to a blank line): tags dropped, <img> -> [image: alt]
      local body = {}
      while i <= n and not blank(src[i]) do
        body[#body + 1] = src[i]
        i = i + 1
      end
      local t = concat(body, " ")
      local ind = smatch(l, "^(%s*)")
      local runs, style = {}, nil
      local function out()
        if sfind(runs_text(runs), "%S") then emit_wrapped(D, runs, W, ind, ind, nil) end
        runs = {}
      end
      local p = 1
      while p <= #t do
        local a, b = sfind(t, "</?%a[%w%-]*[^<>]*>", p)
        local txt = ssub(t, p, (a or #t + 1) - 1)
        if sfind(txt, "%S") then parse(trim(txt), style, runs); push(runs, " ", nil) end
        if not a then break end
        local tag = ssub(t, a, b)
        local close, name = smatch(tag, "^<(/?)(%a[%w%-]*)")
        name = string.lower(name)
        if name == "img" then
          push(runs, IMG .. (html_attr(tag, "alt") or smatch(html_attr(tag, "src") or "", "([^/]+)$") or "") .. "] ", "dim")
        elseif HTML_BLOCK[name] and name ~= "img" then
          out()  -- block tags (and <br>) end the line
          style = (close == "" and sfind(name, "^h%d$") or name == "summary") and "strong" or nil
        end
        p = b + 1
      end
      out()
    elseif list_item(l) then
      local ind, mark, rest = list_item(l)
      local body = { rest }
      i = i + 1
      while i <= n and not list_item(src[i]) and not starts_block(src, i, concat(body, " ")) do
        body[#body + 1] = src[i]
        i = i + 1
      end
      local depth = math.floor(#ind / 2)
      local bullet = sfind(mark, "%d") and mark or BULLETS[depth % 3 + 1]
      local runs = {}
      local task = smatch(body[1], "^%[([ xX])%]%s+")
      if task then
        body[1] = sgsub(body[1], "^%[[ xX]%]%s+", "")
        push(runs, task == " " and "☐ " or "☑ ", task == " " and "task" or "done")
      end
      local parts = para_parts(body)
      for k, p in ipairs(parts) do
        local rr = k == 1 and runs or {}
        parse(p, (task and task ~= " ") and "strike" or nil, rr)
        local first = ind .. bullet .. " "
        local cont = srep(" ", dwidth(first))
        emit_wrapped(D, rr, W, k == 1 and first or cont, cont, nil)
      end
    else
      -- paragraph (setext heading when underlined with === / ---)
      local lines = { l }
      i = i + 1
      local setext
      while i <= n do
        local x = src[i]
        if sfind(x, "^ ? ? ?=+%s*$") then setext = "h1"; i = i + 1; break end
        if sfind(x, "^ ? ? ?%-+%s*$") and not blank(lines[1]) then setext = "h2"; i = i + 1; break end
        if starts_block(src, i, concat(lines, " ")) or refdef(x) and not open_code(concat(lines, " ")) then break end
        lines[#lines + 1] = x
        i = i + 1
      end
      if setext then
        emit_heading(D, inline(concat(lines, " ")), setext, W)
      else
        local ind = smatch(l, "^(%s*)")
        if #ind >= 4 then
          for _, x in ipairs(lines) do emit(D, x, nil, "code") end
        else
          for _, p in ipairs(para_parts(lines)) do
            emit_wrapped(D, inline(p), W, ind, ind, nil)
          end
        end
      end
    end
  end
  return D
end

---------------------------------------------------------------- Far glue

if type(Macro) == "function" then
  local F = far.Flags
  local TITLE = "Markdown preview"
  local docs = {}    -- [lower-case path] = rendered doc
  local active = {}  -- [EditorID] = { doc, done = {} }

  local function is_md(name)
    name = string.lower(name or "")
    return sfind(name, "%.md$") or sfind(name, "%.markdown$") or sfind(name, "%.mdown$")
        or sfind(name, "%.mkdn?$") or sfind(name, "%.mdx$")
  end

  local function paint(id, a)
    local info = editor.GetInfo(id)
    if not info then return end
    local spans = a.doc.spans
    local last = math.min(info.TotalLines, info.TopScreenLine + info.WindowSizeY)
    for ln = info.TopScreenLine, last do
      if not a.done[ln] then
        a.done[ln] = true
        local sp = spans[ln]
        if sp then
          for _, s in ipairs(sp) do
            -- default priority (normal) is above FarColorer's colors (0)
            editor.AddColor(id, ln, s[1], s[2], 0, s[3])
          end
        end
      end
    end
  end

  Event {
    group = "EditorEvent";
    description = "Markdown preview: inline colors";
    action = function(id, event)
      if event == F.EE_REDRAW then
        local a = active[id]
        if a == nil then
          local doc = docs[string.lower(editor.GetFileName(id) or "")]
          a = doc and { doc = doc, done = {} } or false
          active[id] = a
        end
        if a then paint(id, a) end
      elseif event == F.EE_CLOSE then
        local a = active[id]
        if a then
          active[id] = nil
          for k, d in pairs(docs) do if d == a.doc then docs[k] = nil end end
        end
      end
    end;
  }

  local function preview_editor()
    local info = editor.GetInfo()
    if not info then return end
    local src = {}
    for k = 1, info.TotalLines do src[k] = editor.GetString(nil, k, 3) or "" end
    local W = math.max(40, (info.WindowSizeX or Far.Width) - 1)
    local D = M.render(src, W)

    local dir = (win.GetEnv("TEMP") or "C:\\Windows\\Temp") .. "\\far-md-preview"
    win.CreateDir(dir, "t")
    local base = sgsub(info.FileName or "preview.md", "^.*[\\/]", "")
    local safe = sgsub(base, "[^%w%.%-_]", "_") .. ".mdpv"
    local path = dir .. "\\" .. safe
    local fp, err = io.open(path, "wb")
    if not fp then far.Message(tostring(err), TITLE, nil, "w") return end
    fp:write("\239\187\191", concat(D.lines, "\r\n"), "\r\n")
    fp:close()
    docs[string.lower(path)] = D
    editor.Editor(path, "MD: " .. base, nil, nil, nil, nil,
      F.EF_NONMODAL + F.EF_IMMEDIATERETURN + F.EF_DELETEONLYFILEONCLOSE
      + F.EF_DISABLEHISTORY + F.EF_DISABLESAVEPOS + F.EF_LOCKED + F.EF_OPENMODE_RELOADIFOPEN,
      1, 1, 65001)
  end

  Macro {
    description = "Markdown: rendered preview";
    area = "Editor"; key = "AltF3";
    condition = function() return is_md(Editor.FileName) end;
    action = preview_editor;
  }

  Macro {
    description = "Markdown: rendered preview";
    area = "Shell"; key = "AltF3";
    condition = function() return not APanel.Folder and is_md(APanel.Current) end;
    action = function()
      Keys("F4")
      if Area.Editor and is_md(Editor.FileName) then preview_editor() end
    end;
  }
end

return M
