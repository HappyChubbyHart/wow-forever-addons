-- 打法小抄里的光环这一行：有小帮手时用它算的那一句，没有时用固定的一句
R[1433] = { -300, -2700, 2500, 2500, "赤脊山" }
AREA[44] = 1433
LEVEL = 21
setQuests({})
setPos(1433, 0.31, 0.47, "赤脊山"); tick(2)
local function st(s) return (tostring(s):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function rot(tag)
  print_orig("== " .. tag)
  for _, f in ipairs(ALLFS) do
    if tostring(f._text):find("打怪顺序", 1, true) then
      for line in st(f._text):gmatch("[^\n]+") do if line:find("光环") or line:find("读不到") then print_orig("   " .. line) end end
    end
  end
end
_G.SidekickAPI = { spellKey = function(n) if n == "惩罚光环" then return "6" end if n == "虔诚光环" then return "click" end return "1" end,
  auraLine = function() return "光环（按你点着的怪算）：开 {惩罚光环}惩罚光环——普通怪，比虔诚光环好 4%" end }
clickBtn("打法"); tick(2)
rot("A. 小帮手给了推荐")
_G.SidekickAPI.auraLine = function() return nil end
tick(2); clickBtn("打法"); tick(1); clickBtn("打法"); tick(2)
rot("B. 小帮手没给（比如不是圣骑士、或关了）→ 用固定的一句")
