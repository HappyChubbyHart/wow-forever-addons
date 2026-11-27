-- Sidekick AutoQuest.lua 的模拟测试：模拟跟一个 NPC 对话的整个过程
local AD = arg[1]
local function widget() local w = { _scripts = {} } return setmetatable(w, { __index = function(t, k) if k == "SetScript" then return function(self, n, f) self._scripts[n] = f end end return function() end end }) end
function CreateFrame() local f = widget() EVF = EVF or f return f end
UIParent = widget()
C_Timer = { After = function(_, f) f() end }
LOG = {}
function print(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end LOG[#LOG + 1] = table.concat(t, " ") end
SlashCmdList = {}
function hooksecurefunc() end
SHIFT = false
function IsShiftKeyDown() return SHIFT end
ns = {}
local function load_(file) assert(loadfile(AD .. "/" .. file))("Sidekick", ns) end
load_("Core.lua"); load_("AutoQuest.lua")
SidekickDB = {}
local function fire(e, ...) EVF._scripts.OnEvent(EVF, e, ...) end
fire("PLAYER_LOGIN")
-- NPC：一个完成了的任务、一个能接的、一个灰色的
NPC = { active = { { questID = 1, title = "交这个", isComplete = true } },
        avail = { { questID = 2, title = "接这个", isTrivial = false, isIgnored = false }, { questID = 3, title = "灰色的", isTrivial = true, isIgnored = false } } }
CHOICES, MONEY = 1, 0
ACTIONS = {}
local function act(s) ACTIONS[#ACTIONS + 1] = s end
C_GossipInfo = {
  GetActiveQuests = function() return NPC.active end,
  GetAvailableQuests = function() return NPC.avail end,
  SelectActiveQuest = function(id) act("交任务 " .. id); fire("QUEST_PROGRESS") end,
  SelectAvailableQuest = function(id) act("看任务 " .. id); fire("QUEST_DETAIL") end,
}
function IsQuestCompletable() return true end
function GetQuestMoneyToGet() return MONEY end
function CompleteQuest() act("完成任务"); fire("QUEST_COMPLETE") end
function GetNumQuestChoices() return CHOICES end
function GetQuestReward(n) act("领奖励 " .. tostring(n)); table.remove(NPC.active, 1); fire("QUEST_FINISHED"); fire("GOSSIP_SHOW") end
function QuestFlagsPVP() return false end
function AcceptQuest() act("接受任务"); table.remove(NPC.avail, 1); fire("QUEST_FINISHED"); fire("GOSSIP_SHOW") end
print = print
local function run(tag) ACTIONS = {}; LOG = {}; fire("GOSSIP_SHOW"); io.write("== ", tag, "\n   ", table.concat(ACTIONS, " → "), "\n"); for _, l in ipairs(LOG) do io.write("   说：", l, "\n") end end
run("1. 右键点 NPC（1 个完成、1 个能接、1 个灰色）")
NPC = { active = { { questID = 4, title = "多个奖励", isComplete = true } }, avail = {} }; CHOICES = 3
run("2. 交一个有 3 个奖励可选的任务")
NPC = { active = { { questID = 5, title = "要花钱", isComplete = true } }, avail = {} }; CHOICES = 1; MONEY = 100
run("3. 交任务要花钱")
MONEY = 0; SHIFT = true
NPC = { active = { { questID = 6, title = "按着 Shift", isComplete = true } }, avail = { { questID = 7, title = "x", isTrivial = false, isIgnored = false } } }
run("4. 按住 Shift 点 NPC")
SHIFT = false
-- 交不掉的任务（交了还在）：不会来回循环
GetQuestReward = function(n) act("领奖励 " .. tostring(n)); fire("GOSSIP_SHOW") end
NPC = { active = { { questID = 8, title = "交不掉", isComplete = true } }, avail = {} }
run("5. 交不掉的任务（不该无限循环）")
fire("GOSSIP_CLOSED")
SidekickDB.autoquest = false
NPC = { active = { { questID = 9, title = "关掉了", isComplete = true } }, avail = {} }
run("6. /sk autoquest 关掉以后")
io.write("lastError: ", tostring(SidekickDB.lastError), "\n")
