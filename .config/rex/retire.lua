-- Retire agent tabs, T3 Code style (built on park.lua).
--
-- retire:   clear the tab's program status (drops it from Activity) and park
--           it, still running, in the "retired" session at the bottom of the
--           sidebar. The tab keeps its label, so it keeps showing the
--           program's live title.
-- unretire: move a parked tab back to the session it came from.
--
-- close_or_retire (cmd+w) and close_tab_or_retire (alt+cmd+w) retire a tab
-- instead of closing it when closing would end an agent: the last pane of the
-- tab is an agent, or, for a tab close, any pane is. Every pane is kept. Tabs
-- already in the retired or snoozed session close normally. Other ways of
-- closing a tab (the sidebar, closing the app window) are not intercepted.

local park = require("park")

local M = {}

-- Foreground commands and program status apps that count as an agent.
local AGENT_COMMANDS = { claude = true, codex = true, agy = true }
local AGENT_APPS = { ["claude-code"] = true, codex = true, antigravity = true }
local LIVE_STATES = { idle = true, working = true, blocked = true }

function M.retire(session_id, block_id)
  return park.park(session_id, block_id, "retired", { clear = true })
end

function M.unretire(session_id, block_id)
  return park.unpark(session_id, block_id, true)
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

-- The tab holding block_id, its blocks (tiled and floating), and the session label.
local function tab_of(session_id, block_id)
  local view, err = rex.call("session.view", { session_id = session_id })
  if err ~= nil then error(err, 0) end
  for _, w in ipairs(view.windows or {}) do
    local blocks, holds = {}, false
    for _, layer in ipairs(w.layers or {}) do
      for _, b in ipairs(layer.blocks or {}) do
        table.insert(blocks, b)
        if b.block_id == block_id then holds = true end
      end
    end
    if holds then return w, blocks, view.label end
  end
end

-- Retire one pane without its tab: a pane that shares a tab is first moved
-- into a tab of its own, then that tab is retired. Agents delegated to a side
-- pane (the harness delegate skill) use this when they finish.
function M.retire_pane(session_id, block_id)
  local window, blocks, session_label = tab_of(session_id, block_id)
  if not window then error("retire_pane: no tab holds the pane", 0) end
  local bucket = park.bucket_of(session_id, session_label)
  if bucket then error("retire_pane: the pane is already " .. bucket, 0) end
  if #blocks == 1 then return M.retire(session_id, block_id) end

  local label
  for _, b in ipairs(blocks) do
    if b.block_id == block_id then label = b.label end
  end
  -- Moving a focused pane makes its new tab active, so the tab the user was
  -- on is brought back once the pane has left.
  local view = rex.call("session.view", { session_id = session_id })
  local active = view and view.active_window_id

  -- Rex places an existing block only beside another block, so the new tab
  -- starts with a placeholder shell that is closed once the pane is in.
  local created, err = rex.call("session.new_window", {
    session_id = session_id, focus = false, window_label = label,
    layout = { block = { flavor = "com.superlogical.terminal.shell" } },
  })
  if err ~= nil then error(err, 0) end
  local placeholder = created.block_ids[1]
  local _, move_err = rex.call("session.move_block", {
    session_id = session_id, block_id = block_id, anchor_block_id = placeholder,
  })
  local _, close_err = rex.call("block.close", { session_id = session_id, block_id = placeholder })
  if move_err ~= nil then error(move_err, 0) end
  -- Retiring now would carry the placeholder into retired with the pane.
  if close_err ~= nil then error("retire_pane: could not close the placeholder shell: " .. tostring(close_err), 0) end
  -- retire moves whichever tab holds the pane, so make sure that is still the
  -- new tab with nothing else in it.
  local now, now_blocks = tab_of(session_id, block_id)
  if not now or now.window_id ~= created.window_id or #now_blocks ~= 1 then
    error("retire_pane: the pane's new tab changed before it could be retired", 0)
  end

  local result = M.retire(session_id, block_id)
  if active then rex.call("session.focus_window", { session_id = session_id, window_id = active }) end
  return result
end

-- Retire instead of closing the focused pane when it is the tab's last pane
-- and an agent. Returns the retire result, or nil to close normally.
function M.retire_on_close(session_id, block_id)
  if not block_id then return nil end
  local window, blocks, label = tab_of(session_id, block_id)
  if not window or park.bucket_of(session_id, label) or #blocks ~= 1 then return nil end
  if not M.is_agent(session_id, block_id) then return nil end
  return M.retire(session_id, block_id)
end

-- Retire instead of closing the tab when any of its panes is an agent.
function M.retire_on_tab_close(session_id, block_id)
  if not block_id then return nil end
  local window, blocks, label = tab_of(session_id, block_id)
  if not window or park.bucket_of(session_id, label) then return nil end
  for _, b in ipairs(blocks) do
    if b.creator_name == "com.superlogical.terminal" and M.is_agent(session_id, b.block_id) then
      return M.retire(session_id, block_id)
    end
  end
  return nil
end

-- An agent calls actions through `rex do` (origin "api"), where client actions such as
-- selecting a session fail unless Rex.app allows remote control; the move itself is done.
local function from_app(ctx)
  return ctx.origin ~= "api"
end

function M.register()
  rex.action{
    name = "retire",
    title = "Retire Tab",
    description = "Clear the tab's activity and move it to the retired session",
    keywords = "archive done resolve settle t3",
    run = function(ctx)
      local result = M.retire(ctx.session_id, ctx.block_id)
      if from_app(ctx) then rex.client.queue("session.collapse", { session_id = result.bucket_session_id }) end
      return result
    end,
  }
  rex.action{
    name = "retire_pane",
    title = "Retire Pane",
    description = "Move the pane into a tab of its own and retire that tab",
    keywords = "archive done resolve settle delegate",
    run = function(ctx)
      return M.retire_pane(ctx.session_id, ctx.block_id)
    end,
  }
  rex.action{
    name = "unretire",
    title = "Unretire Tab",
    description = "Move a retired tab back to the session it came from",
    keywords = "restore reopen unarchive unpark unsettle",
    run = function(ctx)
      local result = M.unretire(ctx.session_id, ctx.block_id)
      if from_app(ctx) then rex.client.queue("session.select", { session_id = result.session_id, window_id = result.window_id }) end
      return result
    end,
  }
  rex.action{
    name = "close_or_retire",
    title = "Close (Retire Agent Tabs)",
    description = "Close the focused pane; retire the tab instead if this would close an agent's last pane",
    keywords = "close pane retire",
    run = function(ctx)
      local result = M.retire_on_close(ctx.session_id, ctx.block_id)
      if result then return result end
      rex.client.queue("client.close")
    end,
  }
  rex.action{
    name = "close_tab_or_retire",
    title = "Close Tab (Retire Agent Tabs)",
    description = "Close the tab; retire it with all its panes instead if any pane is an agent",
    keywords = "close tab retire",
    run = function(ctx)
      local result = M.retire_on_tab_close(ctx.session_id, ctx.block_id)
      if result then return result end
      rex.client.queue("client.tab.close")
    end,
  }
end

return M
