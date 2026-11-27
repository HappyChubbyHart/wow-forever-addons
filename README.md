# WoW: Forever 新手插件：下一步（StepGuide）+ 小帮手（Sidekick）

给《魔兽世界：无限》（WoW: Forever，界面版本 16001）新手用的两个插件。目标是**告诉你现在该做什么、去哪里、点什么**，少查攻略、少走冤枉路。

- 主要按**简体中文客户端**写的（英文客户端大部分功能也能用）。
- 只显示提示、帮你卖灰色垃圾、修理装备。**不替你放技能、不移动角色**，技能栏只在你自己点“一键放好”时才改，并且能撤销。
- 强烈建议同时装 [Questie](https://github.com/Questie/Questie)：任务的位置、交任务的人、商人这些数据都从它那里读。

## 安装

把 `StepGuide` 和 `Sidekick` 两个文件夹复制到：

```
World of Warcraft/_forever_/Interface/AddOns/
```

进游戏后在角色选择界面左下角的“插件”里勾上，或者在游戏里输入 `/reload`。

## 下一步（StepGuide）

屏幕上一个小窗口，按顺序列出你现在该做的事，并用箭头带路。

- **下一步清单**：交任务、接任务、做任务、找训练师、加天赋、修理、卖东西、背包满了、死了跑尸……左边带绿条的那一条就是箭头指着的。鼠标停在一条上看详细，点一下箭头就改指它。
- **箭头会沿路走**：城里沿着 NPC 的巡逻路线、野外沿着你自己走过的路，不会让你直线撞墙；跨地图会算走路、坐飞行点、坐地铁/船、用炉石哪个快。
- **地下、楼上的地方**：铁炉堡地下的副本门口、死亡矿井的入口、月溪镇二楼的商人……先带你去楼梯/入口。屋里显示“就在你旁边”但没看到人时，会提醒你“可能在楼上或楼下”。
- **路线**：把这张地图上能做的任务排成一圈，一站一站带你走，最后回城交任务。太难的（精英、红色、橙色）单独列出来“先别接”。
- **打法**：按你技能栏上真实的按键写的打怪顺序小抄（光环那一行跟着你点的怪实时变化）。
- **Questie 任务栏整理**：右边任务列表只展开你所在的地图。

常用命令：

| 命令 | 作用 |
|---|---|
| `/step` | 显示/隐藏窗口 |
| `/step 详细` / `/step 简洁` | 每一条都写全 / 只写箭头指的那条（默认） |
| `/step 任务栏` | Questie 任务列表全部展开 / 只展开当前地图 |
| `/step route` | 看箭头算出来的跨地图路线 |
| `/step icons 60` | 地图上任务图标的大小（百分比） |
| `/step reset` | 窗口位置、宽度恢复默认 |

`/ask 问题` 和“问助手”按钮需要电脑上另外跑一个小助手程序（调用 Claude 回答），**不在这个仓库里**。没有它，其他功能照常用。

## 小帮手（Sidekick）

| 功能 | 说明 |
|---|---|
| 装备建议 | 任务奖励、背包里的装备：比身上的好还是差、好在哪 |
| 背包检查 `/sk bags` | 分成“可以卖 / 学了专业有用 / 任务要用 / 该换上 / 留着”；开商人时自动弹出，你自己点卖哪些；哪样不想卖就点“留” |
| 自动卖垃圾、自动修理 | 开商人时卖掉灰色物品、修好装备；按住 Shift 开商人这一次不自动 |
| 背包满了腾格子 | 背包满时点拾取窗口里值钱的东西：自动扔掉最不值钱的一格（灰色或几个铜的材料）再捡 |
| 自动接/交任务 | 右键 NPC：能交的交、能接的接；多个奖励时停下来让你挑；比你高 3 级以上的、要花钱的不自动 |
| 圣印/祝福/光环提醒 | 脚下的图标提醒你开；低血量时屏幕上方出现救命按钮 |
| 光环推荐 `/sk 光环` | 按你点着的怪（等级、精英、几只在打你、放什么系法术）和你自己的护甲、伤害，算哪个光环最划算 |
| 技能栏检查 `/sk bars` | 每个键是什么、什么时候按；学了新技能提醒放上去 |
| 聊天框 Tab 换频道、信箱常用收件人 | |

输入 `/sk` 看全部开关。

## 测试

`tests/` 里是脱离游戏、用 Lua 模拟游戏接口的测试（需要 `lua` 5.3/5.4）：

```
cd tests
lua sg_harness.lua ../StepGuide scen_rot.lua      # “下一步”窗口的各种场景
lua auraadvice_test.lua ../Sidekick               # 小帮手的模块测试
```

## 说明

- 这个客户端的很多数值在战斗中对插件是“保密”的（血量、增益、冷却等），插件读不到的就不提醒，宁可少提醒，不乱提醒。
- 部分坐标和数据（地下入口、楼上的商人等）是手动补的，欢迎改 `StepGuide/Data.lua` 补充。

## English (short)

Two addons for **WoW: Forever** (interface 16001), written for new players and mainly for the Simplified Chinese client:

- **StepGuide** – a "what to do next" list with a pathing arrow (quests, trainers, talents, repairs, selling, corpse runs), a per-zone quest route planner, multi-zone travel (flight paths, tram, boats, hearthstone), hidden/underground entrance hints, and a rotation cheat sheet.
- **Sidekick** – gear advice, a bag review panel at vendors, auto-sell junk and repair, make-room-when-bags-are-full looting, auto quest accept/turn-in, seal/blessing/aura reminders, a dynamic paladin aura advisor, and an action bar checker.

Questie is strongly recommended. The `/ask` feature needs an external helper that is not part of this repository.

## License

MIT，见 [LICENSE](LICENSE)。
