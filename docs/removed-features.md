# 已移除功能清单（大简化）

> 2026-12-04 起。目的：个人使用，删掉不用的外围（社区/论坛/DSbot/宠物/伙伴/酒馆/工坊/美化社区/匿名统计/分享链接），
> 让设置页、会话功能、构建面和上游同步面都收窄。DSH 的核心（聊天、会话、模型、权限、手机操控、联网搜索、终端、主机）不动。
>
> 每刀的操作交接（当前包、CI run、下一刀顺序、真机验收判据）写在手机侧 `/sdcard/DSHAE/docs/DSH-交接-*.md`，
> 那份**不进仓库**；本文件是仓库内唯一的进度台账，两个工作区都从这里接续。
> 三条工作线（简化 / 防护 / 同步）与全部文档的位置：`docs/工作文档.md`；手机侧总索引：`/sdcard/DSHAE/docs/索引.md`。
>
> **“连根拔起”的验收门槛**：删完后 `grep -ri` 在 `app/lib`、`app/android/app/src/main`、`app/assets` 里 0 命中；
> 设置搜索、全部功能、抽屉、深链、快捷方式里都不再出现；包内无对应资源。

> **2026-12-05 顺序调整：第二刀提前。** 宠物不是独立一块：`lib/pets` 的 pack/prefs/signals 被伙伴、工坊、主题包、实时通知共用，
> `ui/pets/pet_sprite` 被伙伴页共用，聊天页的浮层也直接接在 chat/composer 上。先删宠物会留下 288K 共享库和大量接线，
> 等第二刀还要再动一次。实际顺序改为：组 1 → 组 2 → **第二刀（酒馆 → 工坊 → 伙伴）** → 组 3 宠物 → 组 4 主题包 → 组 5–7。
> 第二刀也按小组推进，一组一验。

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
- [x] 第二刀 A：酒馆（2026-12-05）
  - 删除 `app/lib/tavern`（45 文件）、`app/lib/ui/tavern`（65 文件）、`app/test/tavern`（117 文件）、`app/assets/tavern`、`packages/dsh_tavern`（607 文件 13 MB）
  - `pubspec.yaml`：去掉 `dsh_tavern` path 依赖与 `assets/tavern/`；`pubspec.lock` 同时去掉 json5 / math_expressions / yaml_edit
  - 入口：`main.dart` 的 `registerPageLink(tavernPageLink…)` 与 `page_links.dart` 的 `tavernPageLink`，随后 `registerPageLink` 机制整体已无人使用，一并删除
  - 模式：`AppMode` 只剩 work/companion；`mode_switch` 的页面/标签/图标/副标题/短标签分支；已存 `'tavern'` 的启动偏好回退到 work
  - 首启：`root_gate._chooseTavern`、`OnboardingFlow.onTavern`、`RuntimeSetupPage.onTavern`、`RuntimeChoiceView` 的第三张卡与 `RuntimeOption.tavern`；标题固定为「DSH 在哪里运行？」
  - 系统入口：`TavernIntakeHost`、`SystemEntryHost` 的角色卡/DeepSeek 导出分支、`isDeepSeekExport` 依赖
  - 图标：`AppIcons.tavern*` 四个与 `lorebook`/`textSpeed`（只被酒馆用）
  - 文案：删 `tavern_*.arb` 六个分片；共享分片删 `modeTavernSubtitle`、`localEnvTavernTitle/Detail`、`localEnvChooseUseTitle`；`usageStatsFooter` 去掉酒馆消息
  - 指南：删 `docs/guide/{zh,en}/13-tavern.md`，README/SKILL/01/03/10/11 与 harmony 对应页去掉酒馆行，`guide_sync.py` 重建 34 个文件
  - 法务：删 SillyTavern 条目与 jQuery/Lodash/Zod/YAML 四个画布库（连同 `assets/licenses/` 四个许可文件与测断言、`assets/licenses/*` 的 pubspec 条目）
  - 顺手：`THIRD_PARTY_NOTICES.md` 与 `third_party_licenses_test.dart` 里组 1 遗留的 discourse-emojis 条目（`app/lib/forum` 已删，注册早没了）；`ci.yml` 的 `dsh_tavern` 包测试
  - 保留未删：`UsageCount.tavern`、`UsageTokenSource.tavern`、`UsageOperation.onboardingTavern` 是上报契约/本地账本的线上键，组 5 删上报时一起清；`MarkdownPatterns`、`WallpaperBackdrop.scene`、`Composer.sendWhenEmpty` 等通用件已无调用方，随伙伴（第二刀 C）一并回收
- [x] 第二刀 B：创意工坊（2026-12-05，同日真机验收通过）
  - 删除 `app/lib/workshop`（8 文件 1,990 行）、`app/lib/ui/workshop`（23 文件 6,168 行）、`app/lib/state/workshop_*`（12 文件 3,141 行）
  - 删除测试 63 文件：`test/workshop`、`test/state/workshop_*`、`test/ui/workshop`、`test/support/workshop_*`、`companion_workshop_test`、`pet_workshop_export_test`
  - **整机制删 `WorkshopReceipt`**：三个 library 不再读/写 `.workshop-source.json`，`install(zip)` 不再接受 workshop 参数，`remove()` 不再校验期望记录，`workshopReceipt(s)` 删除；替换由本地 id 决定
  - 抽出 `app/lib/packs/` 公共层：`pack_limits.dart`（体积/预览/文本/哈希/许可集）与 `pack_export.dart`（导出目标解析、串行落盘、稳定错误码 `pack_*`），供主题/宠物/伙伴共用
  - 入口：设置 › 宠物「创意工坊」行、主题设置「主题创意工坊」、伙伴小屋菜单/名册/空态三处、`Spots.workshop` 与 `SpotCondition.workshopBuilt`、设置搜索条件、`AppIcons.workshop`、`companion_chrome` 的 `tertiary` 槽
  - 文案：删 4 个 `workshop_*.arb` 分片（325 键）+ `searchNeedsWorkshop`/`searchKwWorkshop`/`companionSetupWorkshop`；桌面/设置标题改「主题包」、主题创作器改「主题创作器」
  - 指南：`06-pets` 四份（zh/en × 普通/鸿蒙）删「创意工坊」整节，README/SKILL 去索引与关键词；`guide_sync.py` 重建
  - 保留：本地主题导入/导出（「导出主题包 (.zip)」）、主题创作器、本地宠物包导入、伙伴从文件导入
- [ ] 第二刀 C：伙伴小屋/陪伴模式/语音（`lib/companion` 23.6k 行、`ui/companion` 504K、`assets/companion` 148K、`assets/whale` 184K、202 个 Kotlin 文件牵连）
- [ ] 组 3 宠物（在第二刀之后：`ui/pets`、`lib/pets`、`assets/pets` 2.7M、聊天浮层、设置入口、桌面浮窗、快捷方式）
- [ ] 组 4 主题包与工坊（只删社区主题与投稿，保留本地主题/壁纸）
- [ ] 组 5 匿名统计（只删上报，保留本地用量）
- [ ] 组 6 托管分享链接（`HostedLinksPage`，不动导出会话）
- [ ] 组 7 “问 AI”设置入口（只删入口，保留风险提示里的内联）

### 4.1 宠物耦合图（删宠物前必须一起处理）

| 被宠物提供的能力 | 现在的使用方 | 处理顺序 |
|---|---|---|
| `pet_pack` / `pet_pack_validator` / `pet_name_alias` | 主题包校验、伙伴包导入、工坊 | 先删伙伴/工坊，再删宠物；主题包校验在组 4 改 |
| `pet_prefs` / `pet_library` / `pet_sheets` | 伙伴浮窗、工坊、设置 | 伙伴/工坊删完后只剩宠物 |
| `pet_signals` / `pet_state` / `pet_mood` | 通知、实时活动、星标提示、伙伴 | 先删伙伴与通知里的宠物分支 |
| `overlay_channel` / `pet_overlay_bridge` | 伙伴浮窗、桌面浮窗、原生 `PetOverlay` | 伙伴浮窗删掉后再删原生浮窗 |
| `ui/pets/pet_sprite` | 伙伴页 | 伙伴删完后宠物才可整目录删 |
| `ui/pets/pet_perch` / `pet_stage` / `petHeadroom` | 聊天列表、聊天页、输入框、dock、活动条 | 删宠物时一并改 chat 布局与测试 |
| `assets/pets` | 内置宠物包、设置预览、伙伴可能引用 | 确认伙伴/工坊不依赖后再删 |

**判定**：第二刀做完后，`grep -rn "pets/" app/lib app/test` 应只剩宠物自身；那时再按组 3 清单一次删干净。

### 4.2 工坊逐文件清单（2026-12-05 盘点）

**要删的**

| 面 | 数量 | 位置 |
|---|---|---|
| 逻辑 | 8 文件 1,990 行 | `app/lib/workshop/`（client / http / models / export / preview / receipt / repository / github_device_flow） |
| 页面 | 23 文件 6,168 行 | `app/lib/ui/workshop/`（browse / installed / mine / publish 四段 + 发布预览、封面、披露、举报） |
| 状态 | 12 文件 3,141 行 | `app/lib/state/workshop_*.dart`（account/auth/catalog/dependencies/install/installed/preferences/publication/publish/report/submissions） |
| 测试 | 63 文件 17,612 行 | `test/workshop/`(14)、`test/state/workshop_*(~25)`、`test/ui/workshop/`(12)、`test/support/workshop_*`(9)、`test/companion/companion_workshop_test.dart`、`test/pets/pet_workshop_export_test.dart`、`test/themes/theme_pack_test.dart` 的部分 |
| 文案 | 4 分片 325 键 | `parts/workshop_{en,zh}.arb`、`workshop_installed_*`、`workshop_mine_*`、`workshop_publish_*` |
| 共享文案 | 5 键 | `search_needs_workshop`、`search_kw_workshop`（search_*）、`companion_setup_workshop`（companion_*）、`workshopTitle`/`workshopEntrySubtitle` 在 workshop_* 里随分片删 |
| 其余 | — | `Spots.workshop` + `SpotCondition.workshopBuilt`、`AppIcons.workshop`、`settings_search_page` 的 workshopBuilt 分支、`appearance_page` 的「主题包与创意工坊」标题、`theme_packs_section` 的「主题创意工坊」入口 |

**与另外三块的共用点（必须先拆）**

1. **伙伴**
   - `companion_pack.dart`：`WorkshopReceipt` / `WorkshopException` / `workshopExportTarget` / `workshopCommitExport` / `workshopCheckReplacement` / `workshopCheckRemoval` / `workshopReceiptName`，约 30 处，组成「安装记录、替换校验、导出 zip」。
   - `companion_page.dart`：三处入口——名册 sheet「去创意工坊找一位」、空态 tertiary、伙伴小屋菜单「创意工坊」；返回后的 `_afterWorkshop` / `_afterRosterWorkshop`。
   - `companion_stage.dart`：封面校验用 `workshopPreviewBytes` / `workshopPreviewSide` 两个常量。
   - `companion_pack_export.dart`：用 `workshopText` / `workshopHash` / `workshopArchiveBytes` 等工具函数。
2. **宠物**
   - `pet_library.dart`：`WorkshopReceipt.read`、`install(zip, workshop:)`、`workshopReceipt(s)`、`remove(expectedWorkshop:)`、`_readWorkshopReceipt` 注入，约 20 处。
   - `pet_settings_page.dart`：设置 › 宠物 的「创意工坊」行（`Spots.workshop`）。
   - `pet_signals.dart:99` 的本地 `install(zip)` 是文件导入，保留。
3. **主题包**
   - `theme_library.dart`：同样的 receipt 读取与 `install(workshop:)`、`workshopReceipt(s)`。
   - `theme_packs_section.dart`：本地导入/导出（file_picker + theme-import zip）与 Theme Studio 保留；只去掉 `workshopAvailable` 的按钮和 `workshopCatalogProvider.setKind`。
   - `theme_studio_sheet.dart` 是本地创作器，保留（组 4 再谈社区源）。

**要决定的一件事**

`WorkshopReceipt` 只服务「这个包是从工坊装的、要不要更新/被作者撤回」。工坊没了以后它没有读者，也没有写者。建议**整机制删掉**：三处 library 的 `install(zip, workshop:)` 去掉可选参数、`remove(expectedWorkshop:)` 去掉参数、删 `workshopReceipt(s)`；包里不再写 `workshopReceiptName` 文件。这样三块各自回到「从文件导入 / 卸载」的最小形态。代价是三个 library 的测试要改（约 6 个文件）。

替代方案是保留一份改名后的 receipt 模块给三块继续读写，改动更小，但会留下没人读的格式和 300+ 行死代码，等伙伴/宠物再删一次。

**留着不动的**

- `exportZip`（三个 library 的导出）：工坊没有以后没有调用方，但伙伴/宠物那两刀会把宿主一起删，暂不单独清。
- 本地主题导入/导出、Theme Studio、本地宠物包导入、伙伴从文件导入。
