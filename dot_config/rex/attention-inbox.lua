-- Runs as a `rex do` script inside the picker terminal, using Rex's Lua 5.1.
local M = {}
local esc = "\27"
local groups = { "Needs attention", "Recent & running", "Other panes" }
local color = { ["?"] = 33, ["!"] = 31, ["✓"] = 32, ["•••"] = 36, ["·"] = 90 }

-- Keep ANSI and other terminal controls out of text, including UTF-8 C1 codes.
local function plain(s)
  return (s:gsub("[%z\1-\31\127]", " "):gsub("\194[\128-\159]", " "))
end

local function chars(s)
  return s:gmatch("[^\128-\191][\128-\191]*")
end

local function cells(char)
  if #char == 1 then return 1 end
  local a, b, c, d = char:byte(1, 4)
  local n = #char == 2 and (a - 192) * 64 + b - 128
    or #char == 3 and (a - 224) * 4096 + (b - 128) * 64 + c - 128
    or #char == 4 and (a - 240) * 262144 + (b - 128) * 4096 + (c - 128) * 64 + d - 128
    or 0
  -- Common combining marks, joiners and variation selectors take no cells.
  if (n >= 0x300 and n <= 0x36f) or n == 0x200d or (n >= 0xfe00 and n <= 0xfe0f) then return 0 end
  if (n >= 0x1100 and n <= 0x115f) or (n >= 0x2e80 and n <= 0xa4cf)
      or (n >= 0xac00 and n <= 0xd7a3) or (n >= 0xf900 and n <= 0xfaff)
      or (n >= 0xfe10 and n <= 0xfe6f) or (n >= 0xff01 and n <= 0xff60)
      or (n >= 0xffe0 and n <= 0xffe6) or (n >= 0x1f300 and n <= 0x1faff) or n >= 0x20000 then
    return 2
  end
  return 1
end

local function width(text)
  local n = 0
  for char in chars(text) do n = n + cells(char) end
  return n
end

local function clip(text, limit)
  if limit < 1 then return "" end
  if width(text) <= limit then return text end
  local parts, used = {}, 0
  for char in chars(text) do
    used = used + cells(char)
    if used >= limit then break end
    parts[#parts + 1] = char
  end
  return table.concat(parts) .. "…"
end

local function style(code, text)
  return esc .. "[" .. code .. "m" .. text .. esc .. "[0m"
end

function M.filter(rows, query)
  local terms, matches = {}, {}
  for term in query:lower():gmatch("%S+") do terms[#terms + 1] = term end
  for _, row in ipairs(rows) do
    local text = (row.title .. " " .. row.location):lower()
    local match = true
    for _, term in ipairs(terms) do
      if not text:find(term, 1, true) then match = false; break end
    end
    if match then matches[#matches + 1] = row end
  end
  return matches
end

local function row_line(row, columns, selected)
  local badge = row.badge .. string.rep(" ", 3 - width(row.badge))
  local marker = row.current and "●" or " "
  local lead = (selected and "›" or " ") .. marker .. " " .. style(color[row.badge] or 90, badge) .. " "
  local age_width = width(row.age)
  local age_column = columns - age_width + 1
  local location_column = math.floor(columns * 0.53)
  local show_location = columns >= 46
  local title_end = show_location and location_column or age_column
  local title = clip(row.title, title_end - 9)
  local location = show_location and esc .. "[" .. location_column .. "G" ..
    style(90, clip(row.location, columns - 10 - location_column)) or ""
  return lead .. (selected and style(1, title) or title) .. location ..
    esc .. "[" .. age_column .. "G" .. style(90, row.age)
end

-- Sections are render lines only. The cursor moves through indices in `matches`.
function M.frame(matches, selected, columns, rows, query, top)
  if rows < 6 or columns < 24 then return { clip("Enlarge pane · Esc closes", columns) }, 1 end
  local lines, cursor_line, group = {}, nil, nil
  for i, row in ipairs(matches) do
    if row.group ~= group then
      group = row.group
      lines[#lines + 1] = style(90, clip(groups[group], columns))
    end
    if i == selected then cursor_line = #lines + 1 end
    lines[#lines + 1] = row_line(row, columns, i == selected)
  end
  local room = rows - 4
  if cursor_line then
    top = math.max(1, math.min(top, cursor_line, math.max(1, #lines - room + 1)), cursor_line - room + 1)
  else
    top, lines[1] = 1, style(90, "No matching panes")
  end
  local out = { style(1, "Attention Inbox"), style(33, clip("› " .. query, columns)) }
  for i = top, top + room - 1 do out[#out + 1] = lines[i] or "" end
  local row = matches[selected]
  local detail = ""
  if row then
    detail = row.activity
    if columns < 46 then detail = detail .. " · " .. row.location end
    if row.command then detail = detail .. " · " .. row.command end
    if row.directory then detail = detail .. (row.command and " in " or " · ") .. row.directory end
  end
  out[#out + 1] = style(2, clip(detail, columns))
  out[#out + 1] = style(90, clip("↑↓ Highlight  ·  Enter Jump  ·  Esc Cancel  ·  ● Current pane", columns))
  return out, top
end

local function stty(...)
  local r, err = rex.exec({ "/bin/sh", "-c", 'exec /bin/stty "$@" </dev/tty', "stty", ... }, { timeout = 2 })
  if not r or not r.ok then error(err or (r and r.stderr) or "stty failed", 0) end
  return r.stdout
end

local function paste()
  -- Consume the whole bracketed paste; embedded newlines must never choose a row.
  local stop, tail, parts = esc .. "[201~", "", {}
  while true do
    local byte = io.read(1)
    if byte then
      tail = (tail .. byte):sub(-#stop)
      if #parts < 513 + #stop then parts[#parts + 1] = byte end
      if tail == stop then
        if #parts > 512 + #stop then return "" end
        return plain(table.concat(parts):sub(1, -#stop - 1))
      end
    end
  end
end

local function input()
  local byte = io.read(1)
  if not byte then return end
  if byte == esc then
    local prefix = io.read(1)
    if not prefix then return "cancel" end
    if prefix ~= "[" and prefix ~= "O" then return end
    local sequence = ""
    for _ = 1, 24 do
      local c = io.read(1)
      if not c then return end
      sequence = sequence .. c
      if c:match("[@-~]") then break end
    end
    if sequence == "A" then return "up" end
    if sequence == "B" then return "down" end
    if sequence == "200~" then return "text", paste() end
    return
  end
  if byte == "\3" then return "cancel" end
  if byte == "\13" or byte == "\n" then return "accept" end
  if byte == "\8" or byte == "\127" then return "backspace" end
  if byte == "\21" then return "clear" end
  local lead = byte:byte()
  if lead >= 32 and lead < 127 then return "text", byte end
  if lead < 194 or lead > 244 then return end
  for _ = 1, lead < 224 and 1 or lead < 240 and 2 or 3 do
    local part = io.read(1)
    if not part or not part:match("^[\128-\191]$") then return end
    byte = byte .. part
  end
  return "text", plain(byte)
end

local function screen_size()
  local result = rex.block.call("com.superlogical.terminal", "size", {})
  if result and result.columns > 0 and result.rows > 0 then return result.columns, result.rows end
  local rows, columns = stty("size"):match("(%d+)%s+(%d+)")
  return tonumber(columns) or 80, tonumber(rows) or 24
end

local function interact(rows)
  local query, selected, top = "", 1, 1
  local matches = rows
  local columns, height, measured, painted
  local dirty = true
  while true do
    local now = os.time()
    if now ~= measured then
      local w, h = screen_size()
      if columns ~= w or height ~= h then dirty, painted = true, nil end
      columns, height, measured = w, h, now
    end
    if dirty then
      local frame
      frame, top = M.frame(matches, selected, columns, height, query, top)
      local out = painted and {} or { esc .. "[2J" }
      for i, line in ipairs(frame) do
        if not painted or line ~= painted[i] then
          out[#out + 1] = esc .. "[" .. i .. ";1H" .. esc .. "[2K" .. line
        end
      end
      if #out > 0 then io.write(table.concat(out)); io.flush() end
      dirty, painted = false, frame
    end
    local key, text = input()
    if key == "cancel" then return end
    if key == "accept" and matches[selected] then
      local w, h = screen_size()
      if w == columns and h == height and w >= 24 and h >= 6 then return matches[selected].id end
      measured = nil -- Repaint a resized terminal before accepting a choice.
    elseif key == "up" or key == "down" then
      selected = math.max(1, math.min(#matches, selected + (key == "up" and -1 or 1)))
      dirty = true
    elseif key == "text" or key == "backspace" or key == "clear" then
      local next_query = key == "text" and query .. text or key == "clear" and "" or
        query:gsub("[^\128-\191][\128-\191]*$", "")
      if #next_query <= 512 and next_query ~= query then
        local previous = matches[selected]
        query, selected, top = next_query, 1, 1
        matches = M.filter(rows, query)
        for i, row in ipairs(matches) do if row == previous then selected = i; break end end
        dirty = true
      end
    end
  end
end

local function run(dir)
  local choice = assert(io.open(dir .. "/choice", "w"))
  local ok, err = pcall(function()
    local source = assert(io.open(dir .. "/rows", "r"))
    local payload = assert(source:read("*a"))
    source:close()
    local rows = assert(rex.json.decode(payload))
    for _, row in ipairs(rows) do
      for _, field in ipairs({ "title", "location", "command", "directory" }) do
        if row[field] then row[field] = plain(row[field]) end
      end
    end
    local saved = stty("-g"):gsub("%s+$", "")
    local worked, selected = pcall(function()
      stty("raw", "-echo", "min", "0", "time", "1")
      io.write(esc .. "[?1049h" .. esc .. "[?25l" .. esc .. "[?7l" .. esc .. "[?2004h"); io.flush()
      return interact(rows)
    end)
    io.write(esc .. "[0m" .. esc .. "[?2004l" .. esc .. "[?7h" .. esc .. "[?25h" .. esc .. "[?1049l"); io.flush()
    stty(saved)
    if not worked then error(selected, 0) end
    if selected then assert(choice:write(selected, "\n")) end
  end)
  choice:close()
  if not ok then error(err, 0) end
end

if rex and rex.args and rex.args.dir then run(rex.args.dir) else return M end
