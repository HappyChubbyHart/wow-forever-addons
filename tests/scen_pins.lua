-- 模拟游戏自己的地图任务图标（QuestPinMixin），图标在打开地图时才创建
local function newPin(mixin)
  local p = { _scale = 1, startScale = 1, endScale = 1.2, positioned = 0 }
  for k, v in pairs(mixin) do p[k] = v end
  function p:GetScale() return self._scale end
  function p:SetScale(v) self._scale = v end
  function p:ApplyCurrentPosition() self.positioned = self.positioned + 1 end
  function p:IsIgnoringGlobalPinScale() return false end
  return p
end
QuestPinMixin = { ApplyCurrentScale = function(self) self:SetScale(1.1) self:ApplyCurrentPosition() end }
QuestOfferPinMixin = { ApplyCurrentScale = function(self) self:SetScale(1.0) self:ApplyCurrentPosition() end }
PINS = {}
WorldMapFrame = { ExecuteOnAllPins = function(self, fn) for _, p in ipairs(PINS) do fn(p) end end }
-- 地图插件加载了（ADDON_LOADED）
for _, f in ipairs(frames) do if f._scripts.OnEvent and rawget(f, "_ev") and f._ev.ADDON_LOADED and not f._ev.PLAYER_LOGIN then f._scripts.OnEvent(f, "ADDON_LOADED", "Blizzard_SharedMapDataProviders") end end
StepGuideDB.questieIconScale = nil; StepGuideDB.mapPinScale = nil
local q, o = newPin(QuestPinMixin), newPin(QuestOfferPinMixin)
PINS = { q, o }
q:ApplyCurrentScale(); o:ApplyCurrentScale()
print_orig("默认 60%：? 图标", q._scale, "! 图标", o._scale)
q:ApplyCurrentScale(); q:ApplyCurrentScale()
print_orig("多算几次不会越来越小：", q._scale)
SlashCmdList.STEPGUIDE("icons 40")
print_orig("/step icons 40 后：", q._scale, o._scale, "db", StepGuideDB.mapPinScale)
SlashCmdList.STEPGUIDE("icons")
dump("提示", true)
-- 挂钩之前就建好的图标（用的是原来的函数）
local OldMixin = { ApplyCurrentScale = function(self) self:SetScale(1.1) self:ApplyCurrentPosition() end }
local early = newPin(OldMixin); early.pinTemplate = "QuestPinTemplate"
table.insert(PINS, early)
SlashCmdList.STEPGUIDE("icons 50")
print_orig("早建的图标也缩了：", early._scale, "再刷一次：", (function() WorldMapFrame:ExecuteOnAllPins(function(p) p:ApplyCurrentScale() end) return early._scale end)())
print_orig("新图标：", q._scale)
