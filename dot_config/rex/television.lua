-- Standalone rex do script. No init.lua registration or active-client lookup.
local job = rex.args
local sid, origin = rex.session_id, rex.block_id
assert(origin and origin == job.block and sid, 'Missing Rex origin')
assert(job.channel == 'files' or job.channel == 'text', 'Unsupported channel')
assert(job.cwd:sub(1, 1) == '/', 'Expected absolute cwd')

local function call(method, args)
  args.session_id = sid
  local result, err = rex.call(method, args)
  if not result then error(err, 0) end
  return result
end

local function window()
  local view = call('session.view', {})
  for _, w in ipairs(view.windows) do
    if w.window_id == view.active_window_id then return w end
  end
  error('No active window')
end

local function exec(argv)
  local result = rex.exec(argv, { timeout = 2 })
  assert(result and result.ok, 'Failed to run ' .. argv[1])
  return (result.stdout:gsub('\n$', ''))
end

local function valid(path, line, text)
  if path == '' or path:match('^/') or ('/' .. path .. '/'):find('/../', 1, true) then return false end
  local file = job.cwd .. '/' .. path
  local check = rex.exec({'/bin/test', '-f', file}, {timeout = 1})
  if not check or not check.ok then return false end
  if not line then return true end
  local result = rex.exec({'/usr/bin/awk', '-v', 'n=' .. line,
    'NR == n { print; exit }', file}, {timeout = 2})
  return result and result.ok and result.stdout == text .. '\n'
end

local function selection(row)
  assert(#row <= 65536 and not row:find('[%z\r\n]'), 'Expected one bounded selection')
  if job.channel == 'files' then
    assert(valid(row), 'Unknown file')
    return {status = 'selected', path = row}
  end
  -- Both the path and the matched text may themselves contain :digits:.
  local choice, start = nil, 1
  for _ = 1, 16 do
    local a, b, n = row:find(':([1-9]%d*):', start)
    if not a then return assert(choice, 'Unknown text match') end
    local path, text = row:sub(1, a - 1), row:sub(b + 1)
    if valid(path, n, text) then
      assert(not choice, 'Ambiguous text match')
      choice = {status = 'selected', path = path, line = tonumber(n), text = text}
    end
    start = b
  end
  error('Too many possible line numbers')
end

-- The terminal has a PTY, not a separate stdout reply. Publish only after tv exits.
-- If the CLI disappears, let the terminal exit and Rex remove its own layer.
local popup = [=[
  dir=$1 owner=$2; shift 2
  (
    while kill -0 "$owner" 2>/dev/null; do /bin/sleep 1; done
    /bin/rm -f "$dir/out" "$dir/code"
    /bin/rmdir "$dir"
    kill -TERM "$$"
  ) &
  guard=$!
  trap 'kill "$guard" ${child:-} 2>/dev/null; exit 0' HUP TERM
  ulimit -f 256
  "$@" </dev/tty >"$dir/out" &
  child=$!
  wait "$child"
  printf '%s\n' "$?" >"$dir/code"
  kill "$guard" 2>/dev/null
]=]

local bounds = {0.1, 0.125, 0.8, 0.75}
local size = call('block.method', {block_id = origin, method = 'size'})
local tv = exec({'/usr/bin/which', 'tv'})
assert(tv:match('^/[^%c]+$'), 'Expected absolute tv path')
local owner = exec({'/bin/sh', '-c', 'echo $PPID'})
local dir = exec({'/usr/bin/mktemp', '-d', '/tmp/rex-tv.XXXXXXXX'})
local layer
local function pick()
  local command = {'/bin/sh', '-c', popup, 'tv-popup', dir, owner, tv, job.channel,
    '--no-remote', '--keybindings', 'enter="confirm_selection"', '--source-output', '{strip_ansi}'}
  local w = window()
  assert(w.focused_block_id == origin, 'Origin lost focus')
  layer = call('session.new_layer', {
    window_id = w.window_id, bounds = bounds, focus = true,
    layout = rex.layout.block{
      flavor = 'com.superlogical.terminal.shell', label = 'Television',
      options = {
        command = command, cwd = job.cwd, env = {PATH = os.getenv('PATH')},
        shell = 'none', login = false, exit = {on_completion = true, quick_exit_threshold_ms = 0},
        size = {columns = math.max(1, math.floor(size.columns * bounds[3])),
                rows = math.max(1, math.floor(size.rows * bounds[4]))},
      },
    },
  })
  local deadline = os.time() + 30
  local ticks = 0
  repeat
    rex.sleep(0.05)
    ticks = ticks + 1
    if ticks % 8 == 0 then
      local current = window()
      local found = false
      for _, l in ipairs(current.layers) do
        for _, b in ipairs(l.blocks) do found = found or b.block_id == origin end
      end
      assert(found and current.window_id == w.window_id, 'Origin closed or inactive')
      if current.focused_block_id ~= layer.block_ids[1] then
        -- A normal exit also closes the layer, after publishing its status.
        local status = io.open(dir .. '/code', 'r')
        assert(status, 'Picker lost focus')
        status:close()
      end
    end
    local f = io.open(dir .. '/code', 'r')
    if f then
      local code = tonumber(f:read('*l'))
      f:close()
      if code then
        if code == 130 then return {status = 'cancelled'} end
        assert(code == 0, 'Television exited ' .. code)
        local output = assert(io.open(dir .. '/out', 'rb'))
        local row = output:read(65538) or ''
        output:close()
        if row == '' then return {status = 'cancelled'} end
        return selection((row:gsub('\n$', '')))
      end
    end
  until os.time() >= deadline
  error('Television timed out')
end

local ok, result = pcall(pick)
if layer then rex.call('session.close_layer', {session_id = sid, layer_id = layer.layer_id}) end
os.remove(dir .. '/code')
os.remove(dir .. '/out')
os.remove(dir)
if not ok then error(result, 0) end
assert(window().focused_block_id == origin, 'Origin lost focus')
return result
