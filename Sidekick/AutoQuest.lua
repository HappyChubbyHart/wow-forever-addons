-- 自动接任务、交任务：右键点 NPC 一下，能交的全交，能接的全接。
--   · 奖励只有一个或者没有：自动领。有好几个可以选：停下来让你自己挑（鼠标放上去看小帮手的建议）
--   · 交任务要花钱的、PVP 任务、灰色（等级太低、几乎没经验）的任务：不自动
--   · 按住 Shift 再右键点 NPC：这一次什么都不自动
--   · 奖励是“唯一”的东西、你背包里已经有了（比如重复任务《勇气之书》给的那本书）：不自动交，告诉你为什么
--   · 自动交了却没交成（游戏拒绝了）：2 分钟内再点这个 NPC 不自动，窗口留给你自己看
--   · 比你高 3 级以上的任务（橙色、红色）不自动接，跟“下一步”里“先别接”一致；想接就自己点它，再点“接受”
--   · /sk autoquest 开关
-- 游戏不允许插件替你去点 NPC，所以“右键点一下 NPC”这一步还是要你自己来。
local ADDON, ns = ...

local tried = {}   -- 这次跟 NPC 对话里已经试过的任务（防止交不了的任务来回循环）
local skipThis = false
local recent = {}  -- 最近自动交了却没交成的任务（"q"..questID / "t"..任务名 → 时间）
local RECENT = 120
local pending      -- 刚点了领奖励、还在等游戏确认的任务
local HIGH = 3     -- 比你高这么多级就不自动接
local highSkipped = {} -- 因为等级太高没自动接的任务（你自己点开它时也不自动点“接受”）
local function playerLevel() return (UnitLevel and tonumber(UnitLevel("player"))) or 0 end
local function tooHigh(lv) lv = tonumber(lv) return lv and lv > 0 and lv >= playerLevel() + HIGH end
local function sayHigh(names)
  if #names == 0 or tried.saidHigh then return end
  tried.saidHigh = true
  ns.say(("没自动接：%s。比你高 3 级以上，现在做太难（“下一步”里也写着先别接）。想接就自己点它，再点“接受”"):format(table.concat(names, "、")))
end

local function on()
  return ns.db and ns.db.autoquest and not skipThis
end

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f = pcall(fn, ...)
  if ok then return a, b, c, d, e, f end
end

local function now() return GetTime and GetTime() or 0 end
local function failedLately(id, title)
  for _, k in ipairs({ id and ("q" .. id), title and ("t" .. title) }) do
    if k and recent[k] and now() - recent[k] < RECENT then return true end
  end
  return false
end
local function markFailed(id, title)
  if id then recent["q" .. id] = now() end
  if title then recent["t" .. title] = now() end
end
local function currentQuest()
  local id = call(GetQuestID)
  if id == 0 then id = nil end
  return id, call(GetTitleText)
end

-- 这件东西是不是“唯一”的（Unique：身上只能有一个）
local function isUnique(link, itemID)
  if not (C_TooltipInfo and (C_TooltipInfo.GetHyperlink or C_TooltipInfo.GetItemByID)) then return false end
  local data = (link and C_TooltipInfo.GetHyperlink and call(C_TooltipInfo.GetHyperlink, link))
    or (itemID and C_TooltipInfo.GetItemByID and call(C_TooltipInfo.GetItemByID, itemID))
  if type(data) ~= "table" or type(data.lines) ~= "table" then return false end
  local U = ITEM_UNIQUE or "Unique"
  local UM = ITEM_UNIQUE_MULTIPLE and ITEM_UNIQUE_MULTIPLE:gsub("%%d", "%%d+"):gsub("[%(%)]", "%%%0") or nil
  for _, line in ipairs(data.lines) do
    local t = line.leftText
    if type(t) == "string" and not ns.secret(t) then
      if t == U or (UM and t:match("^" .. UM .. "$")) then return true end
    end
  end
  return false
end

-- 奖励里有没有你已经有了的唯一物品；有就返回它的名字/链接
local function ownedUniqueReward()
  local count = (C_Item and C_Item.GetItemCount) or GetItemCount
  for i = 1, (call(GetNumQuestRewards) or 0) do
    local name, _, _, _, _, itemID = call(GetQuestItemInfo, "reward", i)
    local link = call(GetQuestItemLink, "reward", i)
    local have = call(count, itemID or link, true)
    if type(have) == "number" and have > 0 and isUnique(link, itemID) then return link or name or "那件奖励" end
  end
end

-- 新式对话框（大多数 NPC）
local function onGossip()
  skipThis = IsShiftKeyDown and IsShiftKeyDown() or false
  if not on() or not C_GossipInfo then return end
  for _, q in ipairs(call(C_GossipInfo.GetActiveQuests) or {}) do
    if q.isComplete and q.questID and not tried["a" .. q.questID] and not failedLately(q.questID, q.title) then
      tried["a" .. q.questID] = true
      call(C_GossipInfo.SelectActiveQuest, q.questID)
      return
    end
  end
  local high = {}
  for _, q in ipairs(call(C_GossipInfo.GetAvailableQuests) or {}) do
    if q.questID and not q.isTrivial and not q.isIgnored and tooHigh(q.questLevel) then
      highSkipped[q.questID] = true
      high[#high + 1] = ("《%s》%d 级"):format(tostring(q.title), tonumber(q.questLevel))
    elseif q.questID and not q.isTrivial and not q.isIgnored and not tried["n" .. q.questID] then
      tried["n" .. q.questID] = true
      call(C_GossipInfo.SelectAvailableQuest, q.questID)
      return
    end
  end
  sayHigh(high)
end

-- 老式任务对话框（有些 NPC 直接弹任务列表）
local function onGreeting()
  skipThis = IsShiftKeyDown and IsShiftKeyDown() or false
  if not on() then return end
  for i = 1, (call(GetNumActiveQuests) or 0) do
    local title, isComplete = call(GetActiveTitle, i)
    local key = "ga" .. tostring(title)
    if isComplete and not tried[key] and not failedLately(nil, title) then
      tried[key] = true
      call(SelectActiveQuest, i)
      return
    end
  end
  local high = {}
  for i = 1, (call(GetNumAvailableQuests) or 0) do
    local isTrivial, _, _, _, questID = call(GetAvailableQuestInfo, i)
    local key = "gn" .. tostring(questID or i)
    local lv = call(GetAvailableLevel, i)
    if not isTrivial and tooHigh(lv) then
      if questID then highSkipped[questID] = true end
      high[#high + 1] = ("《%s》%d 级"):format(tostring(call(GetAvailableTitle, i)), tonumber(lv))
    elseif not isTrivial and not tried[key] then
      tried[key] = true
      call(SelectAvailableQuest, i)
      return
    end
  end
  sayHigh(high)
end

-- 任务说明（接任务）
local function onDetail()
  if not on() then return end
  if call(QuestFlagsPVP) then return end
  local id = call(GetQuestID)
  if id and highSkipped[id] then return end   -- 你自己点开的高等级任务：让你看完自己决定
  if QuestFrame and QuestFrame.autoQuest then
    call(AcknowledgeAutoAcceptQuest)
  else
    call(AcceptQuest)
  end
end

-- 交任务第一步：“完成任务”
local function onProgress()
  if not on() then return end
  if failedLately(currentQuest()) then return end
  if not call(IsQuestCompletable) then return end
  if (call(GetQuestMoneyToGet) or 0) > 0 then
    ns.say("这个任务交的时候要花钱，自己看一下再点“完成任务”")
    return
  end
  call(CompleteQuest)
end

-- 交任务第二步：领奖励
local function onComplete()
  if not on() then return end
  local id, title = currentQuest()
  if failedLately(id, title) then return end
  if (call(GetQuestMoneyToGet) or 0) > 0 then return end
  local n = call(GetNumQuestChoices) or 0
  if n <= 1 then
    local dup = ownedUniqueReward()
    if dup then
      markFailed(id, title)
      ns.say(("这个任务（%s）的奖励 %s 只能有一个，你背包里已经有了，所以交不了，也不用交。"
        .. "它要是带黄色“!”的东西，右键点背包里的它，就能开始下一个任务。"):format(title or "?", dup))
      return
    end
    pending = { id = id, title = title, t = now() }
    call(GetQuestReward, n)
    -- 2 秒后游戏还没说“交完了”：当作没交成，2 分钟内不再自动交它
    ns.after(2, function()
      if pending and pending.t and now() - pending.t >= 1.9 then
        markFailed(pending.id, pending.title)
        ns.say(("《%s》没交成（游戏的原因看聊天框里红字/黄字那一行）。2 分钟内再点这个 NPC，小帮手不自动交，窗口留给你自己看。"):format(pending.title or "?"))
        pending = nil
      end
    end)
  else
    ns.say(("这个任务有 %d 个奖励可以选：鼠标放到每个奖励上看小帮手的建议，点一个，再点“完成任务”"):format(n))
  end
end

local function later(fn) ns.after(0.05, fn) end
ns.on("GOSSIP_SHOW", function() later(onGossip) end)
ns.on("QUEST_GREETING", function() later(onGreeting) end)
ns.on("QUEST_DETAIL", function() later(onDetail) end)
ns.on("QUEST_PROGRESS", function() later(onProgress) end)
ns.on("QUEST_COMPLETE", function() later(onComplete) end)
-- 跟 NPC 说完话：清掉“试过的”记录
ns.on("GOSSIP_CLOSED", function() tried = {} end)
ns.on("QUEST_TURNED_IN", function() pending = nil end)
ns.on("QUEST_FINISHED", function() ns.after(1, function() if not (QuestFrame and QuestFrame:IsShown()) and not (GossipFrame and GossipFrame:IsShown()) then tried = {} end end) end)
