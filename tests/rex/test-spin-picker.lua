local config = arg[1] or "dot_config/rex/init.lua"
local action, picker, queued, calls, bindings
local inventory, projects, projects_after_pick, chosen, directory

local function reset()
  picker, queued, calls, bindings = nil, {}, {}, {}
  inventory = { { session_id = "session:existing", label = "Existing" } }
  projects = "Owner/repo name\nOther/duplicate\nOther/duplicate\nNo projects found.\n"
  projects_after_pick = nil
  directory = "/tmp/spin projects/host/Owner/repo name\n"
  rex = {
    bind = function(key, name) bindings[key] = name end,
    action = function(spec) if spec.name == "spin_project_picker" then action = spec.run end end,
    exec = function(argv, opts)
      assert(opts.timeout and opts.timeout <= 5, "unbounded Spin command")
      if argv[1] == "spin" then return nil, "executable file not found (Rex app PATH)" end
      if argv[4] == "rex-spin" then
        assert(argv[1] == "/bin/sh" and argv[2] == "-c" and argv[3]:find("/shims/spin", 1, true))
        assert(argv[3]:find("MISE_AUTO_INSTALL=0", 1, true), "picker must not install a tool")
        argv = { "spin", table.unpack(argv, 5) }
      end
      calls[#calls + 1] = argv
      if argv[1] == "spin" and argv[2] == "list" then
        assert(argv[3] == "--format" and argv[4] == "plain")
        return { ok = true, stdout = projects }
      end
      if argv[1] == "spin" and argv[2] == "go" then
        assert(argv[3] == "--" and argv[4] == "Owner/repo name")
        return { ok = true, stdout = directory }
      end
      assert(argv[1] == "/bin/test" and argv[2] == "-d" and argv[3] == directory:sub(1, -2))
      return { ok = true }
    end,
    call = function(method, args)
      if method == "session.list" then return { sessions = inventory } end
      assert(method == "session.create")
      calls[#calls + 1] = method
      assert(args.label == "Owner/repo name")
      local terminal = args.initial_windows[1].layout
      assert(terminal.flavor == "com.superlogical.terminal.shell")
      assert(terminal.options.cwd == directory:sub(1, -2))
      assert(not terminal.options.command, "do not start project services")
      return { session_id = "session:new" }
    end,
    layout = { block = function(spec) return spec end },
    ui = { pick = function(spec)
      picker = spec
      if projects_after_pick ~= nil then projects = projects_after_pick end
      return chosen
    end },
    client = { queue = function(name, args) queued[#queued + 1] = { name, args.session_id } end },
  }
  assert(loadfile(config))()
  assert(type(action) == "function", "Spin action is not registered")
  assert(bindings["ctrl+b>p"] == "spin_project_picker")
end

local function run(choice)
  chosen = choice
  action({ client_id = "client:local" })
end

reset()
run("session:existing")
assert(#picker.items == 2, "duplicates and non-project lines must not be selectable")
assert(picker.title == "Spin")
assert(picker.items[1].detail == "switch" and picker.items[2].detail == "new")
assert(picker.items[2].title == "Owner/repo name", "keep the full project name searchable")
assert(#calls == 1, "switch must not resolve or create a project")
assert(#queued == 1 and queued[1][1] == "session.select" and queued[1][2] == "session:existing")

reset()
run("project:Owner/repo name")
assert(calls[#calls] == "session.create")
assert(#queued == 1 and queued[1][2] == "session:new")

reset()
run(nil)
assert(#calls == 1 and #queued == 0, "cancel must not change anything")

reset()
chosen = "session:unknown"
assert(not pcall(action, { client_id = "client:local" }))
assert(#queued == 0)

reset()
projects_after_pick = "Other/repo\n"
chosen = "project:Owner/repo name"
assert(not pcall(action, { client_id = "client:local" }))
assert(#queued == 0 and calls[#calls][2] == "list", "a removed project must not be resolved")

reset()
directory = "/tmp/host/Owner/renamed\n"
chosen = "project:Owner/repo name"
assert(not pcall(action, { client_id = "client:local" }))
assert(#queued == 0 and calls[#calls][2] == "go", "a fuzzy result must not create a session")

reset()
local ok = pcall(action, {})
assert(not ok and #calls == 0 and #queued == 0, "no action without an invoking client")

print("Spin picker: switch, create, cancel, stale selection, ambiguous projects, and client safety passed")
