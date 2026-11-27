-- 背包检查：把背包里的东西分成“该换上 / 可以卖 / 学专业有用 / 任务要用 / 留着用 / 卖不掉”。
-- 任务要用的东西是对照你任务日志里的目标文字判断的，不是猜的。
-- 输入 /sk bags 打开；在商人旁边打开时，可以一键卖掉“可以卖”那一组（一次最多 12 件，都能从“购回”买回来）。
local ADDON, ns = ...
local B = {}
ns.Bags = B

local GROUPS = {
  { key = "equip",  title = "|cff40ff40该换上 / 该装上|r" },
  { key = "sell",   title = "|cffffd100可以卖|r" },
  { key = "maybe",  title = "|cffffb060可以卖，但学了专业有用|r" },
  { key = "quest",  title = "|cff60c0ff任务要用，别卖|r" },
  { key = "keep",   title = "|cffffffff留着用|r" },
  { key = "nosell", title = "|cffa0a0a0商人不收|r" },
}
local TIP = {
  equip = "|cff40ff40该换上|r", sell = "|cffffd100可以卖|r", maybe = "|cffffb060可以卖（学了专业有用）|r",
  quest = "|cff60c0ff任务要用，别卖|r", keep = "留着用", nosell = "|cffa0a0a0商人不收|r",
}

local function getInfo(link)
  local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if type(f) ~= "function" then return nil end
  local ok, name, _, quality, _, minLevel, _, _, _, equipLoc, _, sellPrice, classID, subclassID = pcall(f, link)
  if not ok or not name then return nil end
  return { name = name, quality = quality or 1, minLevel = minLevel or 0, equipLoc = equipLoc or "",
           sellPrice = sellPrice or 0, classID = classID, subclassID = subclassID }
end

---------------------------------------------------------------------------
-- 任务日志里的目标文字（缓存，任务有变化才重读）
---------------------------------------------------------------------------
local objectives, objectivesDirty = {}, true

local function readObjectives()
  objectivesDirty = false
  objectives = {}
  if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo and C_QuestLog.GetQuestObjectives) then
    return
  end
  for i = 1, (tonumber((ns.try(C_QuestLog.GetNumQuestLogEntries))) or 0) do
    local q = ns.try(C_QuestLog.GetInfo, i)
    if type(q) == "table" and not q.isHeader and q.questID then
      local objs = ns.try(C_QuestLog.GetQuestObjectives, q.questID)
      if type(objs) == "table" then
        for _, o in ipairs(objs) do
          if type(o.text) == "string" and o.text ~= "" and not ns.secret(o.text) then
            objectives[#objectives + 1] = { text = o.text, title = q.title }
          end
        end
      end
    end
  end
end

-- 返回 任务名, 要几个（目标里写着“3/10”就是 10；看不出数量时是 nil，整组都留着）
local function questFor(name)
  if objectivesDirty then readObjectives() end
  local title, need, unknown
  for _, o in ipairs(objectives) do
    if o.text:find(name, 1, true) then
      title = title or o.title
      local n = tonumber(o.text:match("%d+%s*/%s*(%d+)"))
      if n then need = (need or 0) + n else unknown = true end
    end
  end
  if unknown then need = nil end
  return title, need
end

---------------------------------------------------------------------------
-- 背包（容器）大小
---------------------------------------------------------------------------
local capCache = {}
local function bagCapacity(link)
  if capCache[link] ~= nil then return capCache[link] or nil end
  local n
  if C_TooltipInfo and C_TooltipInfo.GetHyperlink then
    local data = ns.try(C_TooltipInfo.GetHyperlink, link)
    if type(data) == "table" and type(data.lines) == "table" then
      for _, line in ipairs(data.lines) do
        local t = line.leftText
        if type(t) == "string" and not ns.secret(t) then
          local m = t:match("(%d+)%s*格") or t:match("(%d+) Slot")
          if m then n = tonumber(m) break end
        end
      end
    end
  end
  capCache[link] = n or false
  return n
end

local function equippedBags()
  local empty, sizes = 0, {}
  for bag = 1, (NUM_BAG_SLOTS or 4) do
    local n = tonumber((ns.try(C_Container.GetContainerNumSlots, bag))) or 0
    if n == 0 then empty = empty + 1 else sizes[#sizes + 1] = n end
  end
  table.sort(sizes)
  return empty, sizes
end

---------------------------------------------------------------------------
-- 一件东西属于哪一组
---------------------------------------------------------------------------
-- e = { link, count, noValue, questInfo }；返回 组, 原因
-- e.skipQuest = true：不看任务日志（用来判断“任务用不完、多出来的那些”该放哪组）
local function classify(e)
  local info = getInfo(e.link)
  if not info then return "loading" end
  e.name = info.name
  e.value = (info.sellPrice or 0) * (e.count or 1)
  e.classID = info.classID

  local qi = e.questInfo
  if type(qi) == "table" and type(qi.questID) == "number" and qi.questID > 0 and not qi.isActive then
    return "quest", "能接任务：右键点它"
  end
  if not e.skipQuest then
    local title, need = questFor(info.name)
    if title then
      e.need = need
      return "quest", "《" .. title .. "》要用" .. (need and (" " .. need .. " 个") or "")
    end
  end
  if info.classID == 12 or (type(qi) == "table" and qi.isQuestItem) then return "quest", "任务物品" end
  if e.noValue or info.sellPrice <= 0 then
    if e.id == 6948 or info.name == "炉石" then return "keep", "炉石：回绑定的旅店用" end
    return "nosell"
  end

  local c, s = info.classID, info.subclassID
  local isGear = (c == 2 or c == 4) and info.equipLoc ~= "" and info.equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE"
  if isGear and ns.Gear then
    local v = ns.Gear.verdict(e.link)
    if v.kind == "loading" then return "loading" end
    if v.kind == "upgrade" then
      return "equip", "比身上的好" .. ((v.diff and v.diff ~= "") and ("（" .. v.diff .. "）") or "") .. "，右键点它换上"
    end
    if v.kind == "later" and v.wouldBe == "upgrade" then return "keep", v.reason .. "，到时候比身上的好" end
    if info.equipLoc == "INVTYPE_BODY" or info.equipLoc == "INVTYPE_TABARD" then return "maybe", "衬衣/战袍，只是好看" end
    if v.kind == "unknown" then return "maybe", v.reason end
    local why = (v.kind == "unusable") and ("你穿不了：" .. tostring(v.reason)) or "不如身上的"
    if info.quality >= 2 then why = why .. "（绿色装备放拍卖行能多卖点）" end
    return "sell", why
  end
  if info.quality == 0 then return "sell", "灰色垃圾" end
  if c == 1 then return "bag" end
  if c == 0 then return "keep" end
  if c == 7 then
    if s == 5 then return "maybe", "布：学急救可以做绷带" end
    if s == 8 then return "maybe", "肉：学烹饪才有用" end
    return "maybe", "学专业才有用"
  end
  if c == 9 then return "maybe", "配方：学了对应专业才有用，也可以放拍卖行" end
  if c == 13 then return "keep", "钥匙" end
  if (c == 6 or c == 11) and ns.playerClass() == "PALADIN" then return "sell", "圣骑士用不上" end
  if c == 5 then return "maybe", "施法材料，看你的职业用不用" end
  if c == 15 then return "sell", "杂物" end
  return "maybe"
end

---------------------------------------------------------------------------
-- 扫描整个背包
---------------------------------------------------------------------------
local report = { groups = {}, loading = false }

local function scan()
  objectivesDirty = true
  local groups, bagItems, loading = {}, {}, false
  for _, g in ipairs(GROUPS) do groups[g.key] = {} end
  if not (C_Container and C_Container.GetContainerNumSlots) then return { groups = groups } end
  local seen = {}
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    for slot = 1, (tonumber((ns.try(C_Container.GetContainerNumSlots, bag))) or 0) do
      local it = ns.try(C_Container.GetContainerItemInfo, bag, slot)
      if type(it) == "table" and type(it.hyperlink) == "string" and it.itemID then
        local e = { bag = bag, slot = slot, id = it.itemID, link = it.hyperlink, count = it.stackCount or 1,
                    noValue = it.hasNoValue, locked = it.isLocked }
        if C_Container.GetContainerItemQuestInfo then e.questInfo = ns.try(C_Container.GetContainerItemQuestInfo, bag, slot) end
        local group, why = classify(e)
        e.why = why
        if group == "loading" then
          loading = true
        elseif group == "bag" then
          e.cap = bagCapacity(e.link)
          bagItems[#bagItems + 1] = e
        else
          -- 同一种东西分几格放时合成一行显示（卖的时候还是一格一格卖）
          local key = group .. ":" .. e.id
          local row = seen[key]
          if row then
            row.count = row.count + e.count
            row.value = row.value + e.value
            table.insert(row.parts, e)
          else
            row = { name = e.name, link = e.link, count = e.count, value = e.value, why = why, parts = { e } }
            seen[key] = row
            table.insert(groups[group], row)
          end
        end
      end
    end
  end

  -- 任务只要 10 个、背包里有 59 个：留够 10 个，多出来的按平常的规矩分组（比如布放进“学了专业有用”）
  local moved = {}
  for _, row in ipairs(groups.quest) do
    local need = row.parts[1].need
    if type(need) == "number" and row.count > need then
      table.sort(row.parts, function(a, b) return a.count < b.count end)
      local keep, kept, rest = {}, 0, {}
      for _, e in ipairs(row.parts) do
        if kept < need then keep[#keep + 1] = e; kept = kept + e.count else rest[#rest + 1] = e end
      end
      for _, e in ipairs(rest) do
        e.skipQuest = true
        local g, why = classify(e)
        if groups[g] and g ~= "quest" then
          local key = g .. ":" .. e.id
          local r2 = moved[key]
          if not r2 then
            r2 = { name = e.name, link = e.link, count = 0, value = 0, parts = {},
                   why = ("任务只要 %d 个，这些是多出来的%s"):format(need, why and ("：" .. why) or "") }
            moved[key] = r2
            table.insert(groups[g], r2)
          end
          r2.count = r2.count + e.count
          r2.value = r2.value + (e.value or 0)
          table.insert(r2.parts, e)
        else
          keep[#keep + 1] = e; kept = kept + e.count
        end
      end
      if #keep < #row.parts then
        row.parts = keep
        row.count = kept
        row.value = 0
        for _, e in ipairs(keep) do row.value = row.value + (e.value or 0) end
        row.why = row.why .. ("，留了 %d 个"):format(kept)
      end
    end
  end

  -- 背包：先补空的背包栏，再换掉最小的
  local empty, sizes = equippedBags()
  table.sort(bagItems, function(a, b) return (a.cap or 0) > (b.cap or 0) end)
  for _, e in ipairs(bagItems) do
    local row = { name = e.name, link = e.link, count = 1, value = e.value, parts = { e } }
    if empty > 0 then
      empty = empty - 1
      row.why = ("有空的背包栏，装上多 %s 格：右键点它"):format(e.cap or "几")
      table.insert(groups.equip, row)
    elseif e.cap and sizes[1] and e.cap > sizes[1] then
      row.why = ("%s 格，比你身上最小的背包（%d 格）大：把它拖到右下角背包栏里那个小背包上换掉"):format(e.cap, sizes[1])
      sizes[1] = e.cap
      table.sort(sizes)
      table.insert(groups.equip, row)
    else
      row.why = "背包栏都满了，这个不比身上的大"
      table.insert(groups.sell, row)
    end
  end

  for _, g in ipairs(GROUPS) do
    table.sort(groups[g.key], function(a, b) return (a.value or 0) > (b.value or 0) end)
  end
  return { groups = groups, loading = loading }
end

---------------------------------------------------------------------------
-- 面板
---------------------------------------------------------------------------
local panel = CreateFrame("Frame", "SidekickBagPanel", UIParent)
panel:SetWidth(360)
panel:SetHeight(100)
panel:SetPoint("TOP", UIParent, "TOP", -40, -100)
panel:SetFrameStrata("DIALOG")
panel:SetClampedToScreen(true)
panel:SetMovable(true)
panel:EnableMouse(true)
panel:RegisterForDrag("LeftButton")
panel:SetScript("OnDragStart", panel.StartMoving)
panel:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  if ns.db then ns.db.bagPanelPos = { self:GetLeft(), self:GetTop() } end
end)
local bg = panel:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints()
bg:SetColorTexture(0, 0, 0, 0.85)
local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOPLEFT", 8, -6)
title:SetText("背包检查")
local text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
text:SetPoint("TOPLEFT", 8, -26)
text:SetWidth(344)
text:SetJustifyH("LEFT")
text:SetWordWrap(true)
if text.SetSpacing then text:SetSpacing(2) end

local close = CreateFrame("Button", nil, panel)
close:SetSize(22, 18)
close:SetPoint("TOPRIGHT", -2, -2)
local closeText = close:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
closeText:SetAllPoints()
closeText:SetText("X")
close:SetScript("OnClick", function() panel:Hide() end)

local sellBtn = CreateFrame("Button", nil, panel)
sellBtn:SetSize(344, 24)
sellBtn:SetPoint("TOPLEFT", 8, -26)
local sellBg = sellBtn:CreateTexture(nil, "BACKGROUND")
sellBg:SetAllPoints()
sellBg:SetColorTexture(0.55, 0.42, 0.05, 0.95)
local sellHl = sellBtn:CreateTexture(nil, "HIGHLIGHT")
sellHl:SetAllPoints()
sellHl:SetColorTexture(1, 1, 1, 0.2)
local sellText = sellBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
sellText:SetAllPoints()
sellText:SetTextColor(1, 1, 1)
sellBtn:Hide()

-- 第二个按钮：连“学了专业有用”的那一组也一起卖
local allBtn = CreateFrame("Button", nil, panel)
allBtn:SetSize(344, 22)
allBtn:SetPoint("TOPLEFT", 8, -54)
local allBg = allBtn:CreateTexture(nil, "BACKGROUND")
allBg:SetAllPoints()
allBg:SetColorTexture(0.35, 0.25, 0.1, 0.95)
local allHl = allBtn:CreateTexture(nil, "HIGHLIGHT")
allHl:SetAllPoints()
allHl:SetColorTexture(1, 1, 1, 0.2)
local allText = allBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
allText:SetAllPoints()
allBtn:Hide()

local function lineFor(row, showPrice)
  local s = "· " .. row.name
  if row.count and row.count > 1 then s = s .. " ×" .. row.count end
  if showPrice and row.value and row.value > 0 then s = s .. "  " .. ns.coins(row.value) end
  if row.why then s = s .. "\n    |cffa0a0a0" .. row.why .. "|r" end
  return s
end

local function plain(s)
  return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end

---------------------------------------------------------------------------
-- “留着不卖”：在面板上点一行就标成“留”，可以点好几样；再点一下改回“卖”
-- 记在 SidekickDB.keepItems 里，以后打开商人也不会自动卖它
---------------------------------------------------------------------------
local function isKept(id) return (id and ns.db and ns.db.keepItems and ns.db.keepItems[id]) and true or false end
B.isKept = isKept
local function toggleKeep(id)
  if not (ns.db and id) then return end
  ns.db.keepItems = ns.db.keepItems or {}
  if ns.db.keepItems[id] then ns.db.keepItems[id] = nil else ns.db.keepItems[id] = true end
end

local safeRender -- 下面定义
local rowPool, textPool = {}, {}

local function getRow(i)
  local r = rowPool[i]
  if r then return r end
  r = CreateFrame("Button", nil, panel)
  r:SetWidth(344)
  local hl = r:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.12)
  r.tagBg = r:CreateTexture(nil, "BACKGROUND")
  r.tagBg:SetPoint("TOPLEFT", 0, -1)
  r.tagBg:SetSize(30, 16)
  r.tag = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  r.tag:SetPoint("TOPLEFT", 0, -2)
  r.tag:SetWidth(30)
  r.label = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.label:SetPoint("TOPLEFT", 36, -2)
  r.label:SetWidth(308)
  r.label:SetJustifyH("LEFT")
  r.label:SetWordWrap(true)
  if r.label.SetSpacing then r.label:SetSpacing(2) end
  r:SetScript("OnClick", function(self)
    if not self.itemID or (ns.Vendor and ns.Vendor.isBusy()) then return end
    toggleKeep(self.itemID)
    if safeRender then safeRender() end
  end)
  r:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.link then pcall(GameTooltip.SetHyperlink, GameTooltip, self.link) end
    GameTooltip:AddLine(isKept(self.itemID) and "|cff40ff40点一下：改回“卖”|r" or "|cffff6060点一下：标成“留”，不卖它|r")
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  rowPool[i] = r
  return r
end

local function getText(i)
  local t = textPool[i]
  if t then return t end
  t = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  t:SetWidth(344)
  t:SetJustifyH("LEFT")
  t:SetWordWrap(true)
  if t.SetSpacing then t:SetSpacing(2) end
  textPool[i] = t
  return t
end

local function rowText(row, kept)
  local s = row.name
  if row.count and row.count > 1 then s = s .. " ×" .. row.count end
  if row.value and row.value > 0 then s = s .. "  " .. ns.coins(row.value) end
  if kept then
    s = "|cff909090" .. s .. "（你选了留着）|r"
  end
  if row.why then s = s .. "\n|cffa0a0a0" .. row.why .. "|r" end
  return s
end

local retries = 0
local function render()
  report = scan()
  local G = report.groups
  local atVendor = ns.Vendor and ns.Vendor.isOpen()
  local busy = ns.Vendor and ns.Vendor.isBusy()

  -- 要卖的件数和钱数（不算标了“留”的）
  local function tally(key)
    local total, count, kept = 0, 0, 0
    for _, row in ipairs(G[key]) do
      if isKept(row.parts[1].id) then kept = kept + 1
      else total = total + (row.value or 0); count = count + #row.parts end
    end
    return total, count, kept
  end
  local sellTotal, sellCount, sellKept = tally("sell")
  local maybeTotal, maybeCount, maybeKept = tally("maybe")

  local blocks = {}
  local function addText(str) blocks[#blocks + 1] = { text = str } end
  if #G.sell + #G.maybe > 0 then
    addText("|cffffd100点一行就标成“留”，不会卖它；可以点好几样，再点一下改回“卖”。|r|cffa0a0a0标了“留”的东西以后打开商人也不会被自动卖掉|r")
  end
  if not atVendor and sellCount > 0 then
    addText("|cffa0a0a0走到任意商人旁边右键点他，这里会出现“一键卖掉”按钮|r")
  end
  for _, g in ipairs(GROUPS) do
    local list = G[g.key]
    -- 在商人旁边只列跟卖东西有关的几组，面板短一点
    if atVendor and (g.key == "keep" or g.key == "nosell") then list = {} end
    if #list > 0 then
      local head = g.title
      if g.key == "sell" then head = head .. ("  要卖的共 %s"):format(ns.coins(sellTotal)) end
      if g.key == "maybe" then head = head .. ("  共 %s"):format(ns.coins(maybeTotal)) end
      addText(" ")
      addText(head)
      local clickable = (g.key == "sell" or g.key == "maybe")
      for _, row in ipairs(list) do
        if clickable then blocks[#blocks + 1] = { row = row } else addText(lineFor(row, false)) end
      end
    end
  end
  if #blocks == 0 then addText("背包是空的") end
  if report.loading then addText("|cffa0a0a0有几件东西的数据还在加载，稍等会自动刷新|r") end

  -- 按钮放在最上面，面板再长也点得到
  local top = 26
  local function skipped(n) return n > 0 and ("，跳过你留的 %d 样"):format(n) or "" end
  if atVendor and sellCount > 0 then
    sellText:SetText(busy and "正在卖……"
      or ("一键卖掉“可以卖”的 %d 件（%s）%s"):format(sellCount, ns.coins(sellTotal), skipped(sellKept)))
    sellBtn:Show()
    top = top + 28
  else
    sellBtn:Hide()
  end
  if atVendor and maybeCount > 0 then
    allBtn:ClearAllPoints()
    allBtn:SetPoint("TOPLEFT", 8, -top)
    if sellCount > 0 then
      allText:SetText(("连“学了专业有用”的也卖掉（再多 %d 件，%s）%s"):format(maybeCount, ns.coins(maybeTotal), skipped(maybeKept)))
    else
      allText:SetText(("卖掉“学了专业有用”的 %d 件（%s）%s"):format(maybeCount, ns.coins(maybeTotal), skipped(maybeKept)))
    end
    allBtn:Show()
    top = top + 26
  else
    allBtn:Hide()
  end

  text:Hide()
  local y, ri, ti = top, 0, 0
  local out = {}
  for _, b in ipairs(blocks) do
    if b.row then
      ri = ri + 1
      local r = getRow(ri)
      local id = b.row.parts[1].id
      local kept = isKept(id)
      r.itemID, r.link = id, b.row.link
      r.tag:SetText(kept and "|cffff6060留|r" or "|cff40ff40卖|r")
      if kept then r.tagBg:SetColorTexture(0.45, 0.08, 0.08, 0.9) else r.tagBg:SetColorTexture(0.08, 0.35, 0.08, 0.9) end
      r.label:SetText(rowText(b.row, kept))
      local h = math.max(r.label:GetStringHeight() or 14, 16) + 6
      r:SetHeight(h)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -y)
      r:Show()
      y = y + h
      out[#out + 1] = (kept and "[留] " or "[卖] ") .. plain(rowText(b.row, false))
    else
      ti = ti + 1
      local t = getText(ti)
      t:SetText(b.text)
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -y)
      t:Show()
      y = y + (t:GetStringHeight() or 12) + 2
      out[#out + 1] = plain(b.text)
    end
  end
  for i = ri + 1, #rowPool do rowPool[i]:Hide(); rowPool[i].itemID = nil end
  for i = ti + 1, #textPool do textPool[i]:Hide() end
  panel:SetHeight(y + 8)

  if ns.db then
    ns.db.bagReport = { when = date and date("%m-%d %H:%M") or "", lines = out }
  end
  if report.loading and retries < 10 then
    retries = retries + 1
    ns.after(0.5, function() if panel:IsShown() then render() end end)
  end
end

safeRender = function()
  local ok, err = pcall(render)
  if not ok then
    ns.fail("bags", err)
    for _, r in ipairs(rowPool) do r:Hide() end
    for _, t in ipairs(textPool) do t:Hide() end
    text:ClearAllPoints()
    text:SetPoint("TOPLEFT", 8, -26)
    text:SetText("|cffff4040背包检查出错了：|r" .. tostring(err))
    text:Show()
  end
end

local function sellGroups(keys)
  if not (ns.Vendor and ns.Vendor.isOpen()) then return end
  local entries = {}
  for _, key in ipairs(keys) do
    for _, row in ipairs(report.groups[key] or {}) do
      for _, e in ipairs(row.parts) do
        if not e.locked and not isKept(e.id) then entries[#entries + 1] = e end
      end
    end
  end
  if ns.Vendor.sellEntries(entries) then
    sellText:SetText("正在卖……")
    sellBtn:Show()
  end
end
sellBtn:SetScript("OnClick", function() sellGroups({ "sell" }) end)
allBtn:SetScript("OnClick", function() sellGroups({ "sell", "maybe" }) end)

function B.show()
  retries = 0
  panel:Show()
  safeRender()
end

function B.refresh()
  if panel:IsShown() then
    ns.after(0.3, function() if panel:IsShown() then safeRender() end end)
  end
end

-- 鼠标提示：不是装备的东西，在提示框里写一句“可以卖 / 任务要用 / 留着用”
local function onTooltip(tooltip, data)
  if not (ns.db and ns.db.bagpanel) then return end
  if tooltip ~= GameTooltip then return end
  local link
  if TooltipUtil and TooltipUtil.GetDisplayedItem then
    local ok, _, l = pcall(TooltipUtil.GetDisplayedItem, tooltip)
    if ok then link = l end
  end
  if not link and type(data) == "table" then link = data.hyperlink end
  if type(link) ~= "string" or ns.secret(link) then return end
  local info = getInfo(link)
  if not info then return end
  if (info.classID == 2 or info.classID == 4) and info.equipLoc ~= "" and info.equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" then
    return -- 装备由“装备建议”那一行负责
  end
  if info.classID == 1 then return end
  local group, why = classify({ link = link, count = 1 })
  if not TIP[group] then return end
  local id = tonumber(link:match("item:(%d+)"))
  if (group == "sell" or group == "maybe") and isKept(id) then
    tooltip:AddLine("小帮手：你选了留着，不会卖它（在背包检查里再点一下可以改回）", 1, 1, 1, true)
    tooltip:Show()
    return
  end
  tooltip:AddLine("小帮手：" .. TIP[group] .. (why and ("（" .. why .. "）") or ""), 1, 1, 1, true)
  tooltip:Show()
end

table.insert(ns.inits, function()
  if ns.db.bagPanelPos and ns.db.bagPanelPos[1] then
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", ns.db.bagPanelPos[1], ns.db.bagPanelPos[2])
  end
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
      local ok, err = pcall(onTooltip, tooltip, data)
      if not ok then ns.fail("bagtip", err) end
    end)
  end
end)
panel:Hide()

ns.on("QUEST_LOG_UPDATE", function() objectivesDirty = true end)
ns.on("BAG_UPDATE_DELAYED", B.refresh)
ns.on("PLAYER_EQUIPMENT_CHANGED", B.refresh)
-- 打开商人：等自动卖垃圾卖完，只要还有“可以卖”“学了专业有用”“该换上”的东西，就弹出面板
-- （以前只看“可以卖”那一组：剩下的全是布、肉这类东西时面板不弹，第二个按钮也就看不到）
local afterAutoSell
local function afterAutoSellBody(tries)
  if not (ns.Vendor and ns.Vendor.isOpen()) then return end
  if panel:IsShown() then return end
  if ns.Vendor.isBusy() and tries < 30 then
    ns.after(0.5, function() afterAutoSell(tries + 1) end)
    return
  end
  local r = scan()
  local n = 0
  for _, key in ipairs({ "sell", "maybe", "equip" }) do
    for _, row in ipairs(r.groups[key]) do
      if key == "equip" or not isKept(row.parts[1].id) then n = n + #row.parts end
    end
  end
  if n > 0 then
    B.show()
  elseif r.loading and tries < 30 then
    ns.after(0.5, function() afterAutoSell(tries + 1) end)
  else
    local q, k = #r.groups.quest, 0
    for _, key in ipairs({ "sell", "maybe" }) do
      for _, row in ipairs(r.groups[key]) do if isKept(row.parts[1].id) then k = k + 1 end end
    end
    local notes = {}
    if q > 0 then notes[#notes + 1] = ("%d 样是任务要用的"):format(q) end
    if k > 0 then notes[#notes + 1] = ("%d 样是你标了“留”的"):format(k) end
    ns.say(("背包里没有别的能卖的了%s。想看全部东西或改“留/卖”，输入 /sk bags"):format(
      #notes > 0 and ("（" .. table.concat(notes, "，") .. "，帮你留着）") or ""))
  end
end

-- 出错了要说出来：以前背包检查一出错，面板就悄悄不弹了
afterAutoSell = function(tries)
  local ok, err = pcall(afterAutoSellBody, tries)
  if not ok then
    ns.fail("bagpanel", err)
    ns.say("背包检查出错了，卖东西的面板弹不出来（截图发给 CC 看）：" .. tostring(err))
  end
end

ns.on("MERCHANT_SHOW", function()
  if not (ns.db and ns.db.bagpanel) then return end
  if IsShiftKeyDown and IsShiftKeyDown() then return end
  ns.after(0.6, function() afterAutoSell(0) end)
end)
ns.on("MERCHANT_CLOSED", function()
  if panel:IsShown() then panel:Hide() end
end)

-- 背包满了时：找出最不值钱的一格，告诉你丢哪个能腾出位置
function B.cheapest()
  local r = scan()
  local best
  for _, key in ipairs({ "sell", "maybe" }) do
    for _, row in ipairs(r.groups[key]) do
      for _, e in ipairs(row.parts) do
        if not isKept(e.id) and (not best or (e.value or 0) < (best.value or 0)) then best = e end
      end
    end
    if best then break end
  end
  return best
end

-- 任务日志里有没有要这件东西的（比如赤脊山炖肉要的肉）
function B.questNeeds(name)
  if type(name) ~= "string" or name == "" or ns.secret(name) then return false end
  objectivesDirty = true
  return questFor(name) ~= nil
end

-- 背包满了捡东西时（LootRoom.lua）：能扔掉腾格子的东西里最便宜的一格
--   · “可以卖”那一组：灰色垃圾、不如身上的装备、杂物
--   · “学了专业有用”那一组里的材料（布、肉、草药……），一格整堆卖不到 maxMat 铜的
--   · 任务要用的、留着用的、商人不收的、比身上好的、标了“留”的都不在这两组里，不会扔
function B.cheapestToDrop(maxMat)
  local r = scan()
  local best
  local function consider(e)
    if e.bag and e.slot and not e.locked and not isKept(e.id) and type(e.value) == "number"
       and (not best or e.value < best.value) then
      best = e
    end
  end
  for _, row in ipairs(r.groups.sell or {}) do
    for _, e in ipairs(row.parts) do consider(e) end
  end
  for _, row in ipairs(r.groups.maybe or {}) do
    for _, e in ipairs(row.parts) do
      if e.classID == 7 and (e.value or 0) <= (maxMat or 100) then consider(e) end
    end
  end
  return best
end

local lastFullHint = 0
ns.on("UI_ERROR_MESSAGE", function(_, msg)
  if ns.secret(msg) or type(msg) ~= "string" then return end
  if msg ~= ERR_INV_FULL and msg ~= INVENTORY_FULL then return end
  -- 刚在拾取窗口里处理过（腾了格子或者已经说过为什么不腾）：不再重复说
  if ns.lootRoomAt and GetTime() - ns.lootRoomAt < 3 then return end
  if GetTime() - lastFullHint < 8 then return end
  lastFullHint = GetTime()
  local e = B.cheapest()
  local hint = "背包满了，所以东西（包括任务物品）拿不到。"
  if e then
    hint = hint .. ("最不值钱的是 %s%s（%s）：打开背包，把它拖到背包外面的空地上松手，点“是”丢掉，就能腾出一格")
      :format(e.link or e.name, (e.count or 1) > 1 and (" ×" .. e.count) or "", ns.coins(e.value or 0))
  else
    hint = hint .. "输入 /sk bags 看看哪些可以丢或卖"
  end
  ns.say(hint)
  if UIErrorsFrame and UIErrorsFrame.AddMessage then
    UIErrorsFrame:AddMessage("背包满了！" .. (e and ("丢掉 " .. e.name .. " 腾一格") or "先清背包"), 1, 0.5, 0.1)
  end
end)

ns.commands.bags = B.show
ns.commands.bag = B.show
