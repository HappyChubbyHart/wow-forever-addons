-- 信箱：常用收件人。打开信箱时自动填好默认收件人；信箱旁边有一列名字。
--   · 点名字：填成收件人，并且按他的职业，把背包里“他能用、你用不了”的装备自动放进附件
--   · 点“寄出”：一键寄给他（没放东西时先自动放，再寄）
--   · 名字左边的小格子是他的职业，点一下可以换
-- 寄钱要过游戏自己的确认，所以寄钱时只填名字，让你点游戏的“寄出”。
local ADDON, ns = ...

local MAX_CONTACTS = 8
local FIRST_CONTACT = nil -- 想一打开信箱就默认填某个人：把 nil 换成他的角色名，比如 "某某某"
local FIRST_CLASS = "MAGE"

---------------------------------------------------------------------------
-- 各职业能用的武器、护甲（经典版规则）
-- 武器小类：0 单手斧 1 双手斧 2 弓 3 枪 4 单手锤 5 双手锤 6 长柄 7 单手剑 8 双手剑 10 法杖
--           13 拳套 14 杂项 15 匕首 16 投掷 18 弩 19 魔杖 20 鱼竿
-- 护甲小类：0 杂项（戒指、项链、饰品） 1 布 2 皮 3 锁 4 板 6 盾 7 圣契 8 神像 9 图腾
---------------------------------------------------------------------------
local function set(list) local t = {} for _, v in ipairs(list) do t[v] = true end return t end
local PROF = {
  WARRIOR = { w = set { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 }, a = set { 0, 1, 2, 3, 4, 6 } },
  PALADIN = { w = set { 0, 1, 4, 5, 6, 7, 8 },                        a = set { 0, 1, 2, 3, 4, 6, 7 } },
  HUNTER  = { w = set { 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 },     a = set { 0, 1, 2, 3 } },
  ROGUE   = { w = set { 2, 3, 4, 7, 13, 15, 16, 18 },                  a = set { 0, 1, 2 } },
  PRIEST  = { w = set { 4, 10, 15, 19 },                               a = set { 0, 1 } },
  SHAMAN  = { w = set { 0, 1, 4, 5, 10, 13, 15 },                      a = set { 0, 1, 2, 3, 6, 9 } },
  MAGE    = { w = set { 7, 10, 15, 19 },                               a = set { 0, 1 } },
  WARLOCK = { w = set { 7, 10, 15, 19 },                               a = set { 0, 1 } },
  DRUID   = { w = set { 4, 5, 6, 10, 13, 15 },                         a = set { 0, 1, 2, 8 } },
}
local CLASS_ORDER = { "MAGE", "PRIEST", "WARLOCK", "ROGUE", "DRUID", "HUNTER", "SHAMAN", "WARRIOR", "PALADIN" }
local ZH = { WARRIOR = "战士", PALADIN = "圣骑士", HUNTER = "猎人", ROGUE = "潜行者", PRIEST = "牧师",
             SHAMAN = "萨满", MAGE = "法师", WARLOCK = "术士", DRUID = "德鲁伊" }
local function className(cls)
  if not cls then return nil end
  return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cls]) or ZH[cls] or cls
end
local function classColor(cls)
  local c = cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
  if c and c.colorStr then return "|c" .. c.colorStr end
  return "|cffffffff"
end

-- 按职业规则：这个职业能不能装备这件（nil = 不是装备）
local function canEquip(cls, classID, sub)
  local p = PROF[cls]
  if not p or not sub then return nil end
  if classID == 2 then return p.w[sub] or sub == 14 or sub == 20 or false end
  if classID == 4 then return p.a[sub] or false end
  return nil
end

-- 提示框里的“职业：法师、术士”这一行
local classLinePrefix
local function classRestriction(link)
  if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then return nil end
  if not classLinePrefix then
    local fmt = ITEM_CLASSES_ALLOWED or "职业：%s"
    classLinePrefix = fmt:gsub("%%s", ""):gsub("[%(%)%.%%%+%-%*%?%[%^%$]", "%%%0")
  end
  local ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
  if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
  for _, line in ipairs(data.lines) do
    local t = line.leftText
    if type(t) == "string" and not ns.secret(t) and t:find("^" .. classLinePrefix) then return t end
  end
end

---------------------------------------------------------------------------
-- 名单
---------------------------------------------------------------------------
local function db() return ns.db end
local function contacts()
  local d = db()
  if not d then return {} end
  if type(d.mailContacts) ~= "table" then d.mailContacts = { FIRST_CONTACT } end
  if not d.mailDefault then d.mailDefault = d.mailContacts[1] end
  if type(d.mailClass) ~= "table" then d.mailClass = FIRST_CONTACT and { [FIRST_CONTACT] = FIRST_CLASS } or {} end
  return d.mailContacts
end
local function classOf(name) contacts() return db().mailClass[name] end
local function cycleClass(name)
  contacts()
  local cur = db().mailClass[name]
  local idx = 0
  for i, c in ipairs(CLASS_ORDER) do if c == cur then idx = i end end
  db().mailClass[name] = CLASS_ORDER[idx + 1] -- 最后一个之后变回“没设”
end

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

local function addContact(name)
  name = trim(name)
  if name == "" then return false end
  local list = contacts()
  for _, n in ipairs(list) do if n:lower() == name:lower() then return false end end
  table.insert(list, name)
  while #list > MAX_CONTACTS do table.remove(list, 1) end
  return true
end

local function removeContact(name)
  local list = contacts()
  for i, n in ipairs(list) do
    if n == name then table.remove(list, i) break end
  end
  if db().mailDefault == name then db().mailDefault = list[1] end
end

---------------------------------------------------------------------------
-- 寄信窗口
---------------------------------------------------------------------------
local function nameBox() return SendMailNameEditBox end

local function fillName(name)
  local box = nameBox()
  if not (box and name) then return end
  box:SetText(name)
  box:ClearFocus()
  if SendMailFrame_CanSend then pcall(SendMailFrame_CanSend) end
end

local function showSendTab()
  if MailFrameTab_OnClick and MailFrame and MailFrame:IsShown() then pcall(MailFrameTab_OnClick, nil, 2) end
end

local function maxAttach() return ATTACHMENTS_MAX_SEND or 12 end

local function hasAttachment()
  if not HasSendMailItem then return false end
  for i = 1, maxAttach() do
    if HasSendMailItem(i) then return true end
  end
  return false
end

local function freeAttachSlots()
  local out = {}
  if not HasSendMailItem then return out end
  for i = 1, maxAttach() do
    if not HasSendMailItem(i) then out[#out + 1] = i end
  end
  return out
end

local function moneyTyped()
  if not (MoneyInputFrame_GetCopper and SendMailMoney) then return 0 end
  local ok, c = pcall(MoneyInputFrame_GetCopper, SendMailMoney)
  return ok and tonumber(c) or 0
end

local function firstItemName()
  if not GetSendMailItem then return nil end
  for i = 1, maxAttach() do
    local name = GetSendMailItem(i)
    if name then return name end
  end
end

---------------------------------------------------------------------------
-- 背包里“他能用、你用不了”的东西
---------------------------------------------------------------------------
local function candidates(cls)
  local out = {}
  local me = ns.playerClass()
  if not (cls and PROF[cls] and C_Container and C_Container.GetContainerNumSlots) then return out end
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local hisName, myName = className(cls), className(me)
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    for slot = 1, (tonumber((ns.try(C_Container.GetContainerNumSlots, bag))) or 0) do
      local it = ns.try(C_Container.GetContainerItemInfo, bag, slot)
      if type(it) == "table" and it.hyperlink and not it.isBound and not it.isLocked and (it.quality or 1) >= 1 then
        local ok, name, _, _, _, _, _, _, _, equipLoc, _, _, classID, sub = pcall(getInfo, it.hyperlink)
        if ok and name and equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" then
          local his, mine = canEquip(cls, classID, sub), canEquip(me, classID, sub)
          local restrict = classRestriction(it.hyperlink)
          if restrict then
            -- 有职业限制时以提示框为准
            his = his ~= false and restrict:find(hisName, 1, true) ~= nil
            mine = mine and restrict:find(myName or "?", 1, true) ~= nil
          end
          if his and not mine then
            out[#out + 1] = { bag = bag, slot = slot, link = it.hyperlink, name = name }
          end
        end
      end
    end
  end
  return out
end

local attaching = false
-- 把东西一件一件放进附件（每件隔 0.15 秒，等游戏反应过来）。放完调用 done(放了几件, 还剩几件)
local function attachFor(name, done)
  local cls = classOf(name)
  if not cls then
    if done then done(0, 0, "noclass") end
    return
  end
  if attaching then return end
  local list = candidates(cls)
  local free = freeAttachSlots()
  local n = math.min(#list, #free)
  if n == 0 then
    if done then done(0, #list, (#free == 0) and "full" or "none") end
    return
  end
  attaching = true
  local i, names = 0, {}
  local function step()
    i = i + 1
    if i > n or not (MailFrame and MailFrame:IsShown()) then
      attaching = false
      if CursorHasItem and CursorHasItem() and ClearCursor then ClearCursor() end
      if done then done(#names, #list - #names, nil, names) end
      return
    end
    local e = list[i]
    local ok = pcall(function()
      if CursorHasItem and CursorHasItem() then ClearCursor() end
      C_Container.PickupContainerItem(e.bag, e.slot)
      ClickSendMailItemButton(free[i])
    end)
    if ok then names[#names + 1] = e.link or e.name end
    ns.after(0.15, step)
  end
  step()
end

local function attachMessage(name, put, left, why, names)
  local cls = classOf(name)
  if why == "noclass" then
    return ("%s 还没设职业：点名字左边的小格子选一下，以后点名字就会自动放好他能用的东西"):format(name)
  elseif why == "full" then
    return "附件格子满了，先寄掉这一封"
  elseif why == "none" or put == 0 then
    return ("背包里没有%s能用、你用不了的装备"):format(className(cls) or "他")
  end
  local s = ("已放进 %d 件%s能用、你用不了的：%s"):format(put, className(cls) or "", table.concat(names or {}, "、"))
  if left > 0 then s = s .. ("。还有 %d 件放不下（一封最多 %d 件），寄完再点一次"):format(left, maxAttach()) end
  return s
end

---------------------------------------------------------------------------
-- 寄出
---------------------------------------------------------------------------
local function doSend(name)
  local body = SendMailBodyEditBox and SendMailBodyEditBox:GetText() or ""
  local subject = SendMailSubjectEditBox and trim(SendMailSubjectEditBox:GetText()) or ""
  if subject == "" then
    subject = firstItemName() or "给你的信"
    if SendMailSubjectEditBox then SendMailSubjectEditBox:SetText(subject) end
  end
  local ok, err = pcall(SendMail, name, subject, body)
  if not ok then
    ns.say("寄不出去：" .. tostring(err) .. "。请点信箱下面的“寄出”按钮")
  else
    ns.say(("正在寄给 %s ……"):format(name))
  end
end

local function sendTo(name)
  showSendTab()
  fillName(name)
  if moneyTyped() > 0 then
    ns.say(("收件人已经填成 %s。寄钱要你自己点信箱下面的“寄出”，游戏会再问你确认一次"):format(name))
    return
  end
  local body = SendMailBodyEditBox and SendMailBodyEditBox:GetText() or ""
  if hasAttachment() or trim(body) ~= "" then
    doSend(name)
    return
  end
  -- 什么都没放：先按他的职业自动放，再寄
  attachFor(name, function(put, left, why, names)
    if put > 0 then
      ns.say(attachMessage(name, put, left, why, names))
      ns.after(0.4, function()
        if MailFrame and MailFrame:IsShown() and hasAttachment() then doSend(name) end
      end)
    else
      ns.say(attachMessage(name, put, left, why, names)
        .. "。想寄别的：背包里右键点物品放进附件，再点“寄出”")
    end
  end)
end

---------------------------------------------------------------------------
-- 信箱旁边的名单（挂在信箱窗口上：信箱一关，名单跟着消失）
---------------------------------------------------------------------------
local panel = CreateFrame("Frame", "SidekickMailPanel", UIParent)
panel:SetSize(240, 60)
panel:Hide()
local bg = panel:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints()
bg:SetColorTexture(0, 0, 0, 0.8)
local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOPLEFT", 8, -6)
title:SetText("常用收件人")
local hint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
hint:SetWidth(224)
hint:SetJustifyH("LEFT")
hint:SetWordWrap(true)

local function flatButton(parent, w, h, r, g, b)
  local btn = CreateFrame("Button", nil, parent)
  btn:SetSize(w, h)
  btn.bg = btn:CreateTexture(nil, "BACKGROUND")
  btn.bg:SetAllPoints()
  btn.bg:SetColorTexture(r, g, b, 0.95)
  local hl = btn:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.2)
  btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  btn.text:SetAllPoints()
  return btn
end

local function tip(btn, lines)
  btn:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    for i, l in ipairs(lines(self)) do
      if i == 1 then GameTooltip:AddLine(l) else GameTooltip:AddLine(l, 1, 1, 1, true) end
    end
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

local rows = {}
local render
local function getRow(i)
  if rows[i] then return rows[i] end
  local r = {}
  r.cls = flatButton(panel, 44, 20, 0.12, 0.12, 0.12)
  r.cls:SetScript("OnClick", function(self) cycleClass(self.who) render() end)
  tip(r.cls, function(self)
    return { "他的职业：" .. (className(classOf(self.who)) or "没设"),
             "点一下换成下一个职业。设好以后，点他的名字会自动放进“他能用、你用不了”的装备" }
  end)
  r.name = flatButton(panel, 122, 20, 0.15, 0.15, 0.2)
  r.name.text:SetJustifyH("LEFT")
  r.name.text:ClearAllPoints()
  r.name.text:SetPoint("LEFT", 6, 0)
  r.name.text:SetPoint("RIGHT", -4, 0)
  r.name:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.name:SetScript("OnClick", function(self, button)
    local who = self.who
    if button == "RightButton" then
      removeContact(who)
      ns.say(("已从名单里删掉 %s"):format(who))
      render()
      return
    end
    db().mailDefault = who
    showSendTab()
    fillName(who)
    render()
    attachFor(who, function(put, left, why, names) ns.say(attachMessage(who, put, left, why, names)) end)
  end)
  tip(r.name, function(self)
    local cls = classOf(self.who)
    return { self.who,
             "左键：填成收件人（以后默认寄给他）" .. (cls and ("，并放进" .. className(cls) .. "能用、你用不了的装备") or ""),
             "|cffff8080右键：从名单里删掉|r" }
  end)
  r.send = flatButton(panel, 52, 20, 0.55, 0.42, 0.05)
  r.send.text:SetText("寄出")
  r.send:SetScript("OnClick", function(self) sendTo(self.who) render() end)
  tip(r.send, function(self)
    return { "一键寄给 " .. tostring(self.who),
             "附件里有东西就直接寄；没放东西就先按他的职业自动放，再寄。寄钱要你自己点游戏的“寄出”" }
  end)
  rows[i] = r
  return r
end

local addBtn = flatButton(panel, 224, 20, 0.1, 0.3, 0.1)
addBtn.text:SetText("+ 把收件人框里的名字加进名单")
addBtn:SetScript("OnClick", function()
  local box = nameBox()
  local name = box and trim(box:GetText()) or ""
  if name == "" then
    ns.say("先在信箱“收件人”那一栏输入名字，再点这个按钮")
  elseif addContact(name) then
    ns.say(("已把 %s 加进常用收件人。点名字左边的小格子可以设他的职业"):format(name))
  else
    ns.say(("%s 已经在名单里了"):format(name))
  end
  render()
end)

render = function()
  local list = contacts()
  local y = -26
  for i, who in ipairs(list) do
    local r = getRow(i)
    r.cls.who, r.name.who, r.send.who = who, who, who
    local cls = classOf(who)
    r.cls.text:SetText(cls and (classColor(cls) .. className(cls) .. "|r") or "|cff808080职业?|r")
    local isDefault = (who == db().mailDefault)
    r.name.text:SetText((isDefault and "|cffffd100★ " or "|cffffffff") .. who .. "|r")
    r.cls:ClearAllPoints()
    r.cls:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, y)
    r.name:ClearAllPoints()
    r.name:SetPoint("LEFT", r.cls, "RIGHT", 3, 0)
    r.send:ClearAllPoints()
    r.send:SetPoint("LEFT", r.name, "RIGHT", 3, 0)
    r.cls:Show(); r.name:Show(); r.send:Show()
    y = y - 23
  end
  for i = #list + 1, #rows do rows[i].cls:Hide(); rows[i].name:Hide(); rows[i].send:Hide() end
  addBtn:ClearAllPoints()
  addBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, y - 2)
  y = y - 26
  hint:SetText("★ 默认收件人，打开信箱自动填好。点名字：自动放进他能用、你用不了的装备；点“寄出”一键寄。寄过信的新名字会自动加进来")
  hint:ClearAllPoints()
  hint:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, y - 2)
  y = y - 4 - (hint:GetStringHeight() or 20)
  panel:SetHeight(-y + 6)
end

---------------------------------------------------------------------------
-- 打开信箱 / 寄完信
---------------------------------------------------------------------------
local lastTo
local hooked = false
local pendingSwitch = false

local function hookOnce()
  if hooked then return end
  hooked = true
  if type(SendMail) == "function" then
    hooksecurefunc("SendMail", function(name) lastTo = name end)
  end
  -- 寄完一封，游戏会清空收件人；帮你填回默认的，方便接着寄
  if type(SendMailFrame_Reset) == "function" then
    hooksecurefunc("SendMailFrame_Reset", function()
      if ns.db and ns.db.mail and MailFrame and MailFrame:IsShown() and ns.db.mailDefault then
        fillName(ns.db.mailDefault)
      end
    end)
  end
  -- 名单挂在信箱窗口上：信箱关了它就跟着隐藏（以前只靠“信箱关闭”通知，有时收不到，名单就一直留在屏幕上）
  if MailFrame then
    panel:SetParent(MailFrame)
    panel:SetFrameStrata(MailFrame:GetFrameStrata() or "HIGH")
    panel:SetFrameLevel((MailFrame:GetFrameLevel() or 1) + 5)
    if MailFrame.HookScript then MailFrame:HookScript("OnHide", function() panel:Hide() end) end
  end
end

ns.on("MAIL_SHOW", function()
  if not (ns.db and ns.db.mail) then return end
  hookOnce()
  contacts()
  ns.after(0.15, function()
    if not (MailFrame and MailFrame:IsShown()) then return end
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", 4, 0)
    render()
    panel:Show()
    local box = nameBox()
    if box and trim(box:GetText()) == "" and ns.db.mailDefault then fillName(ns.db.mailDefault) end
  end)
  pendingSwitch = true
end)

-- 收件箱读完了、里面没有信：直接切到“寄信”（有信就留在收件箱，免得你漏看）
ns.on("MAIL_INBOX_UPDATE", function()
  if not pendingSwitch or not (ns.db and ns.db.mail) then return end
  pendingSwitch = false
  local n = GetInboxNumItems and GetInboxNumItems()
  if tonumber(n) == 0 then showSendTab() end
end)

ns.on("MAIL_CLOSED", function() panel:Hide(); pendingSwitch = false; attaching = false end)

ns.on("MAIL_SEND_SUCCESS", function()
  if not (ns.db and ns.db.mail) then return end
  if lastTo and trim(lastTo) ~= "" then
    if addContact(lastTo) then ns.say(("已把 %s 加进常用收件人，下次直接点名字就行"):format(trim(lastTo))) end
    ns.say(("寄出去了：%s"):format(trim(lastTo)))
  end
  lastTo = nil
  if panel:IsShown() then render() end
end)

ns.on("MAIL_FAILED", function() lastTo = nil end)
