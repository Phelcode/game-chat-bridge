local UEHelpers = require("UEHelpers")

local prefixes = { "ue4ss/Mods/ChatBridge/", "../ue4ss/Mods/ChatBridge/" }
local cfg = {
  toggleKey = "F8",
  dataDir = "ue4ss/ChatBridgeData",
  inbox = "inbox.txt",
  outbox = "outbox.txt",
  maxLines = 50,
  panel = { x = 40, y = 40, w = 480, h = 260, opacity = 0.85 },
}

local function fileExists(p)
  local f = io.open(p, "r")
  if f then f:close() return true end
  return false
end

for _, p in ipairs(prefixes) do
  if fileExists(p .. "config.lua") then
    local ok, user = pcall(dofile, p .. "config.lua")
    if ok and type(user) == "table" then
      for k, v in pairs(user) do cfg[k] = v end
    end
    break
  end
end

local function esc(s)
  return (s:gsub("\\", "\\\\"):gsub("\n", "\\n"):gsub("\t", "\\t"))
end

local function unesc(s)
  return (s:gsub("\\(.)", function(c)
    if c == "n" then return "\n" end
    if c == "t" then return "\t" end
    if c == "\\" then return "\\" end
    return "\\" .. c
  end))
end

local function splitTabs(s)
  local t = {}
  for field in string.gmatch(s .. "\t", "(.-)\t") do t[#t + 1] = field end
  return t
end

local root, bg, scrollBox, editBox
local visible = false
local EVis = StaticFindObject("Enum /Script/UMG.EVisibility")

local function newObj(classPath, outer)
  local cls = StaticFindObject(classPath)
  if cls == nil then return nil end
  if StaticConstructObject then
    local ok, obj = pcall(StaticConstructObject, cls, outer)
    if ok and obj ~= nil then return obj end
  end
  if NewObject then return NewObject(cls, outer) end
  return nil
end

local function setVis(w, name)
  if EVis ~= nil then
    local ok = pcall(function() w:SetVisibility(EVis[name]) end)
    if ok then return end
  end
  local nums = { Visible = 0, Collapsed = 1, Hidden = 2, HitTestInvisible = 3, SelfHitTestInvisible = 4 }
  w:SetVisibility(nums[name])
end

local function addLine(from, source, text, ts)
  if scrollBox == nil then return end
  local tb = newObj("Class /Script/UMG.TextBlock", scrollBox)
  if tb == nil then return end
  local stamp = ""
  if ts then stamp = os.date("%H:%M", ts) .. " " end
  tb:SetText(FText(string.format("[%s%s] %s: %s", stamp, source, from, text)))
  tb:SetColorAndOpacity({ R = 1, G = 1, B = 1, A = 1 })
  tb.AutoWrapText = true
  scrollBox:AddChild(tb)
  while scrollBox:GetChildrenCount() > cfg.maxLines do
    scrollBox:RemoveChild(scrollBox:GetChildAt(0))
  end
  scrollBox:ScrollToEnd()
end

local function sendText(s)
  local f = io.open(cfg.dataDir .. "/" .. cfg.outbox, "a")
  if f then
    f:write(esc(s) .. "\n")
    f:close()
  end
end

local function buildUI()
  local pc = UEHelpers:GetPlayerController()
  if pc == nil then return false end
  local viewport = pc:GetWorld():GetGameViewport()
  root = newObj("Class /Script/UMG.CanvasPanel", viewport)
  if root == nil then return false end
  setVis(root, "HitTestInvisible")
  viewport:AddViewportWidgetContent(root, 100)

  local p = cfg.panel
  bg = newObj("Class /Script/UMG.Border", root)
  bg:SetBackgroundColor({ R = 0.02, G = 0.02, B = 0.03, A = p.opacity or 0.85 })
  local slot = root:AddChild(bg)
  slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 0, Y = 0 } })
  slot:SetOffsets({ Left = p.x, Top = p.y, Right = p.x + p.w, Bottom = p.y + p.h })

  local inner = newObj("Class /Script/UMG.CanvasPanel", bg)
  local bslot = bg:AddChild(inner)
  bslot:SetPadding({ Left = 6, Top = 6, Right = 6, Bottom = 6 })
  bslot:SetHorizontalAlignment(0)
  bslot:SetVerticalAlignment(0)

  scrollBox = newObj("Class /Script/UMG.ScrollBox", inner)
  local s1 = inner:AddChild(scrollBox)
  s1:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 0, Y = 0 } })
  s1:SetOffsets({ Left = 0, Top = 0, Right = p.w - 12, Bottom = p.h - 46 })

  editBox = newObj("Class /Script/UMG.EditableTextBox", inner)
  local s2 = inner:AddChild(editBox)
  s2:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 0, Y = 0 } })
  s2:SetOffsets({ Left = 0, Top = p.h - 40, Right = p.w - 12, Bottom = p.h - 12 })
  editBox:SetText(FText(""))
  editBox.OnTextCommitted:Add(function(_, text, _commit)
    local s = text:ToString()
    if s ~= nil and s ~= "" then sendText(s) end
    editBox:SetText(FText(""))
  end)

  setVis(bg, "Collapsed")
  return true
end

local function setVisible(v)
  visible = v
  if bg == nil then return end
  setVis(bg, v and "Visible" or "Collapsed")
  local pc = UEHelpers:GetPlayerController()
  if pc == nil then return end
  if v then
    pcall(function() pc:SetInputModeUIOnly({ WidgetToFocus = editBox }) end)
    pc.bShowMouseCursor = true
    if editBox ~= nil then pcall(function() editBox:SetKeyboardFocus() end) end
  else
    pcall(function() pc:SetInputModeGameOnly({}) end)
    pc.bShowMouseCursor = false
    pcall(function() pc:FlushPressedKeys() end)
  end
end

local key = Key[cfg.toggleKey] or Key.F8
RegisterKeyBind(key, function()
  if root == nil then
    if not buildUI() then return end
  end
  setVisible(not visible)
end)

local inboxLines = 0
local function poll()
  local f = io.open(cfg.dataDir .. "/" .. cfg.inbox, "r")
  if f then
    local lines = {}
    for line in f:lines() do lines[#lines + 1] = line end
    f:close()
    if #lines < inboxLines then inboxLines = #lines end
    for i = inboxLines + 1, #lines do
      local parts = splitTabs(lines[i])
      if #parts >= 5 then
        addLine(unesc(parts[3]), unesc(parts[4]), unesc(parts[5]), tonumber(parts[2]))
      end
    end
    inboxLines = #lines
  end
  ExecuteWithDelay(250, poll)
end
ExecuteWithDelay(250, poll)

print("[ChatBridge] loaded, toggle key: " .. cfg.toggleKey .. "\n")
