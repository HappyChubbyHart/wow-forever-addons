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
WaypointLocationPinMixin = { ApplyCurrentScale = function(self) self:SetScale(1.0) end }
SuperTrackWaypointPinMixin = { ApplyCurrentScale = function(self) self:SetScale(1.0) end }
local function tex(w, h) local t = { w = w, h = h } function t:GetSize() return self.w, self.h end function t:SetSize(a, b) self.w, self.h = a, b end return t end
SuperTrackedFrame = { Icon = tex(42, 42), Arrow = tex(30, 30) }
function SuperTrackedFrame:UpdateIcon() self.Icon:SetSize(42, 42) end -- 游戏每次按图集重设大小
function SuperTrackedFrame:UpdateIconSize() self.navFrameRadius = math.max(self.Icon:GetSize()) end
PINS = {}
WorldMapFrame = { ExecuteOnAllPins = function(self, fn) for _, p in ipairs(PINS) do fn(p) end end }
StepGuideDB.mapPinScale = 0.4 -- 他之前用 /step icons 缩过
for _, f in ipairs(frames) do if f._scripts.OnEvent and rawget(f, "_ev") and f._ev.ADDON_LOADED and not f._ev.PLAYER_LOGIN then f._scripts.OnEvent(f, "ADDON_LOADED", "x") end end
local q, w, e = newPin(QuestPinMixin, "QuestPinTemplate"), newPin(WaypointLocationPinMixin, "WaypointLocationPinTemplate"), newPin(SuperTrackWaypointPinMixin, "SuperTrackWaypointPinTemplate")
PINS = { q, w, e }
for _, p in ipairs(PINS) do p:ApplyCurrentScale() end
print_orig("之前：任务图标", q._scale, "目标标记", w._scale, "边上的三角", e._scale, "画面图标", SuperTrackedFrame.Icon.w, "画面三角", SuperTrackedFrame.Arrow.w)
-- 进游戏 5 秒后：任务图标改回原来大小
for _, f in ipairs(frames) do if f._scripts.OnEvent and rawget(f, "_ev") and f._ev.PLAYER_ENTERING_WORLD and not f._ev.PLAYER_LOGIN and not f._ev.ADDON_LOADED then f._scripts.OnEvent(f, "PLAYER_ENTERING_WORLD") end end
RUNT()
for _, p in ipairs(PINS) do p:ApplyCurrentScale() end
print_orig("进游戏后：任务图标", q._scale, "目标标记", w._scale, "边上的三角", e._scale, "db.mapPinScale", StepGuideDB.mapPinScale)
SlashCmdList.STEPGUIDE("mark 30")
print_orig("/step mark 30：目标标记", w._scale, "边上的三角", e._scale, "画面图标", SuperTrackedFrame.Icon.w, "画面三角", SuperTrackedFrame.Arrow.w, "任务图标不变", q._scale)
SuperTrackedFrame:UpdateIcon(); SuperTrackedFrame:UpdateIcon()
print_orig("画面图标多刷几次不会越来越小：", SuperTrackedFrame.Icon.w)
dump("x", true)
