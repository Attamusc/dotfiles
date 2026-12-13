local inbox = dofile(arg[1] or "dot_config/rex/attention-inbox.lua")

local function row(id, group, title, location, age)
  return { id = id, group = group, title = title, location = location, age = age,
    badge = group == 1 and "?" or "·", activity = group == 1 and "Needs input" or "No activity reported" }
end

local rows = {
  row("one", 1, "検索 deploy", "Backend / Rollout", "2m ago"),
  row("two", 2, "Docs checks", "Docs / Preview", "7m ago"),
  row("three", 3, "é é é Shell", "Backend / Rollout", "—"),
}
rows[1].command, rows[1].directory = "pi", "~/src/api"
rows[3].current = true

local function clean(line)
  return (line:gsub("\27%[[0-9;]*[mG]", " "))
end

local result = inbox.filter(rows, "BACKEND rollout")
assert(#result == 2 and result[1] == rows[1] and result[2] == rows[3], "filter preserves incoming activity order")
assert(#inbox.filter(rows, "[") == 0, "search uses literal text")
local display = inbox.frame(result, 1, 80, 14, "BACKEND rollout", 1)
local text = clean(table.concat(display, "\n"))
assert(text:find("Needs attention", 1, true) and text:find("Other panes", 1, true))
assert(not text:find("Recent & running", 1, true) and not text:find("Session / tab", 1, true))
assert(text:find("Needs input · pi in ~/src/api", 1, true))
assert(display[4]:find("\27[75G", 1, true), "age is anchored at the right edge even with a wide title")
assert(text:find("●", 1, true) and not text:find("three", 1, true))

local narrow = inbox.frame(result, 1, 25, 8, "", 1)
assert(narrow[4]:find("\27[20G", 1, true), "narrow popup still shows age")
assert(not narrow[4]:find("Backend", 1, true), "hide row location before crowding the age")
assert(#inbox.frame({}, 1, 14, 5, "", 1) == 1, "very small terminal clips safely")
local empty = inbox.frame({}, 1, 40, 8, "nothing", 1)
assert(clean(empty[3]):find("No matching panes", 1, true))

local scrolled, top = inbox.frame(rows, 3, 80, 6, "", 1)
assert(top == 5 and clean(scrolled[4]):find("Shell", 1, true), "last selected pane stays visible across sections")
print("PASS: literal filtering, activity groups, age alignment, detail strip, and narrow/scroll layouts")
