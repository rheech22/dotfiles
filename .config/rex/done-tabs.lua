-- The daemon owns completion records; the action owns acknowledgements.
-- Separate files keep a newly completed turn safe while another is being visited.
local M = {}
local dir = (os.getenv("HOME") or "") .. "/.local/state/rex"
local function read(name)
  local f = io.open(dir .. "/" .. name .. ".json", "r")
  if not f then return {} end
  local text = f:read("*a"); f:close()
  local value = rex.json.decode(text)
  return value or {}
end
local function write(name, value)
  local result = rex.exec({"mkdir", "-p", dir})
  if not result or not result.ok then error("Cannot create completion state directory") end
  local path = dir .. "/" .. name .. ".json"
  local tmp = path .. "." .. (tostring({}):match("0x%x+") or tostring(os.time())) .. ".tmp"
  local f = assert(io.open(tmp, "w"))
  assert(f:write(rex.json.encode(value))); f:close()
  assert(os.rename(tmp, path))
end

function M.record(session, block, window, state)
  local history = read("done-history")
  history.blocks = history.blocks or {}
  local previous = history.blocks[block]
  if state ~= "done" then
    if previous then history.blocks[block] = nil; write("done-history", history) end
    return
  end
  if previous then return end -- repeated reports of the same completed turn
  history.sequence = (history.sequence or 0) + 1
  history.blocks[block] = {session = session, window = window, sequence = history.sequence}
  write("done-history", history)
end

-- Keep the current traversal stable. New completions join the following batch.
function M.choose(history, progress, view, session)
  progress.seen = progress.seen or {}
  progress.batches = progress.batches or {}
  local windows, groups = {}, {}
  for _, w in ipairs(view.windows or {}) do windows[w.window_id] = true end
  for block, entry in pairs(history.blocks or {}) do
    if entry.session == session and windows[entry.window] and (progress.seen[block] or 0) < entry.sequence then
      if entry.window == view.active_window_id then
        progress.seen[block] = entry.sequence
      else
        local group = groups[entry.window] or {window = entry.window, sequence = 0, blocks = {}}
        group.sequence = math.max(group.sequence, entry.sequence)
        group.blocks[block] = entry.sequence
        groups[entry.window] = group
      end
    end
  end
  local batch = progress.batches[session] or {}
  local function take()
    while #batch > 0 do
      local entry = table.remove(batch, 1)
      local current = groups[entry.window]
      if current and current.sequence == entry.sequence then return current end
    end
  end
  local next_tab = take()
  if not next_tab then
    for _, group in pairs(groups) do batch[#batch + 1] = group end
    table.sort(batch, function(a,b) return a.sequence > b.sequence end)
    next_tab = take()
  end
  progress.batches[session] = batch
  return next_tab
end

function M.visit(ctx)
  local history, progress = read("done-history"), read("done-visits")
  local view, err = rex.call("session.view", {session_id = ctx.session_id})
  if err then error(err) end
  if ctx.origin ~= "api" and ctx.block_id then
    local current = require("park").window_for_block(view, ctx.block_id)
    if current then view.active_window_id = current.window_id end
  end
  local target = M.choose(history, progress, view, ctx.session_id)
  if not target then
    write("done-visits", progress)
    return {message = "No unseen completed tabs"}
  end
  if ctx.origin == "api" then
    local _, focus_error = rex.call("session.focus_window", {session_id = ctx.session_id, window_id = target.window})
    if focus_error then error(focus_error) end
  else
    -- Each Rex app has its own selected tab; changing server focus alone does not select it there.
    rex.client.queue("session.select", {session_id = ctx.session_id, window_id = target.window})
  end
  for block, sequence in pairs(target.blocks) do progress.seen[block] = sequence end
  write("done-visits", progress)
  return {window_id = target.window}
end

function M.register()
  rex.action{
    name = "visit_done_tab", title = "Visit Next Unseen Completed Tab",
    description = "Visit completed tabs newest first; stay here when all have been seen",
    keywords = "done complete recent unread visit next",
    run = M.visit,
  }
end
return M
