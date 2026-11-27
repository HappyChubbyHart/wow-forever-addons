-- 圣印、祝福、光环提醒 + 审判可用提示 + 低血量救命按钮。
--
-- 这个版本的客户端有两条限制，老插件（WeakAuras、PallyPower 那一套）的做法在这里行不通：
--   1. 玩家血量对插件永远“保密”，不能比较大小。所以低血量不能自己判断，
--      只能把血量百分比交给游戏的“曲线”换算成透明度，再设给图标。
--   2. 战斗中读不到身上的增益。所以脱战时扫一遍记下来，战斗中靠“你自己放了什么技能”来更新。
-- 原则：读不到就不提醒，宁可少提醒，不乱提醒。
local ADDON, ns = ...
local R = {}
ns.Remind = R

local NOT_KEEPUP = {
  ["保护祝福"] = true, ["自由祝福"] = true, ["牺牲祝福"] = true,
  ["Blessing of Protection"] = true, ["Blessing of Freedom"] = true, ["Blessing of Sacrifice"] = true,
}
local JUDGE = { ["审判"] = true, ["Judgement"] = true, ["Judgment"] = true }
-- 只是临时用一下的圣印（十字军：开场挂一下；愤怒：当坦克嘲讽用），提醒按钮不记成“平时用的”
local SITUATIONAL = { ["十字军圣印"] = true, ["愤怒圣印"] = true, ["Seal of the Crusader"] = true, ["Seal of Fury"] = true }
local EMERGENCY = { { "圣疗术", "Lay on Hands" }, { "保护祝福", "Blessing of Protection" } }
local PREFER = { seal = "正义圣印", blessing = "力量祝福", aura = "虔诚光环" }
local LABEL = { seal = "开圣印", blessing = "上祝福", aura = "开光环", judge = "审判" }
local KINDS = { "aura", "blessing", "seal" }

local function classify(name)
  if type(name) ~= "string" then return nil end
  if name:find("圣印", 1, true) or name:find("^Seal of") then return "seal" end
  if name:find("光环", 1, true) or name:find(" Aura$") then return "aura" end
  if (name:find("祝福", 1, true) or name:find("Blessing of", 1, true)) and not NOT_KEEPUP[name] then
    return "blessing"
  end
  return nil
end

---------------------------------------------------------------------------
-- 我会哪些技能
---------------------------------------------------------------------------
local spells = {}      -- kind -> { id, name, icon, ids = {所有等级} }
local byName = {}      -- 技能名 -> { id（最高等级）, ids }

local function scanSpellbook()
  byName = {}
  if not (C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines) then return end
  local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
  for i = 1, (ns.try(C_SpellBook.GetNumSpellBookSkillLines) or 0) do
    local line = ns.try(C_SpellBook.GetSpellBookSkillLineInfo, i)
    if type(line) == "table" and line.itemIndexOffset and line.numSpellBookItems then
      for s = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
        local it = ns.try(C_SpellBook.GetSpellBookItemInfo, s, bank)
        if type(it) == "table" and it.spellID and it.name and not it.isPassive and not it.isOffSpec then
          local e = byName[it.name] or { ids = {} }
          e.id = it.spellID
          e.name = it.name
          e.icon = it.iconID or (C_Spell and C_Spell.GetSpellTexture and ns.try(C_Spell.GetSpellTexture, it.spellID))
          e.ids[#e.ids + 1] = it.spellID
          byName[it.name] = e
        end
      end
    end
  end

  spells = {}
  local last = (ns.db and ns.db.last) or {}
  for _, kind in ipairs(KINDS) do
    local pick = (last[kind] and byName[last[kind]]) or byName[PREFER[kind]]
    if not pick then
      for name, e in pairs(byName) do
        if classify(name) == kind then pick = e break end
      end
    end
    spells[kind] = pick
  end
  for name, e in pairs(byName) do
    if JUDGE[name] then spells.judge = e end
  end
  spells.emergency = {}
  for _, names in ipairs(EMERGENCY) do
    local e = byName[names[1]] or byName[names[2]]
    if e then spells.emergency[#spells.emergency + 1] = e end
  end
end

---------------------------------------------------------------------------
-- 状态：脱战时扫描，战斗中靠自己放的技能更新
---------------------------------------------------------------------------
local st = { seal = { unknown = true }, blessing = { unknown = true }, aura = { unknown = true } }
local readable = false
local inCombat = false
local diag = {}

local function scanAuras()
  if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return false end
  if C_Secrets and C_Secrets.ShouldAurasBeSecret then
    local ok, s = pcall(C_Secrets.ShouldAurasBeSecret)
    if ok and ns.bool(s, true) then return false end
  end
  local found = {}
  for i = 1, 60 do
    local a = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
    if ns.secret(a) then return false end
    if a == nil then break end
    if type(a) ~= "table" or ns.secret(a.name) or ns.secret(a.expirationTime) or ns.secret(a.duration) then
      return false
    end
    local kind = classify(a.name)
    if kind and not found[kind] then
      local exp = (type(a.expirationTime) == "number" and a.expirationTime > 0) and a.expirationTime or nil
      found[kind] = { active = true, expires = exp, name = a.name }
      if type(a.duration) == "number" and a.duration > 0 and ns.db then
        ns.db.dur = ns.db.dur or {}
        ns.db.dur[a.name] = a.duration
      end
    end
  end
  for _, kind in ipairs(KINDS) do st[kind] = found[kind] or { active = false } end
  return true
end

local function rescan()
  local ok, good = pcall(scanAuras)
  readable = ok and good or false
  -- 光环在这个游戏里是“姿态”，姿态栏在战斗中也读得到
  if GetShapeshiftForm and GetNumShapeshiftForms then
    local n, form = ns.try(GetNumShapeshiftForms), ns.try(GetShapeshiftForm)
    if type(n) == "number" and not ns.secret(n) and n > 0 and type(form) == "number" and not ns.secret(form) then
      diag.form = form
      -- 先确认“开着光环时姿态栏确实不是 0”，之后才敢只凭姿态栏判断
      if readable and st.aura.active and form > 0 and ns.db then ns.db.auraIsForm = true end
      if ns.db and ns.db.auraIsForm and not readable then
        st.aura = { active = form > 0 }
      end
    end
  end
end

local function isActive(kind)
  local s = st[kind]
  if not s or s.unknown then return nil end
  if s.active and s.expires and GetTime() > s.expires then return false end
  return s.active and true or false
end

local function timeLeft(kind)
  local s = st[kind]
  if s and s.active and s.expires then return s.expires - GetTime() end
  return nil
end

local function onCast(unit, _, spellID)
  if ns.secret(unit) or unit ~= "player" then return end
  if ns.secret(spellID) then diag.castSecret = true return end
  diag.castSecret = false
  local name = C_Spell and C_Spell.GetSpellName and ns.try(C_Spell.GetSpellName, spellID)
  if type(name) ~= "string" or ns.secret(name) then return end
  local kind = classify(name)
  if kind == "seal" then diag.sealAt, diag.sealName, diag.judgeAt = GetTime(), name, nil end
  if JUDGE[name] and diag.sealAt then diag.judgeAt = GetTime() end
  if kind then
    local dur = ns.db and ns.db.dur and ns.db.dur[name]
    st[kind] = { active = true, expires = dur and (GetTime() + dur) or nil, name = name }
    if ns.db then
      ns.db.last = ns.db.last or {}
      if ns.db.last[kind] ~= name and byName[name] and not SITUATIONAL[name] then
        ns.db.last[kind] = name
        spells[kind] = byName[name]
      end
    end
  elseif JUDGE[name] then
    local had = isActive("seal")
    if ns.db and ns.db.judgeConsumes == true then st.seal = { active = false } end
    -- 能读到增益时，顺便学一下：审判会不会把圣印用掉
    if had then
      ns.after(0.7, function()
        rescan()
        if readable and ns.db then ns.db.judgeConsumes = not isActive("seal") end
      end)
    end
  end
  ns.after(0.3, rescan)
end

---------------------------------------------------------------------------
-- 冷却、按键
---------------------------------------------------------------------------
local function spellReady(id)
  if not (C_Spell and C_Spell.GetSpellCooldown) then return nil end
  local info = ns.try(C_Spell.GetSpellCooldown, id)
  if type(info) ~= "table" then return nil end
  local ready
  if info.isActive ~= nil and not ns.secret(info.isActive) then
    ready = not (info.isActive and not ns.bool(info.isOnGCD, false))
    diag.cdMode = "isActive"
  else
    local ok, r = pcall(function() return info.startTime == 0 or info.duration <= 1.5 end)
    if not ok then diag.cdMode = "secret" return nil end
    ready = r
    diag.cdMode = "numbers"
  end
  if ready and C_Spell.IsSpellUsable then
    local usable = ns.try(C_Spell.IsSpellUsable, id)
    if usable ~= nil and not ns.secret(usable) then return usable and true or false end
  end
  return ready
end

local keyCache, keyCacheAt = {}, 0
local function keyFor(entry)
  if not entry then return nil end
  local now = GetTime()
  if now - keyCacheAt > 5 then keyCache, keyCacheAt = {}, now end
  if keyCache[entry.name] ~= nil then return keyCache[entry.name] or nil end
  local key = false
  if C_ActionBar and C_ActionBar.FindSpellActionButtons and GetBindingKey then
    for _, id in ipairs(entry.ids or { entry.id }) do
      local slots = ns.try(C_ActionBar.FindSpellActionButtons, id)
      if type(slots) == "table" then
        for _, slot in ipairs(slots) do
          if type(slot) == "number" and slot >= 1 and slot <= 12 then
            local k = GetBindingKey("ACTIONBUTTON" .. slot)
            if k then key = k break end
          end
        end
      end
      if key then break end
    end
  end
  keyCache[entry.name] = key
  return key or nil
end

---------------------------------------------------------------------------
-- 图标
---------------------------------------------------------------------------
local row = CreateFrame("Frame", "SidekickRemindRow", UIParent)
row:SetSize(60, 60)
row:SetPoint("CENTER", UIParent, "CENTER", 0, -175)
row:SetFrameStrata("MEDIUM")
row:SetClampedToScreen(true)
local rowBg = row:CreateTexture(nil, "BACKGROUND")
rowBg:SetAllPoints()
rowBg:SetColorTexture(0, 0.4, 1, 0.25)
rowBg:Hide()

local function makeIcon(parent, size)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(size, size)
  f.border = f:CreateTexture(nil, "BACKGROUND")
  f.border:SetPoint("TOPLEFT", -3, 3)
  f.border:SetPoint("BOTTOMRIGHT", 3, -3)
  f.border:SetColorTexture(1, 0.15, 0.15, 0.95)
  f.tex = f:CreateTexture(nil, "ARTWORK")
  f.tex:SetAllPoints()
  f.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  f.key = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  f.key:SetPoint("TOPRIGHT", -1, -1)
  f.key:SetTextColor(1, 1, 1)
  f.label = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.label:SetPoint("TOP", f, "BOTTOM", 0, -4)
  -- 第二行小字：为什么（比如“精英怪”“怪放火焰法术”）
  f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.sub:SetPoint("TOP", f.label, "BOTTOM", 0, -1)
  f.sub:SetTextColor(1, 0.85, 0.3)
  f.pulse = f:CreateAnimationGroup()
  local a = f.pulse:CreateAnimation("Alpha")
  a:SetFromAlpha(1)
  a:SetToAlpha(0.35)
  a:SetDuration(0.45)
  f.pulse:SetLooping("BOUNCE")
  f:Hide()
  return f
end

local icons = {}
local function showIcons(list)
  for i, item in ipairs(list) do
    local f = icons[i]
    if not f then f = makeIcon(row, 42); icons[i] = f end
    f.tex:SetTexture(item.icon or 134400)
    f.key:SetText(item.key or "")
    f.label:SetText(item.label or "")
    f.sub:SetText(item.sub or "")
    if item.warn then
      -- 黄色：不是缺了，是有更合适的
      f.border:SetColorTexture(1, 0.8, 0.1, 0.95)
      f.label:SetTextColor(1, 0.85, 0.2)
      if f.pulse:IsPlaying() then f.pulse:Stop() end
      f:SetAlpha(1)
    elseif item.good then
      f.border:SetColorTexture(0.2, 1, 0.2, 0.95)
      f.label:SetTextColor(0.3, 1, 0.3)
      if not f.pulse:IsPlaying() then f.pulse:Play() end
    else
      f.border:SetColorTexture(1, 0.15, 0.15, 0.95)
      f.label:SetTextColor(1, 0.35, 0.35)
      if f.pulse:IsPlaying() then f.pulse:Stop() end
      f:SetAlpha(1)
    end
    f:ClearAllPoints()
    f:SetPoint("CENTER", row, "CENTER", (i - (#list + 1) / 2) * 76, 0)
    f:Show()
  end
  for i = #list + 1, #icons do
    if icons[i].pulse:IsPlaying() then icons[i].pulse:Stop() end
    icons[i]:Hide()
  end
end

-- 低血量救命按钮：整块的透明度由“血量百分比 → 曲线”直接给出，插件自己不知道血量是多少
local low = CreateFrame("Frame", "SidekickLowHP", UIParent)
low:SetSize(200, 86)
low:SetPoint("CENTER", UIParent, "CENTER", 0, 150)
low:SetFrameStrata("HIGH")
low:SetAlpha(0)
local lowBg = low:CreateTexture(nil, "BACKGROUND")
lowBg:SetAllPoints()
lowBg:SetColorTexture(0.35, 0, 0, 0.7)
local lowTitle = low:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
lowTitle:SetPoint("TOP", 0, -6)
lowTitle:SetTextColor(1, 0.3, 0.3)
lowTitle:SetText("血量危险！")
local lowIcons = {}
local lowBroken = false
local curve

local function makeCurve()
  if not (C_CurveUtil and C_CurveUtil.CreateCurve and UnitHealthPercent) then return nil end
  local ok, c = pcall(C_CurveUtil.CreateCurve)
  if not ok or not c then return nil end
  -- 35% 以下完全显示，36% 以上完全隐藏（用 4 个点的折线，不依赖“阶梯”类型的细节）
  local good = pcall(function()
    c:AddPoint(0, 1)
    c:AddPoint(0.35, 1)
    c:AddPoint(0.36, 0)
    c:AddPoint(1, 0)
  end)
  if not good then return nil end
  local okE, lowV, highV = pcall(function() return c:Evaluate(0.2), c:Evaluate(0.8) end)
  diag.curve = okE and (tostring(lowV) .. "/" .. tostring(highV)) or "evalfail"
  if okE and not (lowV > 0.9 and highV < 0.1) then return nil end
  return c
end

local function updateLow(testing)
  if lowBroken then return end
  local list = spells.emergency or {}
  if #list == 0 then low:SetAlpha(0) return end
  for i, e in ipairs(list) do
    local f = lowIcons[i]
    if not f then f = makeIcon(low, 34); lowIcons[i] = f end
    local ready = spellReady(e.id)
    f.tex:SetTexture(e.icon or 134400)
    f.tex:SetDesaturated(ready == false)
    f.key:SetText((ready ~= false) and (keyFor(e) or "") or "")
    if ready == false then
      f.border:SetColorTexture(0.3, 0.3, 0.3, 0.9)
      f.label:SetText("现在用不了")
      f.label:SetTextColor(0.7, 0.7, 0.7)
    else
      f.border:SetColorTexture(0.2, 1, 0.2, 0.95)
      f.label:SetText(e.name)
      f.label:SetTextColor(0.3, 1, 0.3)
    end
    f:ClearAllPoints()
    f:SetPoint("TOP", low, "TOP", (i - (#list + 1) / 2) * 84, -28)
    f:Show()
  end
  if testing then low:SetAlpha(1) return end
  local dead = ns.bool(UnitIsDeadOrGhost("player"), false)
  if not inCombat or dead or not (ns.db and ns.db.lowhp) then low:SetAlpha(0) return end
  local ok
  if curve then
    local okP, a = pcall(UnitHealthPercent, "player", true, curve)
    ok = okP and pcall(low.SetAlpha, low, a)
    diag.low = ok and "curve" or "curvefail"
  else
    ok = pcall(function()
      local pct = UnitHealth("player") / UnitHealthMax("player")
      low:SetAlpha(pct <= 0.35 and 1 or 0)
    end)
    diag.low = ok and "numbers" or "unreadable"
  end
  if not ok then lowBroken = true; low:SetAlpha(0) end
end

---------------------------------------------------------------------------
-- 决定现在显示什么
---------------------------------------------------------------------------
local testUntil = 0
local moving = false

local function entryItem(kind, good)
  local e = spells[kind]
  if not e then return nil end
  return { icon = e.icon, key = keyFor(e), label = LABEL[kind], good = good }
end

local function update()
  if not ns.db then return end
  local testing = GetTime() < testUntil or moving
  local list = {}

  if testing then
    for _, kind in ipairs({ "aura", "blessing", "seal" }) do
      local item = entryItem(kind, false)
      if item then list[#list + 1] = item end
    end
    local j = entryItem("judge", true)
    if j then list[#list + 1] = j end
  elseif ns.db.remind and ns.playerClass() == "PALADIN" then
    local dead = ns.bool(UnitIsDeadOrGhost("player"), false)
    local taxi = ns.bool(UnitOnTaxi and UnitOnTaxi("player"), false)
    local mounted = ns.bool(IsMounted and IsMounted(), false)
    if not dead and not taxi and not mounted then
      local hasTarget = ns.bool(UnitExists("target"), false)
      local hostile = hasTarget and ns.bool(UnitCanAttack("player", "target"), inCombat)
        and not ns.bool(UnitIsDead("target"), false)
      local fight = inCombat or hostile
      local resting = ns.bool(IsResting and IsResting(), false)

      -- 光环：开哪个按“光环推荐”算（打的怪、你的属性），没有推荐就用你上次开的
      local adv = ns.AuraAdvice and ns.AuraAdvice.remindItem and ns.AuraAdvice.remindItem()
      if isActive("aura") == false and (fight or not resting) then
        local item = entryItem("aura", false)
        if adv then
          item = item or { label = LABEL.aura }
          item.icon = adv.icon or item.icon
          item.key = keyFor(adv)
          item.sub = fight and adv.short or nil
        end
        list[#list + 1] = item
      elseif adv and adv.switch and fight then
        list[#list + 1] = { icon = adv.icon, key = keyFor(adv), label = "换光环", sub = adv.short, warn = true }
      end
      local bless = isActive("blessing")
      if bless == false and (fight or not resting) then
        list[#list + 1] = entryItem("blessing", false)
      elseif bless and not inCombat and not resting then
        local left = timeLeft("blessing")
        if left and left < 120 then
          local item = entryItem("blessing", false)
          if item then item.label = "祝福快没了"; list[#list + 1] = item end
        end
      end
      local seal = isActive("seal")
      if seal == false and fight then
        list[#list + 1] = entryItem("seal", false)
      end
      if spells.judge and inCombat and hostile and seal and spellReady(spells.judge.id) then
        list[#list + 1] = entryItem("judge", true)
      end
    end
  end

  showIcons(list)
  if ns.playerClass() == "PALADIN" then updateLow(GetTime() < testUntil) end
end

local function safeUpdate()
  local ok, err = pcall(update)
  if not ok then ns.fail("remind", err) end
end
R.update = safeUpdate

---------------------------------------------------------------------------
-- 调试信息（/sk debug）：把当前状态显示在屏幕上方
---------------------------------------------------------------------------
local dbg = CreateFrame("Frame", "SidekickDebug", UIParent)
dbg:SetSize(620, 30)
dbg:SetPoint("TOP", UIParent, "TOP", 0, -30)
local dbgBg = dbg:CreateTexture(nil, "BACKGROUND")
dbgBg:SetAllPoints()
dbgBg:SetColorTexture(0, 0, 0, 0.7)
local dbgText = dbg:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
dbgText:SetPoint("TOPLEFT", 6, -4)
dbgText:SetWidth(608)
dbgText:SetJustifyH("LEFT")
dbg:Hide()

local function fmtState(kind)
  local a = isActive(kind)
  if a == nil then return kind .. "=?" end
  local left = timeLeft(kind)
  return kind .. "=" .. (a and "on" or "OFF") .. (left and ("(%ds)"):format(left) or "")
end

local function updateDebug()
  if not dbg:IsShown() then return end
  local parts = {
    "combat=" .. tostring(inCombat), "readable=" .. tostring(readable),
    fmtState("aura"), fmtState("blessing"), fmtState("seal"),
    "judge=" .. tostring(spells.judge and spellReady(spells.judge.id)),
    "cd=" .. tostring(diag.cdMode), "castSecret=" .. tostring(diag.castSecret),
    "form=" .. tostring(diag.form), "low=" .. tostring(diag.low) .. (lowBroken and "(BROKEN)" or ""),
    "curve=" .. tostring(diag.curve), "judgeConsumes=" .. tostring(ns.db and ns.db.judgeConsumes),
  }
  local durs = {}
  for name, d in pairs((ns.db and ns.db.dur) or {}) do durs[#durs + 1] = name .. "=" .. d end
  parts[#parts + 1] = "dur{" .. table.concat(durs, " ") .. "}"
  if diag.combat then parts[#parts + 1] = "|cffffd100战斗中记录: " .. diag.combat .. "|r" end
  if ns.lastError then parts[#parts + 1] = "|cffff4040ERR " .. ns.lastError .. "|r" end
  dbgText:SetText(table.concat(parts, "  "))
  dbg:SetHeight((dbgText:GetStringHeight() or 12) + 8)
end

---------------------------------------------------------------------------
table.insert(ns.inits, function()
  ns.db.dur = ns.db.dur or {}
  ns.db.last = ns.db.last or {}
  if SITUATIONAL[ns.db.last.seal or ""] then ns.db.last.seal = nil end
  scanSpellbook()
  curve = makeCurve()
  inCombat = ns.bool(UnitAffectingCombat("player"), false)
  rescan()
  if ns.db.pos then
    row:ClearAllPoints()
    row:SetPoint("CENTER", UIParent, "CENTER", ns.db.pos[1], ns.db.pos[2])
  end
  if ns.db.debug then dbg:Show() end
  C_Timer.NewTicker(0.2, function() safeUpdate(); updateDebug() end)
  C_Timer.NewTicker(1, function()
    if not inCombat or readable then pcall(rescan) end
  end)
end)

ns.on("UNIT_AURA", function(unit)
  if ns.secret(unit) or unit ~= "player" then return end
  rescan()
end)
ns.on("UNIT_SPELLCAST_SUCCEEDED", onCast)
ns.on("PLAYER_REGEN_DISABLED", function()
  inCombat = true
  rescan()
  ns.after(2, function()
    rescan()
    diag.combat = ("readable=%s cd=%s castSecret=%s low=%s"):format(tostring(readable), tostring(diag.cdMode),
      tostring(diag.castSecret), tostring(diag.low))
    -- 存一份到存档里，方便事后检查战斗中到底读得到什么
    if ns.db then ns.db.diagCombat = ((date and date("%m-%d %H:%M ")) or "") .. diag.combat .. (lowBroken and " lowBROKEN" or "") end
  end)
end)
ns.on("PLAYER_REGEN_ENABLED", function()
  inCombat = false
  rescan()
  -- 战斗中读不到增益，所以脱战这一刻学一下：放过审判之后，圣印还在不在？
  if readable and ns.db and diag.sealAt and diag.judgeAt and diag.judgeAt > diag.sealAt then
    local dur = ns.db.dur and ns.db.dur[diag.sealName]
    local shouldStillRun = (not dur) or (GetTime() < diag.sealAt + dur - 2)
    if shouldStillRun then ns.db.judgeConsumes = (isActive("seal") == false) end
  end
  diag.sealAt, diag.judgeAt = nil, nil
end)
ns.on("PLAYER_ENTERING_WORLD", function() ns.after(1, rescan) end)
ns.on("PLAYER_DEAD", function()
  for _, kind in ipairs(KINDS) do st[kind] = { active = false } end
end)
ns.on("UPDATE_SHAPESHIFT_FORM", rescan)
ns.on("SPELLS_CHANGED", function() ns.after(0.5, scanSpellbook) end)

ns.commands.test = function()
  testUntil = GetTime() + 6
  ns.say("预览 6 秒：脚下是提醒图标，头顶是低血量救命按钮")
end

ns.commands.move = function()
  moving = not moving
  if moving then
    rowBg:Show()
    row:SetSize(330, 70)
    row:SetMovable(true)
    row:EnableMouse(true)
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", row.StartMoving)
    row:SetScript("OnDragStop", function(self)
      self:StopMovingOrSizing()
      local cx, cy = self:GetCenter()
      local ux, uy = UIParent:GetCenter()
      if cx and ux then
        ns.db.pos = { cx - ux, cy - uy }
        self:ClearAllPoints()
        self:SetPoint("CENTER", UIParent, "CENTER", ns.db.pos[1], ns.db.pos[2])
      end
    end)
    ns.say("拖动蓝色区域来移动提醒图标，放好后再输入一次 /sk move")
  else
    rowBg:Hide()
    row:SetSize(60, 60)
    row:EnableMouse(false)
    ns.say("提醒图标位置已锁定")
  end
end

ns.commands.debug = function()
  ns.db.debug = not ns.db.debug
  if ns.db.debug then dbg:Show() else dbg:Hide() end
end

function ns.refreshAll()
  safeUpdate()
  if ns.Gear then ns.Gear.refresh() end
end
