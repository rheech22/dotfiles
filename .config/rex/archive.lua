-- Close agent tabs and panes, keeping what is needed to open them again.
--
-- Closing ends the agent's process. Before that, the command that resumes its
-- conversation is recorded in ~/.local/state/rex/archive.json, with the working
-- directory, the tab's label and the session it was in. Reopening starts that
-- command in a new tab. retire.lua and snooze.lua are built on this.
--
-- The resume command comes from Rex: programs report it with Program Resume
-- (OSC 7577), and Rex filters it through the resume.trust rules in init.lua.
-- It can hold secrets passed as flags, so the state file stays in the 0700
-- state directory.
--
-- A closed agent loses its running turn and background tasks, so a busy agent
-- is never closed: the request is refused, or, for a call through `rex do`
-- (an agent closing its own tab is mid-turn by definition), held until the
-- turn ends and then done by park-daemon.lua.

local park = require("park")

local M = {}

local STATE_PATH = park.STATE_DIR .. "/archive.json"
local SHELL = "com.superlogical.terminal.shell"
local KEEP_RETIRED = 200

-- Foreground commands and program status apps that count as an agent.
local AGENT_COMMANDS = { claude = true, codex = true, agy = true }
local AGENT_APPS = { ["claude-code"] = "claude", codex = "codex", antigravity = "agy" }
local FALLBACK = (os.getenv("HOME") or "") .. "/.config/rex/resume-fallback.py"
local LIVE_STATES = { idle = true, working = true, blocked = true }
local BUSY = { working = true, blocked = true }

local function must(result, err)
  if err ~= nil then error(err, 0) end
  return result
end

-- A script run with `rex do` can only act on the session it is attached to;
-- park-daemon.lua replaces this to attach first. Actions need nothing.
function M.enter(session_id) end

function M.load()
  local state = park.read_json(STATE_PATH)
  state.entries = state.entries or {}
  state.pending = state.pending or {}
  return state
end

function M.save(state)
  park.write_json(STATE_PATH, state)
end

function M.is_agent(session_id, block_id)
  local p = park.block_method(session_id, block_id, "process")
  local fg = p and p.foreground
  if fg then
    local command = (fg.argv0 or fg.name or ""):match("([^/]+)$") or ""
    if AGENT_COMMANDS[command] then return true end
  end
  -- done and error records outlive the program, so only live states count.
  local status = park.block_method(session_id, block_id, "program_status")
  for _, r in ipairs((status and status.records) or {}) do
    if LIVE_STATES[r.state] and AGENT_APPS[r.effective_app or r.app or ""] then return true end
  end
  return false
end

local function is_busy(session_id, block_id)
  local status = park.block_method(session_id, block_id, "program_status")
  for _, r in ipairs((status and status.records) or {}) do
    if BUSY[r.state] then return true end
  end
  return false
end

-- Which agent runs in the pane: "claude", "codex" or "agy". Claude's process is
-- named after its version, so the program status app is the fallback.
local function agent_of(session_id, block_id, fg)
  local command = fg and (fg.argv0 or fg.name or ""):match("([^/]+)$")
  if command and AGENT_COMMANDS[command] then return command end
  local status = park.block_method(session_id, block_id, "program_status")
  for _, r in ipairs((status and status.records) or {}) do
    local agent = AGENT_APPS[r.effective_app or r.app or ""]
    if agent then return agent end
  end
end

-- The command Rex would run to resume the pane's program after a restart.
-- Rex has none for an agent that never reported one, such as a codex started
-- without the codex() shell function; resume-fallback.py then works it out.
local function resume_record(session_id, block_id)
  local result = park.block_method(session_id, block_id, "program_resume_records")
  for _, r in ipairs((result and result.records) or {}) do
    if r.chosen and r.trusted and type(r.command) == "table" and #r.command > 0 then return r end
  end
  local p = park.block_method(session_id, block_id, "process")
  local fg = p and p.foreground
  local agent = agent_of(session_id, block_id, fg)
  if not (agent and fg and fg.pid and fg.cwd) then return nil end
  local run = rex.exec({
    FALLBACK, "--agent", agent, "--pid", tostring(fg.pid), "--cwd", fg.cwd, "--block", block_id,
  })
  if not (run and run.ok) then return nil end
  local ok, found = pcall(rex.json.decode, run.stdout)
  if not ok or type(found) ~= "table" or type(found.command) ~= "table" then return nil end
  return { program = agent, command = found.command, cwd = found.cwd }
end

-- The tab holding block_id and its blocks, tiled and floating.
local function tab_of(view, block_id)
  for _, w in ipairs(view.windows or {}) do
    local blocks, holds = {}, false
    for _, layer in ipairs(w.layers or {}) do
      for _, b in ipairs(layer.blocks or {}) do
        table.insert(blocks, b)
        if b.block_id == block_id then holds = true end
      end
    end
    if holds then return w, blocks end
  end
end

local function pane_title(session_id, window, block, alone)
  if alone then return park.display_name(session_id, window) end
  if block.label and block.label ~= "" then return block.label end
  local t = park.block_method(session_id, block.block_id, "title")
  if t and t.title and t.title ~= "" then return t.title end
  return park.display_name(session_id, window)
end

-- Drop the oldest retired entries past the limit. Snoozed entries always stay.
local function prune(entries)
  local retired = 0
  for _, e in ipairs(entries) do
    if e.bucket == "retired" then retired = retired + 1 end
  end
  local i = 1
  while retired > KEEP_RETIRED and i <= #entries do
    if entries[i].bucket == "retired" then
      table.remove(entries, i)
      retired = retired - 1
    else
      i = i + 1
    end
  end
end

-- Record the agents in a tab (scope "tab") or one pane (scope "pane") and close it.
--
-- opts.bucket    "retired" or "snoozed"; opts["until"] is the wake time of a snooze.
-- opts.strict    fail when there is no agent that can be resumed. Without it,
--                nil is returned and the caller closes the tab or pane itself.
-- opts.defer     hold the request until a busy agent's turn ends instead of failing.
--
-- Returns { entries = ids } once closed, or { deferred = true }.
function M.close(session_id, block_id, opts)
  opts = opts or {}
  local scope = opts.scope or "tab"
  M.enter(session_id)
  local view = must(rex.call("session.view", { session_id = session_id }))
  local window, blocks = tab_of(view, block_id)
  if not window then error("no tab holds the pane", 0) end

  local agents = {}
  for _, b in ipairs(blocks) do
    local in_scope = scope == "tab" or b.block_id == block_id
    if in_scope and b.creator_name == "com.superlogical.terminal" and M.is_agent(session_id, b.block_id) then
      table.insert(agents, b)
    end
  end
  if #agents == 0 then
    if opts.strict then error("there is no agent here to resume later", 0) end
    return nil
  end

  for _, b in ipairs(agents) do
    if is_busy(session_id, b.block_id) then
      if not opts.defer then
        error("the agent is still working or waiting for an answer; closing it now would stop its task", 0)
      end
      local state = M.load()
      state.pending[block_id] = {
        session_id = session_id, scope = scope, bucket = opts.bucket or "retired", ["until"] = opts["until"],
      }
      M.save(state)
      return { deferred = true }
    end
  end

  local now = os.time()
  local label = window.label or ""
  if label:match("^Window %x+$") then label = "" end
  local alone = #agents == 1 and (scope == "pane" and #blocks == 1 or scope == "tab")
  local entries = {}
  for _, b in ipairs(agents) do
    local r = resume_record(session_id, b.block_id)
    if r then
      table.insert(entries, {
        id = string.format("%d-%s", now, b.block_id:sub(-12)),
        bucket = opts.bucket or "retired",
        ["until"] = opts["until"],
        at = now,
        agent = r.program or r.command[1],
        command = r.command,
        cwd = r.cwd,
        title = pane_title(session_id, window, b, alone),
        label = label,
        from = session_id,
        from_label = view.label,
      })
    elseif opts.strict then
      error("the agent's conversation could not be identified, so it would be lost. Send it a message first", 0)
    end
  end
  if #entries == 0 then return nil end

  local state = M.load()
  local ids = {}
  for _, e in ipairs(entries) do
    table.insert(state.entries, e)
    ids[e.id] = true
  end
  state.pending[block_id] = nil
  prune(state.entries)
  M.save(state)

  local _, err
  if scope == "tab" then
    _, err = rex.call("session.close_window", { session_id = session_id, window_id = window.window_id })
  else
    _, err = rex.call("block.close", { session_id = session_id, block_id = block_id })
  end
  if err ~= nil then
    -- Still open, so it must not also be listed as closed.
    state = M.load()
    for i = #state.entries, 1, -1 do
      if ids[state.entries[i].id] then table.remove(state.entries, i) end
    end
    M.save(state)
    error(err, 0)
  end

  local list = {}
  for _, e in ipairs(entries) do table.insert(list, e.id) end
  return { entries = list }
end

-- Carry out held requests whose agent is no longer busy. Called by the daemon.
function M.close_pending()
  local state = M.load()
  local done = {}
  for block_id, p in pairs(state.pending) do
    M.enter(p.session_id)
    local view = rex.call("session.view", { session_id = p.session_id })
    if not view or not tab_of(view, block_id) then
      -- Closed or moved by hand since.
      state.pending[block_id] = nil
      M.save(state)
    elseif not is_busy(p.session_id, block_id) then
      local ok, err = pcall(M.close, p.session_id, block_id, {
        scope = p.scope, bucket = p.bucket, ["until"] = p["until"], strict = true,
      })
      if ok then
        table.insert(done, block_id)
      else
        rex.log("warn", "archive: couldn't close " .. block_id .. ": " .. tostring(err))
        state = M.load()
        state.pending[block_id] = nil
        M.save(state)
      end
    end
  end
  return done
end

local function find(state, id)
  for i, e in ipairs(state.entries) do
    if e.id == id then return e, i end
  end
end

-- Start an entry's agent again in a new tab of session_id and drop the entry.
function M.reopen(id, session_id, focus)
  local state = M.load()
  local entry = find(state, id)
  if not entry then error("that tab is no longer in the list", 0) end
  if entry.cwd then
    local r = rex.exec({ "test", "-d", entry.cwd })
    if not (r and r.ok) then error("its directory is gone: " .. entry.cwd, 0) end
  end
  local args = {
    session_id = session_id, focus = focus,
    layout = { block = { flavor = SHELL, options = { command = entry.command, cwd = entry.cwd } } },
  }
  if entry.label and entry.label ~= "" then args.window_label = entry.label end
  M.enter(session_id)
  local created = must(rex.call("session.new_window", args))

  state = M.load()
  local _, i = find(state, id)
  if i then table.remove(state.entries, i) end
  M.save(state)
  return { window_id = created.window_id, block_id = created.block_ids[1], session_id = session_id, entry = entry }
end

-- The session an entry came from. Rex destroys a session with its last tab,
-- so it may be gone; then one with the same label, or a new one under it.
local function origin_session(entry)
  local list = (must(rex.call("session.list", {})).sessions) or {}
  for _, s in ipairs(list) do
    if s.session_id == entry.from then return s.session_id end
  end
  if entry.from_label and entry.from_label ~= "" then
    for _, s in ipairs(list) do
      if s.label == entry.from_label then return s.session_id end
    end
    return must(rex.call("session.create", { label = entry.from_label })).session_id
  end
  if list[1] then return list[1].session_id end
  return must(rex.call("session.create", {})).session_id
end

-- Reopen every snoozed entry whose time is up, in the session it came from.
-- One that can't be reopened becomes a retired entry, so it stays in reach
-- instead of being retried forever. Returns what reopen returned for each.
function M.wake_due()
  local now = os.time()
  local woke = {}
  for _, e in ipairs(M.load().entries) do
    if e.bucket == "snoozed" and (e["until"] or 0) <= now then
      local ok, result = pcall(function() return M.reopen(e.id, origin_session(e), false) end)
      if ok then
        table.insert(woke, result)
      else
        rex.log("warn", "archive: couldn't wake " .. tostring(e.title) .. ": " .. tostring(result))
        local state = M.load()
        local entry = find(state, e.id)
        if entry then
          entry.bucket, entry["until"] = "retired", nil
          M.save(state)
        end
      end
    end
  end
  return woke
end

local function short_dir(path)
  local home = os.getenv("HOME") or ""
  if home ~= "" and path:sub(1, #home) == home then return "~" .. path:sub(#home + 1) end
  return path
end

local function ago(time)
  local s = os.time() - time
  if s < 3600 then return math.max(1, math.floor(s / 60)) .. "m ago" end
  if s < 86400 then return math.floor(s / 3600) .. "h ago" end
  return os.date("%m/%d", time)
end

-- Entries of a bucket, or of both when bucket is nil: snoozed by wake time,
-- then retired, newest first.
function M.list(bucket)
  local out = {}
  for _, e in ipairs(M.load().entries) do
    if bucket == nil or e.bucket == bucket then table.insert(out, e) end
  end
  table.sort(out, function(a, b)
    if a.bucket ~= b.bucket then return a.bucket == "snoozed" end
    if a.bucket == "snoozed" then return (a["until"] or 0) < (b["until"] or 0) end
    return (a.at or 0) > (b.at or 0)
  end)
  return out
end

-- Show the list in the command palette and reopen the chosen tab here.
-- format_until turns a wake time into text (snooze.lua's).
function M.pick(ctx, bucket, title, format_until)
  local entries = M.list(bucket)
  if #entries == 0 then error("nothing here yet", 0) end
  local items = {}
  for _, e in ipairs(entries) do
    local snoozed = e.bucket == "snoozed"
    table.insert(items, {
      id = e.id,
      title = (e.title and e.title ~= "") and e.title or e.agent,
      subtitle = e.agent .. " · " .. short_dir(e.cwd or ""),
      detail = snoozed and ("~" .. format_until(e["until"])) or ago(e.at or os.time()),
      icon = snoozed and "clock" or nil,
    })
  end
  local id = rex.ui.pick{ title = title, items = items }
  if id == nil then return nil end
  local result = M.reopen(id, ctx.session_id, true)
  -- new_window's focus makes the tab active on the server; the app follows only when told.
  rex.client.queue("session.select", { session_id = result.session_id, window_id = result.window_id })
  return result
end

return M
