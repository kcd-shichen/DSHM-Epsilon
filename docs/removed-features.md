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
| 5 | 匿名统计 | 引导页 / 设置里的“发送匿名使用统计” | 已删（§4.7）；本地用量保留 | 已删（§4.7） | 无 |
| 6 | 分享链接（托管） | 设置 › 隐私 › 我的分享链接 | 已删（§4.9）；本地分享保留 | 已删（§4.9） | 无 |
| 7 | “问 AI”设置入口 | 设置 › 帮助与关于 › 问 AI | 已删（§4.10）；风险提示/审批、顶栏与搜索内联保留 | 已删（§4.10） | 无 |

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
  - 保留未删：`UsageCount.tavern`、`UsageTokenSource.tavern`、`UsageOperation.onboardingTavern` 是上报契约/本地账本的线上键，组 5 删上报时一起清；`MarkdownPatterns`、`Composer.sendWhenEmpty` 等通用件仍在用，`WallpaperBackdrop.scene` 等组 3/4 再看
- [x] 第二刀 B：创意工坊（2026-12-05，同日真机验收通过）
  - 删除 `app/lib/workshop`（8 文件 1,990 行）、`app/lib/ui/workshop`（23 文件 6,168 行）、`app/lib/state/workshop_*`（12 文件 3,141 行）
  - 删除测试 63 文件：`test/workshop`、`test/state/workshop_*`、`test/ui/workshop`、`test/support/workshop_*`、`companion_workshop_test`、`pet_workshop_export_test`
  - **整机制删 `WorkshopReceipt`**：三个 library 不再读/写 `.workshop-source.json`，`install(zip)` 不再接受 workshop 参数，`remove()` 不再校验期望记录，`workshopReceipt(s)` 删除；替换由本地 id 决定
  - 抽出 `app/lib/packs/` 公共层：`pack_limits.dart`（体积/预览/文本/哈希/许可集）与 `pack_export.dart`（导出目标解析、串行落盘、稳定错误码 `pack_*`），供主题/宠物/伙伴共用
  - 入口：设置 › 宠物「创意工坊」行、主题设置「主题创意工坊」、伙伴小屋菜单/名册/空态三处、`Spots.workshop` 与 `SpotCondition.workshopBuilt`、设置搜索条件、`AppIcons.workshop`、`companion_chrome` 的 `tertiary` 槽
  - 文案：删 4 个 `workshop_*.arb` 分片（325 键）+ `searchNeedsWorkshop`/`searchKwWorkshop`/`companionSetupWorkshop`；桌面/设置标题改「主题包」、主题创作器改「主题创作器」
  - 指南：`06-pets` 四份（zh/en × 普通/鸿蒙）删「创意工坊」整节，README/SKILL 去索引与关键词；`guide_sync.py` 重建
  - 保留：本地主题导入/导出（「导出主题包 (.zip)」）、主题创作器、本地宠物包导入、伙伴从文件导入
- [x] 第二刀 C：伙伴小屋/陪伴模式/语音通话（2026-12-06；CI run `47544080622` 成功，包 `simplify5-12060049`，2026-12-06 真机验收通过）
  - Dart：删 `lib/companion`（62 文件 23,594 行）、`lib/ui/companion`（15 文件 11,524 行）、`lib/state/companion_agent_state.dart`、`lib/ui/speech/voice_call_page.dart` + `ui/speech/call/`（5 文件 2,694 行）、`test/companion`（74 文件 42,225 行）与目录外 11 个伙伴测试/support/fixture
  - 接线：`app.dart` 4 个 owner、会话/通知/手机回合/新对话隐藏预设、系统入口/抽屉/主机切换/网页首页、`launcher_entries` 3 个 entry + `forCompanion`、`page_links`、`chat_list` 她的标记、`mode_switch`/`app_mode_state`/界面「启动时进入」、`notify` 她的信号、`pets` 渲染器/悬浮窗、`ui_config` 的 `companion-adapt` 技能
  - 语音公共层（先抽）：`companion_voice{,_source}.dart` → `lib/speech/speech_voice{,_source}.dart`，符号 `CompanionVoice*`/`CompanionSpeaker` → `SpeechVoice*`/`SpeechSpeaker`；`CompanionVoicePage` → `ui/speech/voice_reading_page.dart`（只保留朗读）；原生通道 `dsh/companion_voice` → `dsh/speech_voice`，Android 插件移到 `voice/SpeechVoicePlugin.kt`；iOS/ohos 只改通道字符串。**保留**朗读与语音输入，删语音通话
  - Android 原生：删 `companion/`（26 文件 3,532 行）、`pet/CompanionFloat*`（382 行）、`phone/Companion*`（4 文件 1,169 行）、`phone/a11y/Companion*`（211 行）；`PetOverlay`/`PetView` 去掉她的网页渲染与取景，保留像素宠物；清单/服务/小组件/提醒/数字助理/通知监听/常驻/屏幕投影/快捷方式类型/无障碍采样一并清（`VoiceDiagnostics`/`ManagedSkillInstaller` 里的伙伴分支删掉，类本身仍被语音输入/手机技能使用，保留）；`res` 12 个伙伴资源与 `i18n_strings.xml` 伙伴串删除；Android 单测删伙伴 4 + 浮窗策略/屏幕采样/会话登记，`PetActionsTest`/`ManagedSkillInstallerTest`/`ImageReadSourcesTest` 同步
  - 文案：删 `companion_{zh,en}.arb`（821/827 键）；朗读还在用的 40 个 `companionVoice*` 键迁进 `speech_*.arb` 并改名 `speechVoice*`；删 `modes_*.arb`、`viewTipCompanion`、`botsPetOverlay*`、`speechCall*`/`speechBackdrop*`、`iosSpeechCallEndNoRecognizer`、`searchKwPetOverlayShows`；`harmonyKwPets`/`searchKwPets`/`searchKwVoice`/`speechReadFooter`/`usageStatsFooter` 改词
  - 资源：删 `assets/companion/` 148K、`assets/skills/companion-adapt/` 20K 与 pubspec 两条；`assets/whale` 保留（聊天鲸尾/星标）
  - 指南：`06-pets` 四份删「伙伴小屋」整节与悬浮窗里的她；`01-chat` 四份删语音通话段、保留朗读；`10-settings` 四份删模式与通话设置；`11-faq` 删小屋/通话计数；README/SKILL（普通 + 鸿蒙）去伙伴索引；`guide_sync.py` 重建 34 文件
  - 例外（保留的持久化/外部契约，与酒馆同类）：`UsageTokenSource.companion`、`UsageCount.room/call` 是本地账本/上报旧键；`hiddenNewChatPresets` 继续藏着旧主机的 `dsh-go-companion-full`；iOS / HarmonyOS 的伙伴小组件不在本刀 0 命中门槛内，暂留，TTS 通道已同步改名；`docs/design/companion*.md` 留作历史
  - 验证：`flutter analyze` 0 error；`test/speech`、`test/pets`、`test/notify`、`test/system_entry`、`test/themes`、`test/usage`、`test/arch` 等定向跑过；已知红是 golden（字体环境）、聊天头/输入条几何（本机字体度量）与两条既有 theme seams；Android `:app:compileX64DebugKotlin`、`processX64DebugMainManifest`、`processX64DebugResources` 通过
  - 0 命中（按伙伴功能词/路径）：`app/lib` 只剩上面 5 处持久化/外部键（`grep -ri companion`）；`app/assets` 为 0；`app/android/app/src/main` 的伙伴包/资源/服务为 0——Kotlin `companion object` 与手机技能 API `prepareCompanionAuxiliaryCall` 不算
  - 遗留（不影响功能）：`iosSpeechCallEndNoRecognizerSignedIn` 无引用键；`speech_audio` 通话 API 与 ohos `OhosSpeechCall` 无调用方；iOS/ohos 小组件与 `IOSCompanionVoice` 类名暂留
- [x] 组 3 宠物（CI 成功、包内三检通过、2026-12-06 真机验收通过；`ui/pets`、宠物库/资源、聊天浮层、设置入口、Android 桌面浮窗、快捷方式截图已删；实时活动保留文字/计时，去掉宠物图；见 §4.5）
- [x] 组 4 主题包与工坊（社区/工坊已随第二刀删；本刀清投稿校验门槛与宠物共享层；玻璃图标修复包 `simplify9-12070057`，2026-12-06 真机验收通过；见 §4.6）
- [x] 组 5 匿名统计（只删上报，保留本地用量；`simplify10c-12101125`，2026-12-10 真机验收；见 §4.7）
- [x] 组 6 托管分享链接（`HostedLinksPage`，不动导出会话；`simplify12-12121325`，2026-12-12 真机验收；见 §4.9）
- [x] 组 7 “问 AI”设置入口（只删入口，保留风险提示里的内联；`simplify13-12121643`，2026-12-12 真机验收；见 §4.10）
- [x] §4.11 整套「问 AI」与 guide 技能（`simplify14-12121829`，2026-12-13 真机验收；见 §4.11）
- [x] §4.12 向导清理：欢迎页 + 后台厂商路径（`simplify15-12130106`，2026-12-13 真机验收；见 §4.12）
- [x] §4.13 最终清理（服务端工坊、`docs/guide`、pack rules、architecture、imports；`simplify16-12131224`，2026-12-13 真机验收；见 §4.13）
- [x] §4.14 宠物市场退役（服务端宠物+适配表市场、`docs/pets`、workshop 残留；2026-12-13 执行；见 §4.14）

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

**判定**：第二刀（含 C）已经做完，伙伴/工坊不再引用宠物件；`grep -rn "pets/" app/lib app/test` 只剩宠物自身与聊天浮层，按组 3 清单一次删干净。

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

### 4.3 伙伴逐文件清单（2026-12-05 盘点）

**范围与保留**

- 删：伙伴小屋、陪伴/完整模式、桌面浮窗里的她、她的通知/实时活动/提醒/小组件/数字助理、语音通话、伙伴包导入导出、伙伴记忆/适配/主动性/提醒。
- 留：聊天里的**朗读**（DeepSeek TTS 与系统 TTS 引擎）、语音输入/识别、像素宠物与它的悬浮窗（组 3 再删）、主题/宠物包导入导出。
- `assets/whale`（聊天鲸尾、星标）与 `assets/pets/whale-girl`（星标）**不是**伙伴专用，保留。
- 旧伙伴会话不删数据：去掉会话过滤后会作为普通会话出现在列表里。旧 `app_mode.startup=companion` 回退到工作。
- iOS / HarmonyOS 的伙伴小组件不在本刀删除范围内（0 命中门槛只覆盖 `app/lib`、`app/android/app/src/main`、`app/assets`）；但 TTS 通道改名后要同步改两边的通道名，否则朗读在两端失效。

**Dart**

| 面 | 数量 | 位置 |
|---|---|---|
| 伙伴逻辑 | 62 文件 23,594 行 | `app/lib/companion/` |
| 伙伴页面 | 16 文件 12,141 行 | `app/lib/ui/companion/`；其中 `companion_voice_page.dart`（617 行）的 `shared: true` 分支是**朗读设置**，要移到 `ui/speech/` |
| 状态 | 1 文件 67 行 | `app/lib/state/companion_agent_state.dart` |
| 语音通话 UI | 5 文件 2,694 行 | `app/lib/ui/speech/voice_call_page.dart`、`ui/speech/call/`（`speech_ui.dart` 保留：聊天朗读在用） |
| 测试 | 74 文件 42,225 行 | `app/test/companion/` |
| 测试（目录外） | 25 文件提及、7 文件导入 | 见下 |

目录外需要改/删的测试：`test/chat/companion_initial_budget_test.dart`、`test/notify/companion_signal_alerts_test.dart`、`test/ui_config/companion_adapt_skill_test.dart`、`test/speech/voice_call*`（2）、`test/support/companion_*`（5）、`test/pets/overlay/*`（companion renderer 用例）、`test/modes/mode_switch_test.dart`、`test/system_entry/launcher_entries_test.dart`、`test/usage/usage_v4_ledger_test.dart`、`test/arch/import_direction_test.dart`、`test/fixtures/companion_initiative_c212.json`。其余为 l10n/注释提及。

**Dart 接线（目录外，全部要清）**

`app.dart`（4 个 provider）、`state/sessions_state.dart`（会话过滤）、`state/notify_state.dart`（她的信号/连接）、`state/phone_turn_end.dart`（回小屋）、`state/new_chat_modes.dart`（隐藏预设）、`state/app_mode_state.dart` + `ui/modes/mode_switch.dart` + `ui/settings/interface_page.dart`（模式系统只剩「工作」，整个删）、`ui/shell/system_entry_host.dart`、`ui/shell/sessions_drawer.dart`（固定行）、`ui/remote/host_switcher.dart`、`ui/web/web_home.dart`、`ui/chat/chat_list.dart`（她的会话标记）、`ui/chat/chat_rows.dart`（只改注释）、`ui/chat/empty_state.dart`、`ui/settings/index/settings_pages.dart`、`ui/settings/voice_settings_page.dart`（去通话/她的背景）、`ui/theme/app_icons.dart`、`links/launcher_entries.dart`（3 个 entry + forCompanion）、`links/page_links.dart`、`notify/chat_alerts.dart`（32 处信号投递）、`notify/live_art.dart`（只改注释）、`phone/phone_channel.dart`（setCompanionSessions）、`pets/pet_prefs.dart`、`pets/pet_signals.dart`、`pets/pet_overlay_bridge.dart`、`pets/overlay_channel.dart`、`ui/pets/overlay_settings_tile.dart`、`ui_config/ui_skill.dart`、`usage/*`（持久化键保留）。

**原生 Android**

| 面 | 数量 | 位置 |
|---|---|---|
| 伙伴逻辑 | 26 文件 3,532 行 | `android/.../dsh_app/companion/` |
| 伙伴浮窗 | 2 文件 382 行 | `pet/CompanionFloatPolicy.kt`、`pet/CompanionFloatView.kt` |
| 手机桥 | 4 文件 1,169 行 | `phone/CompanionEngineSessions.kt`、`CompanionPhoneBridge.kt`、`CompanionScreenBridge.kt`、`CompanionScreenProjectionActivity/Service.kt` |
| 无障碍 | 2 文件 211 行 | `phone/a11y/CompanionScreenChange.kt`、`CompanionScreenSampler.kt` |
| 悬浮窗宿主 | 2,463 行、158 处 | `pet/PetOverlay.kt` 去掉她的渲染，**保留像素宠物** |
| 手机操控 | 25 处 | `phone/PhoneControl.kt` 去掉 companion 会话/调用准入；保留普通手机操控 |
| 清单/插件 | 各 6–27 处 | `AndroidManifest.xml`、`MainActivity.kt`、`DshFlutterEngine.kt`、`PhonePlugin.kt`、`PhoneA11yService.kt`、`shortcuts/*`、`VoiceDiagnostics.kt`、`ManagedSkillInstaller.kt` |
| 资源 | 12 文件 | `res/layout/companion_widget.xml`、`res/drawable*/companion_widget*`、`res/values*/companion_*`、`res/xml/companion_*`、`i18n_strings.xml` 条目 |

**资源 / 文案 / 指南**

- `app/assets/companion/` 7 文件 148K、`app/assets/skills/companion-adapt/` 3 文件 20K；`pubspec.yaml` 两条资源。
- `lib/l10n/parts/companion_zh.arb` 821 键、`companion_en.arb` 827 键；朗读设置还在用的键迁到 `speech_*.arb`（键名改成 `speechVoice*`）。
- 指南 18 份提及：`README`/`SKILL`、`01-chat`（语音通话段）、`06-pets`（伙伴小屋整节 + 悬浮窗里的她）、`10-settings`（模式/语音段）、`11-faq`、Harmony 对应页。
- `docs/design/companion*.md` 8 份设计文档暂留作历史（不在 0 命中门槛内）。
- 工具：`tool/companion/`、`tool/companion_agent_a3.dart`、`tool/companion_memory_replay_test.dart`、`tool/bundle_tests.py` 的清单。

**先抽公共层：语音**

`lib/companion/companion_voice.dart`（629 行）与 `companion_voice_source.dart`（788 行）不是伙伴专用的：聊天**朗读**与语音输入都在用。做法：

1. 移到 `lib/speech/`，符号 `CompanionVoice*` → `SpeechVoice*`、`CompanionSpeaker` → `SpeechSpeaker`；`companionSpeakerProvider` 删除，`speechSpeakerProvider` 保留。
2. 原生通道 `dsh/companion_voice` → `dsh/speech_voice`，Android `CompanionVoicePlugin` 移到 `voice/SpeechVoicePlugin.kt`；iOS/ohos 只改通道字符串，文件名/类名留在原地（不在本刀门槛内）。
3. `companion_voice_page.dart` 的 `shared: true` 分支移到 `ui/speech/voice_reading_page.dart`（`SpeechVoicePage`）；非 shared 分支随伙伴页删除。
4. 持久化键不变（`speech_voice_v1` 等），旧朗读设置照常读。

**顺序**

1. C1 抽语音公共层（单独可编译、单测过）。
2. C2 删 Dart 伙伴目录与接线，`flutter analyze` 到 0 error。
3. C3 删 Android 伙伴原生，保留像素宠物；Gradle 编译。
4. C4 删文案/资源/指南/工具，`l10n_merge.py`、`guide_sync.py` 检查。
5. 全量测试、CI 出包、真机验收（清单见新交接）。


### 4.4 宠物逐文件清单（2026-12-06 盘点）

**范围**

- 删：设置 › 外观 › 宠物整页（大小 / 安静 / App 外显示 / 显示时机 / 换宠物 / 导入 / 让 AI 做一只宠物）；聊天里的宠物（`pet_perch` 输入条/dock/活动条、`pet_stage` 聊天层、`pet_bubble`、空态鲸尾让位）；桌面浮窗（Android `PetOverlay`/`PetOverlayService`、iOS PiP）；快捷方式截图；通知宠物气泡；访问引导的桌宠权限；星标提示里的宠物运行/等待条件。
- 保留（组 4 主题包校验还在用）：`pet_pack.dart`、`pet_pack_validator.dart`、`pet_pack_rules.g.dart`、`pet_archive.dart`、`pet_json.dart`、`pet_png.dart`（后三个是 validator 的 part）、`pet_name_alias.dart`、`pet_unicode_data.g.dart`。
- 不是宠物：`assets/star/star_whale.webp`（星标弹窗）与 `assets/whale`（聊天鲸尾）。**更正 4.3 的说法**：`assets/pets/whale-girl` 不是星标用图，只被宠物自身、dev probe 与测试引用，可随 `assets/pets` 删。
- 待决策：实时活动（`live_*`）完全由 `petState`/`petSignals` 驱动，默认开启；删宠物必须连它一起删，或改造成无宠物的状态源。iOS PiP 还被手机操控用作任务状态浮窗，本机不能编译 iOS，建议像伙伴小组件一样暂留原生、只删 Dart 入口（待确认）。

**先抽公共层：`PetStateName`**

`pet_pack.dart` 只为 `PetStateName` 依赖 `pet_state.dart`（`animFor`/`bonusOf`/`variants`/`roam`）。先把该枚举留在 `pet_pack.dart` 或新 `pet_pack_state.dart`，其余 `pet_state.dart` 随宠物删；否则组 4 的主题包校验会断。

**Dart**

| 面 | 数量 | 位置 |
|---|---|---|
| 宠物逻辑 | 20 文件 6,894 行 | `app/lib/pets/`（保留上面 8 个共享文件，其余删） |
| 宠物页面 | 9 文件 1,931 行 | `app/lib/ui/pets/`（整目录删） |
| 测试 | 30 文件 7,194 行 + 23M goldens/failures | `app/test/pets/`、`test/access/access_pet_default_test.dart`、`test/notify/pet_answer_generation_test.dart`、`test/phone/ios_pet_pip_section_test.dart`、`test/ui_config/pet_theme_skill_test.dart` |
| dev | 1 文件 | `app/lib/dev/pet_actions_probe_main.dart` |

**Dart 接线（目录外）**

`app.dart`（`PetSheets` 内存压力）、`state/access_state.dart`（桌宠权限/overlay 项）、`state/star_prompt.dart`（`petFocus`/`petPending` 改成 `ChatState.running`/`approvals`/`questions`）、`state/notify_state.dart`（`AlertDelivery.pet`、`petOnScreen`、`answerFromPet`、`petHearAlert`）、`state/live_activity_state.dart`（实时活动）、`notify/live_activity.dart`、`notify/live_art.dart`、`notify/chat_alerts.dart`（`petToken`/`petChoices`）、`ui/chat/{chat_list,chat_screen,composer,empty_state}.dart`、`ui/chat/dock/dock_pill.dart`、`ui/chat/widgets/activity_strip.dart`、`ui/plugins/native/{composer_capsules,composer_strip}.dart`、`ui/settings/{settings_screen,notification_settings}.dart`、`ui/settings/index/{settings_pages,spots}.dart`、`ui/settings/appearance/theme_studio_preview.dart`、`ui/shell/{home_shell}.dart`、`ui/web/web_home.dart`、`ui/phone/{ios_pet_pip_section,restricted_settings_guide}.dart`、`ui/common/risk_notice.dart`、`plugins/seams/adapters/pet_adapter.dart`、`ui/access/*`。

**Android 原生**

| 面 | 数量 | 位置 |
|---|---|---|
| 宠物包 | 19 文件 6,370 行 | `android/.../dsh_app/pet/`；**保留 `EdgeSnap.kt`**（`SafeArea`/`Side`/`Dock`/`WindowPos`/`EdgeSnap` 被 `phone/a11y` 的悬浮球/控制条使用），删其余 18 文件 |
| 单测 | 16 文件 2,971 行 | `android/app/src/test/.../pet/` 整目录 |
| 插件/清单 | — | `DshFlutterEngine.kt` 的 `PetOverlayPlugin`；`AndroidManifest.xml` 的 `PetOverlayService`；`shortcuts/EntryActivity.kt`/`ShortcutsPlugin.kt` 的截图与问一句；`notify/ChatNotifier.kt` 的 `ResultSilence`；`notify/LiveActivity.kt` 的 `PetOverlay.portrait`；`PhoneA11yService.hideControlOverlayForPetScreenshot` |

**iOS**

`ios/Runner/PetOverlay/` 5 文件 1,713 行（`IOSPetOverlay`、`PetOverlayState`、`PetOverlayPack`、`PetOverlayFrameRenderer`、`PetOverlayPictureInPicture`）；`AppDelegate`/`EngineChannel`/`IOSPhoneBridge`/`IOSAudioSessionCoordinator`/`RunnerTests` 的接线；`IOSPetOverlay` 同时被手机操控用作后台任务状态浮窗。本机不能编译 iOS，建议暂留原生，只删 `ui/phone/ios_pet_pip_section.dart` 与 Dart 设置入口，待平台清理。

**实时活动（待决策）**

Dart 3 文件 430 行（`notify/live_activity.dart`、`notify/live_art.dart`、`state/live_activity_state.dart`）；Android 2 文件 488 行（`notify/LiveActivity.kt`、`LiveContent.kt`）；iOS 3 文件 701 行（`CompanionWidget/LiveActivity*.swift`、`Runner/IOSLiveActivity.swift`）；设置开关 `notify_live` 默认 true。选项：A 随宠物删（最彻底）；B 改造成无宠物的通用状态，另开一刀。

**文案 / 资源 / 指南**

- `lib/l10n/parts/pet_actions_{en,zh}.arb` 整片；`bots_*.arb` 的 `botsPet*`/`botsPets`；`view_*.arb` 的 `viewTipPetBubble`/`viewTipPetPlay`；`live_*.arb` 整片（若删实时活动）；`risk_*` 的 `riskPetOverlay*`；`access_*` 的 `accessFeaturePet*`；`search_*` 的 `searchKwPets`/`searchKwPetOverlayShows`/`harmonyKwPets`。
- `assets/pets/` 2.7M、`pubspec.yaml` 三条；`assets/star/` 与 `assets/whale/` 保留。
- 指南 `06-pets` 四份、`10-settings` 四份、`11-faq` 四份、README/SKILL（普通 + 鸿蒙）；`guide_sync.py` 重建。
- `docs/design/pets*.md` 留作历史；`THIRD_PARTY_NOTICES.md` 若有宠物资源来源随资源删。

**顺序**

1. P1 抽 `PetStateName`；删聊天/设置/访问/星标接线，`flutter analyze` 到 0 error。
2. P2 删通知宠物气泡与 pet UI/库（保留 pack 共享层），analyze。
3. P3 删 Android 原生（保留 `EdgeSnap.kt`），Gradle 编译。
4. P4 删文案/资源/指南/测试，`l10n_merge.py`、`guide_sync.py`。
5. P5 按决定处理实时活动与 iOS PiP。
6. 全量测试、CI 出包、真机验收（清单见新交接）。


### 4.5 组 3 实施记录（2026-12-06）

**Dart**

- 删 `lib/ui/pets/` 整目录、`lib/pets/` 的宠物包/导入/浮窗/预置/表缓存/语音弹窗/Codex 转换；`lib/dev/pet_actions_probe_main.dart`。
- 保留 `pet_pack.dart`、`pet_pack_validator.dart`、`pet_pack_rules.g.dart`、`pet_archive.dart`、`pet_json.dart`、`pet_png.dart`、`pet_name_alias.dart`、`pet_unicode_data.g.dart`（组 4 主题包校验仍用）。
- **实时活动拆分**：保留 `pet_mood.dart` / `pet_state.dart` / `pet_signals.dart` 作为状态引擎（暂名 `pet_*`），去掉 `pet_prefs`/`petPackProvider`/`petSheets`/浮窗依赖；`live_activity_state.dart` 不再送 `packId`/宠物图，`live_art.dart` 删除；`lib/ui/chat/live_focus_reporter.dart` 替代原来的宠物层上报聊天焦点。设置里的实时活动开关与原生协议不变。
- 删聊天/输入条/dock/活动条/空态的 `PetPerch`/`PetStage`/`PetBubble`/`PetAvoid`/`PetCover`/`petHeadroom`；设置页 `SettingsPageId.pets`、宠物 spots/入口；访问引导的 `AccessFeature.pet`/`AccessItem.overlay`/桌宠风险提示；星标提示改用 `ChatState.running`/`approvals`/`questions`；通知去掉宠物气泡投递（`AlertDelivery.pet`/`answerFromPet`/`petOnScreen`），保留状态引擎的 alert 事件。
- 快捷方式去掉 `ScreenshotEntry`/`screenshot` 类型（截图来自桌面浮窗，随宠物删）；native/网页入口同步删。

**Android**

- 删 `pet/` 下 18 个原生文件（保留 `EdgeSnap.kt`，已移到 `phone/a11y/EdgeSnap.kt`，手机操控共用）；删 `pet/` 16 个单测、`shortcuts/ScreenshotFiles.kt`、`ScreenshotEntry.kt` 与截图测试。
- 清 `AndroidManifest` 的 `SYSTEM_ALERT_WINDOW`、`PetOverlayService`；`DshFlutterEngine` 的 `PetOverlayPlugin`；`ChatNotifier` 的 `ResultSilence`；`LiveActivity` 的 `PetOverlay.portrait`（现在只显示手机操控的目标 App 图标，无宠物图）；`PhoneA11yService.hideControlOverlayForPetScreenshot`。
- 删 `res/drawable/ic_pet_*`、`values*/i18n_strings.xml` 的 pet 段；`ManagedSkillInstaller` 白名单去掉 `pet-theme`。

**文案 / 资源 / 指南 / 法务**

- 删 `lib/l10n/parts/pet_actions_*`；清 `botsPet*`/`searchKwPet*`/`harmonyKwPets`/`riskPetOverlay*`/`accessFeaturePet*`/`iosPetPip*`/`viewTipPet*`；`liveIosSubtitle`、`performanceChoiceHint` 去掉宠物措辞。`l10n_merge.py` 重建。`ui_config` 的 `pet` 字段（id/position/quiet）与 `shellPet`/`shellConfigPetId` 一并删，主题配置不再接受宠物项。
- 删 `assets/pets/` 2.7M、`assets/skills/pet-theme/`，`pubspec.yaml` 对应 4 条；`tool/` 的宠物打包/转换/探针工具；`06-pets` 四份指南与相关链接/段落，`guide_sync.py` 重建 32 文件。
- `THIRD_PARTY_NOTICES.md` 去掉 `ic_pet_*` 与 Codex Pet 转换说明（Unicode 表仍用于包名校验）。

**保留 / 延后**

- `lib/pets` 只剩状态引擎 + 组 4 共享的包校验层；不是宠物 UI。实时活动仍是宠物状态名驱动，但不再有宠物图；后续可把 `pet_*` 引擎改名为 `live_*`。
- iOS/ohos 的 PiP/宠物小组件原生暂留（Dart 入口/PiP 设置已删）；整平台删除按用户决定另开一刀，不影响本刀 Android 包。
- `iosSpeechCallEndNoRecognizerSignedIn` 等语音通话死文案仍待 l10n 清理（不影响本刀）。
- 本机 `flutter analyze` 0 error，剩 6 条既有 unused import 警告；Android `compileX64DebugKotlin`、`compileX64DebugUnitTestKotlin`、`processX64DebugMainManifest`、`processX64DebugResources` 通过。CI run `47559417746` 成功，包 `simplify6-12060326`（sha256 `64dc576d…`）；`libapp.so` 的 `宠物`/`桌宠`/`悬浮宠物` 均 0，`assets/pets`/`pet-theme` 条目 0，runtime/baseId 与已装一致。本机测试仍受 Noto CJK Light/Bold 缺失限制，未复跑全量。

**验收（2026-12-06）**

- 用户确认真机验收通过。独立复核：CI 日志实际 checkout `2a4cbb5d9`；本机 APK 与 artifact `15949799141` 解出的 `app-arm64-release.apk` 字节一致（sha256 `64dc576d…`）；`aapt2`/runtime/baseId 与记录相符。
- 未清完、随组 4 出包一起处理：`plugins/seams/adapters/pet_adapter.dart`、`AppIcons.pet`/`native_icons` 的 `'pet'` 映射（死适配器）；`docs/guide/en/04-phone-control.md` 的 “pet PiP” 段；`THIRD_PARTY_NOTICES.md` 的“主题包/宠物包”与 Clawd“宠物包通用”措辞；`README.md`/`README.en.md` 的宠物段与 32 张未引用 pet GIF。本机 `app/test/pets/failures/` 18M 旧 golden 图未入库，已删。

### 4.6 组 4 实施清单（2026-12-06 盘点）

**现状**：工坊在第二刀 B 已删；设置里已无社区主题浏览/投稿入口。`grep -rn "workshop|Workshop" app/lib app/test docs/guide` 为 0，指南与 l10n 也没有工坊/社区主题键。组 4 只剩三块：

1. **社区投稿校验门槛**：`ThemePackValidator` 的 `market: true` 只被 `test/themes/theme_pack_test.dart` 调用，作用是要求 `author`/`license`/`source` 齐全；本机导入与 Theme Studio 都不走它。`packs/pack_limits.dart` 只有 `packLicenses` 被这条门槛引用，其余 7 个常量 0 引用。删 `market` 参数与 `pack_limits.dart`，主题元数据字段仍保留（本地导出可带作者/许可/来源）。
2. **共享校验层改名/拆分**：
   - 迁移到 `packs/`：`pet_archive.dart`、`pet_json.dart`、`pet_png.dart`、`pet_name_alias.dart`、`pet_unicode_data.g.dart`、`pet_pack_rules.g.dart`；`PetArchive`→`PackArchive`、`PetValidationException`→`PackValidationException`、`decodePetJson`→`decodePackJson`、`petNameAlias`→`packNameAlias`、`petArchiveByteCap`→`packArchiveByteCap` 等。
   - 删除：`pet_pack.dart`（仅 `PetTimings.of(PetPack?)` 引用，该方法无调用方）、宠物 schema 校验（`PetPackValidator`/`ValidatedPetPack`）、`pet_pack_rules` 的 sheet 专用上限。
   - 结果：`pets/` 只留 `pet_mood`/`pet_state`/`pet_signals`（实时活动引擎）；主题包只依赖 `packs/pack_*`。
3. **组 3 尾巴**：`plugins/seams/adapters/pet_adapter.dart`（`AppIcons.pet`/native icon 的 `'pet'` 映射是插件 schema 的一部分，保留）；`docs/guide/en/04-phone-control.md` 的 “pet PiP” 段；`THIRD_PARTY_NOTICES.md` 的宠物包措辞；`README.md`/`README.en.md` 的宠物 GIF 与 `docs/pets/` 链接；本机 `app/test/pets/failures/` 18M（未入库）。

**保留**：本地主题导入/导出、Theme Studio、内置主题、壁纸、`packs/pack_export.dart`、主题包 `author`/`license`/`source` 可选字段。

**实施（2026-12-06）**

- 删 `market` 参数与 `packs/pack_limits.dart`；`theme_pack_test` 的投稿用例改为普通导入校验。
- 通用归档/JSON/PNG/名称归一化迁到 `packs/pack_archive.dart`（+ `pack_archive_reader`/`pack_json`/`pack_png`/`pack_name_alias`/`pack_rules.g.dart`/`pack_unicode_data.g.dart`）；符号改 `Pack*`。主题库、校验器、Theme Studio 改用新层。
- 删 `pets/pet_pack.dart`、`pet_pack_validator.dart`、`pet_pack_rules.g.dart` 及旧 part 文件；`PetTimings.of(PetPack?)` 无调用方，一并删。`pets/` 只剩 `pet_mood`/`pet_state`/`pet_signals`。
- 生成器改名 `tool/generate_pack_validation_data.py`，规则文件改名 `tool/pack.rules.json`，输出 `lib/packs/pack_*`；Unicode 表不变（15.0.0）。
- 组 3 尾巴：删 `pet_adapter`/`seams` export/注册/测试、`PluginClientInfo.pet`；`AppIcons.pet` 与 native icon 的 `'pet'` 映射**保留**（插件 SDK 的 view schema 仍列 `pet`，删掉会让 `native_icons_test`/`schema_sync_test` 红）；iOS 实时活动不再发 `artKey`（无 packId 时原生本来不画）；`guide/en/04` 去 pet PiP；`THIRD_PARTY_NOTICES` 与 `README.md`/`README.en.md` 去宠物包/宠物图；本机 `test/pets/failures` 18M 删除。
- 验证：`flutter analyze` 0 error（6 条既有 unused import 警告）；`theme_pack_test`、`adapters_test`、`live_ios_test` 通过；`l10n_merge --check` 70 parts/6247 keys；`guide_sync --check` 32 文件。既有红仍是 `theme_seams_wiring` 两条（BoxDecoration/ShapeDecoration 断言）与 golden 字体环境，不新增基线。
- 复查修正（2026-12-06）：`app/assets/skills/dsh-go-ui/` 的 schema/example/SKILL/check.mjs 还留着 `pet` 配置段，导致 `schema_sync_test`/`check_mjs_parity_test`/`parser_test` 红；已删，applied 计数 15→14，夹具与期望同步。`native_icons_test` 要求保留 `pet` 图标，已恢复。`live_ios_test` 改为断言不发 `artKey`。
- 回归：`flutter analyze` 0 error；`test/ui_config` 的 parser/parity/schema、`test/plugins/seams`、`native_icons_test`、`theme_pack_test`、`theme_studio_test`、`live_ios_test` 共 217 条通过。示例主题包 `/sdcard/DSHAE/sample-theme-paper.zip` 已生成，并用 `ThemeLibrary` 端到端验证：install → list → load → export → 再校验全部通过。
- 出包：复查修正包 CI run `47607672809` 成功，artifact `15970671832`；包 `/sdcard/DSHAE/DSH-epsilon-1.4.1-simplify8-12061221.apk`（versionCode `12061221`，sha256 `025c23be…`，222,624,442 B）；APK 编自 `2d03ce086`。包内 `PetAdapter`/`PetArchive` 0、中文宠物词 0、`dsh-go-ui` 技能无 pet、英文 04 指南无 pet PiP、`assets/pets` 0。首包 `simplify7-12061120` 已废弃，不要装。
- 验收发现（2026-12-06）：外观 › 功能图标 ›「玻璃渐变」预览左上终端图标，顶部出现红/洋红竖条纹，左下图标也有缺块；其余两个正常。`terminal.webp` 母版与仓库 golden 均正常。复核（2026-12-07；2026-12-09 更正）：3.50.1 对照包（`test3501-12070358`）在**玻璃模糊关闭**时同样复现（第三组第一个图标缺块），所以不是 3.50.2 首坏、不是引擎版本回归；问题在 `cacheWidth` 缩放 `terminal.webp`（透明区白/脏 RGB），玻璃模糊关闭时背景变实、白块更明显。已去掉 `cacheWidth`，让 288px 母版由绘制阶段缩放；这会改变 tile goldens，按既有字体环境规矩不本机更新基线。修复包 CI run `47675910761` 成功，artifact `15999242663`；包 `/sdcard/DSHAE/DSH-epsilon-1.4.1-simplify9-12070057.apk`（versionCode `12070057`，sha256 `63692495…`，222,623,722 B），APK 编自 `d11f0b778`。
- 验收（2026-12-06）：用户在 `simplify8` 上确认组 4 其余判据通过；`simplify9` 只改玻璃解码，用户确认「玻璃渐变」四个图标在深/浅色下全部正常、无顶部条纹或下排裁切。组 4 关闭。2026-12-09 复测 `simplify9b`：玻璃模糊开/关都正常，修复闭环。



### 4.7 组 5 匿名统计盘点（2026-12-10）

**目标**：删掉匿名上报（Dart + Android/iOS/ohos 的 `dsh/usage` 设备事实 + v1–v4 账本 + 开关/引导/升级提示），保留本地用量与余额（`state/usage_state.dart`、`ui/chat/usage_sheet.dart`、`balance_widgets.dart` 及其测试）。

**Dart 删除**
- `app/lib/usage/` 整目录：`usage_stats.dart`（控制器/开关/v1–v4 上报）、`usage_net.dart`（endpoint/HTTP/设备通道）、`usage_ledger.dart`（日计数 v1–v3）、`usage_v4_ledger.dart`（v4 日活/token 源）。
- `app/lib/ui/settings/usage_stats_section.dart`、`app/lib/ui/onboarding/usage_notice_row.dart`、`app/lib/ui/shell/usage_upgrade_notice.dart`。

**接线修改**
- `app/lib/app.dart` 去掉 `ref.read(usageStatsProvider)`。
- `ui/onboarding/welcome_page.dart` 去掉 `UsageNoticeRow`；`ui/settings/privacy_page.dart` 去掉 `UsageStatsSection`。
- `ui/settings/index/spots.dart`：删 `Spots.usageStats` 与对应搜索项。
- `ui/shell/root_gate.dart`：删 `_setupUsage`/`_observeSetup` 与 `UsageUpgradeNotice` 包裹；保留 `showUsagePrivacyNotice`。
- `ui/common/usage_privacy_notice.dart`：去掉 `shellUsagePrivacyStats`/`shellUsagePrivacyAndroid` 两段；保留条款/免责/隐私三段。
- `ui/common/third_party_licenses.dart`：去掉“统计开关不控制 ML Kit”的句子，保留 ML Kit 自身会发统计的披露。
- `state/chat_state.dart`：删 `_sent`、`_finishUsageTurn`、`_observeUsageTurn`、`_countTokens`、`_usageTurnEnd/_usageFirstText/_usageTurn/_usageAttempt` 及其调用；只删统计分支，不动消息/回合/transcript。
- `state/connection_state.dart`：`_observeRemoteLink` 只做统计，整段删（含调用）。
- `state/plugins/installed_plugins.dart`、`state/plugins/plugin_install_queue.dart`：删 `beginOperation` 统计。
- `ui/chat/chat_screen.dart`：删 voice/gen 计数。
- `ui/share/share_image_page.dart`、`ui/share/share_panel.dart`、`ui/share_code/share_code_panel.dart`：删 share 计数。

**原生删除**
- Android：`usage/UsagePlugin.kt`、`test/.../usage/UsageDeviceTest.kt`；`DshFlutterEngine.kt` 去掉注册。
- iOS：`Runner/UsageChannel.swift`；`DshPlugin.swift` 去掉注册。
- ohos：`plugins/UsagePlugin.ets`；`EntryAbility.ets` 去掉 import/注册。

**l10n / 指南 / 法务**
- 删 `parts/usage_{en,zh}.arb`；`search_*.arb` 删 `searchKwUsageStats`；`shell_*.arb` 删 `shellUsagePrivacyStats`/`shellUsagePrivacyAndroid`。
- 顺手删 `ios_*.arb` 的 `iosSpeechCallEndNoRecognizerSignedIn`（语音通话死键，组 5 的 l10n pass 一起清）。
- `l10n_merge.py` 重建；`guide/{zh,en,harmony}/10-settings` 与 `11-faq` 删“发送匿名使用统计”段；`THIRD_PARTY_NOTICES.md` 的 ML Kit 段去掉“统计开关”措辞；`guide_sync.py` 重建。
- 保留本地用量/余额文案与 `usage_sheet` 相关键。

**测试**
- 删 `app/test/usage/` 整目录（stats/e2e/ledger/v4/upgrade/ui/ohos 契约/support/goldens `usage_notice_*`）。
- 保留 `test/chat/subscription_usage_*`、`usage_commands_test`、`usage_context_display_test`、`test/state/usage_*`、`test/chat/goldens/usage_sheet_*`（本地用量/余额）。

**验收**
- `grep -rn "usageStatsProvider|UsageStatsSection|UsageNoticeRow|UsageUpgradeNotice|UsageCount|UsageOperation|dsh/usage" app/lib app/android app/ios app/ohos` 删后应为 0（本地用量用 `SessionUsage`/`UsageState`，不在这组词里）。
- 首启欢迎页无统计开关；设置 › 隐私与分享无“改进 DSH Go”段；没有升级 toast；会话的本地用量/余额 sheet 正常。
- `flutter analyze` 0 error；定向测试；`l10n_merge --check`、`guide_sync --check`；CI 出包 + 真机。

**风险**
- `chat_state` 的统计观察与核心事件流交织，删时要保留 transcript/stream 处理；`_observeUsageTurn`/`_countTokens` 只删统计分支，不动消息/回合状态。
- `_observeRemoteLink` 只服务统计，可整段删；确认无其他调用。
- iOS/ohos 本机不能编译，做代码级删除 + 记录；Android 走 `compileX64DebugKotlin`/CI。

**实施（2026-12-10）**

- 删 `app/lib/usage/`（4 文件，1566 行）、`ui/settings/usage_stats_section.dart`、`ui/onboarding/usage_notice_row.dart`、`ui/shell/usage_upgrade_notice.dart`。
- 接线：`app.dart` 不再启动控制器；`welcome_page`/`privacy_page` 去组件；`spots.dart` 删 `usage-stats` 搜索项；`root_gate` 去 `_setupUsage`/`_observeSetup` 与升级提示包裹，保留 `showUsagePrivacyNotice`（只留条款/免责/隐私三段）；`chat_state` 删回合/token 统计分支，保留消息/回合/transcript；`connection_state` 整段删 `_observeRemoteLink`；插件列表/安装、语音/生成、三个分享入口的计数删除。
- 盘点外的依赖：`update_state` 的当前版本原先经 `dsh/usage` 的 `device` 读取；通道删除后改用编译期 `DSH_APP_VERSION`（构建脚本写入 `name+code`）。`plugins_state` 的仅 part 导入一并删。`test/star` 的 `NoPhone` 改为本文件私有类；`test/update/ohos_notice*` 的版本夹具改为高于编译版（1.4.1）的 99.0.0，去掉 `dsh/usage` mock；`runtime/tests/ohos` 删 `usage-channel.test.mjs`、入口夹具去 `UsagePlugin`。iOS README 的通道说明同步。
- 原生：Android `usage/UsagePlugin.kt` + `UsageDeviceTest.kt`；iOS `UsageChannel.swift`；ohos `UsagePlugin.ets`；三端注册同步删。iOS/ohos 仅代码级，未在本机编译。
- 文案：删 `usage_{zh,en}.arb`，`searchKwUsageStats`、`shellUsagePrivacyStats`/`Android`、`harmonyUsageNotSent`、`iosSpeechCallEndNoRecognizerSignedIn`；`l10n_merge` 重建 69 parts / 6232 keys（原 70 / 6247）。指南 4 个 10-settings 条目、4 个 11-faq「App 会发送哪些数据」段删除，ML Kit 段去“统计开关”句；`guide_sync` 32 文件。`THIRD_PARTY_NOTICES.md` 同句删除。
- 测试：删 `app/test/usage/`；`settings_search_test` 去统计搜索用例；`direct_send_diagnostics_test` 去计数假实现与 9 条断言。
- prefs 清理（2026-12-10）：MT MCP 实测已装设备仍有 `flutter.usage_stats_enabled/noticed/v4_noticed/v4_ledger`（v4 账本含匿名 iid 与日计数）；新增 `app/lib/state/removed_usage_prefs.dart`，启动时 remove 9 个旧键（含历史键），单测覆盖；10c 安装后应用 MT MCP 复查 `usage_stats` 应为 0。
- 验收复查（2026-12-10）：设置搜索「统计」仍命中「隐私与分享」，来源是页面关键词 `searchKwPrivacy`（`隐私,数据,日志,分享,统计` / `…statistics`），不是统计组件残留；已删这两个词并加回归测试。
- 文本残留复查：`THIRD_PARTY_NOTICES.md` 的“统计开关不控制该 SDK”句已删；`docs/design/usage-metrics.md`、`docs/design/harmonyos/usage-device.md`、`docs/design/harmonyos/README.md` 的 usage 行、`docs/architecture.md` 的 usage 段属于历史/待重写文档，留到最终文档清理。已装设备的 9 个 `usage_stats_*` prefs 键无代码读取（匿名 ID/日账本），可随下一刀加一次性清理或保留为惰性数据。
- 验证：`flutter analyze` 0 error（25 issues，与删前基线一致，净新增 0）；`l10n_merge --check`、`guide_sync --check` 通过；Android `compileX64DebugKotlin`/`compileX64DebugUnitTestKotlin` BUILD SUCCESSFUL；定向测试 881 通过 / 25 失败；失败为 19 条 golden + 6 条 star（2 条逻辑、4 条几何/golden），已用 HEAD `627cbb5c8` 干净工作树逐条复现，均为本机字体替身环境的既有红，不是本刀引入。`ohos_notice*` 调整后 13 条全过。
- 出包：`simplify10-12100807`（搜索关键词残留）与 `simplify10b-12101007`（关键词已修，但已装 prefs 仍有旧账本）均被取代；当前 `simplify10c-12101125`，CI run `48463888282`，artifact `16364146132`，构建实际 checkout `669be8f62`（Flutter 3.50.2），包 `/sdcard/DSHAE/DSH-epsilon-1.4.1-simplify10c-12101125.apk`（versionCode `12101125`，sha256 `de4b9155…`，222,572,050 B）。
- 包内检查（10c）：`assets/runtime/manifest.json` 的 `runtimeVersion` `…5b876309ea7c`、`upgrade.baseId` `4e5b05…` 与已装 simplify9b 一致；`libapp.so` 中「匿名使用统计」「发送匿名」「改进 DSH Go」「usage-stats」及 `UsageStatsSection`/`UsageUpgradeNotice`/`UsageNoticeRow`/`dsh/usage`/`go.dshtui.com/api/usage` 的 UTF-8/UTF-16LE 计数均为 0，正向对照「用量」「余额」仍在；`searchKwPrivacy` 旧值（含「统计」/`statistics`）为 0、新值在包内；一次性清理的 9 个 `usage_stats_*` 键名作为清理代码保留（包内可见）；技能指南无「App 会发送哪些数据」。签名为 CI 新 debug 证书，本机已关闭签名校验，可直接覆盖。
- **验收（2026-12-10）**：用户安装 10c，设置搜索「统计」不再命中；MT MCP 复查 `FlutterSharedPreferences.xml` 的 `usage_stats` 为 0（10c 的一次性清理生效）；组 5 关闭。

### 4.8 诊断瘦身（2026-12-10，用户选 A）

**目标**：删掉自动故障分析、系统输入法诊断、诊断包导出/分享；保留无界面启动快照、极简「复制诊断信息」「让 AI 看诊断」和开发者选项（直接启动 / tawcroot）。

**保留**
- `lib/diagnostics/`：`diagnostics_channel`（只留 `info`/`engineLog`/`recordAppError`/`recordVoiceStage`）、`diagnostics_markdown`、`diagnostics_publish`、`diagnostics_sections`、`redact`、`app_error_log`。
- `ui/settings/diagnostics_page.dart` 顶部：运行时/连接信息、复制报告、让 AI 看诊断、`DirectEngineSettings`（约 200 行）。
- 三端 `RuntimePlugin.publishDiagnostics`；`$DSH_HOME/dsh-app/diagnostics.md`；`dsh-go-support` 技能读取快照。
- 设置入口 `SettingsPageId.diagnostics` / `Spots.diagnostics` 保留，页面内容缩水。

**删除**
- Dart：`automatic_diagnostics.dart`（580）、`system_ime_diagnostics.dart`（70）、`system_ime_evidence.dart`（156）、`diagnostics_bundle.dart`（245）、`diagnostics_export.dart`（115）、`zip_writer.dart`（133）。
- UI：`diagnostics_page.dart` 的 `AutomaticDiagnosticsSection`、`SystemImeDiagnosticsSection`、`DiagnosticsExportCard`/`DiagnosticsBundleNote`；`ui/engine/diagnostics_export_card.dart`（220）。
- 原生：Android `SystemImeEvidence.kt`（117）、`SystemImeLogcat.kt`（72）、`SystemImePrompt.kt`（117）及 `DiagnosticsPlugin` 的 `collectSystemIme`/`cancelSystemIme` 分支；ohos 对应分支；iOS 无 IME。
- 设置：`AppSettings.automaticDiagnostics` 字段、加载/保存、开关与同意弹窗；旧 prefs 键 `automatic_diagnostics` 惰性保留。
- 文案：`diagnostics_*.arb` 的 `automaticDiagnostics*`/`systemIme*` 键；保留 `pluginsDiagnostics*`、`diagnosticsForAi*`、复制/连接/运行时相关键。
- 指南：`10-settings` 的自动故障分析/输入法诊断/导出诊断包句；`11-faq` 对应段；`dsh-go-support` 的“导出诊断包发 issue”步骤改为读快照/复制报告。
- 测试：`automatic_diagnostics_*` 4 个、`system_ime_*` 2 个、`diagnostics_bundle_test`、`diagnostics_export_ui_test`、`zip_writer_test`、导出几何/benchmark 相关；保留 markdown/publish/sections/redact/app_error_log/connection/phone/voice/runtime_log。

**风险**
- `app_error_log` 被 `chat_state` 使用；`redact` 被复制报告和 markdown 使用；`diagnostics_publish` 在 `root_gate` 启动时调用。三者不能顺手删。
- 删 IME 原生方法时三端 `DiagnosticsPlugin` 同步，避免 Dart 调不到方法。
- 自动分析设置键留在旧安装里，无代码读取，不专门清理（与组 5 的匿名账本不同，不含设备/日账）。

**验收**
- 诊断页无自动故障分析、输入法诊断、导出 ZIP/分享；复制报告、让 AI 看诊断、直接启动/tawcroot 正常。
- 启动后 `diagnostics.md` 仍生成（版本/运行时/连接/设置，不含 IME 证据）。
- `flutter analyze` 0 error；定向测试；Android `compileX64DebugKotlin`；CI + 真机。

**实施（2026-12-10/11）**

- 删 Dart：`automatic_diagnostics.dart`、`system_ime_diagnostics.dart`、`system_ime_evidence.dart`、`diagnostics_export.dart`、`zip_writer.dart`；`diagnostics_bundle.dart` 只留快照与 `summary`，`diagnostics_sections` 去自动分析事实。
- 诊断页 538→189 行：保留运行时/连接信息、复制报告、让 AI 看诊断、`DirectEngineSettings`；删自动分析/输入法诊断/导出卡。
- 原生：Android 删 `SystemImeEvidence.kt`/`SystemImeLogcat.kt`/`SystemImePrompt.kt`、`BackgroundControl.collectSystemIme`、`PrivilegedDisplayCore` 的 `OP_COLLECT_SYSTEM_IME` 分支与 Proto 常量；ohos 删 IME 分支（保留 AbilityAware 供字号）；iOS 无 IME。
- 设置：删 `AppSettings.automaticDiagnostics` 与 `setAutomaticDiagnostics`；旧 prefs 键 `automatic_diagnostics` 惰性保留。
- 文案：删 `diagnostics_{zh,en}.arb` 与 `phoneDiagnosticsExport`；`l10n_merge` 68 parts / 6180 keys。指南 4 份 FAQ/10-settings、harmony README、`dsh-go-support` 技能同步；`guide_sync` 32 文件。
- 测试：删自动/IME/导出/ZIP 相关 17 个 Dart 文件与 2 个 Android 测试；其余 bundle 断言改为 `diagnosticsSections` 或 `snapshot.appErrors`。`test/diagnostics` + safe_mode + settings search + 相关 chat/engine 共 519 通过；14 条失败均为本机字体替身环境的 golden（safe_mode 的 engine_failed/banner 因删「导出诊断包」链接需要重基线）。
- 验证：`flutter analyze` 0 error / 25 issues（基线）；Android `compileX64DebugKotlin` + `compileX64DebugUnitTestKotlin` BUILD SUCCESSFUL；`l10n_merge --check`、`guide_sync --check` 通过。
- 出包：`simplify11-12120842`（CI `48907473465`）包内还剩“导出诊断包”死文案与 support 技能残留，已废弃；当前 `simplify11b-12120901`，CI run `48909707033`，artifact `16587519010`，编自 `4bd24b90e`，versionCode `12120901`，sha256 `dab709ff…`，222,505,670 B。
- 包内检查（11b）：`automaticDiagnostics`/`AutomaticDiagnostics`/`systemIme`/`SystemIme`/`collectSystemIme`/`diagnostics_export`/`DiagnosticsExport`/`zip_writer`/`ZipWriter`/「导出诊断包」/「诊断包」/「自动故障分析」/「系统输入法诊断」的 UTF-8/UTF-16LE 计数均为 0；「让 AI 看诊断」「复制诊断信息」仍在；技能资产无诊断包/自动分析；runtime 身份与已装一致。
- **验收（2026-12-12）**：用户安装 11b 并确认；`diagnostics.md` 显示 `1.4.1+12120901`，只剩环境/设置/证据/连接/性能/日志，无 IME/自动分析段；prefs 无 `automatic_diagnostics`。诊断瘦身关闭。

### 4.9 组 6：托管分享链接（2026-12-12）

**目标**：删掉 App 侧托管对话链接的创建、停止、恢复、管理、打开；保留本地 `.dshgo` 分享码/导出/回放、分享落地页和插件市场（同一个 host）。

**保留**
- `lib/share_code/`、`ui/share/`（文字/图片/文件/分享码）、`ui/replay/`、`ui/share_code/`。
- `shareHostOrigin`：从 `share_hosted/hosted_config.dart` 移到 `lib/links/share_origin.dart`，供 `share_link.dart` 的落地页和 `plugin_links.dart` 的市场链接使用。
- `services/share-worker/`：老链接、落地页、插件市场继续由它服务，不在本刀删除。

**删除**
- Dart：`lib/share_hosted/hosted_client.dart`、`hosted_crypto.dart`、`hosted_link.dart`、`hosted_links_state.dart`；`hosted_config.dart` 迁移后删。
- UI：`lib/ui/share_hosted/` 5 个文件（maker/page/tile/manage/host）。
- 设置：`SettingsPageId.sharedLinks`、`settings_pages` 映射、`spots` meta/keywords、隐私页 `HostedLinksSettingsTile`。
- 分享面板：链接 action、`ShareLinkPage`、`ShareWork.link`、`linkMaker`/expiry/stop/restore、Hosted 错误与导入。
- 链接：`app_links` 的 `registerHostedLinks`/`_offHosted`；`share_intake` 的 `hostedLink`/`findHostedUrl`；`credential_recovery` 的 `hostedLinksProvider` 失效。
- 文案：`remoteHosted*`、`viewShareLink*`、`searchKwSharedLinks`；鸿蒙凭据清理句里的“已发布的分享链接还在”。
- 测试：`test/share_hosted/*`、`test/secrets/hosted_storage_recovery_test.dart`、分享面板/链接的 hosted 用例与 goldens。
- 文档：`10-settings` 我的分享链接、FAQ 托管链接段；`docs/design/share-links.md` 标为历史（服务端仍保留）。

**风险**
- `share_link.dart` 与 `plugin_links.dart` 不能跟着删，它们还要 `shareHostOrigin`。
- `replay_viewer.g.dart` 是网页查看器生成物，里面的 hosted 解析先不动；它不是 App 的托管创建/管理入口。
- `services/share-worker` 不删：旧链接和插件市场还要用。

**验收**
- 分享面板没有「链接」；设置 › 隐私没有「我的分享链接」。
- 本地分享码、导出图片/文字/文件、回放正常；旧托管链接不再由 App 接管（浏览器仍可打开）。
- `flutter analyze` 0 error；定向测试；Android 编译；CI + 真机。

**实施（2026-12-12）**

- 83 文件、+113/−4967；删 `lib/share_hosted/` 5 文件、`lib/ui/share_hosted/` 5 文件、分享面板「链接」页/状态、设置「我的分享链接」页/tile、`registerHostedLinks`/`hostedLink` intake、`hostedLinksProvider` 恢复失效。
- `shareHostOrigin` 移到 `lib/links/share_origin.dart`；本地 `.dshgo`/分享码/落地页/插件市场继续用。
- 文案删 34 个 `remoteHosted*`、4 个 `viewShareLink*`、`searchKwSharedLinks`；鸿蒙凭据清理句去掉“已分享链接”；指南 07/10、README、support 技能同步。
- 测试删 `test/share_hosted/*`、`hosted_storage_recovery_test`、hosted 导入/链接用例；修 `page_links_test` 的旧 `pets`/`shared-links` 期望。选定 170 条非 golden 通过；6 条 share panel golden 因字体替身环境失败，首屏 golden 需在完整字体机器重基线（链接入口已删）。
- `flutter analyze` 0 error / 26 issues（基线 25 + 1 条 info）；Android `compileX64DebugKotlin` + `compileX64DebugUnitTestKotlin` BUILD SUCCESSFUL；`l10n_merge` 68 parts / 6141 keys；`guide_sync` 32 文件通过。
- 出包：CI run `48935924336` 成功，artifact `16600057484`，编自 `7c96ece63`；包 `simplify12-12121325`，versionCode `12121325`，sha256 `f5f5b77d…`，222,458,370 B。
- 包内检查：`HostedLinksPage`/`HostedShareClient`/`HostedLinksController`/`hostedLinksProvider`/`hostedShareClientProvider`/`remoteHosted`/`viewShareLink`/`ConversationLink`/`LinkExpiry`/`shared-links`/「我的分享链接」均为 0；`go.dshtui.com` 仍在（本地落地页/插件市场）。
- 真机验收：分享面板无「链接」、设置 › 隐私无「我的分享链接」；本地 `.dshgo`/分享码、图片/文件/文字分享与回放进得去。
- **验收（2026-12-12）**：用户安装 `simplify12` 并确认；`diagnostics.md` 为 `1.4.1+12121325`；包内 hosted 类/键/页面 id/「我的分享链接」为 0，`go.dshtui.com` 仍在；`FlutterSecureStorage.xml` 无 `hosted_links` 旧键。组 6 关闭。
- 收尾（2026-12-12）：删 4 个无引用文案键 `viewShareCreateLink`/`viewShareStop`/`viewShareStopTitle`/`viewShareStopped` 与两处旧链接注释；l10n 68 parts / 6137 keys；提交 `606242de9`（下个包带上，不影响已验收行为）。

### 4.10 组 7：「问 AI」设置入口（2026-12-12）

**目标**：只删设置 › 帮助与关于 › 使用帮助这一行与 `Spots.askAi`；保留风险提醒/审批、开启手机操控前的披露、手机操控/插件/远程主机三个顶栏、设置搜索无结果时的内联「问 AI」。

**盘点（开工前）**
- 入口：`settings_screen.dart` 的 `settings-ask-ai` 行（条件 `askAiAvailableProvider`）；`spots.dart` 的 `Spots.askAi` 与 `_rows`。
- 只被该入口使用、随之失效：`AskAiTopic.overview`、`askAiQuestionOverview`、`askAiHelpTitle`、`askAiHelpSubtitle`、`searchKwHelp`。
- 保留：其余 8 个 `AskAiTopic`、`askAiTooltip`、`askAiAboutApp/WithGuide/NoGuide`、`AskAiButton`/`AskAiLink`/`askAi`/`askAiQuestion`、搜索页 `searchAskAi` 内联。
- 测试：`test/common/ask_ai_test.dart` 的「设置」组两条改为「设置不再有使用帮助行」；搜索无结果的内联测试不动。
- 指南：`docs/guide/{zh,en,harmony/zh,harmony/en}/10-settings.md` 的「使用帮助 / Help」一条要删，跑 `guide_sync.py`。
- 风险：设置首页/搜索 golden 会少一行（本机字体环境不重基线）；`AskAiTopic.values` 少一个，遍历测试仍应通过；搜索「帮助/问 AI」仍可能命中诊断/关于等行，不保证 0 命中。
- 验收：设置 › 帮助与关于无「使用帮助」；搜索「使用帮助」不出现该行；风险提醒/审批/三个顶栏/搜索无结果的问 AI 仍可用；analyze、定向测试、CI、真机。

**实施（2026-12-12）**
- 删：`settings_screen.dart` 的 `settings-ask-ai` 行；`spots.dart` 的 `Spots.askAi` 与 `_rows` 条目；`AskAiTopic.overview`；文案 `askAiHelpTitle`、`askAiHelpSubtitle`、`askAiQuestionOverview`、`searchKwHelp`。
- 保留：其余 8 个 `AskAiTopic`；风险提醒/审批里的 `AskAiLink`；开启手机操控前的披露；手机操控/插件/远程主机三个顶栏；设置搜索无结果时的 `searchAskAi` 内联；`askAiTooltip`。
- 指南：四份 `10-settings.md`（zh/en、main/harmony）删「使用帮助 / Help」条，`guide_sync.py` 重新生成 32 个技能文件。
- 测试：`test/common/ask_ai_test.dart` 的「设置」组改为断言没有「使用帮助」行；`ask_ai_test` + `settings_search_test` 40 通过，`our_rows_search` + `about_page` + `settings/index` 54 通过；`flutter analyze` 0 error / 26 issues（基线）；`l10n_merge` 68 parts / 6133 keys（原 6137）。
- 待办：CI 出包 + 真机验收。
- **出包（2026-12-12）**：CI run `48953614717` 成功，artifact `16608243054`，编自 `6df85ae07`；包 `simplify13-12121643`，versionCode `12121643`，sha256 `281e20d23d5bd1f21b376d47d5cf303e8374f857065811eec39fd604871394eb`，222,458,158 B。
- 包内检查：`使用帮助`、`不懂的地方，问 AI`、`askAiHelpTitle`、`askAiHelpSubtitle`、`askAiQuestionOverview`、`searchKwHelp`、`settings-ask-ai`、`ask-ai` 均为 0；正向 `问 AI` 4 次、「不确定？问 AI」、「让 AI 看诊断」、「复制诊断信息」、插件/远程问题仍在；指南 `10-settings` 已无「使用帮助」条。
- **待办：真机验收**（设置 › 帮助与关于无「使用帮助」；搜索「使用帮助」不再出现该行；风险提醒/审批、三个顶栏、搜索无结果的「问 AI」仍可用）。
- **验收（2026-12-12）**：用户安装 `simplify13` 并确认；`diagnostics.md` 为 `1.4.1+12121643`；设置 › 帮助与关于无「使用帮助」；搜索不再出现该行；风险提醒/顶栏/搜索内联入口正常。组 7 关闭。

### 4.11 整套「问 AI」与 guide 技能（2026-12-12）

**目标**：删 App 内全部「问 AI」入口与状态，包括风险提醒/审批、手机操控披露、手机操控/插件/远程主机顶栏、设置搜索无结果；删 `/dsh-go-guide` 命令、内置指南技能与指南资产。保留风险提醒、手机操控披露本身；保留 `docs/guide/` 作为仓库文档（不再打包进 App）。

**盘点**
- UI：`ui/common/ask_ai.dart`（按钮/链接/跳转）、`ui/common/risk_notice.dart` 的 `ask` 字段与 `RiskChoice.ask`、`phone_disclosure_sheet.dart` 的 `ask` 分支、四个页面顶栏按钮、设置搜索 `_NoResults` 的 `AskAiLink`。
- 状态：`state/ask_ai.dart`（158 行；问题、guide 路由、附件、`askAiAvailableProvider`）。
- 指南技能：`ui_config/ui_skill.dart` 的 `guideSkillName` 与第三个 loader；`app/assets/skills/dsh-go-guide/` 55 文件（约 440K）；`pubspec.yaml` 资源项；Android/iOS/ohos 的允许名单；`guide_skill_test`、`skill_native_lifecycle_test` 的 guide 夹具。
- 工具：`app/tool/guide_sync.py` 与 `test_guide_sync.py`；CI 的 `guide_sync --check`；CONTRIBUTING / AGENTS / `.agents/skills/review` 的同步说明。
- 文案：`riskAskAi`、`askAiTooltip`、`askAiAboutApp/WithGuide/NoGuide`、8 个 `askAiQuestion*`、`searchAskAi`、`searchNeedsNativeUi`。
- 保留：风险提醒与手机操控披露（去掉问 AI 链接）、onboarding、`docs/guide/` 文档。

**实施**
- 110 文件、+55/−5845；删 `state/ask_ai.dart`、`ui/common/ask_ai.dart`、`test/common/ask_ai_test.dart`、`app/assets/skills/dsh-go-guide/`、`app/tool/guide_sync.py`、`test_guide_sync.py`、`ui_config/guide_skill_test.dart`。
- `ui_skill.dart` 只装 `dsh-go-ui` / `dsh-go-plugin` / `dsh-go-support`；Android/iOS/ohos 允许名单同步；`pubspec.yaml` 去掉 guide 资源。
- 删 15 个文案键，`l10n_merge` 68 parts / 6118 keys（原 6133）；`flutter analyze` 0 error / 26 issues（基线）。
- 测试更新：风险提醒/手机页/插件/远程/聊天/设置搜索的 ask 用例删除或改为“没有入口”；`ask_ai_test` 删除；guide 技能测试删除，生命周期夹具改用 `dsh-go-support`。
- 文档：CI 去掉 guide_sync；CONTRIBUTING/AGENTS/review 规则去掉 guide 同步；`docs/guide` 保留为文档。
- 待办：CI 出包 + 真机验收。
- **出包（2026-12-12）**：CI run `48963222993` 成功，artifact `16612164562`，编自 `6845e4c4e`；包 `simplify14-12121829`，versionCode `12121829`，sha256 `ce2b6529b4a10f4cf56eeb409dba2e0e548645bf90ab050f8bd87665947afdcf`，222,291,302 B。
- 包内：技能目录只剩 `dsh-go-ui` / `dsh-go-plugin` / `dsh-go-support`；`dsh-go-guide`、`/dsh-go-guide`、`askAi`、`ask-ai`、`askAiTooltip`、`askAiAboutApp`、`使用帮助`、`不确定？问 AI` 均为 0。残留的「问 AI」1 次是 `diagnosticsForAiDone`（让 AI 看诊断的提示），「Ask AI」1 次是已删 DSbot 的死文案 `botsTeamCreateHint`，都不是问 AI 入口。
- 正向：`让 AI 看诊断`、`复制诊断信息`、插件/远程主机/手机操控文案仍在。
- **已知残留**：旧版已经安装过的 `$DSH_HOME/skills/dsh-go-guide/` 不会被新包自动删除；装 `simplify14` 后用 MT MCP 清理一次。
- 待办：真机验收（无问 AI 入口；风险提醒/披露仍能确认；指南技能不再安装）。
- **验收（2026-12-13 00:23）**：用户安装 `simplify14` 并确认；`diagnostics.md` 为 `1.4.1+12121829`；无问 AI 入口，风险提醒/披露正常。旧 `dsh-go-guide` 技能目录仍在引擎 rootfs；MT MCP 写策略拒绝删除（FILE_ACCESS_DENIED），待手工或用 MT 文件管理器清理。

### 4.12 向导清理：欢迎页 + 后台厂商路径（2026-12-13）

**目标**：删纯品牌欢迎页；后台指南只留系统电池豁免、保护开关和「保持在线」两步，删各厂商设置路径。

**删除**
- `ui/onboarding/welcome_page.dart`；`OnboardingStep.welcome` 与 `onWelcomeDone`；`OnboardingPrefs.welcomeSeen` 及 prefs 键；首启直接进运行环境选择。l10n 删 `shellWelcomeMessage`/`shellGetStarted`。
- `background_guide_page.dart` 的 `_switches`/`_vendors`/`_VendorRow` 与「本机品牌」「其他品牌」两段；保留系统电池优化、后台保护开关、「保持在线」通用两步。
- l10n 删 `pluginsPhoneBrands`/`pluginsOtherBrands`；测试删欢迎页/厂商行用例与 4 张旧 golden。

**验证**
- 31 文件、+31/−517；`flutter analyze` 0 error / 26 issues；l10n 68 parts / 6114 keys。
- 定向测试 174 通过；失败 38 条全是 golden（字体环境）加 1 条 onboarding 状态 Sheet 的字体几何，非本刀逻辑回归。
- 待办：CI 出包 + 真机验收。
- **出包（2026-12-13）**：CI run `49001460363` 成功，artifact `16629001642`，编自 `88e3ae2e4`；包 `simplify15-12130106`，versionCode `12130106`，sha256 `f5ac49a6b9c18a4ff484930092f9d0677fe729a1d728426f64941a05a0cad772`，222,280,986 B。
- 包内：欢迎页两句「把 DeepSeek 智能体」「开始使用」及厂商品牌文案均为 0；「系统电池优化」「保持在线」仍在。「允许后台高耗电」仍出现 1 次，来源是 onboarding 的无障碍/后台说明，不是后台指南的厂商段。
- **安装（2026-12-13 02:29）**：`diagnostics.md` 显示 `1.4.1+12130106`。
- **验收（2026-12-13）**：用户确认 `simplify15` 正常，§4.12 关闭。首启改动无法在现有数据上真机复现，另做四层核对：`OnboardingStep.welcome` 已不存在；`initialOnboardingStep` 在无 runtime/无 prefs 时返回 `OnboardingStep.runtime`（测试通过）；`RootGate` 在 `notInstalled` 下显示 `RuntimeSetupPage`（测试通过）；首屏 golden 为「DSH 在哪里运行？本机/远程主机」；包内 `把 DeepSeek 智能体`、`开始使用`、`WelcomePage`、`welcomeSeen` 均为 0。
### 4.13 最终清理盘点（2026-12-13，先盘点未删）

**目标**：简化线最后一刀。按「删除 / 保留 / 风险 / 验收」逐项过；本节的删除动作尚未执行。

#### A. 代码与包（影响 APK）

| 项 | 现状 | 处理 | 风险 / 验收 |
|---|---|---|---|
| 无线调试帮助 | `ui/phone/dnd_mode_page.dart` 两个 `PhoneOptionsFold`：`phone-adb-pairing-help`（5 步教程 + 手动填写 + 小米 USB 提示）与 `phone-adb-connect-help`（手动连接 + 手动配对 + 小米提示）。l10n 11 键：`phoneDndPairingHelp`、`phoneDndConnectHelp`、`phoneDndDeveloperOptionsStep`、`phoneDndWirelessDebuggingStep`、`phoneDndStartPairingStep`、`phoneDndGetPairingCodeStep`、`phoneDndEnterPairingCodeStep`、`phoneDndManualEntryHint`、`phoneDndManualEntry`、`phoneDndManualConnect`、`phoneDndXiaomiUsbHint`。测试 `app/test/phone/phone_pages_test.dart:84/213/260`。 | 删教程与两个折叠标题；**手动填写/连接建议保留为独立行**（配对通知错过时仍有回退）。若保留，删 7 个纯教程键（两标题 + 5 步 + 小米提示），保留手动键与 `_manualPair`/`_manualConnect`；若一并删，则删全部 11 键和两个方法。 | 风险：全删会让自连 ADB 失去手动回退；测试需重写（手动配对/连接、小米提示）。验收：DND 页无「配对帮助 / 连接不上？」，主按钮正常；保留的手动入口仍能配对/连接。 |
| 主题头像白边 | `theme_role_tag.dart:26` 用 `cacheWidth: themeAvatarDecodeWidth`（96）；常量与 `ResizeImage` 淘汰在 `themes/theme_library.dart:398/405`；`.webp`/`.gif` 头像走 codec 缩放，透明区可能留白/脏 RGB。demo 包 `demo-theme-avatar-{dirty,clean}.zip` 均为 288×288 RGBA。 | 去掉 `.webp`/`.gif` 的 `cacheWidth`（PNG 可保留 96），同步改 `evictThemeImage` 只淘汰实际使用的解码键。若全去掉，需确认大图头像内存可接受（校验上限 4096）。 | 风险：全去掉会让大尺寸头像按原图解码（4096×4096≈64MB RGBA）；只对 webp/gif 去掉可保留 PNG 的优化。验收：装 dirty 包对比白边消失、clean 包正常；聊天头像与全图预览都正常。 |
| unused imports | 6 个 `unused_import` warning：`lib/ui/settings/performance_page.dart:5,14`、`lib/ui/settings/interface_page.dart:27`、`test/remote/local_status_engine_test.dart:12`、`test/engine/engine_page_layout_test.dart:18`、`test/chat/composer_ring_rail_test.dart:16`；另有 6 个 `unnecessary_import` info（`magnify_key.dart`、`speech_voice_source.dart`、`share_panel_pages.dart`、`drawer_folder_owner_test.dart`、`terminal_page_test.dart`、`codebuddy_engine_test.dart`）。 | 一并删。 | 验收：`flutter analyze` 0 error，issues 26 → 14。 |
| 技能资产 | `app/assets/skills/dsh-go-support/SKILL.md:62` 指向 `docs/guide/zh/03-engine-hosts.md`；指南删除后会指向不存在的路径。 | 改成 App 内路径描述（设置 › 本机引擎），不引用仓库文件。 | 包内资源，需新包；验收：包内无 `docs/guide` 字样。 |
| 代码注释 | `app/lib/ui/phone/phone_unlock_page.dart:2` 引用 `docs/guide`。 | 改注释。 | 无。 |

#### B. 文档（仓库；除技能资产外不影响 APK）

| 项 | 现状 | 处理 |
|---|---|---|
| `docs/guide/` | 54 文件 453K：zh 15、en 15、harmony/zh 10、harmony/en 10；`docs/guide/README.md` 是入口。 | 删除。同步改：`app/test/settings/index/guide_nav_test.dart`（删，读 guide 文件）；`.github/workflows/ci.yml` 的 `docs/guide/**` 路径过滤；`README.md`/`README.en.md` 各 7 处链接与表格行；`SECURITY.md`/`SECURITY.en.md`；`AGENTS.md` 两处；`.github/PULL_REQUEST_TEMPLATE.md`；`.agents/skills/review/references/redlines.md`；`docs/release.md`；`docs/同步上游.md`；`app/ios/README.md`；`app/ohos/README.md`；`docs/工作文档.md:29`；`docs/索引.md` 的 `docs/guide/` 行与收尾清单；`docs/architecture.md`。 |
| `docs/architecture.md` | 501 行；§0 图仍写 `pet/`、伙伴小组件/宠物 PiP、Flutter 3.47；§1/§2/§4/§7 仍写 `tavern/` `bots/` `forum/` `community/` `packages/dsh_tavern`；§8 计数过期（design 50 vs 61、maintenance 61 vs 121）；§7/§9 仍用 `guide_sync.py`。 | 整篇重写，按 `simplify/core` 当前模块；或至少重写 §0/§1/§2/§4/§7/§8/§9。 |
| `docs/pets/` | 2 文件；仍写旧 `app/tool/pet-pack.rules.json` 与 `app/lib/pets/pet_pack_rules.g.dart`。 | 保留（share-worker 宠物市场仍服务）；路径改为 `app/tool/pack.rules.json` 与 `app/lib/packs/pack_rules.g.dart`。 |
| `docs/design/*` | 多处历史引用 guide/宠物/伙伴/酒馆。 | 历史文档，保留；不逐篇改。 |

#### C. 服务端与规则（不影响 APK）

| 项 | 现状 | 处理 |
|---|---|---|
| `services/share-worker/scripts/build-workshop-data.mjs` | 读 `app/tool/pet-pack.rules.json`、`app/lib/pets/pet_unicode_data.g.dart`；两个文件已改名/改常量，CI `npm run build` 会失败。 | 改到 `app/tool/pack.rules.json`、`app/lib/packs/pack_unicode_data.g.dart`；`petUnicodeData`→`packUnicodeData`、`petUnicodeDataSha256`→`packUnicodeDataSha256`；保留 `commonValidation.unicodeVersion` 检查。 |
| `app/tool/pack.rules.json` 瘦身 | 该文件是 `pet-pack.rules.json` 100% 改名（内容未变）；share-worker 用整文件 sha256 做 `PET_RULES_SHA256` / `WORKSHOP_VALIDATOR_PROFILE`。 | **建议不瘦身**，只修脚本路径。瘦成 `limits` 会改哈希/校验 profile，可能让旧 workshop 收据失效；要瘦需先确认 workshop 服务可退役。 |
| `services/share-worker/src/workshop-png.ts` | 注释指向 `app/lib/pets/pet_png.dart`。 | 改注释到 `app/lib/packs/pack_png.dart`。 |

**服务端创意工坊删除（用户 2026-12-13 决定）**

- 范围：`services/share-worker/src/workshop*.ts`（12 文件，约 2.9k 行）、`test/workshop*.ts`（23 文件）、`scripts/workshop-e2e*.mjs`（3 个）、`services/share-worker/docs/workshop-*.md`、`docs/ops/workshop-deploy.md`、`src/generated/workshop-data.ts`、`scripts/build-workshop-data.mjs`、`src/index.ts` 的 workshop 路由、`scripts/build-site.mjs` 的 `writeWorkshopData` 调用、`docs/release.md` 的 `DSH_WORKSHOP_ORIGIN`。
- 保留：插件市场、托管分享链接、宠物市场；不删整个 share-worker，不删 R2 桶（旧工坊对象可留档）。
- 删除后：`pack.rules.json` 可只留 `limits` + 元数据；更新 `generate_pack_validation_data.py` 的 EXPECTED 与 `pack_rules.g.dart`。
- 风险：旧客户端/外部调用 `/api/workshop/*` 会 404；部署需重新发布 Worker；宠物市场是否也退役另议。

#### D. 分支与产物

| 项 | 现状 | 处理 |
|---|---|---|
| `test/flutter-3501-cachewidth` | worktree `/tmp/test-wt`，ahead 1/behind 31，clean；远端同名分支。 | `git worktree remove` → 删本地分支；远端分支删除需用户确认。 |
| `workflow/pin-3501` | worktree `/tmp/main-wt`，at origin/main，clean。 | `git worktree remove` → 删本地分支。 |
| `test3501-12070358.apk` | 222,624,562 B 对照包。 | 删（cacheWidth 头像 A/B 用 demo 主题包，不用它）。 |
| `demo-theme-avatar-{clean,dirty}.zip` | 288×288 webp；clean 32,864 B / dirty 6,814 B。 | 保留到 A/B 完成，再决定。 |

#### E. 验收门槛
- `flutter analyze` 0 error，issues ≤14。
- 定向测试：`test/phone/phone_pages_test.dart`、`test/themes`、`test/settings/index`（guide_nav 删除后）、`l10n_merge --check`。
- 真机：DND 页无帮助折叠；保留的手动入口可用；dirty/clean 头像无白边；其余页面正常。
- 出包 + 真机验收；更新台账/交接/索引。

#### 执行结果（2026-12-13）

- **服务端创意工坊已删**（commit `e099d8c06`，47 文件 / 7,528 行删除）：12 个 `workshop*.ts`、23 个 `workshop*` 测试、3 个 e2e 脚本、2 个 workshop docs、`docs/ops/workshop-deploy.md`、`market/schema/workshop.schema.json`、`build-workshop-data.mjs`、`index.ts` 路由、`build-site.mjs` 的 `writeWorkshopData` 调用、`release.md` 的 `DSH_WORKSHOP_ORIGIN`。保留插件市场、托管分享、宠物市场。`pet-adapter-current.test.ts` 只删了读取已删 companion 契约的那一条，其余 4 条保留并通过。
- **share-worker 验证**：`npm run typecheck` 通过；本地 `npm test` 397 通过 / 29 失败，失败全是环境（Miniflare R2 内存、缺 `jq`/`gh`），不是工坊删除；CI 的 x86_64 环境另核。
- **`pack.rules.json` 已瘦身**（commit `d4c2074d7`）：只留 `ruleSet/revision/schema/baseline/limits`；新 sha256 `a7054b5da185def0ab19c5d88638bfc2b6223a8f2f53f22beac10b1fc4eb24e1`；`generate_pack_validation_data.py`、`pack_rules.g.dart`、`docs/pets` 路径与 `pet-market.md` 哈希已同步。
- **`docs/guide/` 已删**（commit `38c30ef68`，73 文件 / 3,826 行删除）：`guide_nav_test`、CI 路径过滤、README/SECURITY/AGENTS/PR 模板/review/release/同步上游/ios/ohos/技能资产/工作文档/索引均已改；`docs/design` 历史引用保留。
- **`docs/architecture.md` 已刷新**（commit `0166d05ea`）：删 tavern/bots/companion/pets/workshop/forum/community/share_hosted 残留与 `guide_sync`；iOS 伙伴/宠物原生与 bridge companion 标为遗留。
- **imports 已清**（commit `a63a3f59b`）：6 个 `unused_import` + 6 个 `unnecessary_import`；`flutter analyze` 0 error / 14 issues（原 26）。`composer_ring_rail`/`terminal_page` 的 12 条失败在清理前后都存在（本机字体/几何基线），非本刀回归。
- **未做**：DND 帮助（保留）、头像 `cacheWidth`（等上游）；宠物市场见 §4.14（已退役）。
- **出包（2026-12-13）**：CI run `49066281889` 成功，artifact `16656921272`，编自 `0cf414512`；包 `simplify16-12131224`，versionCode `12131224`，sha256 `90cc1fd9acdd407838899c694df5ed6eb49f7067b6dfaee89c2a62db44f93007`，222,281,086 B；runtime 与已装同身份（`5b876309ea7c` / `4e5b05…`）；包内 `docs/guide`、`用户指南`、`dsh-go-guide`、`使用指南` 均为 0；`dsh-go-support` 技能已改为「App 内 设置 › 本机引擎」。
- **安装（2026-12-13 14:13）**：`diagnostics.md` 显示 `1.4.1+12131224`，App 正在该包上运行。
- **验收（2026-12-13）**：用户确认 `simplify16` 通过。复核：`flutter analyze` 0 error / 14 issues（基线）；非 golden 测试 783 通过，15 个失败均为 golden/几何基线；包内 `docs/guide`、`用户指南`、`dsh-go-guide`、`使用指南`、`WelcomePage` 均为 0；安装后无新增 `appErrors`。
- **待办**：无；宠物市场见 §4.14（已退役）。

#### 决策记录（2026-12-13）
- DND 帮助：**先不动**（保留两个折叠与手动入口）。
- cacheWidth：**上游问题**（`themeAvatarDecodeWidth` 由上游提交 `ae7b197b8`（chimney，2026-11-23）引入，非简化改动）；倾向等上游，不再改；demo A/B 留作以后。
- `pack.rules.json`：**已随服务端创意工坊删除瘦身**（只留 `ruleSet/revision/schema/baseline/limits`；新哈希见执行结果）。
- 服务端创意工坊：**已删除**（2026-12-13，commit `e099d8c06`）；宠物市场已退役（§4.14）。
- `test3501`：**已删本地+远端分支和 worktree**（2026-12-13）；`test3501-12070358.apk` 暂留。
- `architecture.md`：按交接整篇重写。

### 4.14 宠物市场退役（2026-12-13，已执行）

**目标**：App 已无宠物/伙伴功能，服务端宠物与适配表市场一并退役；插件市场、托管分享、下载、统计不动。

#### A. 代码与服务（影响 share-worker，不影响 APK）

| 项 | 现状 | 处理 |
|---|---|---|
| `src/pet-market*.ts`、`pet-catalog.ts`、`generated/pet-market-profile.ts` | 5 个模块 + 1 个生成文件，783 行；负责 `/market/pets*`、`/market/adapters*` 的发布、读取与校验 | 删 |
| `src/index.ts` | 导入 `isPetMarketPath`/`petMarket`/`publishPetMarket`；路由 `/market/pets*`；cron 里 `publishPetMarket` | 删导入、路由、cron 调用 |
| `scripts/build-pet-market-profile.mjs`、`build-site.mjs` 的 `writePetMarketProfile` | 构建时生成 profile；`npm run build` 会跑 | 删脚本与接线 |
| `wrangler.jsonc` | `PET_MARKET_ENABLED=1`；cron 注释「plugins plus verified pet/adapter artifacts」；`run_worker_first` 的 `/market/*`（插件市场也用，保留） | 删 `PET_MARKET_ENABLED`、改 cron 注释；`/market/*` 保留 |
| 测试 | `test/pet-*.ts` 9 文件 1,597 行 / 62 用例 + fixtures + fakes | 删 |
| 文档 | `services/share-worker/docs/pet-market.md`（177 行） | 删 |

#### B. 文档与历史

| 项 | 现状 | 处理 |
|---|---|---|
| `docs/pets/` | 2 文件 604 行，作者指南；仍写「创意工坊投稿」等已删入口 | 删（功能已不存在） |
| `docs/testing/pet-actions-probe.md`、`pet-screenshot-wheel.md` | 宠物功能测试步骤；引用已删的 `pet_actions_probe_main.dart` 与 `guide_sync.py` | 删 |
| `docs/design/pets.md` | 设计历史 | 保留（历史） |

#### C. 上一刀残留（同一文件，建议一起清）

| 项 | 现状 | 处理 |
|---|---|---|
| `WORKSHOP_*` 环境变量 | `env.ts` 4 个声明 + `wrangler.jsonc` 4 个 var；工坊代码已删，无人读取 | 删 |
| `run_worker_first` 的 `/workshop/admin` | 工坊已删 | 删 |

#### D. 风险与边界

- 部署后 `/market/pets*`、`/market/adapters*` 会 404；旧版 App（含宠物/伙伴的包）会失去市场，当前 `simplify/core` 无任何引用。
- 适配表市场服务的是 `companion_adapt.dart` / Live2D 伙伴模型，随伙伴/宠物一起退役；不是 LLM 模型适配。
- R2 里的 `market/_publication-v1/pets.json`、`adapters.json` 与制品不删，留档；代码删除不会清数据。
- 不影响 APK，不需要新包；需要重新部署 Worker 才生效（部署另行确认）。
- 站点首页仍有宠物功能卡片（`site/home/dist/index.html`），是营销文案，另开清理，不在本刀。

#### E. 验收门槛

- `npm run build`、`npm run typecheck` 通过；`npm test` 与基线一致（环境失败除外）。
- 全仓无 `pet-market`/`PET_MARKET`/`/market/pets`/`/market/adapters` 活跃引用（历史台账/设计文档除外）。
- 插件市场 `/market/index.json`、`/market/dsh-go.json`、`/p/*` 不受影响。

#### 执行记录（2026-12-13）

- 用户决定：适配表市场与宠物市场一起删；`docs/pets/` 与 `docs/testing/pet-*` 删；`WORKSHOP_*` 残留一起清；R2 市场数据也删。
- **代码与文档已删**（commit `57dcd6e69`）：`src/pet-*.ts` 5 个模块 + `generated/pet-market-profile.ts`（生成物，未跟踪）、9 个测试 + 2 个 fixture、`build-pet-market-profile.mjs`、`pet-market.md`、`docs/pets/` 2 份、`docs/testing/pet-*` 2 份。
- **接线已清**：`index.ts` 的导入、`/market/pets*` 路由、cron 的 `publishPetMarket`；`build-site.mjs` 的 `writePetMarketProfile`；`env.ts` 的 `PET_MARKET_ENABLED` 与 `WORKSHOP_*`；`wrangler.jsonc` 的 `PET_MARKET_ENABLED`、`WORKSHOP_*`、`/workshop/admin`、cron 注释。
- **验证**：`npm run build` 通过；`npm run typecheck` 通过；`npm test` 246 通过 / 29 失败，失败与退役前完全一致（`conditional-read`/`upload-conditional` 的 Miniflare R2 内存、`stats-script` 缺 `jq`/`gh`），无新增失败；活跃代码中 `pet-market`/`PET_MARKET`/`/market/pets`/`/market/adapters`/`WORKSHOP_` 为 0。
- **未做（需凭据）**：R2 里的宠物/适配表数据未删。本机没有 Cloudflare 凭据（`~/keys` 不存在，环境无 `CF_*`），无法直接操作 R2；需在配置了 `CF_TOKEN_FILE` 的机器上删 `dshgo-dl/market/_publication-v1/{pets,adapters}.json` 与 `market/{pets,adapters}/` 前缀。代码删除不影响已有对象，也不影响插件市场。
- **影响**：不影响 APK，不需要新包；需要重新部署 Worker 后 `/market/pets*`、`/market/adapters*` 才会 404。旧版 App 的宠物市场会失效，当前 `simplify/core` 无消费方。
