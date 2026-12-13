local config = arg[1] or "dot_config/rex/init.lua"
local action, bindings, views, picker, selected, on_pick, mutations, queued, reports, exits
local clock = 1735732800 -- 2025-01-01T12:00:00Z

local function block(id, host, label)
  return { block_id = "block:" .. id, host_id = host, label = label, creator_name = "com.superlogical.terminal" }
end

local function window(id, label, focused, ...)
  return { window_id = "window:" .. id, label = label, focused_block_id = focused,
    layers = { { blocks = { ... } } } }
end

local function reset()
  bindings, mutations, queued, picker, on_pick = {}, {}, {}, nil, nil
  reports = { a = { { state = "idle" }, { state = "working", id = "child" } },
    b = { { state = "working" }, { state = "blocked", id = "child" } } }
  exits = { floating = 0 }
  views = {
    ["session:a"] = { label = "Work", windows = {
      window("0123abcd", "Window 0123abcd", "block:a", block("a", "local", "Shell")),
      window("remote", "Foreign tab", "block:remote", block("remote", "foreign", "Remote shell")),
      window("empty", nil, nil),
    } },
    ["session:b"] = { label = "Other\nwork", windows = {
      window("b", "Editor", "block:foreign", block("foreign", "foreign", "Remote shell"),
        block("b", "local", "Shell"), block("unknown", nil, "Unknown host")),
    } },
  }
  views["session:b"].windows[1].layers[2] = { blocks = { block("floating", "local", "Floating") } }
  rex = {
    bind = function(key, name) bindings[key] = name end,
    action = function(spec) if spec.name == "tabs_panes_picker" then action = spec.run end end,
    call = function(method, args)
      if method == "server.status" then return { host_id = "local" } end
      if method == "session.list" then return { sessions = { { session_id = "session:a" }, { session_id = "session:b" } } } end
      if method == "session.view" then return assert(views[args.session_id]) end
      if method == "block.method" then
        local id = args.block_id
        local key = id:match("^block:(.+)$")
        assert(key ~= "foreign" and key ~= "remote" and key ~= "unknown", "never read foreign pane metadata")
        if args.method == "program_status" then return { records = reports[key] or {} } end
        if args.method == "title" then
          if id == "block:a" then return { title = "Named Pi session\n", owner = { name = "pi" } } end
          if id == "block:floating" then return { title = "~/logs", owner = { name = "zsh" } } end
          return {}
        end
        assert(args.method == "process")
        local process = { foreground = { name = "zsh", cwd = "/home/test/project" }, home = "/home/test" }
        if exits[key] then process.last_exit = { exit_code = exits[key] } end
        return process
      end
      assert(method == "session.focus_block" or method == "session.focus_window", method)
      mutations[#mutations + 1] = { method, args }
      return {}
    end,
    ui = { pick = function(spec)
      assert(spec.title == "Tabs & Panes")
      picker = spec
      if on_pick then on_pick() end
      return selected
    end },
    client = { queue = function(name, args)
      assert(name == "session.select")
      queued[#queued + 1] = args
    end },
  }
  assert(loadfile(config, "t", setmetatable({ os = { time = function() return clock end } }, { __index = _G })))()
  assert(bindings["ctrl+b>t"] == "tabs_panes_picker")
  assert(bindings["ctrl+k"] == "tabs_panes_picker")
  assert(bindings["ctrl+b>shift+t"] == "tabs_panes_floating_preview")
end

local function run(id)
  selected = id
  action({ client_id = "client:local", session_id = "session:a" })
end

reset()
run("block:floating")
local by_id = {}
for _, item in ipairs(picker.items) do assert(not by_id[item.id]); by_id[item.id] = item end
assert(#picker.items == 4)
assert(not by_id["window:0123abcd"] and not by_id["window:b"], "tabs with panes have no separate row")
assert(not by_id["window:remote"] and not by_id["block:foreign"] and not by_id["block:unknown"])
assert(by_id["block:a"].title == "Named Pi session", "live program title beats the generic label")
assert(by_id["block:a"].subtitle == "Work / Named Pi session", "auto tab title follows its pane")
assert(by_id["block:b"].title == "zsh ~/project", "missing title uses the foreground command and directory")
assert(by_id["block:b"].subtitle == "Other work / Editor")
assert(by_id["block:floating"].title == "zsh ~/logs", "path-only shell title includes the shell name")
assert(by_id["block:a"].detail == "•••", "child activity beats idle root")
assert(by_id["block:b"].detail == "?")
assert(by_id["block:floating"].detail == "✓")
assert(by_id["window:empty"].icon == "folder" and not by_id["window:empty"].detail)
assert(#mutations == 1 and mutations[1][2].block_id == "block:floating")
assert(#queued == 1 and queued[1].session_id == "session:b" and queued[1].window_id == "window:b")

reset()
reports.a = { { state = "idle" } }
reports.b = { { state = "working" } }
reports.floating = { { state = "working" } }
exits.floating = nil
run(nil)
for _, item in ipairs(picker.items) do
  if item.id == "block:a" then assert(item.detail == nil, "idle shells have no badge") end
  if item.id == "block:b" or item.id == "block:floating" then assert(item.detail == "•••") end
end

reset()
exits.floating = 7
run(nil)
for _, item in ipairs(picker.items) do
  if item.id == "block:floating" then assert(item.detail == "!") end
end

reset()
run("window:empty")
assert(#mutations == 1 and mutations[1][1] == "session.focus_window" and mutations[1][2].window_id == "window:empty")
assert(#queued == 1 and queued[1].window_id == "window:empty")

reset()
on_pick = function() views["session:a"].windows[3].layers[1].blocks[1] = block("new", "local", "New shell") end
local still_empty, changed = pcall(run, "window:empty")
assert(not still_empty and changed:find("no longer available", 1, true))
assert(#mutations == 0 and #queued == 0)

reset()
run(nil)
assert(#mutations == 0 and #queued == 0)
assert(not pcall(action, { client_id = "client:local", server = "remote" }))
assert(not pcall(action, {}))
assert(#mutations == 0 and #queued == 0)

reset()
on_pick = function() views["session:b"].windows[1].layers[1].blocks[2].host_id = "foreign" end
local ok, stale = pcall(run, "block:b")
assert(not ok and stale:find("no longer available", 1, true))
assert(#mutations == 0 and #queued == 0)

reset()
local function report(state, timestamp)
  return { state = state, updated_at = timestamp }
end
local function activity_window(key, ...)
  return window(key, key, "block:" .. key, block(key, "local", key), ...)
end
views["session:a"].windows = {
  activity_window("old"), activity_window("working"), activity_window("idle"),
  activity_window("recent"), activity_window("blocked"), activity_window("newer_working"),
  activity_window("untimed_exit"),
}
views["session:b"].windows = {
  activity_window("error", block("other", "local", "Other split")), activity_window("boundary"),
  activity_window("newest_done"), activity_window("future"), activity_window("after_cutoff"),
}
reports = {
  old = { report("done", "2025-01-01T11:29:59.95Z") },
  working = { report("working", "2025-01-01T12:59:30+01:00") },
  newer_working = { report("working", "2025-01-01T11:59:30.1Z") },
  idle = { report("idle", "2025-01-01T11:59:50Z") },
  recent = { report("done", "2025-01-01T07:00:00.2-05:00"), report("working", "2025-01-01T11:59:59Z") },
  -- A same-priority error can be newer than a blocked record in the same pane.
  blocked = { report("blocked", "2025-01-01T11:35:00Z"), report("error", "2025-01-01T11:44:00Z") },
  error = { report("blocked", "2025-01-01T17:14:59.98+05:30"), report("error", "2025-01-01T17:15:00+05:30") },
  other = { report("working", "2025-01-01T11:59:59Z") },
  boundary = { report("done", "2025-01-01T11:30:00Z") },
  newest_done = { report("done", "2025-01-01T13:00:00.3+01:00") },
  future = { report("done", "2025-01-01T12:01:00Z") },
  after_cutoff = { report("done", "2025-01-01T11:30:00.1Z") },
}
exits = { untimed_exit = 0 }
run(nil)
local order = {}
for _, item in ipairs(picker.items) do order[#order + 1] = item.id end
assert(table.concat(order, ",") == table.concat({
  "block:error", "block:blocked", "block:newest_done", "block:recent",
  "block:after_cutoff", "block:boundary", "block:other", "block:newer_working", "block:working",
  "block:old", "block:idle", "block:untimed_exit", "block:future",
}, ","), table.concat(order, ","))
assert(#mutations == 0 and #queued == 0)

print("PASS: one row per pane, empty tabs, titles, badges, individual activity ordering, cancel, and stale/foreign targets")
