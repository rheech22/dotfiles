local M = {}
local hex = "/Applications/Hex.app/Contents/MacOS/hex"
local commands = dofile(hs.configdir .. "/voice_commands.lua")

function M.bind(actions, pasteText)
  local session
  local escape

  local function finishCapture(action)
    local capture = session
    if not capture or capture.finishing then
      return
    end
    capture.finishing = true
    capture.cancelled = action == "cancel"
    escape:disable()

    local deadline = hs.timer.secondsSinceEpoch() + 1.5
    local function send()
      if session ~= capture then
        return
      end
      local task = hs.task.new(hex, function(code, output)
        if session ~= capture then
          return
        end
        local reply = hs.json.decode(output)
        if code == 0 and reply and reply.changed then
          return
        end
        -- A fast key release can reach Hex before the print-only start.
        if code == 0 and reply and reply.changed == false and hs.timer.secondsSinceEpoch() < deadline then
          hs.timer.doAfter(0.05, send)
          return
        end
        capture.finishing = false
        escape:enable()
        hs.alert.show("Hex could not " .. action .. " dictation")
      end, { "dictation", action, "--json" })
      if not task or not task:start() then
        capture.finishing = false
        escape:enable()
        hs.alert.show("Hex could not " .. action .. " dictation")
      end
    end
    send()
  end

  local function startCapture(gesture)
    if session then
      return
    end

    local capture = { gesture = gesture }
    local task = hs.task.new(hex, function(code, output)
      if session ~= capture then
        return
      end
      session = nil
      escape:disable()
      if capture.cancelled or code == 4 then
        return
      end

      local reply = hs.json.decode(output)
      if code ~= 0 or not reply or reply.status ~= "transcript" or type(reply.text) ~= "string" then
        hs.alert.show(reply and reply.message or "Hex could not transcribe the recording")
        return
      end

      local result = commands.classify(reply.text)
      if result.kind == "action" then
        actions[result.name](result.params)
      else
        pasteText(result.text)
      end
    end, { "dictation", "start", "--print", "--json" })
    if not task then
      hs.alert.show("Could not start Hex")
      return
    end
    capture.task = task
    session = capture
    if task:start() then
      escape:enable()
    else
      session = nil
      hs.alert.show("Could not start Hex")
    end
  end

  escape = hs.hotkey.new({}, "escape", function()
    finishCapture("cancel")
  end)
  return {
    escape = escape,
    toggle = hs.hotkey.bind({ "alt" }, "space", function()
      if session and session.gesture == "toggle" then
        finishCapture("stop")
      else
        startCapture("toggle")
      end
    end),
    hold = hs.hotkey.bind({}, "F1", function()
      startCapture("hold")
    end, function()
      if session and session.gesture == "hold" then
        finishCapture("stop")
      end
    end),
  }
end

return M
