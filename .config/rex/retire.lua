-- Retire agent tabs (built on archive.lua).
--
-- retire:      record how to resume the tab's agents, then close the tab.
-- retire_pane: the same for one pane.
-- unretire:    list what was retired or snoozed and reopen one in a new tab.
--
-- close_or_retire (cmd+w) and close_tab_or_retire (alt+cmd+w) do the same
-- recording when the pane or tab being closed holds an agent, so every closed
-- agent can be found again. Anything else closes as usual. An agent that is
-- still working is not closed; the built-in pane.close still closes it.
-- Other ways of closing a tab (the sidebar, closing the app window) are not
-- intercepted.

local archive = require("archive")
local snooze_format = function(when) return require("snooze").format(when) end

local M = {}

M.is_agent = archive.is_agent

-- An agent calls actions through `rex do` (origin "api"). It may be closing its
-- own tab, mid-turn, so a busy agent is closed once its turn ends.
local function from_api(ctx)
  return ctx.origin == "api"
end

function M.retire(session_id, block_id, defer)
  return archive.close(session_id, block_id, { scope = "tab", bucket = "retired", strict = true, defer = defer })
end

function M.retire_pane(session_id, block_id, defer)
  return archive.close(session_id, block_id, { scope = "pane", bucket = "retired", strict = true, defer = defer })
end

function M.register()
  rex.action{
    name = "retire",
    title = "Retire Tab",
    description = "Close the tab, keeping its agents in the retired list to reopen later",
    keywords = "archive done resolve settle t3",
    run = function(ctx)
      return M.retire(ctx.session_id, ctx.block_id, from_api(ctx))
    end,
  }
  rex.action{
    name = "retire_pane",
    title = "Retire Pane",
    description = "Close the pane, keeping its agent in the retired list to reopen later",
    keywords = "archive done resolve settle delegate",
    run = function(ctx)
      return M.retire_pane(ctx.session_id, ctx.block_id, from_api(ctx))
    end,
  }
  rex.action{
    name = "unretire",
    title = "Reopen Retired or Snoozed Tab…",
    description = "Pick a retired or snoozed agent and resume it in a new tab",
    keywords = "restore reopen unarchive unpark unsettle resume history",
    args = {
      type = "object",
      properties = {
        id = { type = "string", description = "The entry to reopen without the prompt. Without it, a call through rex do returns the list." },
      },
    },
    run = function(ctx, args)
      local id = args and args.id
      if id then return archive.reopen(id, ctx.session_id, not from_api(ctx)) end
      if from_api(ctx) then return { entries = archive.list() } end
      return archive.pick(ctx, nil, "Reopen…", snooze_format)
    end,
  }
  rex.action{
    name = "retired_tabs",
    title = "Retired Tabs…",
    description = "Pick a retired agent and resume it in a new tab",
    keywords = "archive history closed reopen resume",
    run = function(ctx)
      return archive.pick(ctx, "retired", "Retired tabs", snooze_format)
    end,
  }
  rex.action{
    name = "snoozed_tabs",
    title = "Snoozed Tabs…",
    description = "Pick a snoozed agent and resume it now in a new tab",
    keywords = "later remind defer reopen resume wake",
    run = function(ctx)
      return archive.pick(ctx, "snoozed", "Snoozed tabs", snooze_format)
    end,
  }
  rex.action{
    name = "close_or_retire",
    title = "Close (Retire Agents)",
    description = "Close the focused pane; an agent in it goes to the retired list first",
    keywords = "close pane retire",
    run = function(ctx)
      local result = ctx.block_id and archive.close(ctx.session_id, ctx.block_id, { scope = "pane", bucket = "retired" })
      if result then return result end
      rex.client.queue("client.close")
    end,
  }
  rex.action{
    name = "close_tab_or_retire",
    title = "Close Tab (Retire Agents)",
    description = "Close the tab; the agents in it go to the retired list first",
    keywords = "close tab retire",
    run = function(ctx)
      local result = ctx.block_id and archive.close(ctx.session_id, ctx.block_id, { scope = "tab", bucket = "retired" })
      if result then return result end
      rex.client.queue("client.tab.close")
    end,
  }
end

return M
