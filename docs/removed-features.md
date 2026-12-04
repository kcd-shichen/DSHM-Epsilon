# 已移除功能清单（大简化）

> 2026-12-04 起。目的：个人使用，删掉不用的外围（社区/论坛/DSbot/宠物/伙伴/酒馆/工坊/美化社区/匿名统计/分享链接），
> 让设置页、会话功能、构建面和上游同步面都收窄。DSH 的核心（聊天、会话、模型、权限、手机操控、联网搜索、终端、主机）不动。
>
> **“连根拔起”的验收门槛**：删完后 `grep -ri` 在 `app/lib`、`app/android/app/src/main`、`app/assets` 里 0 命中；
> 设置搜索、全部功能、抽屉、深链、快捷方式里都不再出现；包内无对应资源。

## 0. 明确保留（不要误删）

| 项 | 原因 |
|---|---|
| 图像与视频（`ui/settings/media_settings_page.dart`、`state/media_generation.dart`） | 插件本来就不预装，市场一键装；App 侧功能保留 |
| 插件市场（`ui/plugins`、`state/plugins_state.dart`） | 是 App 自己的市场页，不是插件；保留 |
| 远程主机（`ui/remote`、`lib/remote`） | 手机侧没有预装包；`ds-harness-remote` 装在**远端主机**，手机只是登录账号 + SSH。未安装状态，不动 |
| 导出会话 / 网页回放（`share_code/`、`ui/replay/`） | 属于“会话全功能”里的导出，保留 |
| 本地用量与余额（`ui/chat/usage_sheet.dart`） | 只删匿名上报，不删本地统计 |
| 壁纸 / 启动图 / 图标 / 本地主题 | 属于外观，不在“美化”里删 |
| 诊断（`ui/settings/diagnostics_page.dart`） | 排障要用，保留 |

## 1. 第一刀：外围（按组推进，一组一验）

| 组 | 区域 | 入口 | 代码 | 测试文件 | 资源 / 原生 |
|---|---|---|---|---|---|
| 1 | 社区 + 论坛 | 设置 › 帮助与关于 › 社区；全部功能 › 社区；论坛卡片 | `ui/community`(477 行)、`lib/forum`(3.6k 行)、`feature_catalog.dart` 社区段、`Spots.community` | forum 28、community 15 | `assets/community` 7.5K |
| 2 | DSbot | 全部功能 / 抽屉入口 | `ui/bots`(20 文件) | 67 | 视入口而定 |
| 3 | 宠物 | 设置 › 外观 › 宠物；桌面浮窗；快捷方式截图 | `ui/pets`(6.2k 行)、`lib/pets`(288K)、`assets/pets` 2.7M | 76 | PetOverlay / 悬浮窗（Kotlin） |
| 4 | 美化：主题包与工坊 | 设置 › 外观 › 主题包与创意工坊 | `theme_packs_section.dart`、`theme_studio_sheet.dart`、社区主题源 | 与 workshop 共用，需拆分 | 主题包资产 |
| 5 | 匿名统计 | 引导页 / 设置里的“发送匿名使用统计” | `usage/usage_stats.dart`（上报部分）、`ui/onboarding/usage_notice_row.dart` | 待查 | 无 |
| 6 | 分享链接（托管） | 设置 › 隐私 › 我的分享链接 | `HostedLinksPage`、`lib/share_hosted`、`links` 里 hosted 分支 | 待查 | 无 |
| 7 | “问 AI”设置入口 | 设置 › 帮助与关于 › 问 AI | 只删设置入口与 `Spots.askAi`；**保留**风险提示/审批里的内联 askAi | 待查 | 无 |

## 2. 第二刀：伙伴大块（单独一轮）

| 区域 | 代码 | 测试 | 牵连 |
|---|---|---|---|
| 伙伴小屋 / 陪伴模式 / 完整模式 / 语音 | `lib/companion` 62 文件 23.6k 行、`lib/ui/companion` 504K、`companion_voice*` | 141 | 聊天抽屉、通知、分享、Android 浮窗（202 个 Kotlin 文件提到） |
| 酒馆 | `lib/tavern` 45 文件 13.4k 行 | 126 | 首页模式、角色卡、会话 |
| 创意工坊（伙伴） | `lib/workshop` 8 文件 2k 行 | 68（与主题工坊共用） | 伙伴包导出 |
| 资源 | `assets/whale` 184K、`assets/tavern` 736K、`assets/companion` 148K | — | 启动、空态、分享 |

## 3. 同步策略

- 分支：`simplify/core`，从 `de477b68c` 拉出；不与 `sync/v1.4` 合并。
- 每次 rebase 上游后跑 `tooling/cut/reapply.py`（待建）：按本清单删路径 + 校验共享文件里的接线已不存在。
- 新增/修改的上游文件保持最小接线；删除本身是永久分歧，记录在本文件。

## 4. 进度

> golden 规则：本机只有 Noto CJK Regular，Light/Bold 是 Roboto 顶替，按既有规矩**不提交新基线**。
> 涉及删除/改版页面的 golden 留到最终在有完整 CJK 字体的机器上统一重生成；本轮的 golden 红不算回归。

- [x] 组 1 社区 + 论坛（2026-12-04，golden 待统一重生成）
- [x] 组 2 DSbot（2026-12-05，golden 待统一重生成）
  - 删除 `lib/ui/bots`（29 文件）、`lib/state/bots_state.dart`、`test/bots`（64 文件）
  - 共用件抽到 `ui/chat/chat_chrome.dart`、`ui/common/short_time.dart`、`ui/common/confirm_delete.dart`，tavern/pets/phone 改用新位置
  - 深链、ui.json 页面 id、全部功能/抽屉/通知/会话缓存里的 DSbot 接线一并删除
  - 法务与来源注释保留：`third_party_licenses.dart` 的 DS Bot 声明、`GuestSetup.kt` 的 show_view 来源、`dsh_ui_model_test.dart` 的测试来源
- [ ] 组 3 宠物
- [ ] 组 4 主题包与工坊
- [ ] 组 5 匿名统计
- [ ] 组 6 托管分享链接
- [ ] 组 7 问 AI 设置入口
- [ ] 第二刀 伙伴 / 酒馆 / 工坊
