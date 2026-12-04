local M = {}

local simpleActions = {
  browser = "focusBrowser",
  ["브라우저"] = "focusBrowser",
  terminal = "focusTerminal",
  ["터미널"] = "focusTerminal",
  memo = "focusNotes",
  note = "focusNotes",
  notes = "focusNotes",
  ["메모"] = "focusNotes",
  ["노트"] = "focusNotes",
  youtube = "openYouTube",
  ["유튜브"] = "openYouTube",
  netflix = "openNetflix",
  ["넷플릭스"] = "openNetflix",
}

local windowActions = {
  left = "windowLeft",
  ["레프트"] = "windowLeft",
  right = "windowRight",
  ["라이트"] = "windowRight",
  up = "windowUp",
  ["업"] = "windowUp",
  down = "windowDown",
  ["다운"] = "windowDown",
  full = "windowFull",
  maximize = "windowFull",
  ["풀"] = "windowFull",
  ["맥시마이즈"] = "windowFull",
  minimize = "windowMinimize",
  minimise = "windowMinimize",
  ["미니마이즈"] = "windowMinimize",
}

local displayActions = {
  ["1"] = "display1",
  one = "display1",
  ["원"] = "display1",
  ["2"] = "display2",
  two = "display2",
  ["투"] = "display2",
  ["이"] = "display2",
}

local backAliases = {
  back = true,
  ["go back"] = true,
  ["고백"] = true,
  ["고 백"] = true,
  ["돌아가"] = true,
  ["백"] = true,
}

local searchAliases = {
  search = true,
  ["검색"] = true,
  ["서치"] = true,
}

local function asciiLower(value)
  return value:gsub("[A-Z]", string.lower)
end

local function trim(value)
  return value:match "^%s*(.-)%s*$"
end

local function canonicalize(value)
  local result = asciiLower(value)
  result = result:gsub("，", ",")
  result = result:gsub(",", " ")
  result = result:gsub("%s+", " ")
  result = trim(result)

  local changed = true
  while changed do
    changed = false
    for _, punctuation in ipairs({ ".", "!", "?", "。", "！", "？" }) do
      if result:sub(-#punctuation) == punctuation then
        result = result:sub(1, -#punctuation - 1)
        changed = true
      end
    end
  end

  return trim(result)
end

local function stripWakePhrase(value)
  value = value:gsub("，", ","):gsub("。", "."):gsub("：", ":")
  local lower = asciiLower(value)
  local _, prefixEnd = lower:find("^%s*헤이%s*맥")
  if not prefixEnd then
    _, prefixEnd = lower:find("^%s*hey%s+mac")
  end
  if not prefixEnd then
    return
  end

  local remainder = value:sub(prefixEnd + 1)
  if remainder:match("^[%s,.:]+") then
    return remainder:gsub("^[%s,.:]+", "")
  end
end

local function startsWithAlias(value, aliases)
  for alias, action in pairs(aliases) do
    if value == alias or value:sub(1, #alias + 1) == alias .. " " then
      return action
    end
  end
end

local function extractSearch(remainder)
  remainder = remainder:gsub("，", ",")
  local lower = asciiLower(remainder)
  for alias in pairs(searchAliases) do
    if lower:sub(1, #alias) == alias then
      local separator = lower:sub(#alias + 1, #alias + 1)
      if separator:match "[%s,]" then
        local query = remainder:sub(#alias + 1):gsub("^[%s,]+", "")
        if query ~= "" then
          return query
        end
      end
    end
  end
end

function M.classify(text)
  local remainder = stripWakePhrase(text)
  if not remainder then
    return { kind = "paste", text = text }
  end

  local query = extractSearch(remainder)
  if query then
    return {
      kind = "action",
      name = "searchGoogle",
      params = { query = query },
    }
  end

  local command = canonicalize(remainder)
  if backAliases[command] then
    return { kind = "action", name = "goBack", params = {} }
  end

  local action = startsWithAlias(command, simpleActions)
  if action then
    return { kind = "action", name = action, params = {} }
  end

  local windowCommand = command:match "^window (.+)$"
    or command:match "^윈도우 (.+)$"
    or command:match "^윈도 (.+)$"
  if windowCommand then
    action = startsWithAlias(windowCommand, windowActions)
    if action then
      return { kind = "action", name = action, params = {} }
    end
  end

  local displayCommand = command:match "^display (.+)$"
    or command:match "^디스플레이 (.+)$"
  if displayCommand then
    action = startsWithAlias(displayCommand, displayActions)
    if action then
      return { kind = "action", name = action, params = {} }
    end
  end

  return { kind = "paste", text = text }
end

return M
