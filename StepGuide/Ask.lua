-- /ask：在游戏里问 Claude。
-- 插件不能联网，所以这样绕：/ask 问题 → 存进存档并刷新界面（存档只在刷新时写到硬盘）
-- → 电脑上的小助手看到新问题，交给 Claude → 回答念出来、右上角弹提示，并写进 Answer.lua
-- → 你再输入 /ask（不带字）刷新一下，回答就显示在“下一步”窗口最上面。
local ADDON, ns = ...

local function say(m) print("|cff40ff40下一步|r " .. m) end

-- 把问题存进存档并刷新界面（kind = "plan" 是“问助手怎么走最划算”）
-- 必须在你按回车 / 点一下的那一刻调用：游戏只允许那时候刷新界面，等一会儿再刷会被拦下（“插件导致界面行为失效”）
function ns.sendAsk(q, ctx, kind)
  local db = StepGuideDB
  if not db then return end
  if InCombatLockdown and InCombatLockdown() then
    say("打完这一架再问（问的时候要刷新一下界面）")
    return
  end
  db.ask = {
    id = tostring(time()) .. "-" .. tostring(math.random(1000, 9999)),
    q = q, kind = kind,
    t = date("%Y-%m-%d %H:%M:%S"),
    ctx = ctx,
  }
  say("问题记下了，刷新一下界面把它交给电脑（几秒钟）。回答好了会念出来，按 ⌥A 打开助手看全文")
  ReloadUI()
end

-- “问助手：现在怎么走最划算”：把这张地图上能接的、能交的、能做的和插件排的路线一起交给助手
function ns.askPlan()
  local ok, ctx = pcall(ns.askContext)
  if not ok then ctx = { err = tostring(ctx) } end
  local okP, plan = pcall(ns.planContext)
  ctx.plan = okP and plan or { err = tostring(plan) }
  ns.sendAsk("帮我规划：现在最划算该干什么？这张地图上的任务接哪些、按什么顺序做、什么时候去别的地方？", ctx, "plan")
end

SLASH_STEPGUIDEASK1 = "/ask"
SLASH_STEPGUIDEASK2 = "/wen"
SlashCmdList["STEPGUIDEASK"] = function(msg)
  local db = StepGuideDB
  if not db then return end
  msg = (msg or ""):match("^%s*(.-)%s*$")
  if InCombatLockdown and InCombatLockdown() then
    say("打完这一架再问（问的时候要刷新一下界面）")
    return
  end
  if msg == "" then
    say("刷新界面，读回答……")
    ReloadUI()
    return
  end
  if msg == "路线" or msg == "规划" or msg == "plan" then
    ns.askPlan()
    return
  end
  local ok, ctx = pcall(ns.askContext)
  ns.sendAsk(msg, ok and ctx or { err = tostring(ctx) })
end

-- “下一步”窗口最上面：回答，或者“正在问”
local function split(s)
  local out = {}
  for line in (tostring(s or "") .. "\n"):gmatch("(.-)\n") do
    if line:match("%S") then out[#out + 1] = line end
  end
  return out
end

function ns.answerStep(list)
  local db = StepGuideDB
  if not db then return end
  local A = _G.StepGuideAnswer
  local ask = db.ask
  if type(A) == "table" and A.id and A.id ~= db.answerDone then
    local lines = split(A.a)
    lines[#lines + 1] = "|cffa0a0a0看完点这一条关掉 · 再问：/ask 加上问题|r"
    local short = tostring(A.q or "")
    if #short > 36 then short = short:sub(1, 36):gsub("[\128-\191]*$", ""):gsub("[\192-\255]$", "") .. "……" end
    list[#list + 1] = {
      key = "answer", color = "|cff66ccff", title = "Claude 回答了：" .. short .. "（鼠标停上来看，点一下关掉）",
      tipTitle = "Claude 回答：" .. tostring(A.q or ""), clickHint = "关掉这条回答",
      lines = lines,
      onClick = function() db.answerDone = A.id end,
    }
  elseif type(ask) == "table" and ask.id and ask.id ~= db.answerDone and not (type(A) == "table" and A.id == ask.id) then
    list[#list + 1] = {
      key = "asking", color = "|cff66ccff", title = "已经问了：" .. tostring(ask.q or ""),
      lines = {
        "电脑正在想，好了会念出来，屏幕右上角也会弹提示（大约半分钟，规划路线的问题要久一点）",
        "看全文：按 ⌥A 打开助手（不用刷新）；或者输入 /ask 刷新一下，回答会显示在这里",
        "还没刷新过界面的话，先输入 /reload，问题才会交给电脑",
        "|cffa0a0a0一直没动静：电脑上的小助手可能没开。点这一条把它关掉|r",
      },
      onClick = function() db.answerDone = ask.id end,
    }
  end
end
