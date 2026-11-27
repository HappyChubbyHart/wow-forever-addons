-- Sidekick（小帮手）：奖励怎么选、自动卖垃圾和修理、圣印祝福提醒、低血量救命按钮。
-- 只显示提示、卖灰色垃圾、修理装备，不替你放技能、不移动角色。技能栏只在你点“一键放好”时才改，而且能撤销。
local ADDON, ns = ...

ns.defaults = { gear = true, sell = true, repair = true, remind = true, lowhp = true, bagpanel = true, loot = true, tips = true, plates = true, chat = true, barlock = true, mail = true, barhelp = true, autoquest = true, lootroom = true }
ns.names = { gear = "装备建议", sell = "自动卖垃圾", repair = "自动修理", remind = "圣印祝福提醒", lowhp = "低血量救命按钮",
  bagpanel = "商人旁边自动弹出背包检查", loot = "智能拾取", tips = "背包快满/装备快坏/升级提醒",
  plates = "怪头上的血条一直显示（改完要 /reload）", chat = "聊天框按 Tab 换频道",
  barlock = "锁住第 1 排技能栏，不会被翻到空白页", mail = "信箱：常用收件人、自动填名字",
  barhelp = "学了新技能提醒放上技能栏", autoquest = "右键点 NPC 自动接任务、交任务（按住 Shift 不自动）",
  lootroom = "背包满了点捡东西时，扔掉最不值钱的垃圾或几个铜的材料腾一格" }

function ns.say(msg) print("|cff40ff40小帮手|r " .. tostring(msg)) end

function ns.try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g, h, i, j, k, l, m, n = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g, h, i, j, k, l, m, n end
  return nil
end

-- 这个客户端会把一部分数值“保密”：读得到，但不能比较、不能拿来判断
function ns.secret(v)
  if type(issecretvalue) ~= "function" then return false end
  local ok, r = pcall(issecretvalue, v)
  return ok and r and true or false
end

-- 把可能保密的布尔值变成普通布尔值；保密时用 default
function ns.bool(v, default)
  if ns.secret(v) then return default end
  return v and true or false
end

function ns.coins(copper)
  copper = math.floor(tonumber(copper) or 0)
  local f = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
  if type(f) == "function" then
    local ok, s = pcall(f, copper)
    if ok and s then return s end
  end
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. "金" end
  if s > 0 then parts[#parts + 1] = s .. "银" end
  if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "铜" end
  return table.concat(parts)
end

function ns.playerClass() local _, c = UnitClass("player") return c end

---------------------------------------------------------------------------
-- 事件分发：每个模块用 ns.on 注册，出错不会影响别的模块
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local handlers = {}

function ns.on(event, fn)
  if not handlers[event] then
    handlers[event] = {}
    pcall(ev.RegisterEvent, ev, event)
  end
  table.insert(handlers[event], fn)
end

function ns.fail(where, err)
  ns.lastError = where .. ": " .. tostring(err)
  if SidekickDB then SidekickDB.lastError = ns.lastError end
end

ev:SetScript("OnEvent", function(_, event, ...)
  local list = handlers[event]
  if not list then return end
  for _, fn in ipairs(list) do
    local ok, err = pcall(fn, ...)
    if not ok then ns.fail(event, err) end
  end
end)

function ns.after(sec, fn)
  C_Timer.After(sec, function()
    local ok, err = pcall(fn)
    if not ok then ns.fail("timer", err) end
  end)
end

ns.inits = {}
ns.on("PLAYER_LOGIN", function()
  SidekickDB = SidekickDB or {}
  ns.db = SidekickDB
  for k, v in pairs(ns.defaults) do
    if ns.db[k] == nil then ns.db[k] = v end
  end
  ns.db.lastError = nil
  for _, init in ipairs(ns.inits) do
    local ok, err = pcall(init)
    if not ok then ns.fail("init", err) end
  end
end)

---------------------------------------------------------------------------
-- 命令：/sk
---------------------------------------------------------------------------
ns.commands = {}

SLASH_SIDEKICK1 = "/sk"
SLASH_SIDEKICK2 = "/sidekick"
SlashCmdList["SIDEKICK"] = function(msg)
  if not ns.db then return end
  msg = (msg or ""):lower():match("^%s*(.-)%s*$")
  if ns.defaults[msg] ~= nil then
    ns.db[msg] = not ns.db[msg]
    ns.say(ns.names[msg] .. "：" .. (ns.db[msg] and "|cff40ff40开|r" or "|cffff4040关|r"))
    if ns.refreshAll then ns.refreshAll() end
    if ns.Loot then ns.Loot.apply() end
    return
  end
  if ns.commands[msg] then
    local ok, err = pcall(ns.commands[msg])
    if not ok then ns.say("出错：" .. tostring(err)) end
    return
  end
  ns.say("现在的设置（输入 /sk 加后面的词可以开关）：")
  for _, k in ipairs({ "gear", "sell", "repair", "remind", "lowhp", "bagpanel", "loot", "tips", "plates", "chat", "barlock", "mail", "barhelp", "autoquest", "lootroom", "auraadvice" }) do
    print(("   /sk %-8s %s：%s"):format(k, ns.names[k], ns.db[k] and "|cff40ff40开|r" or "|cffff4040关|r"))
  end
  print("   /sk bags    背包检查：哪些能卖、哪些任务要用、哪些该换上")
  print("   /sk bars    技能栏检查：每个键是什么、哪些技能还没放上去，一键放好")
  print("   /sk 光环    现在该开哪个光环、为什么（按你点着的怪和你的属性算）")
  print("   /sk move    拖动提醒图标的位置（再输一次锁定）")
  print("   /sk test    预览提醒图标和低血量救命按钮 6 秒")
  print("   /sk perf    看游戏卡顿是哪个插件造成的，还是电脑本身")
  print("   打开商人时按住 Shift：这一次不自动卖、不自动修")
  if ns.db.lastError then print("   上次出错：" .. tostring(ns.db.lastError)) end
end
