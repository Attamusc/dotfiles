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

local function tool(name)
  local dirs = brew_bins
  if name == "pi" then dirs = { assert(os.getenv("HOME")) .. "/.local/bin" } end
  for _, dir in ipairs(dirs) do
    local path = dir .. "/" .. name
    if exec({ "/bin/test", "-x", path }) then return path end
  end
  error(name .. " is not installed on this Rex server", 0)
end

local function absolute(path)
  return type(path) == "string" and path:sub(1, 1) == "/" and not path:find("%c")
end

local function one_path(output)
  local path = output and output:gsub("\n$", "")
  if absolute(path) then return path end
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

local function shell(dir, command, label)
  local options = { cwd = dir }
  if command then
    options.command = command
    options.shell = "none"
    options.login = false
    options.path_prepend = brew_bins
  end
  return rex.layout.block{ flavor = terminal .. ".shell", label = label, options = options }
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
      layout = shell(dir, { jjui, "--period", "0", dir }, "jjui"),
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
      local pi, right = tool("pi"), layout
      if preset.id == "pi-jjui" then
        local jj, jjui = tool("jj"), tool("jjui")
        local root = one_path(jj_query(jj, dir, "workspace", "root"))
        if not root or physical(root) ~= dir then error("Pi + jjui needs a jj workspace root", 0) end
        right = shell(dir, { jjui, "--period", "0", dir }, "jjui")
      end
      layout = rex.layout.horizontal(0.65, shell(dir, { pi }, "Pi"), right)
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
      layout = shell(dir, { tool("pi") }, "Pi"),
    })
    rex.client.queue("session.select", { session_id = ctx.session_id, window_id = tab.window_id })
  end,
}
rex.bind("ctrl+b>i", "pi_new_tab")
