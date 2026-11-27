local function newPin(mixin, tpl)
  local p = { _scale = 1, startScale = 1, endScale = 1.2, pinTemplate = tpl }
  for k, v in pairs(mixin) do p[k] = v end
  function p:GetScale() return self._scale end
  function p:SetScale(v) self._scale = v end
  function p:ApplyCurrentPosition() end
  function p:IsIgnoringGlobalPinScale() return false end
  return p
end
QuestPinMixin = { ApplyCurrentScale = function(self) self:SetScale(1.0) end }
FlightPointPinMixin = { ApplyCurrentScale = function(self) self:SetScale(1.0) end }
PINS = {}
WorldMapFrame.ExecuteOnAllPins = function(self, fn) for _, p in ipairs(PINS) do fn(p) end end
RESCALED = 0
Questie.db = { profile = { globalScale = 0.6, globalTownsfolkScale = 0.6 } }
local origImport = QuestieLoader.ImportModule
QuestieLoader.ImportModule = function(self, n) if n == "QuestieMap" then return { RescaleIcons = function() RESCALED = RESCALED + 1 end } end return origImport(self, n) end
StepGuideDB.iconsRestored = true -- 之前已经改回过
for _, f in ipairs(frames) do if f._scripts.OnEvent and rawget(f, "_ev") and f._ev.ADDON_LOADED and not f._ev.PLAYER_LOGIN then f._scripts.OnEvent(f, "ADDON_LOADED", "x") end end
local q, fl = newPin(QuestPinMixin, "QuestPinTemplate"), newPin(FlightPointPinMixin, "FlightPointPinTemplate")
PINS = { q, fl }
for _, f in ipairs(frames) do if f._scripts.OnEvent and rawget(f, "_ev") and f._ev.PLAYER_ENTERING_WORLD and not f._ev.PLAYER_LOGIN and not f._ev.ADDON_LOADED then f._scripts.OnEvent(f, "PLAYER_ENTERING_WORLD") end end
RUNT()
for _, p in ipairs(PINS) do p:ApplyCurrentScale() end
print_orig("进游戏后：Questie 城里图标", Questie.db.profile.globalTownsfolkScale, "任务图标", Questie.db.profile.globalScale, "游戏飞行点", fl._scale, "游戏任务图标", q._scale, "rescale", RESCALED)
SlashCmdList.STEPGUIDE("town 250")
print_orig("/step town 250：Questie 城里图标", Questie.db.profile.globalTownsfolkScale, "游戏飞行点", fl._scale, "任务图标不变", Questie.db.profile.globalScale, q._scale)
SlashCmdList.STEPGUIDE("icons 80")
print_orig("/step icons 80：城里图标不变", Questie.db.profile.globalTownsfolkScale, "任务图标", Questie.db.profile.globalScale)
fl:ApplyCurrentScale(); fl:ApplyCurrentScale(); print_orig("飞行点多刷几次不会越来越大：", fl._scale)
SlashCmdList.STEPGUIDE("town"); dump("x", true)
