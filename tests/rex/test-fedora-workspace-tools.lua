-- Drive the actual Pi + jjui action with a simulated Fedora Rex Server.
local home = assert(os.getenv('HOME'))
local checkout = '/work/one checkout'
local tools = { ghq = '/mise/ghq/bin/ghq', jj = '/mise/jj/bin/jj', jjui = '/mise/jjui/bin/jjui' }
local actions, created, probes = {}, nil, 0
local function ok(stdout) return { ok = true, stdout = stdout or '' } end
rex = {
  bind = function() end,
  action = function(action) actions[action.name] = action.run end,
  ui = { pick = function(q) return q.title == 'Checkout' and checkout or 'pi-jjui' end },
  layout = { block = function(b) return b.options end, horizontal = function(_, left, right) return {left, right} end },
  client = { queue = function(method, args) assert(method == 'session.select' and args.session_id == 'fixture') end },
  call = function(method, args)
    assert(method == 'session.create')
    created = args.initial_windows[1].layout
    return { session_id = 'fixture' }
  end,
  exec = function(argv, opts)
    probes = probes + 1
    if argv[1] == '/usr/bin/uname' then return ok('Linux\n') end
    if argv[1] == '/bin/test' and argv[2] == '-x' then
      for _, path in pairs(tools) do if path == argv[3] then return ok() end end
      return { ok = argv[3] == home .. '/.local/bin/pi' or argv[3] == '/usr/bin/chezmoi', stdout = '' }
    end
    if argv[1] == '/bin/sh' then
      if argv[4] == 'rex-mise' then
        assert(opts.cwd == home and argv[3]:find('MISE_OFFLINE=1', 1, true))
        assert(argv[3]:find('MISE_AUTO_INSTALL=0', 1, true) and argv[3]:find('mise" which', 1, true))
        return tools[argv[5]] and ok(tools[argv[5]] .. '\n') or {ok = false}
      end
      if argv[4] == 'rex-dir' then return ok(argv[5] .. '\n') end
      if argv[4] == 'rex-projects' then return ok(checkout .. '\n') end
    end
    if argv[1] == tools.ghq then return ok('/work\n') end
    if argv[1] == '/usr/bin/chezmoi' then return ok('/dotfiles\n') end
    if argv[1] == tools.jj then assert(opts.cwd == checkout); return ok(checkout .. '\n') end
    error('Unexpected command: ' .. table.concat(argv, ' '))
  end,
}
dofile(arg[1] or 'dot_config/rex/init.lua')
for _, name in ipairs({'project_picker', 'workspace_start', 'jj_workspace_picker', 'pi_new_tab',
                       'tabs_panes_picker', 'tabs_panes_floating_preview'}) do
  local success, err = pcall(actions[name], { client_id = 'fixture', server = 'fixture-remote' })
  assert(not success and tostring(err):find('from a local Rex session') and probes == 0 and not created, name)
end
print('PASS: all six local actions refuse remote contexts before tool discovery or session creation')
local ctx = { client_id = 'fixture' }
local workspace = actions.workspace_start
workspace(ctx)
assert(created[1].command[1] == home .. '/.local/bin/pi' and created[1].interactive)
assert(created[2].command[1] == tools.jjui and created[2].path_prepend[1] == '/mise/jj/bin')
assert(created[1].cwd == checkout and created[2].cwd == checkout)
created, tools.jjui = nil, nil
local success, err = pcall(workspace, ctx)
assert(not success and tostring(err):find('jjui') and not created)
print('PASS: Fedora workspace uses mise, DNF chezmoi and standalone Pi; missing jjui refuses launch')
