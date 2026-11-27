-- Sidekick Chat.lua：聊天框 Tab 换频道的模拟测试
local AD = arg[1]
local function widget() local w = { _scripts = {} } return setmetatable(w, { __index = function(t, k) if k == "SetScript" then return function(self, n, f) self._scripts[n] = f end end return function() end end }) end
function CreateFrame() local f = widget() EVF = EVF or f return f end
UIParent = widget()
C_Timer = { After = function(_, f) f() end }
function print(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end io.write(table.concat(t, " "), "\n") end
SlashCmdList = {}
function hooksecurefunc() end
function IsShiftKeyDown() return SHIFT end
function IsInGroup() return GROUP end
function IsInRaid() return false end
function IsInGuild() return false end
function GetChannelList() return 1, "综合", false, 2, "交易", false, 4, "本地防务", false end
function GetChannelName(x) return tonumber(x) end
C_FriendList = { GetNumFriends = function() return 0 end }
ChatFrameUtil = { GetLastTellTarget = function() return "Loyal Lambchops", "WHISPER" end }
-- 聊天输入框
EB = { attrs = { chatType = "SAY" }, text = "" }
function EB:GetAttribute(k) return self.attrs[k] end
function EB:SetAttribute(k, v) self.attrs[k] = v end
function EB:GetText() return self.text end
function EB:UpdateHeader() end
ChatFrame1EditBox = EB
ns = {}
local function load_(file) assert(loadfile(AD .. "/" .. file))("Sidekick", ns) end
load_("Core.lua"); load_("Chat.lua")
SidekickDB = { chat = true, chatPartners = { "Oeob Mage", "Loyal Lambchops" } }
EVF._scripts.OnEvent(EVF, "PLAYER_LOGIN")
local function show() local a = EB.attrs return a.chatType .. (a.chatType == "WHISPER" and (" " .. tostring(a.tellTarget)) or "") .. (a.chatType == "CHANNEL" and (" " .. tostring(a.channelTarget)) or "") end
local function tab(n) for i = 1, n do
  local ok, handled = pcall(ChatEdit_CustomTabPressed, EB)
  print(("Tab %d → %s   (插件接管: %s%s)"):format(i, show(), tostring(handled), ok and "" or (" 出错 " .. tostring(handled))))
end end
print("== 从“说”开始，不在队伍")
tab(8)
print("== 在队伍里，从私聊开始")
GROUP = true; EB.attrs = { chatType = "WHISPER", tellTarget = "Oeob Mage" }
tab(8)
print("== Shift+Tab 往回")
SHIFT = true; EB.attrs = { chatType = "SAY" }
tab(3)
SHIFT = false
print("== 真的私聊了 Loyal 之后，他排到最前")
EVF._scripts.OnEvent(EVF, "CHAT_MSG_WHISPER_INFORM", "", "Loyal Lambchops")
GROUP = false; EB.attrs = { chatType = "SAY" }
tab(2)
