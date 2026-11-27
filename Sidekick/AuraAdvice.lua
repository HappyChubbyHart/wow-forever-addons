-- 光环推荐：按你正在打（或者点着）的怪、和你自己的属性，算哪个光环最划算。
--   · 惩罚光环：怪每打中你一下，还它几点神圣伤害 → 怪死得快
--   · 虔诚光环：加护甲 → 物理伤害少挨（多少要看你的护甲和怪的等级）
--   · 抗性光环：怪放这一系法术时少挨；圣洁光环：神圣伤害 +10%；专注光环：读条不容易被打断
-- 算法：把这一架“打完要多久”和“挨多少打”都算出来。普通怪更看重打得快（少花时间），
--      精英、比你高、被几只围住、组队打副本时更看重少挨打。差不多的时候不叫你换。
-- 这个客户端战斗中很多数值是保密的：读不到的就用脱战时记下的、或者这只怪上次的记录。
-- 只给建议，不替你开光环。脚下的提醒图标会显示“换光环”；/sk 光环 看为什么。
local ADDON, ns = ...
local A = {}
ns.AuraAdvice = A

-- 这个版本（wowf build 71037）每一级光环的数值，从游戏数据表查的
local RANK = {
  [465] = { "devotion", 55 }, [10290] = { "devotion", 160 }, [643] = { "devotion", 275 }, [10291] = { "devotion", 390 },
  [1032] = { "devotion", 505 }, [10292] = { "devotion", 620 }, [10293] = { "devotion", 735 },
  [7294] = { "retribution", 5 }, [10298] = { "retribution", 8 }, [10299] = { "retribution", 12 },
  [10300] = { "retribution", 16 }, [10301] = { "retribution", 20 },
  [19746] = { "concentration", 35 },
  [19876] = { "shadow", 30 }, [19895] = { "shadow", 45 }, [19896] = { "shadow", 60 },
  [19888] = { "frost", 30 }, [19897] = { "frost", 45 }, [19898] = { "frost", 60 },
  [19891] = { "fire", 30 }, [19899] = { "fire", 45 }, [19900] = { "fire", 60 },
  [20218] = { "sanctity", 10 },
}
-- 认不出 spellID 时按名字认，数值按你的等级取（学会等级 → 数值）
local BY_LEVEL = {
  devotion = { { 60, 735 }, { 50, 620 }, { 40, 505 }, { 30, 390 }, { 20, 275 }, { 10, 160 }, { 1, 55 } },
  retribution = { { 56, 20 }, { 46, 16 }, { 36, 12 }, { 26, 8 }, { 16, 5 } },
  shadow = { { 52, 60 }, { 40, 45 }, { 28, 30 } }, frost = { { 56, 60 }, { 44, 45 }, { 32, 30 } },
  fire = { { 60, 60 }, { 48, 45 }, { 36, 30 } }, concentration = { { 1, 35 } }, sanctity = { { 1, 10 } },
}
local CN = { devotion = "虔诚光环", retribution = "惩罚光环", concentration = "专注光环",
  shadow = "暗影抗性光环", frost = "冰霜抗性光环", fire = "火焰抗性光环", sanctity = "圣洁光环" }
local EN = { devotion = "Devotion Aura", retribution = "Retribution Aura", concentration = "Concentration Aura",
  shadow = "Shadow Resistance Aura", frost = "Frost Resistance Aura", fire = "Fire Resistance Aura", sanctity = "Sanctity Aura" }
local KIND_BY_NAME = {}
for k, n in pairs(CN) do KIND_BY_NAME[n] = k end
for k, n in pairs(EN) do KIND_BY_NAME[n] = k end
local SCHOOL_OF = { [2] = "holy", [4] = "fire", [8] = "nature", [16] = "frost", [32] = "shadow", [64] = "arcane" }
local SCHOOL_CN = { fire = "火焰", frost = "冰霜", shadow = "暗影", nature = "自然", arcane = "奥术", holy = "神圣" }
local RES_INDEX = { fire = 2, frost = 4, shadow = 5 }
local RESIST_KINDS = { fire = true, frost = true, shadow = true }
local SPELL_WEIGHT = 1.8   -- 一下法术一般比一下普攻痛，按 1.8 下普攻算
local HOLY_SHARE = 0.35    -- 惩戒骑的伤害里神圣伤害大约占这么多（圣印、审判、神圣打击）

local function num(v)
  if type(v) ~= "number" or ns.secret(v) then return nil end
  if v ~= v then return nil end
  return v
end
local function str(v)
  if type(v) ~= "string" or ns.secret(v) then return nil end
  return v
end
local function now() return GetTime and GetTime() or 0 end
local function pct(x) return math.floor(x * 100 + 0.5) end

---------------------------------------------------------------------------
-- 你会哪些光环、现在开的是哪个
---------------------------------------------------------------------------
local known = {}        -- kind -> { kind, id, value, icon, name }
local activeKind        -- 现在开着的光环（姿态栏，战斗中也读得到）
local otherKinds = {}   -- 队友（别的圣骑士）给你开着的光环：同一种不叠加

local function spellName(id) return str(C_Spell and C_Spell.GetSpellName and ns.try(C_Spell.GetSpellName, id)) end
local function spellIcon(id) return num(C_Spell and C_Spell.GetSpellTexture and ns.try(C_Spell.GetSpellTexture, id)) end
local function levelValue(kind)
  local lv = num(UnitLevel("player")) or 1
  for _, r in ipairs(BY_LEVEL[kind] or {}) do if lv >= r[1] then return r[2] end end
  local t = BY_LEVEL[kind]
  return t and t[#t][2] or 0
end

local function add(id, icon, name)
  id = num(id)
  local r = id and RANK[id]
  local kind = r and r[1] or KIND_BY_NAME[name or (id and spellName(id)) or ""]
  if not kind then return nil end
  local value = r and r[2] or levelValue(kind)
  local cur = known[kind]
  if cur and cur.value >= value then return kind end
  known[kind] = { kind = kind, id = id, ids = { id }, value = value, icon = icon or (id and spellIcon(id)),
    name = (id and spellName(id)) or name or CN[kind] }
  return kind
end

local function isKnown(id)
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    local k = ns.try(C_SpellBook.IsSpellKnown, id)
    if k ~= nil and not ns.secret(k) then return k and true or false end
  end
  if IsPlayerSpell then
    local k = ns.try(IsPlayerSpell, id)
    if k ~= nil and not ns.secret(k) then return k and true or false end
  end
  return false
end

local function forms()
  local n = num(ns.try(GetNumShapeshiftForms)) or 0
  local i = 0
  return function()
    i = i + 1
    if i > n then return nil end
    local icon, active, _, id = ns.try(GetShapeshiftFormInfo, i)
    return i, num(id), num(icon), active
  end
end

local function scanKnown()
  known = {}
  for _, id, icon in forms() do if id then add(id, icon) end end
  for id in pairs(RANK) do
    local k = RANK[id][1]
    if not (known[k] and known[k].value >= RANK[id][2]) and isKnown(id) then add(id) end
  end
end

local function readActive()
  local found, readable = nil, false
  for _, id, _, active in forms() do
    if active ~= nil and not ns.secret(active) then
      readable = true
      if active then
        local k = id and (RANK[id] and RANK[id][1] or KIND_BY_NAME[spellName(id) or ""])
        if k then found = k end
      end
    end
  end
  if readable then activeKind = found end
  return activeKind
end

-- 脱战时看一眼身上的光环：有没有别的圣骑士给你开着的
local function readOthers()
  if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
  local ok = pcall(function()
    local found = {}
    for i = 1, 40 do
      local a = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
      if a == nil or ns.secret(a) then break end
      local nm, src = str(a.name), a.sourceUnit
      local k = nm and KIND_BY_NAME[nm]
      if k and src ~= nil and not ns.secret(src) and src ~= "player" then found[k] = true end
    end
    otherKinds = found
  end)
  return ok
end

---------------------------------------------------------------------------
-- 你自己的属性（读得到的时候记下来，战斗中保密就用记下的）
---------------------------------------------------------------------------
local me = { level = 1 }

local function readMe()
  me.level = num(UnitLevel("player")) or me.level
  local cur = readActive()
  local _, eff = ns.try(UnitArmor, "player")
  eff = num(eff)
  if eff and eff > 0 then
    me.armor = eff - ((cur == "devotion" and known.devotion) and known.devotion.value or 0)
  end
  local mn, mx = ns.try(UnitDamage, "player")
  local sp = ns.try(UnitAttackSpeed, "player")
  mn, mx, sp = num(mn), num(mx), num(sp)
  if mn and mx and sp and sp > 0 and mx > 0 then me.white = (mn + mx) / 2 / sp end
  me.res = me.res or {}
  for s, idx in pairs(RES_INDEX) do
    local _, real, effective = ns.try(UnitResistance, "player", idx)
    local r = num(effective) or num(real)
    if r then me.res[s] = math.max(0, r - ((cur == s and known[s]) and known[s].value or 0)) end
  end
end

local function myDPS()
  local white = me.white or (3 + 0.9 * me.level)
  return white * 1.35   -- 加上圣印、审判、神圣打击
end

local function groupInfo()
  local inGroup = ns.bool(IsInGroup and IsInGroup(), false)
  local size = inGroup and (num(GetNumGroupMembers and GetNumGroupMembers()) or 1) or 1
  size = math.max(1, math.min(size, 5))
  local inInstance, itype = ns.try(IsInInstance)
  inInstance = ns.bool(inInstance, false) and (itype == "party" or itype == "raid")
  return size, inInstance
end

---------------------------------------------------------------------------
-- 你点着的怪
---------------------------------------------------------------------------
local function readTarget(unit)
  unit = unit or "target"
  if not ns.bool(UnitExists(unit), false) then return nil end
  if not ns.bool(UnitCanAttack("player", unit), false) then return nil end
  if ns.bool(UnitIsDead(unit), false) then return nil end
  local t = {}
  t.level = num(ns.try(UnitLevel, unit))
  if t.level and t.level <= 0 then t.level = me.level + 10; t.skull = true end
  t.class = str(ns.try(UnitClassification, unit))
  t.elite = t.class == "elite" or t.class == "rareelite" or t.class == "worldboss"
  t.name = str(ns.try(UnitName, unit))
  local sp = num(ns.try(UnitAttackSpeed, unit))
  if sp and sp > 0.5 and sp < 6 then t.speed = sp end
  t.player = ns.bool(UnitIsPlayer(unit), false)
  return t
end

---------------------------------------------------------------------------
-- 这一架的记录：谁在打你、打中几下、法术是哪一系
---------------------------------------------------------------------------
local fight
local inCombat = false

local function newFight()
  local t = readTarget()
  return { start = now(), swings = 0, landed = 0, magic = {}, casts = 0, n = 1, nMax = 1, nTime = 0, lastN = now(),
    name = t and t.name, level = t and t.level, elite = t and t.elite, zone = str(GetRealZoneText and GetRealZoneText()) }
end

local function countAttackers()
  local n = 0
  for i = 1, 40 do
    local u = "nameplate" .. i
    if ns.bool(UnitExists(u), false) and ns.bool(UnitCanAttack("player", u), false) and not ns.bool(UnitIsDead(u), false) then
      local s = num(ns.try(UnitThreatSituation, "player", u))
      if s then n = n + 1 end
    end
  end
  if n == 0 then
    local s = num(ns.try(UnitThreatSituation, "player", "target"))
    if s then n = 1 end
  end
  return n
end

local function updateCount()
  if not fight then return end
  local t = now()
  local n = countAttackers()
  -- 名牌看不到的时候，用挨打的频率估一下有几只（一只怪大约 2 秒一下）
  local dur = t - fight.start
  if dur >= 5 and fight.swings > 0 then
    local est = math.floor(fight.swings / dur * 2.0 + 0.3)
    if n > 0 then est = math.min(est, n + 1) end   -- 名牌看到几只就信几只，最多再多算一只（在你背后看不到的）
    if est > n then n = est end
  end
  n = math.max(1, math.min(n, 6))
  fight.nTime = fight.nTime + fight.n * (t - fight.lastN)
  fight.lastN = t
  fight.n = n
  if n > fight.nMax then fight.nMax = n end
  if not fight.name then
    local tg = readTarget()
    if tg and tg.name then fight.name, fight.level, fight.elite = tg.name, tg.level, tg.elite end
  end
end

local function onCombatEvent(unit, event, flag, amount, school)
  if ns.secret(unit) or type(unit) ~= "string" then return end
  if unit ~= "player" and not unit:find("^party%d$") then return end
  event = str(event)
  school = num(school)
  if not event or not school or event == "HEAL" or event == "ENERGIZE" then return end
  if not fight then fight = newFight() end
  if school == 1 then
    fight.swings = fight.swings + 1
    if event == "WOUND" or event == "BLOCK" then fight.landed = fight.landed + 1 end
  else
    local s = SCHOOL_OF[school] or "arcane"
    fight.magic[s] = (fight.magic[s] or 0) + 1
  end
end

local function onEnemyCast(unit)
  if ns.secret(unit) or type(unit) ~= "string" then return end
  if unit ~= "target" and not unit:find("^nameplate%d+$") then return end
  if not ns.bool(UnitCanAttack("player", unit), false) then return end
  if not inCombat and unit ~= "target" then return end
  if not fight then
    if not inCombat then return end
    fight = newFight()
  end
  fight.casts = fight.casts + 1
end

-- 打完一架：记到这只怪（按名字）和这张地图上
local function remember(f)
  if not (ns.db and f) then return end
  local dur = now() - f.start
  local seen = f.swings + f.casts
  for _, c in pairs(f.magic) do seen = seen + c end
  if dur < 4 or seen == 0 then return end
  f.nTime = f.nTime + f.n * (now() - f.lastN)
  local rec = { dur = dur, swings = f.swings, landed = f.landed, casts = f.casts, nTime = math.max(f.nTime, dur), magic = f.magic }
  local function merge(tbl, key)
    if not key then return end
    local old = tbl[key]
    local m = { magic = {} }
    for _, k in ipairs({ "dur", "swings", "landed", "casts", "nTime" }) do m[k] = (old and old[k] or 0) * 0.6 + rec[k] end
    for s, c in pairs((old and old.magic) or {}) do m.magic[s] = c * 0.6 end
    for s, c in pairs(rec.magic) do m.magic[s] = (m.magic[s] or 0) + c end
    m.fights = ((old and old.fights) or 0) + 1
    m.at = time and time() or 0
    tbl[key] = m
  end
  ns.db.auraMobs = ns.db.auraMobs or {}
  ns.db.auraZones = ns.db.auraZones or {}
  merge(ns.db.auraMobs, f.name)
  merge(ns.db.auraZones, f.zone)
  -- 最多记 300 只怪，旧的先删
  local list = {}
  for k, v in pairs(ns.db.auraMobs) do list[#list + 1] = { k, v.at or 0 } end
  if #list > 300 then
    table.sort(list, function(a, b) return a[2] < b[2] end)
    for i = 1, #list - 300 do ns.db.auraMobs[list[i][1]] = nil end
  end
  ns.db.auraLast = { name = f.name or "?", dur = math.floor(dur), swings = f.swings, landed = f.landed, casts = f.casts,
    nMax = f.nMax, magic = f.magic, zone = f.zone }
end

---------------------------------------------------------------------------
-- 算账
---------------------------------------------------------------------------
-- 这只怪是怎么打人的：几只、每只每秒打中几下、物理和各系法术各占多少
local function profile(t)
  local p = { n = 1, perMob = 0.85 / ((t and t.speed) or 2.0), phys = 1, magic = {}, src = "默认（还没跟这种怪打过）" }
  local mem = t and t.name and ns.db and ns.db.auraMobs and ns.db.auraMobs[t.name]
  local zone = str(GetRealZoneText and GetRealZoneText())
  local src
  if mem and mem.dur >= 4 then src = mem; p.src = "这种怪以前打过 " .. (mem.fights or 1) .. " 次"
  else
    local z = zone and ns.db and ns.db.auraZones and ns.db.auraZones[zone]
    if z and z.dur >= 8 and not (t and t.name) then
      src = z; p.src = "这张地图上的怪平时的样子"
      local _, instance = groupInfo()
      packs = instance   -- 野外不按地图猜一次来几只；副本里一般一拉就是一群
    end
  end
  local packs = true
  local function use(r, live)
    local nAvg = math.max(1, r.nTime / math.max(r.dur, 1))
    if live then p.n = math.max(1, fight.n)
    elseif packs then p.n = math.min(3, math.max(1, math.floor(nAvg + 0.25))) end
    local physW = r.swings
    local magicW = 0
    for _, c in pairs(r.magic) do magicW = magicW + c * SPELL_WEIGHT end
    -- 怪在读条、法术却没打到你（打队友、被你打断）：也算它是法系
    if magicW == 0 and r.casts > 0 then magicW = r.casts * SPELL_WEIGHT * 0.5 end
    local total = physW + magicW
    if total > 0 then
      p.phys = physW / total
      p.magic = {}
      for s, c in pairs(r.magic) do p.magic[s] = c * SPELL_WEIGHT / total end
    end
    if r.swings > 0 then p.perMob = r.landed / (r.nTime > 0 and r.nTime or r.dur) end
    if r.swings == 0 and total > 0 then p.perMob = 0 end
  end
  if src then use(src, false) end
  -- 正在打：用这一架实际看到的（打中 4 下以上才算数）
  if fight and inCombat then
    local dur = now() - fight.start
    local seen = fight.swings + fight.casts
    for _, c in pairs(fight.magic) do seen = seen + c end
    if dur >= 3 and seen >= 4 then
      use({ dur = dur, swings = fight.swings, landed = fight.landed, casts = fight.casts,
        nTime = math.max(fight.nTime + fight.n * (now() - fight.lastN), dur), magic = fight.magic }, true)
      p.src = ("这一架实际看到的（%d 秒）"):format(math.floor(dur))
    else
      p.n = math.max(p.n, fight.n or 1)
    end
  end
  return p
end

-- 打 n 只怪（一只一只打），返回 打完的时间、挨的打（都是相对值）
--   pm：你这边的伤害倍数（圣洁光环 > 1），rho：惩罚光环每只怪每秒挨的伤害 / 你们每秒的伤害
local function simulate(n, pm, rho)
  local T, D = 0, 0
  local focus, others = 1, 1
  for k = n, 1, -1 do
    local t = focus / (pm + rho)
    T = T + t
    D = D + k * t
    others = math.max(others - rho * t, 0.05)
    focus = others
  end
  return T, D
end

local function resistAvg(r, L) return math.min(0.75, 0.75 * math.max(r, 0) / (5 * math.max(L, 1))) end

function A.evaluate(t)
  local L = (t and t.level) or me.level
  local diff = L - me.level
  local p = profile(t)
  local size, instance = groupInfo()
  local dps = myDPS()
  local partyDPS = dps * (1 + 0.9 * (size - 1))
  local n = math.max(1, math.min(p.n, 5))

  -- 有多看重“少挨打”（普通怪更看重快）
  local w, facts = 0.5, {}
  if t and t.player then facts[#facts + 1] = "打的是玩家" end
  if t and t.elite then facts[#facts + 1] = "精英怪" end
  if t and t.skull then facts[#facts + 1] = "骷髅级（高很多）的怪"
  elseif diff >= 2 then facts[#facts + 1] = ("比你高 %d 级"):format(diff)
  elseif diff <= -4 then facts[#facts + 1] = "比你低好几级" end
  if n >= 2 then facts[#facts + 1] = ("%d 只怪打你"):format(n) end
  local topSchool, topShare = nil, 0
  for s, v in pairs(p.magic) do if v > topShare then topSchool, topShare = s, v end end
  if topSchool and topShare >= 0.3 then facts[#facts + 1] = ("怪放%s法术"):format(SCHOOL_CN[topSchool] or topSchool) end
  if p.perMob < 0.15 and topShare > 0 then facts[#facts + 1] = "怪基本不近身打" end
  if instance then facts[#facts + 1] = "副本里组队"
  elseif size > 1 then facts[#facts + 1] = "组队" end
  if diff >= 2 or n == 2 or size > 1 then w = 1.5 end
  if (t and (t.elite or t.skull)) or diff >= 3 or n >= 3 or instance then w = 4 end
  if #facts == 0 then facts[1] = "普通怪" end

  local armor = me.armor or (me.level * 40)
  local K = 400 + 85 * L
  local holyFactor = 1 - math.min(0.3, 0.03 * math.max(0, diff))
  local holyShare = HOLY_SHARE * dps / partyDPS

  local T0, D0 = simulate(n, 1, 0)
  local base = T0 + w * D0
  local out = {}
  for kind, k in pairs(known) do
    local e = { kind = kind, k = k, gain = 0, other = otherKinds[kind] }
    if kind == "retribution" then
      local hitDps = k.value * holyFactor * p.perMob
      local T, D = simulate(n, 1, hitDps / partyDPS)
      e.gain = 1 - (T + w * D) / base
      e.faster = 1 - T / T0
      e.text = ("怪每打中%s一下还它 %d 点：每只怪每秒约 %.1f 点，%s每秒打约 %d 点 → 这一架快 %d%% 打完")
        :format(size > 1 and "你们任何一个" or "你", k.value, hitDps, size > 1 and "你们一队" or "你自己",
          math.floor(partyDPS + 0.5), pct(e.faster))
      if p.perMob < 0.15 then e.text = "怪不近身打你，惩罚光环几乎没用" end
    elseif kind == "devotion" then
      local cut = k.value / (armor + k.value + K)
      local D = D0 * (1 - p.phys * cut)
      e.gain = 1 - (T0 + w * D) / base
      e.less = p.phys * cut
      e.text = ("你的护甲 %d → %d：物理伤害少挨 %d%%"):format(math.floor(armor), math.floor(armor + k.value), pct(cut))
      if p.phys < 0.9 then e.text = e.text .. ("（这怪 %d%% 是物理）"):format(pct(p.phys)) end
    elseif RESIST_KINDS[kind] then
      local r0 = (me.res and me.res[kind]) or 0
      local m0, m1 = resistAvg(r0, L), resistAvg(r0 + k.value, L)
      local cut = 1 - (1 - m1) / (1 - m0)
      local share = p.magic[kind] or 0
      local D = D0 * (1 - share * cut)
      e.gain = 1 - (T0 + w * D) / base
      e.text = ("%s抗性 +%d：%s法术少挨约 %d%%"):format(SCHOOL_CN[kind], k.value, SCHOOL_CN[kind], pct(cut))
      if share == 0 then e.text = e.text .. "（这怪没放过这一系）" end
    elseif kind == "sanctity" then
      local pm = 1 + k.value / 100 * holyShare
      local T, D = simulate(n, pm, 0)
      e.gain = 1 - (T + w * D) / base
      e.text = ("神圣伤害 +%d%%：你的圣印、审判、神圣打击更痛，约快 %d%%"):format(k.value, pct(1 - T / T0))
    elseif kind == "concentration" then
      e.gain = 0
      e.text = "读条（圣光术）时挨打不容易被打断：只在边挨打边读条回血时才有用"
    end
    if e.other then e.gain = -1; e.text = "队友已经给你开着这个光环了（同一种不叠加），你开别的" end
    out[#out + 1] = e
  end
  table.sort(out, function(a, b)
    if math.abs(a.gain - b.gain) > 1e-6 then return a.gain > b.gain end
    return a.kind < b.kind
  end)
  return { list = out, facts = facts, w = w, n = n, p = p, L = L, diff = diff, dps = dps, armor = armor, t = t, size = size }
end

---------------------------------------------------------------------------
-- 现在该开哪个（每秒算一次，供提醒图标、“打法”小抄用）
---------------------------------------------------------------------------
local state = { at = 0 }
local SWITCH = 0.02   -- 好 2% 以上才叫你换

local function context()
  local t = readTarget()
  if not t and inCombat and fight and fight.level then
    t = { level = fight.level, name = fight.name, elite = fight.elite }
  end
  return t
end

local function refresh()
  if ns.playerClass() ~= "PALADIN" then state = { at = now() } return state end
  readActive()
  if not inCombat then readMe() end
  local count = 0
  for _ in pairs(known) do count = count + 1 end
  local t = context()
  local ev = count > 0 and A.evaluate(t) or nil
  local s = { at = now(), ev = ev, target = t, active = activeKind, count = count }
  if ev and ev.list[1] then
    local best = ev.list[1]
    -- 跟上一次推荐的差不多：不换来换去
    local prev = state.best and state.best.kind
    if prev and prev ~= best.kind then
      for _, e in ipairs(ev.list) do
        if e.kind == prev and best.gain - e.gain < 0.01 then best = e break end
      end
    end
    s.best = best
    local cur
    for _, e in ipairs(ev.list) do if e.kind == activeKind then cur = e end end
    s.cur = cur
    local second
    for _, e in ipairs(ev.list) do
      if e ~= best and not e.other and e.kind ~= "concentration" then second = e break end
    end
    s.second = second
    s.close = second ~= nil and (best.gain - second.gain) < SWITCH
    s.switch = count > 1 and best.kind ~= activeKind and (not cur or best.gain - cur.gain >= SWITCH)
    s.short = ev.facts[1] .. (ev.facts[2] and ("、" .. ev.facts[2]) or "")
  end
  state = s
  return s
end

function A.current()
  if now() - (state.at or 0) > 0.9 then
    local ok, s = pcall(refresh)
    if not ok then ns.fail("aura", s) end
  end
  if not (ns.db and ns.db.auraadvice) then return nil end
  return state.best and state or nil
end

-- 给提醒图标用：要开/要换的光环
function A.remindItem()
  local s = A.current()
  if not s or not s.best then return nil end
  local k = s.best.k
  -- 图标下面地方小，只写最要紧的一条原因
  return { icon = k.icon, name = k.name, ids = k.ids, id = k.id, short = s.ev and s.ev.facts[1], switch = s.switch }
end

-- 给“下一步”窗口的打法小抄用：{技能名} 会被换成按键
function A.rotationLine()
  local s = A.current()
  if not s or not s.best then return nil end
  local k = s.best.k
  local who = s.target and "按你点着的怪算" or (inCombat and "按这一架算" or "没点怪，按平时算")
  local line = ("光环（%s）：开 {%s}%s"):format(who, k.name, k.name)
  if s.count > 1 and s.second then
    if s.close then
      line = line .. ("，跟%s差不多，开哪个都行"):format(s.second.k.name)
    else
      line = line .. ("——%s，比%s好 %d%%"):format(s.short, s.second.k.name, pct(s.best.gain - s.second.gain))
    end
  end
  if s.switch and s.active and known[s.active] then line = line .. ("（你现在开的是%s）"):format(known[s.active].name) end
  return line
end

---------------------------------------------------------------------------
-- /sk 光环：把账算给你看
---------------------------------------------------------------------------
local function explain()
  local s = refresh()
  if ns.playerClass() ~= "PALADIN" then ns.say("光环推荐只给圣骑士用") return end
  if (s.count or 0) == 0 then ns.say("还没认出你会的光环（打开技能书看一下再试）") return end
  local ev = s.ev
  local t = s.target
  local who
  if t then
    who = ("%s %s级%s"):format(t.name or "（名字读不到）", t.skull and "??" or tostring(t.level or "?"),
      t.elite and " 精英" or "")
  else
    who = inCombat and "这一架" or "没点怪：按平时（跟自己同级的普通怪）算"
  end
  ns.say("光环推荐 · " .. who)
  print(("   你：%d 级，护甲 %d（不算虔诚光环），每秒大约打 %d 点%s"):format(me.level, math.floor(ev.armor),
    math.floor(ev.dps + 0.5), ev.size > 1 and ("，队里 %d 人"):format(ev.size) or ""))
  local p = ev.p
  local magic = {}
  for sch, v in pairs(p.magic) do if v >= 0.05 then magic[#magic + 1] = ("%s %d%%"):format(SCHOOL_CN[sch] or sch, pct(v)) end end
  print(("   怪：%d 只，物理 %d%%%s，每只每秒打中%s约 %.1f 下（%s）"):format(ev.n, pct(p.phys),
    #magic > 0 and ("、" .. table.concat(magic, "、")) or "", ev.size > 1 and "你们" or "你", p.perMob, p.src))
  print(("   情况：%s → %s"):format(table.concat(ev.facts, "、"),
    ev.w >= 4 and "这架求稳，少挨打最要紧" or (ev.w > 1 and "少挨打和打得快一样要紧" or "这架不危险，打得快最划算")))
  for i, e in ipairs(ev.list) do
    local mark = (e == s.best) and "|cff40ff40← 推荐|r" or ""
    local on = (e.kind == s.active) and "|cffffd100（开着）|r" or ""
    local score = e.other and "" or ("  |cffa0a0a0综合 %+d%%|r"):format(pct(e.gain))
    print(("   %d. %s%s：%s%s%s"):format(i, e.k.name, on, e.text, mark, score))
  end
  if s.close then
    print("   前两个只差一点点，开哪个都行，不用来回换")
  elseif s.switch then
    print(("   |cffffd100建议换成 %s|r：光环在技能书“光环”那一格里，点一下就换（或按技能栏上它的键）"):format(s.best.k.name))
  end
  print("   |cffa0a0a0换怪、被围住、怪开始放法术时会自动重算；脚下提醒图标出现“换光环”就是该换了|r")
end

ns.commands["光环"] = explain
ns.commands["aura"] = explain
ns.defaults.auraadvice = true
ns.names.auraadvice = "按怪推荐光环（脚下图标出现“换光环”）"

---------------------------------------------------------------------------
table.insert(ns.inits, function()
  if ns.db.auraadvice == nil then ns.db.auraadvice = true end
  inCombat = ns.bool(UnitAffectingCombat("player"), false)
  scanKnown()
  readMe()
  readOthers()
  C_Timer.NewTicker(0.5, function()
    if inCombat then
      local ok, err = pcall(updateCount)
      if not ok then ns.fail("aura", err) end
    end
  end)
end)

ns.on("SPELLS_CHANGED", function() ns.after(0.5, scanKnown) end)
ns.on("UPDATE_SHAPESHIFT_FORMS", function() ns.after(0.2, scanKnown) end)
ns.on("UPDATE_SHAPESHIFT_FORM", function() readActive(); state.at = 0 end)
ns.on("PLAYER_TARGET_CHANGED", function() state.at = 0 end)
ns.on("UNIT_COMBAT", onCombatEvent)
ns.on("UNIT_SPELLCAST_START", onEnemyCast)
ns.on("UNIT_SPELLCAST_CHANNEL_START", onEnemyCast)
ns.on("PLAYER_REGEN_DISABLED", function()
  inCombat = true
  if not fight or now() - fight.start > 3 then fight = newFight() end
  state.at = 0
end)
ns.on("PLAYER_REGEN_ENABLED", function()
  inCombat = false
  local ok, err = pcall(remember, fight)
  if not ok then ns.fail("aura", err) end
  fight = nil
  ns.after(0.5, function() readMe(); readOthers() end)
  state.at = 0
end)
ns.on("UNIT_INVENTORY_CHANGED", function(unit) if unit == "player" and not inCombat then ns.after(0.5, readMe) end end)
ns.on("PLAYER_LEVEL_UP", function() ns.after(1, function() readMe(); scanKnown() end) end)

_G.SidekickAPI = _G.SidekickAPI or {}
_G.SidekickAPI.auraLine = A.rotationLine
A._test = { known = function() return known end, me = me, simulate = simulate, refresh = refresh,
  fight = function() return fight end }
