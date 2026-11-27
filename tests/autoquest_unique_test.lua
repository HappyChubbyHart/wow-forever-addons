-- Sidekick AutoQuest：重复任务的唯一奖励已经有了（《The Tome of Valor》），交不了时不要一点就关窗
local AD = arg[1]
local function widget() local w = { _scripts = {} } return setmetatable(w, { __index = function(t, k) if k == "SetScript" then return function(self, n, f) self._scripts[n] = f end end return function() end end }) end
function CreateFrame() local f = widget() EVF = EVF or f return f end
UIParent = widget()
T = 100
function GetTime() return T end
TIMERS = {}
C_Timer = { After = function(sec, f) TIMERS[#TIMERS + 1] = { at = T + sec, f = f } end }
local function advance(sec)
  local stop = T + sec
  while true do
    table.sort(TIMERS, function(a, b) return a.at < b.at end)
    local nx = TIMERS[1]
    if not nx or nx.at > stop then break end
    table.remove(TIMERS, 1); T = math.max(T, nx.at); nx.f()
  end
  T = stop
end
LOG = {}
function print(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end LOG[#LOG + 1] = table.concat(t, " ") end
SlashCmdList = {}
function hooksecurefunc() end
function IsShiftKeyDown() return false end
ITEM_UNIQUE = "Unique"; ITEM_UNIQUE_MULTIPLE = "Unique (%d)"
ns = {}
local function load_(file) assert(loadfile(AD .. "/" .. file))("Sidekick", ns) end
load_("Core.lua"); load_("AutoQuest.lua")
SidekickDB = {}
local function fire(e, ...) EVF._scripts.OnEvent(EVF, e, ...) end
fire("PLAYER_LOGIN")

-- 物品：6800 = Tome of Valor（唯一、他背包里有 1 本）；118 = 小治疗药水（不唯一、有 3 瓶）
BAGS = { [6800] = 1, [118] = 3 }
UNIQUE = { [6800] = true }
C_Item = { GetItemCount = function(id) return BAGS[id] or 0 end }
C_TooltipInfo = { GetHyperlink = function(l) local id = tonumber(l:match("item:(%d+)")) return { lines = { { leftText = "物品" .. id }, UNIQUE[id] and { leftText = "Unique" } or { leftText = "Use: 回血" } } } end }

QUEST = nil      -- 当前任务 { id, title, reward, works }
SHOWN = false    -- 任务窗口开着没
ACTIONS = {}
local function act(s) ACTIONS[#ACTIONS + 1] = s end
NPC = {}
C_GossipInfo = {
  GetActiveQuests = function() return NPC.active or {} end,
  GetAvailableQuests = function() return NPC.avail or {} end,
  SelectAvailableQuest = function(id) for _, q in ipairs(NPC.avail) do if q.questID == id then QUEST = q end end act("看任务 " .. id); fire("QUEST_DETAIL") end,
  SelectActiveQuest = function(id) for _, q in ipairs(NPC.active) do if q.questID == id then QUEST = q end end act("选任务 " .. id); SHOWN = true; fire("QUEST_PROGRESS") end,
}
function GetQuestID() return QUEST and QUEST.questID or 0 end
function GetTitleText() return QUEST and QUEST.title end
function IsQuestCompletable() return true end
function GetQuestMoneyToGet() return 0 end
function CompleteQuest() act("完成任务"); fire("QUEST_COMPLETE") end
function GetNumQuestChoices() return 0 end
function GetNumQuestRewards() return QUEST and QUEST.reward and 1 or 0 end
function GetQuestItemInfo(kind, i) return "物品" .. QUEST.reward, nil, 1, 1, true, QUEST.reward end
function GetQuestItemLink(kind, i) return "|Hitem:" .. QUEST.reward .. "|h[物品" .. QUEST.reward .. "]|h" end
function GetQuestReward(n)
  act("领奖励")
  if QUEST.works then fire("QUEST_TURNED_IN", QUEST.questID); SHOWN = false
  else act("（游戏：交任务失败，窗口关掉）"); SHOWN = false end
  fire("QUEST_FINISHED")
end
function QuestFlagsPVP() return false end
local function click(tag)
  ACTIONS = {}; LOG = {}; SHOWN = false
  fire("GOSSIP_SHOW"); advance(0.1)
  advance(2.5)
  io.write("== ", tag, "\n   ", (#ACTIONS > 0 and table.concat(ACTIONS, " → ") or "（不自动，对话窗口留着）"), "   窗口还开着：", tostring(SHOWN), "\n")
  for _, l in ipairs(LOG) do io.write("   说：", (l:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")), "\n") end
  fire("GOSSIP_CLOSED")
end

NPC.active = { { questID = 1649, title = "The Tome of Valor", isComplete = true, reward = 6800, works = false } }
click("1. 点 Duthorian Rall：重复任务，奖励是唯一的书，背包里已经有了")
advance(5)
click("2. 马上再点一次")
NPC.active = { { questID = 50, title = "送药", isComplete = true, reward = 118, works = true } }
click("3. 别的任务，奖励是背包里已有的普通药水（不唯一）→ 照常自动交")
NPC.active = { { questID = 60, title = "交不掉的任务", isComplete = true, reward = 118, works = false } }
click("4. 自动交了，游戏没让交成（别的原因）")
advance(5)
click("5. 马上再点 → 不自动，窗口留给你看")
advance(130)
NPC.active = { { questID = 60, title = "交不掉的任务", isComplete = true, reward = 118, works = true } }
click("6. 过了 2 分钟以后 → 又自动了")
-- 比你高 3 级以上的任务不自动接
function UnitLevel() return 21 end
function AcceptQuest() act("接受《" .. QUEST.title .. "》"); for i, q in ipairs(NPC.avail) do if q == QUEST then table.remove(NPC.avail, i) end end fire("QUEST_FINISHED"); fire("GOSSIP_SHOW") end
NPC.active = {}
NPC.avail = { { questID = 1, title = "Speaking of Fortitude", questLevel = 24 }, { questID = 2, title = "Friend of the Library", questLevel = 21 }, { questID = 3, title = "The Shamed Lieutenant", questLevel = 30 } }
click("7. NPC 有 24 级、21 级、30 级三个任务（你 21 级）→ 只自动接 21 级的")
ACTIONS = {}; LOG = {}
QUEST = NPC.avail[1]; fire("QUEST_DETAIL"); advance(0.1)
io.write("== 8. 你自己点开 24 级那个 → 不自动点接受，让你看\n   ", (#ACTIONS > 0 and table.concat(ACTIONS, " → ") or "（不自动，任务说明留着给你看）"), "\n")
io.write("lastError: ", tostring(SidekickDB.lastError), "\n")
