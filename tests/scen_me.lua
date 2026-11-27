local dp = { sizes = { player = 27, party = 11 }, synced = 0 }
function dp:GetUnitPinSizesTable() return self.sizes end
function dp:SetUnitPinSize(u, v) self.sizes[u] = v end
dp.pin = { SynchronizePinSizes = function() dp.synced = dp.synced + 1 end }
WorldMapFrame.dataProviders = { [dp] = true, [{}] = true }
for _, f in ipairs(frames) do if f._scripts.OnEvent and rawget(f, "_ev") and f._ev.ADDON_LOADED and not f._ev.PLAYER_LOGIN then f._scripts.OnEvent(f, "ADDON_LOADED", "x") end end
WorldMapFrame._scripts.OnShow(WorldMapFrame); RUNT()
print_orig("打开地图（默认）：自己的三角", dp.sizes.player, "队友", dp.sizes.party, "同步", dp.synced)
SlashCmdList.STEPGUIDE("mark 40"); print_orig("/step mark 40：", dp.sizes.player)
WorldMapFrame._scripts.OnShow(WorldMapFrame); RUNT(); print_orig("再开一次地图不会越来越小：", dp.sizes.player)
print_orig("lastError:", StepGuideDB.lastError)
