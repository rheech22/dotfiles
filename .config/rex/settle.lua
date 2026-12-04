-- Settle agent tabs, T3 Code style (built on park.lua).
--
-- settle:   clear the tab's program status (drops it from Activity) and park
--           it, still running, in the "settled" session at the bottom of the
--           sidebar. The tab keeps its label, so it keeps showing the
--           program's live title.
-- unsettle: move a parked tab back to the session it came from.

local park = require("park")

local M = {}

function M.settle(session_id, block_id)
  return park.park(session_id, block_id, "settled", { clear = true })
end

function M.unsettle(session_id, block_id)
  return park.unpark(session_id, block_id, true)
end

function M.register()
  rex.action{
    name = "settle",
    title = "Settle Tab",
    description = "Clear the tab's activity and move it to the settled session",
    keywords = "archive done resolve t3",
    run = function(ctx)
      local result = M.settle(ctx.session_id, ctx.block_id)
      rex.client.queue("session.collapse", { session_id = result.bucket_session_id })
      return result
    end,
  }
  rex.action{
    name = "unsettle",
    title = "Unsettle Tab",
    description = "Move a settled tab back to the session it came from",
    keywords = "restore reopen unarchive unpark",
    run = function(ctx)
      local result = M.unsettle(ctx.session_id, ctx.block_id)
      rex.client.queue("session.select", { session_id = result.session_id, window_id = result.window_id })
      return result
    end,
  }
end

return M
