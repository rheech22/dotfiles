-- Move the focused pane to another tab (or break it out into a new tab) in the
-- same Rex session. Registered as a command-palette action in init.lua.

local park = require("park")

local M = {}

local function blocks_of(window)
  local list = {}
  for _, layer in ipairs(window.layers or {}) do
    for _, b in ipairs(layer.blocks or {}) do
      table.insert(list, b)
    end
  end
  return list
end

local function find_window_by_block(view, block_id)
  for i, w in ipairs(view.windows or {}) do
    local blocks = blocks_of(w)
    for _, b in ipairs(blocks) do
      if b.block_id == block_id then
        return w, blocks, i
      end
    end
  end
end

local function best_fit_direction(session_id, anchor_block_id)
  local size = park.block_method(session_id, anchor_block_id, "size")
  if size and size.columns and size.rows and size.cell_width_px and size.cell_height_px then
    local width = size.columns * size.cell_width_px
    local height = size.rows * size.cell_height_px
    if width > 0 and height > 0 then
      return width >= height and "horizontal" or "vertical"
    end
  end
  return "horizontal"
end

local function move_to_new_tab(session_id, block_id, label)
  local created, err = rex.call("session.new_window", {
    session_id = session_id,
    focus = false,
    window_label = label,
    layout = { block = { flavor = "com.superlogical.terminal.shell" } },
  })
  if err ~= nil then error(err, 0) end
  local placeholder = created.block_ids[1]
  local _, move_err = rex.call("session.move_block", {
    session_id = session_id,
    block_id = block_id,
    anchor_block_id = placeholder,
    direction = "horizontal",
    side = "after",
  })
  local _, close_err = rex.call("block.close", { session_id = session_id, block_id = placeholder })
  if move_err ~= nil then error(move_err, 0) end
  if close_err ~= nil then
    error("move_pane_to_tab: could not close placeholder shell: " .. tostring(close_err), 0)
  end
  rex.call("session.focus_block", { session_id = session_id, block_id = block_id })
  return { window_id = created.window_id, block_id = block_id, created_tab = true }
end

function M.move(session_id, block_id, target)
  local view, err = rex.call("session.view", { session_id = session_id })
  if err ~= nil then error(err, 0) end

  local src_win, src_blocks = find_window_by_block(view, block_id)
  if not src_win then error("move_pane_to_tab: no tab holds the focused pane", 0) end

  local src_label
  for _, b in ipairs(src_blocks) do
    if b.block_id == block_id then src_label = b.label end
  end

  local choice = target
  if not choice or choice == "" then
    local items = {}
    if #src_blocks > 1 then
      table.insert(items, {
        id = "__new__",
        title = "New Tab",
        subtitle = "Break pane out into its own tab",
        icon = "plus",
      })
    end
    for idx, w in ipairs(view.windows or {}) do
      if w.window_id ~= src_win.window_id then
        local w_blocks = blocks_of(w)
        if #w_blocks > 0 then
          table.insert(items, {
            id = w.window_id,
            title = string.format("%d. %s", idx, park.display_name(session_id, w)),
            detail = string.format("%d pane%s", #w_blocks, #w_blocks == 1 and "" or "s"),
          })
        end
      end
    end
    if #items == 0 then
      error("move_pane_to_tab: no other tab to move into", 0)
    end
    local picked, why = rex.ui.pick{
      title = "Move pane to tab…",
      placeholder = "Select destination tab",
      items = items,
    }
    if picked == nil then return { cancelled = true, reason = why } end
    choice = picked
  end

  if choice == "__new__" or choice == "new" then
    if #src_blocks <= 1 then
      error("move_pane_to_tab: pane is already alone in its tab", 0)
    end
    return move_to_new_tab(session_id, block_id, src_label)
  end

  local dst_win, dst_blocks
  for _, w in ipairs(view.windows or {}) do
    if w.window_id == choice then
      dst_win = w
      dst_blocks = blocks_of(w)
      break
    end
  end
  if not dst_win or #dst_blocks == 0 then
    error("move_pane_to_tab: destination tab not found: " .. tostring(choice), 0)
  end
  if dst_win.window_id == src_win.window_id then
    error("move_pane_to_tab: pane is already in that tab", 0)
  end

  local anchor = dst_win.focused_block_id or dst_blocks[1].block_id
  local dir = best_fit_direction(session_id, anchor)
  local _, move_err = rex.call("session.move_block", {
    session_id = session_id,
    block_id = block_id,
    anchor_block_id = anchor,
    direction = dir,
    side = "after",
  })
  if move_err ~= nil then error(move_err, 0) end
  rex.call("session.focus_block", { session_id = session_id, block_id = block_id })
  return { window_id = dst_win.window_id, block_id = block_id, direction = dir }
end

function M.register()
  rex.action{
    name = "move_pane_to_tab",
    title = "Move Pane to Tab…",
    description = "Move the focused pane into another tab (or a new tab) in this session",
    keywords = "move pane tab window split break detach send",
    run = function(ctx, args)
      local target = args and args.target
      return M.move(ctx.session_id, ctx.block_id, target)
    end,
  }
end

return M
