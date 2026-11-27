-- 技能栏检查：学了的技能有没有放上技能栏、每个键是什么、什么时候按。
-- 点“一键放好”：没放上的技能放进下面那排的空格子，吃完了的食物按钮换成包里现在有的，旧等级换成新等级。
-- 只在你点按钮时才改技能栏，不会自己动；每次改之前记下原样，点“撤销”就能改回去。
-- /sk bars 打开。学了新技能、又没放上技能栏时会自动弹一次。
local ADDON, ns = ...
local B = {}
ns.Bars = B

local MAXSLOT = 180

-- 每个技能一句话：干什么用、什么时候按（没写的用游戏自己的说明）
local WHAT = {
  ["攻击"] = "普通攻击。右键点怪也会自动开始打",
  ["正义圣印"] = "打怪时一直开着，每一下普攻多打神圣伤害",
  ["十字军圣印"] = "让你攻击变快。打难打的怪：先开它再审判，然后换回正义圣印",
  ["审判"] = "把身上的圣印打到怪身上，好了就按",
  ["神圣打击"] = "近战技能，好了就按",
  ["圣光术"] = "给自己加血（要读条）。先晕住怪再加更稳",
  ["制裁之锤"] = "把怪晕住几秒：趁机加血，或者打断它放法术",
  ["圣佑术"] = "短时间保护你。被几只怪围住时开，再加血",
  ["保护祝福"] = "几秒内不受物理伤害，但也不能攻击。快死时右键给自己；也能左键救队友",
  ["圣疗术"] = "一下回满血，冷却很长。最后的救命手段",
  ["力量祝福"] = "加攻击强度，持续 1 小时。左键给你选中的人，右键给自己。给战士、盗贼",
  ["智慧祝福"] = "回蓝更快，持续 1 小时。左键给你选中的人，右键给自己。给法师、牧师这些用蓝的",
  ["自由祝福"] = "解除减速和定身。左键给选中的人，右键给自己",
  ["虔诚光环"] = "加护甲，少挨物理伤害。开哪个光环小帮手按怪帮你算（/sk 光环）",
  ["惩罚光环"] = "怪打中你一下还它几点伤害，怪死得快。开哪个光环小帮手按怪帮你算（/sk 光环）",
  ["正义之怒"] = "下副本当坦克时才开，自己练级不用",
  ["纯净术"] = "解掉身上的中毒和疾病",
  ["救赎"] = "复活死了的队友（打完架才能用）",
  ["生存意志"] = "人类种族技能：被晕住、被定住时按一下解除",
  ["感知"] = "人类种族技能：更容易看到潜行的敌人",
}
local SKIP = { ["语言"] = true }

local function bank() return (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0 end
local function inCombat() return InCombatLockdown and InCombatLockdown() end
local hasAction = (C_ActionBar and C_ActionBar.HasAction) or HasAction
local function spellName(id) return C_Spell and C_Spell.GetSpellName and ns.try(C_Spell.GetSpellName, id) end
local function itemName(id)
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  return (ns.try(getInfo, id))
end
local function itemCount(id) return (C_Item and C_Item.GetItemCount and tonumber((ns.try(C_Item.GetItemCount, id)))) or 0 end

local function orderOf(name)
  if name:find("光环", 1, true) then return 1 end
  if name:find("祝福", 1, true) then return 2 end
  if name:find("圣印", 1, true) then return 3 end
  if name == "纯净术" then return 4 end
  return 5
end

-- 这个东西是吃的还是喝的
local function foodKind(itemID)
  if not (C_Item and C_Item.GetItemSpell) then return nil end
  local s = ns.try(C_Item.GetItemSpell, itemID)
  if type(s) ~= "string" then return nil end
  if s:find("进食饮水", 1, true) or s:find("Refreshment", 1, true) then return "both" end
  if s:find("喝水", 1, true) or s:find("饮水", 1, true) or s:find("Drink", 1, true) then return "drink" end
  if s:find("进食", 1, true) or s:find("Food", 1, true) then return "food" end
  return nil
end

---------------------------------------------------------------------------
-- 读技能书：会哪些主动技能（同名的不同等级算一个，记最高等级）
---------------------------------------------------------------------------
local function scanBook()
  local list, byName, flyouts = {}, {}, {}
  if not (C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines) then return list, byName, flyouts end
  for i = 1, (ns.try(C_SpellBook.GetNumSpellBookSkillLines) or 0) do
    local line = ns.try(C_SpellBook.GetSpellBookSkillLineInfo, i)
    if type(line) == "table" and line.itemIndexOffset and line.numSpellBookItems and not line.shouldHide then
      for s = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
        local it = ns.try(C_SpellBook.GetSpellBookItemInfo, s, bank())
        if type(it) == "table" and type(it.name) == "string" and not it.isPassive and not it.isOffSpec and not SKIP[it.name] then
          if it.itemType == 4 then
            flyouts[#flyouts + 1] = { name = it.name, flyoutID = it.actionID, index = s, icon = it.iconID }
          elseif (it.itemType == 1 or it.itemType == nil) and it.spellID then
            local e = byName[it.name]
            if not e then
              e = { name = it.name, ids = {}, line = line.name }
              byName[it.name] = e
              list[#list + 1] = e
            end
            e.ids[#e.ids + 1] = it.spellID
            -- 技能书里同名技能是按等级从低到高排的；游戏能告诉我们哪个是最高等级就用它的
            local top = C_ActionBar and C_ActionBar.IsHighestSpellRank and ns.try(C_ActionBar.IsHighestSpellRank, it.spellID)
            if top == true or not e.top then
              e.id, e.index, e.icon, e.sub = it.spellID, s, it.iconID, it.subName
              if top == true then e.top = true end
            end
          end
        end
      end
    end
  end
  return list, byName, flyouts
end

local function flyoutSpells(fid)
  local out = {}
  if not fid then return out end
  local n
  if C_Flyout and C_Flyout.GetFlyoutInfo then
    local info = ns.try(C_Flyout.GetFlyoutInfo, fid)
    n = type(info) == "table" and info.numSlots
  end
  if not n and GetFlyoutInfo then n = select(3, ns.try(GetFlyoutInfo, fid)) end
  for i = 1, (tonumber(n) or 0) do
    local id, name
    if C_Flyout and C_Flyout.GetFlyoutSlotInfo then
      local s = ns.try(C_Flyout.GetFlyoutSlotInfo, fid, i)
      if type(s) == "table" then id, name = s.spellID, s.name end
    end
    if not id and GetFlyoutSlotInfo then
      local a, _, _, nm = ns.try(GetFlyoutSlotInfo, fid, i)
      id, name = a, nm
    end
    if id then out[#out + 1] = name or spellName(id) end
  end
  return out
end

---------------------------------------------------------------------------
-- 读技能栏：每一格放了什么
---------------------------------------------------------------------------
local function readSlot(s)
  if not ns.try(hasAction, s) then return nil end
  local t, id = ns.try(GetActionInfo, s)
  if ns.secret(t) or ns.secret(id) then return nil end
  local e = { type = t, id = id }
  if t == "spell" and id then
    e.name = spellName(id)
  elseif t == "item" and id then
    e.name, e.count, e.food = itemName(id), itemCount(id), foodKind(id)
  elseif t == "macro" and id then
    e.name = GetMacroInfo and ns.try(GetMacroInfo, id)
    local sid = GetMacroSpell and ns.try(GetMacroSpell, id)
    if sid then e.macroSpell = spellName(sid) end
  elseif t == "flyout" and id then
    e.flyout = flyoutSpells(id)
    if C_Flyout and C_Flyout.GetFlyoutInfo then
      local info = ns.try(C_Flyout.GetFlyoutInfo, id)
      e.name = type(info) == "table" and info.name or nil
    end
  end
  return e
end

local function scanBars()
  local slots, onBar, items = {}, {}, {}
  for s = 1, MAXSLOT do
    local e = readSlot(s)
    if e then
      slots[s] = e
      local function mark(n) if n and not onBar[n] then onBar[n] = s end end
      if e.type == "spell" then mark(e.name) end
      mark(e.macroSpell)
      for _, n in ipairs(e.flyout or {}) do mark(n) end
      if e.type == "item" and e.id and not items[e.id] then items[e.id] = s end
    end
  end
  return slots, onBar, items
end

---------------------------------------------------------------------------
-- 这一格按哪个键
---------------------------------------------------------------------------
local function keyText(k)
  if type(k) ~= "string" or k == "" then return nil end
  k = k:gsub("SHIFT%-", "Shift+"):gsub("CTRL%-", "Ctrl+"):gsub("ALT%-", "Alt+")
  return k
end

local function slotKey(slot)
  local cmd = (slot >= 1 and slot <= 12) and ("ACTIONBUTTON" .. slot) or nil
  local D = _G.Dominos
  local reg = D and D.ActionButtons and D.ActionButtons.buttons
  if type(reg) == "table" then
    for btn, action in pairs(reg) do
      if action == slot and type(btn) == "table" and btn.GetAttribute then
        local c = ns.try(btn.GetAttribute, btn, "commandName")
        if type(c) == "string" then cmd = c end
        break
      end
    end
  end
  return cmd and keyText(GetBindingKey and ns.try(GetBindingKey, cmd))
end

-- 下面那排能放东西的空格子（Dominos 第 2、3 排；第 1 排只用来放打架的技能）
local function freeSlots(slots)
  local out = {}
  local D = _G.Dominos
  if not (D and D.Frame and D.Frame.Get) then return out end
  for n = 2, 3 do
    local bar = ns.try(D.Frame.Get, D.Frame, n)
    local shown = bar and bar.IsShown and ns.try(bar.IsShown, bar)
    if shown then
      for s = (n - 1) * 12 + 1, n * 12 do
        if not slots[s] then out[#out + 1] = s end
      end
    end
  end
  return out
end

local function bestInBags(kind)
  if not (C_Container and C_Container.GetContainerNumSlots) then return nil end
  local level = UnitLevel and UnitLevel("player") or 1
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local best, seen = nil, {}
  for bag = 0, 4 do
    for slot = 1, (ns.try(C_Container.GetContainerNumSlots, bag) or 0) do
      local it = ns.try(C_Container.GetContainerItemInfo, bag, slot)
      local id = type(it) == "table" and it.itemID
      if id and not seen[id] then
        seen[id] = true
        local k = foodKind(id)
        if k == kind or k == "both" then
          local minLv = tonumber((select(5, ns.try(getInfo, id)))) or 0
          if minLv <= level then
            local cnt = itemCount(id)
            if not best or minLv > best.lv or (minLv == best.lv and cnt > best.count) then
              best = { id = id, lv = minLv, count = cnt, name = itemName(id) or it.itemName or "?" }
            end
          end
        end
      end
    end
  end
  return best
end

---------------------------------------------------------------------------
-- 检查：哪些没放上、哪些吃完了、哪些是旧等级，以及“一键放好”会怎么放
---------------------------------------------------------------------------
function B.plan()
  local list, byName = scanBook()
  local slots, onBar, items = scanBars()
  local p = { slots = slots, byName = byName, missing = {}, oldRank = {}, actions = {}, noRoom = {} }

  for _, sp in ipairs(list) do
    if not onBar[sp.name] then p.missing[#p.missing + 1] = sp end
  end
  table.sort(p.missing, function(a, b)
    local oa, ob = orderOf(a.name), orderOf(b.name)
    if oa ~= ob then return oa < ob end
    return a.name < b.name
  end)

  for s = 1, MAXSLOT do
    local e = slots[s]
    local sp = e and e.type == "spell" and e.name and byName[e.name]
    if sp and sp.top and e.id ~= sp.id then
      local top = C_ActionBar and C_ActionBar.IsHighestSpellRank and ns.try(C_ActionBar.IsHighestSpellRank, e.id)
      if top == false then p.oldRank[#p.oldRank + 1] = { slot = s, sp = sp } end
    end
  end

  local free = freeSlots(slots)
  -- 吃完了的食物按钮（第 1 排的优先换）
  local stale = {}
  for s = 1, MAXSLOT do
    local e = slots[s]
    if e and e.type == "item" and e.food and (e.count or 0) == 0 then stale[#stale + 1] = s end
  end
  p.stale = {}
  for _, s in ipairs(stale) do p.stale[#p.stale + 1] = s end
  local function want(best, label)
    if not best or items[best.id] then return end
    local s, replace = table.remove(stale, 1), true
    if not s then s, replace = table.remove(free, 1), false end
    if s then
      p.actions[#p.actions + 1] = { slot = s, kind = "item", id = best.id, name = best.name, replace = replace,
                                    what = ("%s（%s，包里有 %d 个）"):format(best.name, label, best.count) }
    end
  end
  p.food, p.drink = bestInBags("food"), bestInBags("drink")
  want(p.food, "吃的，回血")
  want(p.drink, "喝的，回蓝")

  for _, sp in ipairs(p.missing) do
    local s = table.remove(free, 1)
    if s then
      p.actions[#p.actions + 1] = { slot = s, kind = "spell", id = sp.id, name = sp.name, what = sp.name }
    else
      p.noRoom[#p.noRoom + 1] = sp
    end
  end
  for _, o in ipairs(p.oldRank) do
    p.actions[#p.actions + 1] = { slot = o.slot, kind = "spell", id = o.sp.id, name = o.sp.name, replace = true,
                                  what = o.sp.name .. "换成最高等级" }
  end
  return p
end

---------------------------------------------------------------------------
-- 放上去 / 撤销
---------------------------------------------------------------------------
local function cursorHas() return GetCursorInfo and ns.try(GetCursorInfo) ~= nil end
local function clearCursor() if ClearCursor then pcall(ClearCursor) end end

local function pickup(kind, id)
  if kind == "spell" then
    local f = (C_Spell and C_Spell.PickupSpell) or PickupSpell
    if f then pcall(f, id) end
  elseif kind == "item" then
    local f = (C_Item and C_Item.PickupItem) or PickupItem
    if f then pcall(f, id) end
  elseif kind == "macro" then
    if PickupMacro then pcall(PickupMacro, id) end
  elseif kind == "flyout" then
    local _, _, flyouts = scanBook()
    for _, f in ipairs(flyouts) do
      if f.flyoutID == id and C_SpellBook and C_SpellBook.PickupSpellBookItem then
        pcall(C_SpellBook.PickupSpellBookItem, f.index, bank())
      end
    end
  end
  return cursorHas()
end

local function put(slot)
  local f = (C_ActionBar and C_ActionBar.PutActionInSlot) or PlaceAction
  if f then return pcall(f, slot) end
  return false
end

local function same(slot, kind, id, name)
  local e = readSlot(slot)
  if not e or e.type ~= kind then return false end
  return e.id == id or (name and e.name == name)
end

local busy = false
function B.apply(done)
  if busy then return end
  if inCombat() then ns.say("战斗中不能改技能栏，打完再点") return end
  local p = B.plan()
  if #p.actions == 0 then ns.say("技能栏不用改") if done then done() end return end
  if cursorHas() then clearCursor() end
  busy = true
  local changes = {}
  for _, a in ipairs(p.actions) do
    local before = p.slots[a.slot]
    -- 只往确实是空的格子里放（或者换掉吃完的食物、旧等级），别的格子一个都不碰
    local ok = (a.replace and before) or (not a.replace and ns.try(hasAction, a.slot) == false)
    if ok and not inCombat() and pickup(a.kind, a.id) then
      put(a.slot)
      if cursorHas() then clearCursor() end -- 换下来的旧按钮（吃完的食物、旧等级）不要了
      changes[#changes + 1] = { slot = a.slot, what = a.what, new = { kind = a.kind, id = a.id, name = a.name },
                                old = before and { kind = before.type, id = before.id, name = before.name } or false }
    end
  end
  clearCursor()
  -- 服务器确认要一点时间，过一会儿再核对
  ns.after(0.8, function()
    busy = false
    local good, bad = {}, {}
    for _, c in ipairs(changes) do
      if same(c.slot, c.new.kind, c.new.id, c.new.name) then good[#good + 1] = c else bad[#bad + 1] = c end
    end
    if #good > 0 then
      ns.db.barUndo = { when = date and date("%m-%d %H:%M") or "", changes = good }
      local names = {}
      for _, c in ipairs(good) do names[#names + 1] = c.what end
      ns.say(("放好了 %d 个：%s。不满意点“撤销”就改回去"):format(#good, table.concat(names, "、")))
    end
    if #bad > 0 then
      local names = {}
      for _, c in ipairs(bad) do names[#names + 1] = c.what end
      ns.say("这几个没放上（可以点面板里的图标，拿起来自己放）：" .. table.concat(names, "、"))
    end
    if done then done() end
  end)
end

function B.undo(done)
  local u = ns.db and ns.db.barUndo
  if not (u and u.changes) then ns.say("没有可以撤销的") return end
  if inCombat() then ns.say("战斗中不能改技能栏，打完再点") return end
  if not PickupAction then ns.say("这个客户端不能用插件拿下技能栏上的按钮，请自己拖走") return end
  clearCursor()
  local n = 0
  for i = #u.changes, 1, -1 do
    local c = u.changes[i]
    -- 只撤销还是我们放的那个东西的格子（你后来自己改过的不动）
    if same(c.slot, c.new.kind, c.new.id, c.new.name) then
      if c.old and pickup(c.old.kind, c.old.id) then
        put(c.slot)
      else
        pcall(PickupAction, c.slot)
      end
      clearCursor()
      n = n + 1
    end
  end
  ns.db.barUndo = nil
  ns.say(("撤销了 %d 处，技能栏改回原来的样子"):format(n))
  if done then ns.after(0.8, done) end
end

-- 给“下一步”窗口的打法小抄用：这个技能按哪个键
-- 返回 "5" 这样的键；放在没有按键的格子返回 "click"；没放上返回 false；还没学返回 nil
local keyCache, keyDirty = {}, true
local function buildKeys()
  local cache = {}
  local _, byName = scanBook()
  local _, onBar = scanBars()
  for n in pairs(byName) do
    local s = onBar[n]
    cache[n] = s and (slotKey(s) or "click") or false
  end
  -- 种族技能、宏里的技能也算
  for n, s in pairs(onBar) do if cache[n] == nil then cache[n] = slotKey(s) or "click" end end
  return cache
end
function B.spellKey(name)
  if keyDirty then
    -- 战斗中也能读（读不到的格子会跳过）；出错就先用上一次的
    local ok, cache = pcall(buildKeys)
    if ok and next(cache) then keyCache = cache; keyDirty = false end
  end
  return keyCache[name]
end
_G.SidekickAPI = _G.SidekickAPI or {}
_G.SidekickAPI.spellKey = B.spellKey
for _, e in ipairs({ "ACTIONBAR_SLOT_CHANGED", "UPDATE_BINDINGS", "SPELLS_CHANGED", "PLAYER_ENTERING_WORLD" }) do
  ns.on(e, function() keyDirty = true end)
end

---------------------------------------------------------------------------
-- 面板
---------------------------------------------------------------------------
local W = 400
local panel = CreateFrame("Frame", "SidekickBarsPanel", UIParent)
panel:SetWidth(W)
panel:SetHeight(100)
panel:SetPoint("TOP", UIParent, "TOP", 0, -90)
panel:SetFrameStrata("DIALOG")
panel:SetClampedToScreen(true)
panel:SetMovable(true)
panel:EnableMouse(true)
panel:RegisterForDrag("LeftButton")
panel:SetScript("OnDragStart", panel.StartMoving)
panel:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  if ns.db then ns.db.barsPanelPos = { self:GetLeft(), self:GetTop() } end
end)
panel:Hide()
local bg = panel:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints()
bg:SetColorTexture(0, 0, 0, 0.88)
local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOPLEFT", 8, -6)
title:SetText("技能栏检查")

local close = CreateFrame("Button", nil, panel)
close:SetSize(22, 18)
close:SetPoint("TOPRIGHT", -2, -2)
local closeText = close:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
closeText:SetAllPoints()
closeText:SetText("X")

local function makeText()
  local t = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  t:SetWidth(W - 16)
  t:SetJustifyH("LEFT")
  t:SetWordWrap(true)
  if t.SetSpacing then t:SetSpacing(2) end
  return t
end
local head = makeText()
local mid = makeText()
local foot = makeText()

local function makeButton(h, r, g, b)
  local btn = CreateFrame("Button", nil, panel)
  btn:SetSize(W - 16, h)
  local t = btn:CreateTexture(nil, "BACKGROUND")
  t:SetAllPoints()
  t:SetColorTexture(r, g, b, 0.95)
  local hl = btn:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.2)
  btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  btn.text:SetAllPoints()
  btn.text:SetTextColor(1, 1, 1)
  return btn
end
local applyBtn = makeButton(26, 0.15, 0.45, 0.15)
local undoBtn = makeButton(20, 0.35, 0.25, 0.1)
undoBtn.text:SetFontObject("GameFontHighlightSmall")

-- 没放上的技能：一行一个，点图标把技能拿到鼠标上，自己放到想要的格子
local rows = {}
local function row(i)
  local r = rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, panel)
  r:SetSize(W - 16, 26)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(22, 22)
  r.icon:SetPoint("LEFT", 0, 0)
  local hl = r:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.12)
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
  r.text:SetPoint("RIGHT", r, "RIGHT", 0, 0)
  r.text:SetJustifyH("LEFT")
  r.text:SetWordWrap(true)
  r:RegisterForClicks("LeftButtonUp")
  r:SetScript("OnClick", function(self)
    if inCombat() then ns.say("战斗中不能拿技能，打完再点") return end
    if self.sp and pickup("spell", self.sp.id) then
      ns.say(("“%s”已经粘在鼠标上了：点一下技能栏上的空格子放下（按 Esc 或右键取消）"):format(self.sp.name))
    end
  end)
  r:SetScript("OnEnter", function(self)
    if not (self.sp and GameTooltip) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if GameTooltip.SetSpellByID then pcall(GameTooltip.SetSpellByID, GameTooltip, self.sp.id) end
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  rows[i] = r
  return r
end

local function describe(e)
  if not e then return "|cff808080（空）|r" end
  if e.type == "spell" then
    local w = WHAT[e.name or ""]
    return (e.name or "?") .. (w and ("|cffa0a0a0 — " .. w .. "|r") or "")
  elseif e.type == "item" then
    if e.food and (e.count or 0) == 0 then
      return ("%s |cffff6060（吃完了，按钮是空的）|r"):format(e.name or "食物")
    end
    local k = e.food == "drink" and "喝的，回蓝" or e.food and "吃的，回血" or nil
    return ("%s ×%d%s"):format(e.name or "物品", e.count or 0, k and ("|cffa0a0a0 — " .. k .. "|r") or "")
  elseif e.type == "macro" then
    return ("宏：%s"):format(e.name or "?")
  elseif e.type == "flyout" then
    return ("%s（点开是一组：%s）"):format(e.name or "一组技能", table.concat(e.flyout or {}, "、"))
  end
  return e.name or e.type or "?"
end

local function gameWhat(sp)
  local w = WHAT[sp.name]
  if w then return w end
  local d = C_Spell and C_Spell.GetSpellDescription and ns.try(C_Spell.GetSpellDescription, sp.id)
  if type(d) == "string" and d ~= "" and not ns.secret(d) then
    d = d:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[\r\n]+", " ")
    if #d > 90 then d = d:sub(1, 87):gsub("[\128-\191]*$", ""):gsub("[\192-\255]$", "") .. "…" end
    return d
  end
  return "（鼠标放上来看说明）"
end

local lastPlan
function B.render()
  local p = B.plan()
  lastPlan = p
  local lv = UnitLevel and UnitLevel("player") or 0
  title:SetText(("技能栏检查（%d 级）"):format(lv))

  local lines = { "|cffffd100第 1 排（按数字键）：|r" }
  for s = 1, 12 do
    local k = slotKey(s) or ("第" .. s .. "格")
    lines[#lines + 1] = ("|cff40ff40%s|r  %s"):format(k, describe(p.slots[s]))
  end
  local other = {}
  for s = 13, 36 do
    local e = p.slots[s]
    if e then other[#other + 1] = (e.type == "item" and e.food and (e.count or 0) == 0) and ((e.name or "食物") .. "（吃完了）") or (e.name or "?") end
  end
  if #other > 0 then lines[#lines + 1] = "|cffffd100下面那排（用鼠标点）：|r" .. table.concat(other, "、") end
  head:SetText(table.concat(lines, "\n"))

  local y = -26
  head:ClearAllPoints()
  head:SetPoint("TOPLEFT", 8, y)
  y = y - (head:GetStringHeight() or 100) - 8

  local m = {}
  if #p.missing > 0 then
    m[#m + 1] = ("|cffffd100学了但还没放上技能栏的（%d 个）|r  点一行：技能粘到鼠标上，自己放到想要的格子"):format(#p.missing)
  else
    m[#m + 1] = "|cff40ff40学了的技能都已经在技能栏上了|r"
  end
  mid:SetText(table.concat(m, "\n"))
  mid:ClearAllPoints()
  mid:SetPoint("TOPLEFT", 8, y)
  y = y - (mid:GetStringHeight() or 12) - 4

  for i, sp in ipairs(p.missing) do
    local r = row(i)
    r.sp = sp
    r.icon:SetTexture(sp.icon)
    r.text:SetText(("|cffffffff%s|r |cffa0a0a0— %s|r"):format(sp.name, gameWhat(sp)))
    local h = math.max(26, (r.text:GetStringHeight() or 12) + 6)
    r:SetHeight(h)
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", 8, y)
    r:Show()
    y = y - h - 2
  end
  for i = #p.missing + 1, #rows do rows[i]:Hide(); rows[i].sp = nil end

  local f = {}
  if #p.stale > 0 then
    local swap = 0
    for _, a in ipairs(p.actions) do if a.kind == "item" and a.replace then swap = swap + 1 end end
    f[#f + 1] = ("|cffff9a2e有 %d 个食物按钮已经吃完了|r（显示 0，按了没用）。%s"):format(#p.stale,
      swap > 0 and ("一键放好会把其中 %d 个换成你包里现在有的吃的、喝的"):format(swap)
      or (p.food or p.drink) and "你包里的吃的喝的已经在技能栏上了"
      or "包里也没有吃的喝的了，去旅店老板那里买")
  end
  if #p.oldRank > 0 then
    f[#f + 1] = ("|cffff9a2e有 %d 个技能还是旧等级|r，一键放好会换成最高等级"):format(#p.oldRank)
  end
  if #p.noRoom > 0 then
    f[#f + 1] = ("下面两排的空格子不够，还有 %d 个要自己放"):format(#p.noRoom)
  end
  f[#f + 1] = "|cffa0a0a0第 1 排放打架时要按的；光环、祝福这种打架前开一次的放下面那排，用鼠标点就行。“下一步”窗口上的“打法”会按你现在的按键写|r"
  foot:SetText(table.concat(f, "\n"))
  foot:ClearAllPoints()
  foot:SetPoint("TOPLEFT", 8, y - 2)
  y = y - 2 - (foot:GetStringHeight() or 12) - 6

  if #p.actions > 0 then
    applyBtn.text:SetText(("一键放好（%d 处，放之前会记下原样）"):format(#p.actions))
    applyBtn:ClearAllPoints()
    applyBtn:SetPoint("TOPLEFT", 8, y)
    applyBtn:Show()
    y = y - 30
  else
    applyBtn:Hide()
  end
  if ns.db.barUndo then
    undoBtn.text:SetText(("撤销上一次一键放好（%s，%d 处）"):format(ns.db.barUndo.when or "", #(ns.db.barUndo.changes or {})))
    undoBtn:ClearAllPoints()
    undoBtn:SetPoint("TOPLEFT", 8, y)
    undoBtn:Show()
    y = y - 24
  else
    undoBtn:Hide()
  end
  panel:SetHeight(-y + 6)
  return p
end

function B.show()
  if inCombat() then ns.say("打完这一架再看技能栏") return end
  local pos = ns.db and ns.db.barsPanelPos
  if pos and pos[1] and pos[2] then
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos[1], pos[2])
  end
  local ok, err = pcall(B.render)
  if not ok then ns.fail("bars", err) ns.say("技能栏检查出错：" .. tostring(err)) return end
  panel:Show()
end

local function remember()
  if not (ns.db and lastPlan) then return end
  ns.db.barsSeen = ns.db.barsSeen or {}
  for _, sp in ipairs(lastPlan.missing) do ns.db.barsSeen[sp.name] = true end
end
close:SetScript("OnClick", function() remember() panel:Hide() end)
applyBtn:SetScript("OnClick", function() B.apply(function() if panel:IsShown() then pcall(B.render) end end) end)
undoBtn:SetScript("OnClick", function() B.undo(function() if panel:IsShown() then pcall(B.render) end end) end)
panel:RegisterEvent("PLAYER_REGEN_DISABLED")
panel:SetScript("OnEvent", function(self) self:Hide() end) -- 开打就收起来，别挡视线

ns.commands.bars = function() B.show() end

-- 学了新技能、又没放上技能栏：自动弹一次（关掉以后，同一批技能不再弹）
local pending = false
local function check()
  if not (ns.db and ns.db.barhelp) then return end
  if inCombat() then pending = true return end
  pending = false
  if panel:IsShown() then pcall(B.render) return end
  local p = B.plan()
  local seen = ns.db.barsSeen or {}
  local fresh = {}
  for _, sp in ipairs(p.missing) do if not seen[sp.name] then fresh[#fresh + 1] = sp.name end end
  if #fresh > 0 then
    ns.say(("你有 %d 个技能还没放上技能栏：%s。打开了技能栏检查，点“一键放好”就行"):format(#fresh, table.concat(fresh, "、")))
    B.show()
  end
end
local timerOn = false
local function soon()
  if timerOn then return end
  timerOn = true
  ns.after(3, function() timerOn = false; check() end)
end
ns.on("SPELLS_CHANGED", soon)
ns.on("PLAYER_ENTERING_WORLD", function() ns.after(6, soon) end)
ns.on("PLAYER_REGEN_ENABLED", function() if pending then soon() end end)
ns.on("ACTIONBAR_SLOT_CHANGED", function() if panel:IsShown() and not busy then soon() end end)
