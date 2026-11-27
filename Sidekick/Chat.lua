-- 聊天切换：打开聊天框后按 Tab 换频道，Shift+Tab 往回换。
--   说 → 小队 → 团队 → 公会 → 私聊（最近跟你说话的人）→ 综合、交易等你加入的频道 → 喊 → 说……
-- 不在队伍、没有公会时自动跳过。输入 / 开头的命令时 Tab 照旧是游戏自带的补全。
-- 用的是游戏留给插件的 ChatEdit_CustomTabPressed 接口，不改游戏自己的聊天框代码。
local ADDON, ns = ...

local function safeStr(v)
  if type(v) ~= "string" or v == "" or ns.secret(v) then return nil end
  return v
end

-- 最近私聊过的人（别人私聊你、你私聊别人都算），最多记 3 个
-- 存进存档里，/reload 或重新登录后还记得（游戏自己的“最近私聊”一重载就清空了）
local partners = {}
local function remember(name)
  name = safeStr(name)
  if not name then return end
  for i = #partners, 1, -1 do
    if partners[i]:lower() == name:lower() then table.remove(partners, i) end
  end
  table.insert(partners, 1, name)
  while #partners > 3 do table.remove(partners) end
  if ns.db then ns.db.chatPartners = partners end
end

-- 在线的好友也能直接切过去私聊
local function onlineFriends()
  local out = {}
  if not (C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetFriendInfoByIndex) then return out end
  for i = 1, (tonumber((ns.try(C_FriendList.GetNumFriends))) or 0) do
    local info = ns.try(C_FriendList.GetFriendInfoByIndex, i)
    if type(info) == "table" and info.connected and safeStr(info.name) then out[#out + 1] = info.name end
  end
  return out
end

-- 按 Tab 时只“补上”没记过的名字，不调顺序。
-- （以前这里会把正在私聊的人挪到最前面，结果 Tab 永远在两个私聊之间来回跳，到不了小队、说、综合）
local function addIfMissing(name)
  name = safeStr(name)
  if not name then return end
  for _, n in ipairs(partners) do if n:lower() == name:lower() then return end end
  partners[#partners + 1] = name
  while #partners > 3 do table.remove(partners) end
  if ns.db then ns.db.chatPartners = partners end
end

local function whisperTargets(eb)
  local f = (ChatFrameUtil and ChatFrameUtil.GetLastTellTarget) or ChatEdit_GetLastTellTarget
  local name, kind = ns.try(f)
  -- 游戏记的类型可能是 WHISPER 或 SMART_WHISPER，只排除战网好友私聊
  if safeStr(name) and kind ~= "BN_WHISPER" then addIfMissing(name) end
  local cur = eb and eb:GetAttribute("chatType")
  if cur == "WHISPER" or cur == "SMART_WHISPER" then addIfMissing(eb:GetAttribute("tellTarget")) end
  return partners
end

local function channels()
  local out = {}
  if not GetChannelList then return out end
  local list = { pcall(GetChannelList) }
  if not table.remove(list, 1) then return out end
  for i = 1, #list, 3 do
    local id, name, disabled = list[i], list[i + 1], list[i + 2]
    if type(id) == "number" and safeStr(name) and not disabled then
      out[#out + 1] = { id = id, name = name }
    end
  end
  return out
end

local function options(eb)
  local opts = { { type = "SAY", label = "说" } }
  -- 在队伍里：小队排在“说”后面，按一下 Tab 就到；然后是团队、公会，再是私聊
  if IsInGroup and IsInGroup() then opts[#opts + 1] = { type = "PARTY", label = "小队" } end
  if IsInRaid and IsInRaid() then opts[#opts + 1] = { type = "RAID", label = "团队" } end
  if IsInGuild and IsInGuild() then opts[#opts + 1] = { type = "GUILD", label = "公会" } end
  local seen = {}
  for _, name in ipairs(whisperTargets(eb)) do
    seen[name:lower()] = true
    opts[#opts + 1] = { type = "WHISPER", target = name, label = "私聊 " .. name }
  end
  for _, name in ipairs(onlineFriends()) do
    if not seen[name:lower()] then
      seen[name:lower()] = true
      opts[#opts + 1] = { type = "WHISPER", target = name, label = "私聊 " .. name .. "（好友）" }
    end
  end
  for _, c in ipairs(channels()) do
    opts[#opts + 1] = { type = "CHANNEL", channel = c.id, label = c.id .. "." .. c.name }
  end
  opts[#opts + 1] = { type = "YELL", label = "喊" }
  return opts
end
ns.chatOptions = options

local function currentIndex(eb, opts)
  local t = eb:GetAttribute("chatType")
  if t == "SMART_WHISPER" then t = "WHISPER" end
  for i, o in ipairs(opts) do
    if o.type == t then
      if t == "CHANNEL" then
        local ct = eb:GetAttribute("channelTarget")
        local cur = tonumber(ct) or (ct and GetChannelName and GetChannelName(ct))
        if cur == o.channel then return i end
      elseif t == "WHISPER" then
        local target = safeStr(eb:GetAttribute("tellTarget"))
        if target and o.target and target:lower() == o.target:lower() then return i end
      else
        return i
      end
    end
  end
  return 0
end

local function switch(eb, dir)
  local opts = options(eb)
  local i = currentIndex(eb, opts) + dir
  if i > #opts then i = 1 elseif i < 1 then i = #opts end
  local o = opts[i]
  eb:SetAttribute("chatType", o.type)
  eb:SetAttribute("stickyType", o.type)   -- 发完消息后还停在这个频道
  if o.type == "CHANNEL" then eb:SetAttribute("channelTarget", o.channel) end
  if o.type == "WHISPER" then eb:SetAttribute("tellTarget", o.target) end
  if eb.UpdateHeader then eb:UpdateHeader() elseif ChatEdit_UpdateHeader then ChatEdit_UpdateHeader(eb) end
  return o
end
ns.chatSwitch = switch

local prevCustomTab = ChatEdit_CustomTabPressed
ChatEdit_CustomTabPressed = function(eb, ...)
  if ns.db and ns.db.chat and eb and eb.GetText then
    local text = eb:GetText()
    if type(text) ~= "string" or ns.secret(text) then text = "" end
    if not text:find("^%s*/") then
      local ok = pcall(switch, eb, (IsShiftKeyDown and IsShiftKeyDown()) and -1 or 1)
      if ok then return true end
    end
  end
  if prevCustomTab then return prevCustomTab(eb, ...) end
end

for _, e in ipairs({ "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM" }) do
  ns.on(e, function(_, sender) remember(sender) end)
end


table.insert(ns.inits, function()
  if type(ns.db.chatPartners) == "table" then
    -- 先复制一份再读：remember() 会改写 ns.db.chatPartners，边读边改会把名字弄丢
    local saved = {}
    for i, n in ipairs(ns.db.chatPartners) do saved[i] = n end
    for i = #saved, 1, -1 do remember(saved[i]) end
  end
  -- 游戏记“最近私聊”的时候顺便记一份
  if ChatFrameUtil and ChatFrameUtil.SetLastTellTarget then
    hooksecurefunc(ChatFrameUtil, "SetLastTellTarget", function(target, kind)
      if kind ~= "BN_WHISPER" then pcall(remember, target) end
    end)
  end
end)

ns.commands.chatdebug = function()
  local f = (ChatFrameUtil and ChatFrameUtil.GetLastTellTarget) or ChatEdit_GetLastTellTarget
  local n, k = ns.try(f)
  ns.say(("游戏记的最近私聊：%s（%s）"):format(tostring(n), tostring(k)))
  ns.say("插件记的：" .. (#partners > 0 and table.concat(partners, "、") or "（空）"))
  ns.say("在线好友：" .. table.concat(onlineFriends(), "、"))
  local labels = {}
  for _, o in ipairs(options(ChatFrame1EditBox)) do labels[#labels + 1] = o.label end
  ns.say("Tab 顺序：" .. table.concat(labels, " → "))
end
