-- 装备建议：任务奖励选哪个、鼠标指着的装备比不比身上的好、背包里有没有更好的装备。
-- 做法参考 Pawn：每条属性乘一个权重，加起来得分，跟身上同一格的装备比。
-- 比 Pawn 多做的：双手武器会跟“主手+副手”的总和比；不能用的装备直接读提示框里的红字判断。
local ADDON, ns = ...
local G = {}
ns.Gear = G

local LABELS = {
  ITEM_MOD_STRENGTH_SHORT = "力量", ITEM_MOD_AGILITY_SHORT = "敏捷", ITEM_MOD_STAMINA_SHORT = "耐力",
  ITEM_MOD_INTELLECT_SHORT = "智力", ITEM_MOD_SPIRIT_SHORT = "精神", ITEM_MOD_ATTACK_POWER_SHORT = "攻击强度",
  RESISTANCE0_NAME = "护甲", ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "每秒伤害",
}

local SLOTS = {
  INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
  INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
  INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
  INVTYPE_WEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_2HWEAPON = { 16 },
  INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_WEAPONOFFHAND = { 17 },
  INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}
local OFFHAND = { INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true, INVTYPE_WEAPONOFFHAND = true }

-- 属性怎么换算：不用固定权重，而是按你现在的等级、血量、护甲、武器算“这件装备让你变强百分之几”。
--   打得快（输出）：每秒伤害 ≈ 武器每秒伤害 + 攻击强度 ÷ 14
--     力量：1 点 = 2 攻击强度        敏捷：20 点 ≈ 1% 暴击 ≈ 1% 伤害
--   活得久（生存）：有效血量 = 血量 ÷ (1 − 护甲减伤)，护甲减伤 = 护甲 ÷ (护甲 + 400 + 85 × 怪的等级)
--     耐力：1 点 = 10 血           护甲：1 点让有效血量多 1 ÷ (护甲 + 400 + 85 × 等级)
--     敏捷：1 点 = 2 护甲（另算）   智力：多 15 蓝，可以多加血，按耐力的 1/4 算    精神：回蓝，很少
--   总分 = 输出提升% + 0.8 × 生存提升%（单刷练级时两样都要，生存略低一点，因为打完可以吃东西回血）
--   以下属性对惩戒圣骑士练级不算分：法术伤害、治疗、法术命中、抗性、格挡等
local function readNumber(fn, ...)
  if type(fn) ~= "function" then return nil end
  local r = { pcall(fn, ...) }
  if not r[1] then return nil end
  table.remove(r, 1)
  return r
end

local function plain(v)
  if type(v) ~= "number" or ns.secret(v) then return nil end
  return v
end

local cached, cachedAt = nil, -100
local function weights()
  if cached and GetTime() - cachedAt < 5 then return cached end
  local L = UnitLevel("player") or 1
  local K = 400 + 85 * L
  -- 血量（这个版本战斗里会保密，读不到就按等级估）
  local hp = plain((readNumber(UnitHealthMax, "player") or {})[1]) or (60 + 24 * L)
  -- 护甲：读不到就把身上装备的护甲加起来
  local armor
  local ua = readNumber(UnitArmor, "player")
  if ua then armor = plain(ua[2]) or plain(ua[1]) end
  if not armor then
    armor = 0
    for slot = 1, 18 do
      local link = GetInventoryItemLink("player", slot)
      local getStats = (C_Item and C_Item.GetItemStats) or GetItemStats
      local st = link and ns.try(getStats, link)
      if type(st) == "table" and type(st.RESISTANCE0_NAME) == "number" then armor = armor + st.RESISTANCE0_NAME end
    end
  end
  -- 输出：武器每秒伤害 + 攻击强度 ÷ 14
  local wdps = 1 + 0.4 * L
  local mh = GetInventoryItemLink("player", 16)
  local getStats = (C_Item and C_Item.GetItemStats) or GetItemStats
  local st = mh and ns.try(getStats, mh)
  if type(st) == "table" and type(st.ITEM_MOD_DAMAGE_PER_SECOND_SHORT) == "number" then wdps = st.ITEM_MOD_DAMAGE_PER_SECOND_SHORT end
  local ap
  local uap = readNumber(UnitAttackPower, "player")
  if uap and plain(uap[1]) then ap = plain(uap[1]) + (plain(uap[2]) or 0) + (plain(uap[3]) or 0) end
  ap = ap or (3 * L + 40)
  local dps = math.max(wdps + ap / 14, 1)

  local DEF = 0.8
  local sta = 10 / hp
  local arm = 1 / (armor + K)
  cached = {
    ITEM_MOD_STRENGTH_SHORT = (2 / 14) / dps,
    ITEM_MOD_ATTACK_POWER_SHORT = (1 / 14) / dps,
    ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 1 / dps,
    ITEM_MOD_AGILITY_SHORT = (1 / 20) / 100 + DEF * 2 * arm,
    ITEM_MOD_STAMINA_SHORT = DEF * sta,
    RESISTANCE0_NAME = DEF * arm,
    ITEM_MOD_INTELLECT_SHORT = DEF * sta * 0.25,
    ITEM_MOD_SPIRIT_SHORT = DEF * sta * 0.1,
  }
  G.model = { level = L, hp = hp, armor = armor, K = K, dps = dps, wdps = wdps, ap = ap }
  cachedAt = GetTime()
  return cached
end
G.weights = weights


---------------------------------------------------------------------------
-- 读物品
---------------------------------------------------------------------------
local infoCache = {}

local function itemInfo(link)
  if type(link) ~= "string" then return nil end
  local hit = infoCache[link]
  if hit then return hit end
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local ok, name, _, quality, _, minLevel, _, _, _, equipLoc, _, sellPrice, classID, subclassID = pcall(getInfo, link)
  if not ok or not name then return nil end -- 物品数据还没下载完
  local getStats = (C_Item and C_Item.GetItemStats) or GetItemStats
  local stats = ns.try(getStats, link)
  if type(stats) ~= "table" then stats = {} end
  local info = {
    link = link, name = name, quality = quality or 1, minLevel = minLevel or 0,
    equipLoc = equipLoc or "", sellPrice = sellPrice or 0, stats = stats, classID = classID, subclassID = subclassID,
    id = tonumber(link:match("item:(%d+)")),
  }
  infoCache[link] = info
  return info
end
G.itemInfo = itemInfo

local function score(stats)
  local w, total = weights(), 0
  for k, v in pairs(stats) do
    if w[k] and type(v) == "number" then total = total + v * w[k] end
  end
  return total
end

-- 提示框里有红字 = 现在不能用（护甲类型、武器类型、等级、职业限制都会变红）
local function isRed(c)
  return type(c) == "table" and type(c.r) == "number" and c.r > 0.9 and c.g < 0.3 and c.b < 0.3
end

local problemCache = {}
local function tooltipProblem(link)
  local key = link .. ":" .. (UnitLevel("player") or 0)
  if problemCache[key] ~= nil then return problemCache[key] end
  local result = false
  if C_TooltipInfo and C_TooltipInfo.GetHyperlink then
    local ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
    if ok and type(data) == "table" and type(data.lines) == "table" then
      for _, line in ipairs(data.lines) do
        if type(line.leftText) == "string" and line.leftText ~= "" and isRed(line.leftColor) then
          result = line.leftText break
        end
        if type(line.rightText) == "string" and line.rightText ~= "" and isRed(line.rightColor) then
          result = line.rightText break
        end
      end
    end
  end
  problemCache[key] = result
  return result
end

local function slotInfo(slot)
  local link = GetInventoryItemLink("player", slot)
  if not link then return nil, true end      -- 空格子
  local info = itemInfo(link)
  if not info then return nil, false end     -- 还在加载
  return info, true
end

local function addStats(into, stats, sign)
  for k, v in pairs(stats) do
    if type(v) == "number" then into[k] = (into[k] or 0) + v * sign end
  end
end

local function diffText(delta)
  local w = weights()
  local parts = {}
  for k, v in pairs(delta) do
    if w[k] and LABELS[k] and math.abs(v) >= 0.05 then
      parts[#parts + 1] = { k = k, v = v, weight = math.abs(v * w[k]) }
    end
  end
  table.sort(parts, function(a, b) return a.weight > b.weight end)
  local out = {}
  for i = 1, math.min(#parts, 4) do
    local p = parts[i]
    local num = (p.k == "ITEM_MOD_DAMAGE_PER_SECOND_SHORT") and ("%.1f"):format(math.abs(p.v))
      or ("%d"):format(math.floor(math.abs(p.v) + 0.5))
    out[#out + 1] = (p.v > 0 and "+" or "-") .. num .. " " .. LABELS[p.k]
  end
  local total = 0
  for k, v in pairs(delta) do if w[k] and type(v) == "number" then total = total + v * w[k] end end
  local txt = table.concat(out, "、")
  if txt ~= "" then txt = txt .. ("，综合 %s%.1f%%"):format(total >= 0 and "+" or "", total * 100) end
  return txt
end

---------------------------------------------------------------------------
-- 判断：返回 { kind = ..., delta, diff, reason, replaces, info }
-- kind：upgrade 更好 / same 差不多 / worse 更差 / unusable 不能用 / later 等级不够
--       unknown 没法判断 / none 不是装备 / loading 数据没到
---------------------------------------------------------------------------
function G.verdict(link)
  local info = itemInfo(link)
  if not info then return { kind = "loading" } end
  local slots = SLOTS[info.equipLoc]
  if not slots then return { kind = "none", info = info } end
  if info.equipLoc == "INVTYPE_TRINKET" then
    return { kind = "unknown", info = info, reason = "饰品要看特效，自己判断" }
  end

  local level = UnitLevel("player") or 1
  local later = info.minLevel > level
  if not later then
    local problem = tooltipProblem(link)
    if problem then return { kind = "unusable", info = info, reason = problem } end
  end

  local main, mainKnown = slotInfo(16)
  if not mainKnown then return { kind = "loading" } end
  local mainIs2H = main and main.equipLoc == "INVTYPE_2HWEAPON"
  if OFFHAND[info.equipLoc] and mainIs2H then
    return { kind = "same", info = info, reason = "你拿着双手武器，副手的东西用不上" }
  end

  -- 要被换下来的装备
  local delta, replaces = {}, {}
  addStats(delta, info.stats, 1)
  if info.equipLoc == "INVTYPE_2HWEAPON" then
    for _, slot in ipairs({ 16, 17 }) do
      local cur, known = slotInfo(slot)
      if not known then return { kind = "loading" } end
      if cur then addStats(delta, cur.stats, -1); replaces[#replaces + 1] = cur.name end
    end
  elseif #slots == 2 then
    -- 戒指：跟两个里更差的那个比；有空格子就算白捡
    local worst, worstScore, hasEmpty
    for _, slot in ipairs(slots) do
      local cur, known = slotInfo(slot)
      if not known then return { kind = "loading" } end
      if not cur then hasEmpty = true
      else
        local s = score(cur.stats)
        if not worstScore or s < worstScore then worst, worstScore = cur, s end
      end
    end
    if not hasEmpty and worst then addStats(delta, worst.stats, -1); replaces[#replaces + 1] = worst.name end
  else
    local cur, known = slotInfo(slots[1])
    if not known then return { kind = "loading" } end
    if cur then
      if cur.id and cur.id == info.id then return { kind = "same", info = info, reason = "和身上的是同一件" } end
      addStats(delta, cur.stats, -1); replaces[#replaces + 1] = cur.name
    end
  end

  local d = score(delta)
  -- 差距很小时：只有“每一项都不比原来差”才算更好（比如只多 2 点护甲）
  local w, anyUp, anyDown = weights(), false, false
  for k, v in pairs(delta) do
    if w[k] and type(v) == "number" then
      if v > 0.001 then anyUp = true elseif v < -0.001 then anyDown = true end
    end
  end
  -- “护甲精通”：如果它要求全身穿锁甲，换上布甲/皮甲会丢掉这个加成
  local ARMOR_SLOTS = { INVTYPE_HEAD = 1, INVTYPE_SHOULDER = 1, INVTYPE_CHEST = 1, INVTYPE_ROBE = 1, INVTYPE_WAIST = 1,
                        INVTYPE_LEGS = 1, INVTYPE_FEET = 1, INVTYPE_WRIST = 1, INVTYPE_HAND = 1 }
  local spec = G.armorSpec
  local specLoss
  if spec and spec.mail and ARMOR_SLOTS[info.equipLoc] and info.classID == 4 and (info.subclassID == 1 or info.subclassID == 2) then
    specLoss = spec.pct or 0.05
    d = d - specLoss
  end
  local kind = "same"
  if d > 0.003 or (d > 0 and anyUp and not anyDown) then kind = "upgrade"
  elseif d < -0.003 or (d < 0 and anyDown and not anyUp) then kind = "worse" end
  local dt = diffText(delta)
  if specLoss then dt = dt .. ("；但会丢掉“护甲精通”的加成（约 %d%%），扣掉后综合 %s%.1f%%"):format(specLoss * 100, d >= 0 and "+" or "", d * 100) end
  local v = { kind = kind, delta = d, diff = dt, info = info,
              replaces = (#replaces > 0) and table.concat(replaces, "和") or nil }
  if later then
    v.wouldBe = kind
    v.kind = "later"
    v.reason = ("要 %d 级才能穿"):format(info.minLevel)
  end
  return v
end

-- 给卖垃圾模块用：这件装备值得留着吗
function G.worthKeeping(link)
  local v = G.verdict(link)
  if v.kind == "upgrade" or v.kind == "loading" then return true end
  if v.kind == "later" and v.wouldBe == "upgrade" then return true end
  return false
end

local function describe(v)
  if v.kind == "upgrade" then
    return "|cff40ff40比身上的好|r" .. ((v.diff ~= "") and ("（" .. v.diff .. "）") or "")
  elseif v.kind == "worse" then
    return "|cffa0a0a0不如身上的|r" .. ((v.diff ~= "") and ("（" .. v.diff .. "）") or "")
  elseif v.kind == "same" then
    return "|cffa0a0a0" .. (v.reason or "和身上的差不多") .. "|r"
  elseif v.kind == "unusable" then
    return "|cffff5050你不能用|r（" .. tostring(v.reason) .. "）"
  elseif v.kind == "later" then
    return "|cffffd100" .. v.reason .. "|r" .. ((v.wouldBe == "upgrade") and "，到时候比身上的好，先留着" or "")
  elseif v.kind == "unknown" then
    return "|cffffd100" .. (v.reason or "没法判断") .. "|r"
  elseif v.kind == "none" then
    return "|cffa0a0a0不是装备|r"
  end
  return "|cffa0a0a0数据还在加载……|r"
end
G.describe = describe

---------------------------------------------------------------------------
-- 任务奖励：在每个奖励上贴标签，在任务窗口右边写清楚选哪个、为什么
---------------------------------------------------------------------------
local tags = {}
local panel
local retries = 0

local function getTag(button)
  local t = tags[button]
  if t then return t end
  t = CreateFrame("Frame", nil, button)
  t:SetFrameLevel((button:GetFrameLevel() or 1) + 5)
  t:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
  t:SetSize(40, 14)
  t.bg = t:CreateTexture(nil, "BACKGROUND")
  t.bg:SetAllPoints()
  t.text = t:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  t.text:SetPoint("CENTER", 0, 0)
  t.glow = button:CreateTexture(nil, "OVERLAY")
  t.glow:SetAllPoints(button)
  t.glow:SetColorTexture(0.2, 1, 0.2, 0.16)
  t.glow:Hide()
  tags[button] = t
  return t
end

local function setTag(button, text, r, g, b, glow)
  local t = getTag(button)
  t.text:SetText(text)
  t.text:SetTextColor(1, 1, 1)
  t.bg:SetColorTexture(r, g, b, 0.85)
  t:SetWidth((t.text:GetStringWidth() or 30) + 8)
  t:Show()
  if glow then t.glow:Show() else t.glow:Hide() end
end

local function getPanel()
  if panel then return panel end
  panel = CreateFrame("Frame", "SidekickRewardPanel", QuestFrame)
  panel:SetWidth(270)
  panel:SetPoint("TOPLEFT", QuestFrame, "TOPRIGHT", 2, -18)
  panel:SetFrameStrata("HIGH")
  local bg = panel:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.8)
  panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  panel.title:SetPoint("TOPLEFT", 8, -6)
  panel.title:SetText("奖励怎么选")
  panel.text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  panel.text:SetPoint("TOPLEFT", 8, -24)
  panel.text:SetWidth(254)
  panel.text:SetJustifyH("LEFT")
  panel.text:SetWordWrap(true)
  if panel.text.SetSpacing then panel.text:SetSpacing(3) end
  return panel
end

local function hideRewards()
  for _, t in pairs(tags) do t:Hide(); t.glow:Hide() end
  if panel then panel:Hide() end
end

local refreshRewards

local function collect(kind, count)
  local rows = {}
  for i = 1, count do
    local link = ns.try(GetQuestItemLink, kind, i)
    local name, _, amount = ns.try(GetQuestItemInfo, kind, i)
    local v = link and G.verdict(link) or { kind = "loading" }
    rows[#rows + 1] = { type = kind, index = i, link = link, name = name or (v.info and v.info.name) or "?",
                        amount = tonumber(amount) or 1, v = v }
  end
  return rows
end

refreshRewards = function()
  hideRewards()
  if not (ns.db and ns.db.gear) then return end
  if not (QuestFrame and QuestFrame:IsShown() and QuestInfoFrame) then return end
  local rf = QuestInfoFrame.rewardsFrame
  if not rf or not rf:IsVisible() or QuestInfoFrame.questLog then return end

  local choices = collect("choice", tonumber((ns.try(GetNumQuestChoices))) or 0)
  local fixed = collect("reward", tonumber((ns.try(GetNumQuestRewards))) or 0)
  if #choices + #fixed == 0 then return end

  local loading = false
  for _, list in ipairs({ choices, fixed }) do
    for _, row in ipairs(list) do if row.v.kind == "loading" then loading = true end end
  end
  if loading and retries < 15 then
    retries = retries + 1
    ns.after(0.3, refreshRewards)
  end

  -- 选哪个：有提升选提升最大的；都不是提升选卖钱最多的
  local pick, pickWhy
  if #choices > 1 then
    for _, row in ipairs(choices) do
      if row.v.kind == "upgrade" and (not pick or row.v.delta > pick.v.delta) then pick, pickWhy = row, "upgrade" end
    end
    if not pick and not loading then
      local best = 0
      for _, row in ipairs(choices) do
        local price = (row.v.info and row.v.info.sellPrice or 0) * row.amount
        if price > best then pick, pickWhy, best = row, "sell", price end
      end
    end
  end

  -- 标签
  local buttons = rf.RewardButtons
  if type(buttons) == "table" then
    for _, button in ipairs(buttons) do
      if button:IsShown() and (button.objectType == nil or button.objectType == "item") then
        local list = (button.type == "choice") and choices or (button.type == "reward") and fixed or nil
        local row = list and list[button:GetID()]
        if row then
          local k = row.v.kind
          if row == pick and pickWhy == "upgrade" then setTag(button, "选这个", 0.1, 0.6, 0.1, true)
          elseif row == pick and pickWhy == "sell" then setTag(button, "卖钱最多", 0.6, 0.45, 0.05, true)
          elseif k == "upgrade" then setTag(button, (row.type == "reward") and "记得换上" or "也是提升", 0.1, 0.45, 0.1, false)
          elseif k == "unusable" then setTag(button, "不能用", 0.6, 0.1, 0.1, false)
          elseif k == "worse" or k == "same" then setTag(button, "不如身上", 0.3, 0.3, 0.3, false)
          elseif k == "later" then setTag(button, row.v.info.minLevel .. "级可穿", 0.5, 0.4, 0.05, false)
          end
        end
      end
    end
  end

  -- 右边的说明
  local lines = {}
  if #choices > 0 then
    lines[#lines + 1] = (#choices > 1) and "|cffffd100只能选一个：|r" or "|cffffd100会得到：|r"
    for _, row in ipairs(choices) do
      lines[#lines + 1] = ("%s%s|r\n    %s"):format((row == pick) and "|cff40ff40→ " or "|cffffffff", row.name, describe(row.v))
    end
  end
  if #fixed > 0 then
    lines[#lines + 1] = "|cffffd100还会得到：|r"
    for _, row in ipairs(fixed) do
      lines[#lines + 1] = ("|cffffffff%s|r\n    %s"):format(row.name, describe(row.v))
    end
  end
  if pick then
    lines[#lines + 1] = " "
    if pickWhy == "upgrade" then
      lines[#lines + 1] = ("|cff40ff40建议选【%s】|r%s"):format(pick.name,
        pick.v.replaces and ("，换掉身上的" .. pick.v.replaces) or "，这一格现在是空的")
    else
      lines[#lines + 1] = ("都不比身上的好。|cffffd100建议选【%s】|r，拿去卖钱最多（%s）"):format(pick.name,
        ns.coins((pick.v.info and pick.v.info.sellPrice or 0) * pick.amount))
    end
  elseif #choices > 1 and not loading then
    lines[#lines + 1] = " "
    lines[#lines + 1] = "这几个都判断不了，选你用得上的"
  end
  local p = getPanel()
  p.text:SetText(table.concat(lines, "\n"))
  p:SetHeight((p.text:GetStringHeight() or 40) + 34)
  p:Show()
end
G.refreshRewards = refreshRewards

---------------------------------------------------------------------------
-- 鼠标提示：在装备提示框最下面加一行
---------------------------------------------------------------------------
local function isEquipped(info)
  local slots = SLOTS[info.equipLoc]
  if not slots or not info.id then return false end
  for _, slot in ipairs(slots) do
    if GetInventoryItemID("player", slot) == info.id then return true end
  end
  return false
end

local function onTooltip(tooltip, data)
  if not (ns.db and ns.db.gear) then return end
  if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
  local link
  if TooltipUtil and TooltipUtil.GetDisplayedItem then
    local ok, _, l = pcall(TooltipUtil.GetDisplayedItem, tooltip)
    if ok then link = l end
  end
  if not link and type(data) == "table" then link = data.hyperlink end
  if type(link) ~= "string" or ns.secret(link) then return end
  local info = itemInfo(link)
  if not info or not SLOTS[info.equipLoc] or isEquipped(info) then return end
  local v = G.verdict(link)
  if v.kind == "loading" or v.kind == "none" then return end
  tooltip:AddLine("小帮手：" .. describe(v), 1, 1, 1, true)
  tooltip:Show()
end

---------------------------------------------------------------------------
-- 背包里有更好的装备时提醒一次
---------------------------------------------------------------------------
local announced = {}
local scanQueued = false

local function scanBags()
  scanQueued = false
  if not (ns.db and ns.db.gear) then return end
  if InCombatLockdown and InCombatLockdown() then return end
  if not (C_Container and C_Container.GetContainerNumSlots) then return end
  local said = 0
  for bag = 0, 4 do
    for slot = 1, (ns.try(C_Container.GetContainerNumSlots, bag) or 0) do
      local it = ns.try(C_Container.GetContainerItemInfo, bag, slot)
      if type(it) == "table" and type(it.hyperlink) == "string" and it.itemID and not announced[it.itemID] then
        local v = G.verdict(it.hyperlink)
        if v.kind == "upgrade" and said < 3 then
          announced[it.itemID] = true
          said = said + 1
          local msg = ("背包里的 %s 比身上的好（%s）。打开背包，右键点它换上"):format(it.hyperlink, v.diff)
          ns.say(msg)
          if UIErrorsFrame and UIErrorsFrame.AddMessage then
            UIErrorsFrame:AddMessage("背包里有更好的装备：" .. v.info.name, 0.25, 1, 0.25)
          end
        elseif v.kind ~= "loading" and v.kind ~= "upgrade" then
          announced[it.itemID] = true
        end
      end
    end
  end
end

local function queueScan(delay)
  if scanQueued then return end
  scanQueued = true
  ns.after(delay or 1, scanBags)
end
G.scanBags = scanBags

---------------------------------------------------------------------------
-- 读一下“护甲精通”被动的说明（WoW: Forever 新加的），看它是不是要求全身锁甲
local function readArmorSpec()
  G.armorSpec = nil
  if not (C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_Spell and C_Spell.GetSpellDescription) then return end
  local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
  for i = 1, (ns.try(C_SpellBook.GetNumSpellBookSkillLines) or 0) do
    local line = ns.try(C_SpellBook.GetSpellBookSkillLineInfo, i)
    if type(line) == "table" and line.itemIndexOffset then
      for sIdx = line.itemIndexOffset + 1, line.itemIndexOffset + (line.numSpellBookItems or 0) do
        local it = ns.try(C_SpellBook.GetSpellBookItemInfo, sIdx, bank)
        if type(it) == "table" and type(it.name) == "string" and it.name:find("护甲精通", 1, true) and it.spellID then
          local desc = ns.try(C_Spell.GetSpellDescription, it.spellID)
          if type(desc) == "string" and not ns.secret(desc) then
            if ns.db then ns.db.armorSpecText = desc end
            local pct = tonumber(desc:match("(%d+)%%"))
            -- 只有“全身穿锁甲才有 X% 加成”这种才算；“能穿布甲、皮甲和锁甲”只是会穿，不扣分
            if pct and desc:find("锁甲", 1, true) and not desc:find("布甲", 1, true) and not desc:find("皮甲", 1, true) then
              G.armorSpec = { mail = true, pct = pct / 100, text = desc }
            end
          end
          return
        end
      end
    end
  end
end
ns.on("SPELLS_CHANGED", function() pcall(readArmorSpec) end)

table.insert(ns.inits, function()
  pcall(readArmorSpec)
  if type(QuestInfo_Display) == "function" then
    hooksecurefunc("QuestInfo_Display", function() retries = 0; ns.after(0, refreshRewards) end)
  end
  if QuestFrame and QuestFrame.HookScript then
    QuestFrame:HookScript("OnHide", hideRewards)
  end
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
      local ok, err = pcall(onTooltip, tooltip, data)
      if not ok then ns.fail("tooltip", err) end
    end)
  end
  queueScan(6)
end)

for _, e in ipairs({ "QUEST_COMPLETE", "QUEST_DETAIL", "QUEST_ITEM_UPDATE" }) do
  ns.on(e, function() retries = 0; ns.after(0.1, refreshRewards) end)
end
for _, e in ipairs({ "QUEST_FINISHED", "QUEST_PROGRESS", "QUEST_GREETING" }) do
  ns.on(e, hideRewards)
end
ns.on("GET_ITEM_INFO_RECEIVED", function()
  if QuestFrame and QuestFrame:IsShown() then ns.after(0.1, refreshRewards) end
end)
ns.on("PLAYER_EQUIPMENT_CHANGED", function()
  announced = {}
  queueScan(1)
  if QuestFrame and QuestFrame:IsShown() then ns.after(0.1, refreshRewards) end
end)
ns.on("PLAYER_LEVEL_UP", function() announced = {}; queueScan(2) end)
ns.on("BAG_UPDATE_DELAYED", function() queueScan(1) end)
ns.on("PLAYER_REGEN_ENABLED", function() queueScan(1.5) end)

function G.refresh()
  if not (ns.db and ns.db.gear) then hideRewards() else refreshRewards() end
end

ns.commands.weights = function()
  local w = weights()
  local m = G.model or {}
  ns.say(("装备算分依据（%d 级）：血量约 %d、护甲 %d、每秒伤害约 %.1f"):format(m.level or 0, m.hp or 0, m.armor or 0, m.dps or 0))
  local function pct(k, n) return ("%.2f%%"):format((w[k] or 0) * (n or 1) * 100) end
  print("   1 力量 = " .. pct("ITEM_MOD_STRENGTH_SHORT") .. "   1 敏捷 = " .. pct("ITEM_MOD_AGILITY_SHORT")
    .. "   1 耐力 = " .. pct("ITEM_MOD_STAMINA_SHORT"))
  print("   10 护甲 = " .. pct("RESISTANCE0_NAME", 10) .. "   1 智力 = " .. pct("ITEM_MOD_INTELLECT_SHORT")
    .. "   1 每秒伤害 = " .. pct("ITEM_MOD_DAMAGE_PER_SECOND_SHORT"))
  if G.armorSpec then print("   护甲精通：" .. G.armorSpec.text) elseif ns.db.armorSpecText then print("   护甲精通（不要求锁甲）：" .. ns.db.armorSpecText) end
end
