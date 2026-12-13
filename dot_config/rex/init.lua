rex.bind("ctrl+b>c", "client.tab.new")
rex.bind("ctrl+b>shift+c", "session.new")
rex.bind("ctrl+b>s", "session.switch")
rex.bind("ctrl+b>,", "client.tab.previous")
rex.bind("ctrl+b>.", "client.tab.next")
rex.bind("ctrl+b>shift+,", "session.previous")
rex.bind("ctrl+b>shift+.", "session.next")
rex.bind("ctrl+b>n", "session.new")
rex.bind("ctrl+b>r", "client.tab.rename")
rex.bind("ctrl+b>shift+r", "session.rename")
rex.bind("ctrl+b>h", "pane.split", { direction = "right" })
rex.bind("ctrl+b>v", "pane.split", { direction = "down" })
rex.bind("ctrl+b>z", "pane.new_floating")
rex.bind("ctrl+b>w", "pane.close")
rex.bind("ctrl+b>ctrl+b", "pane.send_key", { key = "ctrl+b" })

rex.bind("ctrl+cmd+h", "session.previous")
rex.bind("ctrl+cmd+l", "session.next")
rex.bind("ctrl+cmd+k", "client.tab.previous")
rex.bind("ctrl+cmd+j", "client.tab.next")
rex.bind("ctrl+1", "client.tab.goto", { index = 1 })
rex.bind("ctrl+2", "client.tab.goto", { index = 2 })
rex.bind("ctrl+3", "client.tab.goto", { index = 3 })
rex.bind("ctrl+4", "client.tab.goto", { index = 4 })
rex.bind("ctrl+5", "client.tab.goto", { index = 5 })
rex.bind("ctrl+6", "client.tab.goto", { index = 6 })
rex.bind("ctrl+7", "client.tab.goto", { index = 7 })
rex.bind("ctrl+8", "client.tab.goto", { index = 8 })
rex.bind("ctrl+9", "client.tab.goto", { index = 9 })

rex.bind("shift+cmd+t", "pane.split", { direction = "down" })
rex.bind("ctrl+shift+h", "pane.focus", { direction = "left" })
rex.bind("ctrl+shift+j", "pane.focus", { direction = "down" })
rex.bind("ctrl+shift+k", "pane.focus", { direction = "up" })
rex.bind("ctrl+shift+l", "pane.focus", { direction = "right" })

local function spin_exec(...)
  -- The Rex app’s server does not inherit the login shell’s mise PATH.
  return rex.exec({ "/bin/sh", "-c", [=[
    export MISE_AUTO_INSTALL=0 MISE_OFFLINE=1
    exec "${MISE_DATA_DIR:-${XDG_DATA_HOME:-${HOME:?}/.local/share}/mise}/shims/spin" "$@"
  ]=], "rex-spin", ... }, { timeout = 3 })
end

local function spin_projects()
  local result = spin_exec("list", "--format", "plain")
  if not result or not result.ok then error("Spin project discovery failed on this Rex server", 0) end
  local names, count = {}, {}
  for name in result.stdout:gmatch("[^\r\n]+") do
    local owner, repo = name:match("^([^/%c]+)/([^/%c]+)$")
    if owner and owner ~= "." and owner ~= ".." and repo ~= "." and repo ~= ".." and #name <= 128 then
      names[#names + 1] = name
      count[name] = (count[name] or 0) + 1
    end
  end
  return names, count
end

rex.action{
  name = "spin_project_picker",
  title = "Spin: Open or Switch Project…",
  description = "Switch sessions or open a shell in a local Spin project",
  run = function(ctx)
    if not ctx.client_id then error("Open the Spin picker from a Rex app", 0) end
    local inventory, err = rex.call("session.list", {})
    if not inventory then error(err, 0) end
    local projects, count = spin_projects()
    local items, selected = {}, {}
    local function add(item, target)
      if #items < 2000 and not selected[item.id] then
        items[#items + 1], selected[item.id] = item, target
      end
    end
    for _, session in ipairs(inventory.sessions or {}) do
      add({ id = session.session_id, title = session.label:gsub("%c", " "), detail = "switch", icon = "terminal" }, { session = session.session_id })
    end
    for _, name in ipairs(projects) do
      if count[name] == 1 then
        add({ id = "project:" .. name, title = name, detail = "new", icon = "folder" }, { project = name })
      end
    end
    local choice = rex.ui.pick{ title = "Spin", placeholder = "Filter projects or sessions", items = items }
    if choice == nil then return end
    local target = selected[choice]
    if not target then error("Unavailable Spin picker selection", 0) end
    if target.session then
      rex.client.queue("session.select", { session_id = target.session })
      return
    end

    local name = target.project
    local _, current = spin_projects()
    if current[name] ~= 1 then error("The Spin project is no longer unique and available", 0) end
    local result = spin_exec("go", "--", name)
    local dir = result and result.ok and result.stdout:match("^(/[^%c]+)\r?\n?$")
    local suffix = "/" .. name
    if not dir or dir:sub(-#suffix) ~= suffix then error("Spin did not resolve the exact project", 0) end
    local directory = rex.exec({ "/bin/test", "-d", dir }, { timeout = 3 })
    if not directory or not directory.ok then error("The Spin project directory is no longer available", 0) end
    local created, create_err = rex.call("session.create", {
      label = name,
      initial_windows = {{ window_label = "Terminal", layout = rex.layout.block{
        flavor = "com.superlogical.terminal.shell", options = { cwd = dir },
      } }},
    })
    if not created then error(create_err, 0) end
    rex.client.queue("session.select", { session_id = created.session_id })
  end,
}
rex.bind("ctrl+b>p", "spin_project_picker")

local terminal = "com.superlogical.terminal"
local brew_bins = { "/opt/homebrew/bin", "/usr/local/bin" }

local function call(method, args)
  local result, err = rex.call(method, args)
  if not result then error(err, 0) end
  return result
end

local function exec(argv, cwd)
  local result = rex.exec(argv, { cwd = cwd, timeout = 3 })
  return result and result.ok and result.stdout or nil
end

local function absolute(path)
  return type(path) == "string" and path:sub(1, 1) == "/" and not path:find("%c")
end

local function one_path(output)
  local path = output and output:gsub("\n$", "")
  if absolute(path) then return path end
end

-- Resolve on the server, not against the Mac client's PATH. The interactive
-- shell may activate a checkout-specific mise config; picker discovery must not.
local system
local function server_os()
  if not system then
    local output = exec({ "/usr/bin/uname", "-s" })
    system = output and output:match("^(%a+)%s*$")
  end
  return system
end

local function tool(name)
  local home = assert(os.getenv("HOME"))
  local path
  if name == "pi" then
    path = home .. "/.local/bin/pi"
  else
    local platform = server_os()
    if platform == "Linux" then
      if name == "chezmoi" then
        path = "/usr/bin/chezmoi"
      else
        path = one_path(exec({ "/bin/sh", "-c", [=[
          unset MISE_GLOBAL_CONFIG_FILE
          export MISE_CONFIG_DIR="$HOME/.config/mise" MISE_AUTO_INSTALL=0 MISE_OFFLINE=1
          exec "$HOME/.local/bin/mise" which "$1"
        ]=], "rex-mise", name }, home))
      end
    elseif platform == "Darwin" then
      for _, dir in ipairs(brew_bins) do
        local candidate = dir .. "/" .. name
        if exec({ "/bin/test", "-x", candidate }) then return candidate end
      end
    end
  end
  if path and exec({ "/bin/test", "-x", path }) then return path end
  error(name .. " is not installed on this Rex server", 0)
end

local function physical(dir)
  if not absolute(dir) then return end
  return one_path(exec({ "/bin/sh", "-c", 'unset CDPATH; cd -P -- "$1" && pwd -P', "rex-dir", dir }))
end

local function basename(path)
  return path:match("([^/]+)$") or path
end

local function short_label(label)
  local cut = 129
  while cut > 1 do
    local byte = label:byte(cut)
    if not byte or byte < 128 or byte >= 192 then break end
    cut = cut - 1
  end
  return label:sub(1, cut - 1)
end

local function require_local_client(ctx)
  if not ctx.client_id then error("Open this action from a Rex app", 0) end
  if ctx.server then error("Open this action from a local Rex session", 0) end
end

local function pick(title, placeholder, items)
  if #items == 0 then error("No entries for " .. title, 0) end
  local choice = rex.ui.pick{ title = title, placeholder = placeholder, items = items }
  if choice == nil then return end
  for _, item in ipairs(items) do
    if item.id == choice then return item end
  end
  error("Unavailable picker selection", 0)
end

local floating_picker_label = "Tabs & Panes [floating preview POC]"

local function local_panes(window, host_id, exclude_picker)
  local panes, has_other_host, has_picker = {}, false, false
  for _, layer in ipairs(window.layers or {}) do
    for _, block in ipairs(layer.blocks or {}) do
      if exclude_picker and layer.kind == "floating" and block.label == floating_picker_label then
        has_picker = true
      elseif block.host_id == host_id then
        panes[#panes + 1] = block
      else
        has_other_host = true
      end
    end
  end
  return panes, has_other_host, has_picker
end

local function picker_label(value)
  if type(value) ~= "string" then return end
  value = value:gsub("%c", " "):match("^%s*(.-)%s*$")
  if value ~= "" then return value end
end

local picker_states = { "blocked", "error", "working", "done" }
local picker_state_icons = { blocked = "?", error = "!", working = "•••", done = "✓" }
local picker_recent_seconds = 30 * 60
local month_offsets = { 0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334 }

-- Convert Rex's RFC 3339 timestamps without depending on the server's timezone.
local function picker_report_time(value)
  if type(value) ~= "string" then return end
  local y, m, d, h, min, s, tail = value:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)T(%d%d):(%d%d):(%d%d)(.*)$")
  if not y then return end
  y, m, d, h, min, s = tonumber(y), tonumber(m), tonumber(d), tonumber(h), tonumber(min), tonumber(s)
  local fraction, zone = tail:match("^(%.%d+)(.+)$")
  zone = zone or tail
  local offset = 0
  if zone ~= "Z" then
    local sign, zh, zm = zone:match("^([+-])(%d%d):(%d%d)$")
    if not sign then return end
    offset = (tonumber(zh) * 60 + tonumber(zm)) * 60 * (sign == "+" and 1 or -1)
  end
  if not month_offsets[m] then return end
  local leap = y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0)
  local prev = y - 1
  local floor = math.floor
  local leaps_before_epoch = floor(1969 / 4) - floor(1969 / 100) + floor(1969 / 400)
  local days = (y - 1970) * 365 + floor(prev / 4) - floor(prev / 100) + floor(prev / 400) - leaps_before_epoch
    + month_offsets[m] + d - 1 + (m > 2 and leap and 1 or 0)
  return days * 86400 + h * 3600 + min * 60 + s + (fraction and tonumber(fraction) or 0) - offset
end

local function picker_activity_rank(state, updated, now)
  if state == "blocked" or state == "error" then return 1 end
  if state == "done" and updated and now - updated <= picker_recent_seconds and updated < now + 1 then return 2 end
  if state == "working" then return 3 end
  return 4
end

local function pane_picker_info(session_id, block, now, include_details)
  local label = picker_label(block.label)
  if block.creator_name ~= terminal then return label, nil, 4, -math.huge end
  local function metadata(method)
    return rex.call("block.method", { session_id = session_id, block_id = block.block_id, method = method })
  end

  local status = metadata("program_status")
  local reported = {}
  for _, record in ipairs(status and status.records or {}) do
    if picker_state_icons[record.state] then
      local updated = picker_report_time(record.updated_at) or -math.huge
      reported[record.state] = math.max(reported[record.state] or -math.huge, updated)
    end
  end

  local terminal_title = metadata("title")
  local title = terminal_title and picker_label(terminal_title.title)
  if title then
    local owner = terminal_title.owner and picker_label(terminal_title.owner.name)
    if owner and (title == "~" or title:match("^~/") or title:match("^/")) then title = owner .. " " .. title end
  end
  local use_exit_status = not title or not next(reported)
  local process
  if use_exit_status or include_details then process = metadata("process") end
  local exit_code = process and process.last_exit and process.last_exit.exit_code
  if use_exit_status and type(exit_code) == "number" then
    local state = exit_code == 0 and "done" or "error"
    reported[state] = reported[state] or -math.huge
  end
  local fg = process and process.foreground
  local name, cwd = fg and picker_label(fg.name), fg and picker_label(fg.cwd)
  if cwd and type(process.home) == "string" then
    local home = process.home
    if cwd == home then cwd = "~"
    elseif cwd:sub(1, #home + 1) == home .. "/" then cwd = "~" .. cwd:sub(#home + 1) end
  end
  if not title then title = name and cwd and (name .. " " .. cwd) or name or cwd end
  local state, rank, updated = nil, 4, -math.huge
  for _, known in ipairs(picker_states) do
    local time = reported[known]
    if time then
      local priority = picker_activity_rank(known, time, now)
      if not state or priority < rank or (priority == rank and time > updated) then
        state, rank, updated = known, priority, time
      end
    end
  end
  return title or label, state, rank, updated, name, cwd
end

local function pane_inventory(floating)
  local host_id = call("server.status", {}).host_id
  if not host_id or host_id == "" then error("Could not identify this Rex host", 0) end

  local rows, targets, now = {}, {}, os.time()
  local function add(item, session_id, window_id, block_id, rank, updated)
    if #rows >= 2000 then error("Tabs & Panes exceeds Rex's 2,000-entry picker limit", 0) end
    rows[#rows + 1] = { item = item, rank = rank or 4, updated = rank and rank < 4 and updated or -math.huge,
      index = #rows + 1 }
    targets[item.id] = { session_id = session_id, window_id = window_id, block_id = block_id }
  end

  for _, session in ipairs(call("session.list", {}).sessions) do
    local view = call("session.view", { session_id = session.session_id })
    local session_name = picker_label(view.label) or picker_label(session.label) or session.session_id
    for index, window in ipairs(view.windows or {}) do
      local panes, has_other_host, has_picker = local_panes(window, host_id, floating)
      local tab = picker_label(window.label)
      if tab == "Window " .. window.window_id:sub(-8) then tab = nil end
      if #panes == 0 then
        if not has_other_host and not has_picker then
          add({ id = window.window_id, title = tab or "Tab " .. index, subtitle = session_name, icon = "folder" },
            session.session_id, window.window_id)
        end
      else
        local info, focused_title = {}, nil
        for pane_index, block in ipairs(panes) do
          local title, state, rank, updated, command, cwd = pane_picker_info(session.session_id, block, now, floating)
          title = title or "Pane " .. pane_index
          info[pane_index] = { title = title, state = state, rank = rank, updated = updated, command = command, cwd = cwd }
          if block.block_id == window.focused_block_id then focused_title = title end
        end
        local path = session_name .. " / " .. (tab or focused_title or info[1].title)
        for pane_index, block in ipairs(panes) do
          local pane = info[pane_index]
          local item = { id = block.block_id, title = pane.title, subtitle = path,
            detail = picker_state_icons[pane.state], icon = "terminal" }
          if floating then item.preview = pane end
          add(item, session.session_id, window.window_id, block.block_id, pane.rank, pane.updated)
        end
      end
    end
  end

  table.sort(rows, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    if a.updated ~= b.updated then return a.updated > b.updated end
    return a.index < b.index
  end)
  local items = {}
  for _, row in ipairs(rows) do items[#items + 1] = row.item end
  return items, targets, host_id, now
end

local function validate_pane_target(target, host_id)
  local view = call("session.view", { session_id = target.session_id })
  for _, window in ipairs(view.windows or {}) do
    if window.window_id == target.window_id then
      local panes, has_other_host = local_panes(window, host_id)
      if target.block_id then
        for _, block in ipairs(panes) do
          if block.block_id == target.block_id then return end
        end
      elseif #panes == 0 and not has_other_host then
        return
      end
      break
    end
  end
  error("That tab or pane is no longer available on this machine", 0)
end

local function focus_pane_target(target)
  if target.block_id then
    call("session.focus_block", { session_id = target.session_id, block_id = target.block_id })
  else
    call("session.focus_window", { session_id = target.session_id, window_id = target.window_id })
  end
end

rex.action{
  name = "tabs_panes_picker",
  title = "Tabs & Panes: Switch…",
  description = "Find a pane or empty tab across sessions on this machine",
  run = function(ctx)
    require_local_client(ctx)
    local items, targets, host_id = pane_inventory()
    local item = pick("Tabs & Panes", "Filter by pane, tab, or session name", items)
    if not item then return end
    local target = targets[item.id]
    validate_pane_target(target, host_id)
    focus_pane_target(target)
    rex.client.queue("session.select", { session_id = target.session_id, window_id = target.window_id })
  end,
}
rex.bind("ctrl+b>t", "tabs_panes_picker")
rex.bind("ctrl+k", "tabs_panes_picker")

local activity_labels = { blocked = "Needs input", error = "Failed", working = "Working", done = "Done" }

local function report_age(updated, now)
  if not updated or updated == -math.huge then return "—" end
  local seconds = math.floor(now - updated)
  if seconds < -1 then return "Future" end
  if seconds < 60 then return "Just now" end
  if seconds < 3600 then return math.floor(seconds / 60) .. "m ago" end
  if seconds < 86400 then return math.floor(seconds / 3600) .. "h ago" end
  return math.floor(seconds / 86400) .. "d ago"
end

local function floating_row(item, current, now)
  local pane = item.preview or {}
  local rank = pane.rank or 4
  local activity = item.icon == "folder" and "Empty tab" or activity_labels[pane.state] or "No activity reported"
  return { id = item.id, group = rank == 1 and 1 or rank < 4 and 2 or 3,
    title = item.title, location = item.subtitle, badge = item.detail or "·", current = item.id == current,
    activity = activity, age = report_age(pane.updated, now), command = pane.command, directory = pane.cwd }
end

local config_dir = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.+)/[^/]+$")

-- Keep the app's input connection free while the popup reads from its PTY.

local floating_worker = [==[
  local job = rex.args
  local function call(method, args)
    local result, err = rex.call(method, args)
    if not result then error(err, 0) end
    return result
  end

  local origin = job.origin
  local server = call("server.status", {})
  if server.instance_id ~= job.instance_id then error("Floating picker reached a different Rex server", 0) end
  call("session.attach_all", { event_scope = "session" })

  -- Don't create the layer or its pipes until this worker has connected.
  local view = call("session.view", { session_id = origin.session_id })
  local ready
  for _, window in ipairs(view.windows or {}) do
    if window.window_id == origin.window_id and window.focused_block_id == origin.block_id then
      ready = true
      for _, layer in ipairs(window.layers or {}) do
        for _, block in ipairs(layer.blocks or {}) do
          if layer.kind == "floating" and block.label == job.popup_label then ready = false end
        end
      end
    end
  end
  if not ready then error("The source pane lost focus or already has a floating picker", 0) end

  local temp_root = os.getenv("TMPDIR") or "/tmp"
  local temp = rex.exec({ "/usr/bin/mktemp", "-d", temp_root .. "/rex-pane-picker.XXXXXXXX" }, { timeout = 3 })
  local dir = temp and temp.ok and temp.stdout:match("^(/[^%c]+)\n$")
  if not dir then error("Could not create private picker pipes", 0) end
  local layer
  local ok, target = pcall(function()
    local pipes = rex.exec({ "/usr/bin/mkfifo", dir .. "/rows", dir .. "/choice" }, { timeout = 3 })
    if not pipes or not pipes.ok then error("Could not open private picker pipes", 0) end
    layer = call("session.new_layer", {
      session_id = origin.session_id, window_id = origin.window_id,
      bounds = { 0.09, 0.125, 0.82, 0.75 }, focus = true,
      layout = rex.layout.block{
        flavor = "com.superlogical.terminal.shell", label = job.popup_label,
        options = { command = { job.rex_bin, "-S", job.endpoint, "--autostart=false", "--timeout", "3s",
          "do", job.inbox_script, "dir=" .. dir }, shell = "none", login = false, exit = { on_completion = false } },
      },
    })
    local result = rex.exec({ "/bin/sh", "-c", [=[
      exec 3<"$1/choice" || exit 2
      /bin/cat >"$1/rows" || exit 2
      exec /bin/cat <&3
    ]=], "rex-picker-pipes", dir }, { stdin = job.rows, timeout = 24 })
    if not result or not result.ok then error("Could not read floating picker result", 0) end
    if result.stdout == "" then return end
    local target = job.targets[result.stdout:match("^([^%c]+)\n$")]
    if not target then error("Floating picker returned no valid target", 0) end
    local view = rex.call("session.view", { session_id = target.session_id })
    for _, window in ipairs(view and view.windows or {}) do
      if window.window_id == target.window_id then
        local empty = true
        for _, layer in ipairs(window.layers or {}) do
          for _, block in ipairs(layer.blocks or {}) do
            empty = false
            if block.block_id == target.block_id and block.host_id == job.host_id
                and not (layer.kind == "floating" and block.label == job.popup_label) then
              return target
            end
          end
        end
        if not target.block_id and empty then return target end
      end
    end
    error("That tab or pane is no longer available on this machine", 0)
  end)
  local closed, close_error
  if layer then
    closed, close_error = rex.call("session.close_layer", { session_id = origin.session_id, layer_id = layer.layer_id })
  end
  os.remove(dir .. "/rows")
  os.remove(dir .. "/choice")
  os.remove(dir)
  if not ok then error(target, 0) end
  if not target then return end
  if not closed then error(close_error, 0) end

  -- Closing the focused layer restores the origin. Jump only after that.
  if target.block_id then
    call("session.focus_block", { session_id = target.session_id, block_id = target.block_id })
  else
    call("session.focus_window", { session_id = target.session_id, window_id = target.window_id })
  end
  if target.session_id ~= origin.session_id or target.window_id ~= origin.window_id then
    call("client.perform", { client_id = job.client_id, action = "session.select", timeout_ms = 3000,
      args = { session_id = target.session_id, window_id = target.window_id } })
  end
]==]

rex.action{
  name = "tabs_panes_floating_preview",
  title = "Tabs & Panes: Floating Preview…",
  description = "Attention inbox for local panes and report ages (screen preview unavailable)",
  run = function(ctx)
    require_local_client(ctx)
    if not ctx.session_id or not ctx.block_id then error("Open this action from a local pane", 0) end
    local inbox_script = absolute(config_dir) and config_dir .. "/attention-inbox.lua"
    if not inbox_script or not exec({ "/bin/test", "-r", inbox_script }) then
      error("Install attention-inbox.lua beside the Rex init.lua", 0)
    end
    local server = call("server.status", {})
    local endpoint
    for _, listener in ipairs(server.listeners or {}) do
      if listener.transport == "unix" and listener.endpoint:match("^unix:///") then
        endpoint = listener.endpoint
        break
      end
    end
    -- Linux ps reports only the short command name, not the executable path.
    local rex_bin
    if server.pid then
      local pid = tostring(server.pid)
      local command = server_os() == "Linux" and { "/usr/bin/readlink", "/proc/" .. pid .. "/exe" }
        or { "/bin/ps", "-ww", "-p", pid, "-o", "comm=" }
      rex_bin = one_path(exec(command))
    end
    if not endpoint or not rex_bin or not server.instance_id or server.instance_id == "" then
      error("Could not locate this local Rex server and CLI", 0)
    end
    local items, targets, host_id, now = pane_inventory(true)
    local origin = targets[ctx.block_id]
    if not origin or origin.session_id ~= ctx.session_id then error("The source pane is no longer available", 0) end
    local rows = {}
    for _, item in ipairs(items) do
      rows[#rows + 1] = floating_row(item, ctx.block_id, now)
    end

    local input = assert(rex.json.encode({ rows = assert(rex.json.encode(rows)), targets = targets,
      origin = origin, client_id = ctx.client_id, host_id = host_id, instance_id = server.instance_id,
      popup_label = floating_picker_label, rex_bin = rex_bin, endpoint = endpoint, inbox_script = inbox_script }))
    local worker = assert(rex.exec.start({ rex_bin, "-S", endpoint, "--autostart=false", "--timeout", "5s",
      "do", "-e", floating_worker, "--args", "-" }, { stdin = true, detach = true, timeout = 40 }))
    local sent, err = worker:write(input)
    if not sent then worker:kill(); error(err, 0) end
    worker:close_stdin()
  end,
}
rex.bind("ctrl+b>shift+t", "tabs_panes_floating_preview")

local function foreground(session, block)
  local result = rex.call("block.method", { session_id = session, block_id = block, method = "process" })
  return result and result.foreground
end

local function matching_block(session, matches)
  local blocks = call("session.list_blocks", { session_id = session }).blocks or {}
  for _, block in ipairs(blocks) do
    if block.creator_name == terminal and block.window_id and block.placement == "placed" then
      local process = foreground(session, block.block_id)
      if process and absolute(process.cwd) and matches(process) then return block.block_id end
    end
  end
end

local function shell(dir, command, label, jj)
  local options = { cwd = dir }
  if command then
    options.command = command
    options.shell = "none"
    options.login = false
    options.path_prepend = server_os() == "Linux" and { jj:match("^(.+)/[^/]+$") } or brew_bins
  end
  return rex.layout.block{ flavor = terminal .. ".shell", label = label, options = options }
end

local function pi_shell(dir)
  return rex.layout.block{
    flavor = terminal .. ".shell", label = "Pi",
    options = { cwd = dir, command = { tool("pi") }, interactive = true },
  }
end

local function create_session(label, window, layout)
  local created = call("session.create", {
    label = short_label(label),
    initial_windows = {{ window_label = window, layout = layout }},
  })
  rex.client.queue("session.select", { session_id = created.session_id })
end

local function project_paths()
  local roots = exec({ tool("ghq"), "root", "--all" })
  local source = physical(one_path(exec({ tool("chezmoi"), "source-path" })))
  if not roots or not source then error("Could not find ghq roots and the chezmoi source", 0) end
  local argv = { "/bin/sh", "-c", [=[
    unset CDPATH
    # Only ghq's host/owner/repo layout; a recursive walk can stall on unrelated trees.
    for root do
      for dir in "$root"/*/*/*; do
        if [ -d "$dir" ] && { [ -e "$dir/.git" ] || [ -e "$dir/.jj" ]; }; then
          (cd -P -- "$dir" && pwd -P) || exit 1
        fi
      done
    done
  ]=], "rex-projects" }
  for root in roots:gmatch("[^\n]+") do
    if absolute(root) then argv[#argv + 1] = root end
  end
  local projects = exec(argv)
  if not projects then error("Could not list checkouts in ghq roots", 0) end
  local items, seen = {}, {}
  local function add(path, title)
    if #items < 2000 and absolute(path) and not seen[path] then
      items[#items + 1] = { id = path, title = title, subtitle = path, icon = "folder" }
      seen[path] = true
    end
  end
  add(source, "Dotfiles · " .. basename(source))
  for path in projects:gmatch("[^\n]+") do add(path, basename(path)) end
  return items
end

local function choose_project(title)
  local item = pick(title, "Filter ghq projects or dotfiles", project_paths())
  if not item then return end
  local dir = physical(item.id)
  if dir ~= item.id then error("The project directory moved or is unavailable", 0) end
  return dir
end

local function inside_project(cwd, root)
  if cwd == root then return true end
  if cwd:sub(1, #root + 1) ~= root .. "/" then return false end
  -- A checkout/workspace nested inside this one belongs to itself.
  return exec({ "/bin/sh", "-c", [=[
    dir=$1 root=$2
    while [ "$dir" != "$root" ]; do
      for marker in "$dir/.git" "$dir/.jj"; do
        if [ -e "$marker" ] || [ -L "$marker" ]; then exit 1; fi
      done
      dir=${dir%/*}
    done
  ]=], "rex-project-owner", cwd, root }) ~= nil
end

rex.action{
  name = "project_picker",
  title = "Projects: Open or Switch…",
  description = "Find a checkout in the configured ghq roots or open the dotfiles source",
  run = function(ctx)
    require_local_client(ctx)
    local dir = choose_project("Projects")
    if not dir then return end
    local function focus(session)
      local block = matching_block(session, function(process) return inside_project(process.cwd, dir) end)
      if not block then return false end
      call("session.focus_block", { session_id = session, block_id = block })
      rex.client.queue("session.select", { session_id = session })
      return true
    end
    if ctx.session_id and focus(ctx.session_id) then return end
    -- Cross-session methods require an attachment on this call's connection.
    local inventory = call("session.attach_all", { event_scope = "session" })
    for _, session in ipairs(inventory.sessions or {}) do
      if session.session_id ~= ctx.session_id and focus(session.session_id) then return end
    end
    if physical(dir) ~= dir then error("The project directory changed", 0) end
    create_session(basename(dir), "Terminal", shell(dir))
  end,
}
rex.bind("ctrl+b>f", "project_picker")

local function jj_query(jj, dir, ...)
  return exec({ jj, "--no-pager", "--color=never", "--ignore-working-copy", ... }, dir)
end

local function jj_workspaces(jj, dir)
  local output = jj_query(jj, dir, "workspace", "list", "-T", [=[json(name) ++ "\t" ++ json(root) ++ "\n"]=])
  if not output then error("Could not list jj workspaces in the selected pane's directory", 0) end
  local items = {}
  for line in output:gmatch("[^\n]+") do
    local name_json, root_json = line:match("^([^\t]+)\t([^\t]+)$")
    if name_json and #items < 2000 then
      local name, root = rex.json.decode(name_json), rex.json.decode(root_json)
      if type(name) == "string" and not name:find("%c") and absolute(root) then
        items[#items + 1] = { id = tostring(#items + 1), title = name, subtitle = root, icon = "folder" }
      end
    end
  end
  return items
end

local function jj_store(root)
  if not root then return end
  return one_path(exec({ "/bin/sh", "-c", [=[
    unset CDPATH
    repo=$1/.jj/repo
    if [ -f "$repo" ]; then
      ref=$( /bin/cat "$repo" ) || exit 1
      case "$ref" in /*) repo=$ref ;; *) repo=$1/.jj/$ref ;; esac
    fi
    cd -P -- "$repo" && pwd -P
  ]=], "rex-jj-store", root }))
end

rex.action{
  name = "jj_workspace_picker",
  title = "jj: Open Workspace…",
  description = "Find a registered workspace and open or focus jjui in the current Rex session",
  run = function(ctx)
    require_local_client(ctx)
    local process = ctx.block_id and ctx.session_id and foreground(ctx.session_id, ctx.block_id)
    local cwd = process and physical(process.cwd)
    if not cwd then error("Open this action from a terminal in a jj workspace", 0) end
    local jj, jjui = tool("jj"), tool("jjui")
    local root = physical(one_path(jj_query(jj, cwd, "workspace", "root")))
    local store = jj_store(root)
    if not store or not inside_project(cwd, root) then error("The selected pane is not in a jj workspace", 0) end
    local item = pick("jj", "Filter workspaces by name or path", jj_workspaces(jj, cwd))
    if not item then return end
    local dir = physical(item.subtitle)
    local fresh = false
    for _, candidate in ipairs(jj_workspaces(jj, cwd)) do
      if candidate.title == item.title and candidate.subtitle == item.subtitle then fresh = true; break end
    end
    if not fresh or dir ~= item.subtitle or jj_store(root) ~= store or jj_store(dir) ~= store or
        physical(one_path(jj_query(jj, dir, "workspace", "root"))) ~= dir then
      error("The jj workspace moved, was removed, or is unavailable", 0)
    end
    local block = matching_block(ctx.session_id, function(current)
      return current.cwd == dir and absolute(current.path) and
        exec({ "/bin/test", current.path, "-ef", jjui }) ~= nil
    end)
    if block then
      call("session.focus_block", { session_id = ctx.session_id, block_id = block })
      return
    end
    call("session.new_window", {
      session_id = ctx.session_id,
      window_label = short_label("jj · " .. item.title),
      layout = shell(dir, { jjui, "--period", "0", dir }, "jjui", jj),
    })
  end,
}
rex.bind("ctrl+b>j", "jj_workspace_picker")

rex.action{
  name = "workspace_start",
  title = "Workspace: Start…",
  description = "Preview and launch a preset in a new Rex session",
  run = function(ctx)
    require_local_client(ctx)
    local dir = choose_project("Checkout")
    if not dir then return end
    local preset = pick("Layout", "Launch in " .. basename(dir), {
      { id = "shell", title = "Shell", subtitle = "One terminal · " .. dir, icon = "terminal" },
      { id = "pi-shell", title = "Pi + Shell", subtitle = "Two panes in one tab · " .. dir, icon = "terminal" },
      { id = "pi-jjui", title = "Pi + jjui", subtitle = "Two panes in one tab · jj checkout required", icon = "terminal" },
    })
    if not preset then return end
    local layout = shell(dir)
    if preset.id ~= "shell" then
      local right = layout
      if preset.id == "pi-jjui" then
        local jj, jjui = tool("jj"), tool("jjui")
        local root = one_path(jj_query(jj, dir, "workspace", "root"))
        if not root or physical(root) ~= dir then error("Pi + jjui needs a jj workspace root", 0) end
        right = shell(dir, { jjui, "--period", "0", dir }, "jjui", jj)
      end
      layout = rex.layout.horizontal(0.65, pi_shell(dir), right)
    end
    if physical(dir) ~= dir then error("The checkout directory changed", 0) end
    create_session(basename(dir), preset.title, layout)
  end,
}
rex.bind("ctrl+b>o", "workspace_start")

rex.action{
  name = "pi_new_tab",
  title = "Pi: New Tab",
  description = "Start a fresh Pi conversation beside the current tab",
  run = function(ctx)
    require_local_client(ctx)
    local process = ctx.block_id and ctx.session_id and foreground(ctx.session_id, ctx.block_id)
    local dir = process and physical(process.cwd)
    if not dir then error("Open a Pi tab from a terminal with a working directory", 0) end
    local tab = call("session.new_window", {
      session_id = ctx.session_id,
      focus = true,
      layout = pi_shell(dir),
    })
    rex.client.queue("session.select", { session_id = ctx.session_id, window_id = tab.window_id })
  end,
}
rex.bind("ctrl+b>i", "pi_new_tab")
