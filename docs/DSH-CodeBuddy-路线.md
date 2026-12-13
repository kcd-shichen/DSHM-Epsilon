# CodeBuddy 引擎：路线、已定顺序与原始记录

> **这份文档为什么存在**：2026-12-13 的一个新会话把 S3 当成 R7 之后的下一件，从头重推了一遍方案。
> 原因是 2026-12-04 23:02 定下的顺序没有进任何交接。把这条线固定在这里，后续会话先读这一份。
> 位置：仓库 `docs/DSH-CodeBuddy-路线.md`；总索引 `/sdcard/DSHAE/docs/索引.md`。

## 0. 一句话现状（2026-12-13）

S1 本机引擎和 R7 已完成并真机验收；简化线 2026-12-13 收口（`simplify16` 验收）；
**双引擎设置框架 2026-12-13 已完成三片**（作用域、hub、全部功能）；**端点枚举已产出**
（`docs/DSH-端点枚举.md`：Tier 0 八端点 + `$events`，及 S3 的缺口清单）；**S3 五片已落地**
（`packages/dsh_codebuddy` 四片 + App 接线 `fbb92a855`，`docs/DSH-S3-垫片.md` §10），
**待出包真机验收**。
2026-12-13 用户定形态：**`--serve` 常驻 + ACP 聊天 + REST 功能面 + 自带 Web UI**（§5.2）。
判据是功能面覆盖：CLI 直连没有插件/模组/终端/统计的结构化接口，见 §5.3 与 S3 文档 §0。
交接：`/sdcard/DSHAE/docs/DSH-CodeBuddy-S3-交接-2026-12-13.md`。

## 1. 已定顺序（不再反复）

**大简化 → 双引擎设置框架 → 端点枚举 → S3**

- 定于 2026-12-04 23:02（R7 验收后 1 小时 19 分）。
- 理由（原话三条）：
  1. 大简化会直接删掉双引擎矩阵里的一大半格子；先枚举等于给马上要删的功能做端点表。
  2. 大简化决定设置页的结构；删完 AI/能力/主机之外的分组才定型，双引擎边界才有地方落。
  3. 端点枚举的成本和 UI 无关；S3 的垫片只关心聊天协议（会话、消息、流、文件、审批），不关心设置页怎么分组。
- 另有一条纠正：简化对构建时间帮助很小；收益在维护面、同步冲突面、决策面和安装包资源。不要为了「编得快」做。

## 2. 时间线（精确到分钟，带出处）

| 时间 | 事情 | 证据 |
|---|---|---|
| 12-04 19:30 | R7 文案提交 `de477b68c` | `git log -1 de477b68c` |
| 12-04 21:43 | R7 真机验收，包 `12042029` | `docs/DSH-LSP-交接.md` §9 |
| 12-04 22:59 | 用户问「先枚举端点还是先大简化」，并提出设置页两种做法 | 会话 `root-workspace/01a240cd-…jsonl` 第 639 行 |
| 12-04 23:02 | 回答把顺序定为「大简化 → 双引擎设置框架 → 端点枚举 → S3」 | 同一会话第 694 行 |
| 12-04 23:18 | 简化第一笔 `61bd1fd4f`（大简化清单），`simplify/core` 从 `de477b68c` 拉出 | `git reflog show simplify/core` |
| 12-04 23:45 | `548f1c5b0` 移除社区与论坛 | `git log` |
| 12-05 → 12-13 | 简化 16 轮，组 1–7 全部验收 | `docs/removed-features.md` §4 |
| 12-13 14:13 | `simplify16-12131224` 安装并验收 | 交接 12-13 §0 |

## 3. 双引擎设置框架：当时定的做法

**结论：整块替换，不做逐项开关。**

- **通用层（永远都在）**：外观、界面、通知、语音（保留输入/朗读）、性能、后台、系统权限、隐私、终端、引擎启停、关于。
- **引擎层（按选中引擎整块换）**：模型、权限、个性化、回复偏好、预设；手机操控、联网搜索、插件；引擎参数（子代理/循环/shell/插件清单）。
- **实现**：页面/条目上加声明式 `engineScope: common | dsh | codebuddy`；hub 与搜索按作用域过滤；注册表只有一份，不复制 UI。
- **会话「全部功能」同一套**：DSH 一份目录；CodeBuddy 一份小目录（对话详情、产出文件、导出、终端等它能支撑的），不支持的条目**不出现**，不是灰掉。

**进度（2026-12-13，框架三片已落地）**：

- 第一片（`1b2457335`）：`EngineScope { common, dsh, codebuddy }`、页面/行归属、链式继承、
  搜索按选中引擎过滤；`engine_scope_test.dart` 8 条通过。
- 引擎层已标 dsh 的页面：模型、权限、个性化、回复偏好、预设；手机操控及其子页；联网搜索、图像与视频、插件；
  引擎参数、子代理、循环、shell、插件清单；账户。
- 第二片（`7793b060d`）：hub 的引擎层整块换。选中 CodeBuddy 时 AI、能力两组不出现，
  主机组只去掉引擎参数行；外观、通用、帮助与关于、Epsilon 特性常驻。`settings_hub_engine_test.dart` 2 条通过。
- 第三片（`9ed853de2`）：全部功能 的目录按引擎过滤。选中 CodeBuddy 时只留设置一组
  （「全部设置」仍进引擎感知的 hub 与搜索）；不支持的条目不出现在列表里。
- 顺手修了两条既有红（`c2d2b14a5`）：Epsilon 组进 hub 后几何测试仍按六组量；背景引导的厂商箭头
  已随 `88e3ae2e4` 删除，测试还在找它。
- `flutter analyze` 0 error / 14 info（基线）；settings 批次 95 条、features_pages 12 条非 golden 通过
  （golden 在本机是字体基线红，见 12-13 交接 §0）。
- 框架到此完成。留给 S3 的两件事：CodeBuddy 自己的设置页（模型读 CLI 的 `get_available_models`，
  权限读 `set_permission_mode`，见 5.3）
  与它的「全部功能」小目录——两者都要先有 ACP 客户端/原生会话，不属于框架的过滤层。

## 4. 现在代码到哪了（2026-12-13 核对）

- CodeBuddy 能起：`CodeBuddyProcess` / `CodeBuddyController` / `CodeBuddyService`，`codebuddy --serve`，端口 4599 起顺延，`/api/v1/info` 探活。
- 能聊，但只在它自己的网页里：`app/lib/ui/web/codebuddy_web_screen.dart`（首页 › 网页）。
- 原生聊天页不认识它，四处注释：
  - `app/lib/state/engine_control.dart:51`
  - `app/lib/ui/chat/chat_screen.dart:1624`
  - `app/lib/ui/shell/sessions_drawer.dart:801`
  - `app/lib/ui/engine/engine_screen.dart:742`
- 两个 npm 包共用启动组装与 mounts：`c441a0c63`。
- S3 的落点已经存在：`packages/dsh_client/lib/src/carrier.dart` 的 `DshCarrier` 是可插拔传输（`call` + `openLink`），`package:dsh_remote` 已经用这个缝做过加密隧道。垫片可以只写一个 carrier，UI 不动。

## 5. 预研记录（端点枚举与 S3 用，不是现在的任务）

> 2026-12-13 先读了 CodeBuddy 2.189.0 包内实现；同日用户给了 **Luma**（一个在 Android 上跑 CodeBuddy 的 App）作参照，
> 纠正了前一版「stream-json 是唯一入口」的结论。**以本节为准。**

### 5.1 REST 会话 API 不能跑对话

`dist-server/codebuddy.js` 的 `SessionController`（前缀 `api/v1/sessions`）只有：

```
GET  live / across-projects / workspaces / pins
PUT  pins
DELETE :id
POST :id/rename
GET  :id/history / :id/replay
POST :id/reply
```

没有 create，没有 prompt。`replySession` 第一句就限制：

```js
if (!canDeliverFollowReply(liveSession, id)) return 409 SESSION_FOLLOW_NOT_LIVE
```

它只给「当前正在网页里跑的那一个会话」补一句话。`/api/v1/tasks` 是定时任务模板。
**这一层不能当对话协议用。**

### 5.2 选定形态：`--serve` 常驻 + ACP 聊天 + REST 功能面

`codebuddy --serve` 自带 ACP，Luma 走的就是这条。2026-12-13 定为我们的形态
（理由与功能面对照见 `docs/DSH-S3-垫片.md` §0）：

- 启动（Luma 的 `codebuddy_owner.py`）：
  ```
  codebuddy --serve --host 127.0.0.1 --port <free> --auth password
  env: CODEBUDDY_GATEWAY_AUTH=password
       CODEBUDDY_GATEWAY_PASSWORD=<随机 token>
       SERVER__HOST=127.0.0.1
       DISABLE_AUTOUPDATER=1
  ```
- 请求头：`Authorization: Bearer <token>`、`X-CodeBuddy-Request: 1`、`X-CodeBuddy-Web-Ui: 1`、
  以及连接建立后的 `acp-connection-id: <id>`
- 路由（Luma 的 `codebuddy_http.py`）：
  | 方法 | 路径 | 用途 |
  |---|---|---|
  | GET | `/api/v1/auth/status` | 确认 `authEnabled: true`，否则拒绝连接 |
  | POST | `/api/v1/acp/connect` | 取 `connectionId` |
  | GET | `/api/v1/acp` | SSE 通知流（`session/update` 等） |
  | POST | `/api/v1/acp` | JSON-RPC 请求/响应 |
  | DELETE | `/api/v1/acp` | 关闭观察连接 |
- ACP 方法（Luma 的 `acp.py`）：
  `initialize`（`protocolVersion: 1`）、`session/new`、`session/load`（没有 loadSession 时用 `session/resume`）、
  `session/prompt`（`prompt` 是 text/image block 数组）、`session/cancel`、`session/set_config_option`
- 通知：`session/update`，含 `agent_message_chunk` / `agent_thought_chunk` / `user_message_chunk`、
  工具调用更新、`config_option_update` 等
- 审批：Agent 发 `session/request_permission` 请求，客户端回 JSON-RPC response，带 `optionId`
  （选项来自请求里的 `options`，Luma 另加一个「取消」）
- 会话恢复：`session/load` 带 `sessionId`；`session/new` 返回 `sessionId` 与 `configOptions`
- 模型 / 思考强度 / 权限模式：`configOptions` 目录 + `session/set_config_option`；启动参数 `--permission-mode` / `--effort` 只是初值
- 最低版本：Luma 要求 **2.180.0**（本机 2.189.0 满足）

**本机实测（2026-12-13，CodeBuddy 2.189.0）**：

> 追加（同日，`--auth none`）：`auth/status` 返回 `authEnabled:false` 但 ACP 照常可用，
> **不需要改启动参数、不需要密码**；`POST /api/v1/acp` 的响应是 SSE（`:ok` + `event: message`）；
> `session/load` 有 `historyReplay` 回放。
>
> **更正（同日，用户指出）**：429 只发生在 `deepseek-v4.1-flash` 这个免费模型上，**不是账号限流**。
> `--model fast-model` 实测可用（`result success`、`total_cost_usd: 0`）；
> `hy3` / `hy4-preview` 列在目录里但报 `400 model [...] service info not found`（该账号用不了）。

- `GET /api/v1/auth/status` → `{"authEnabled":true,"authenticated":true}`
- `POST /api/v1/acp/connect` → `{"connectionId":"…","sessionToken":"…"}`
- `POST /api/v1/acp` 的 `initialize` 必须带 `Accept: application/json, text/event-stream`，否则
  `-32000 Not Acceptable: Client must accept both application/json and text/event-stream`
- `session/new` 必须在**同一条 connection** 上先 `initialize`，否则 `-32000 Bad Request: Server not initialized`
- `session/new` 返回 `{sessionId, models:{availableModels:[…]}}`，同时推 `session/update`：
  `session_info_update`、`config_option_update`（`mode` 与 `model` 的完整目录）、`available_commands_update`
- 也就是说：**不用另起进程、不用 stream-json，现有 `--serve` 就能跑完整对话**

### 5.3 CLI 直连（备选，未采用）

```
codebuddy -p --input-format stream-json --output-format stream-json \
  --model fast-model --permission-mode default [--session-id <uuid>]
```

用户偏好：DSH 和 CodeBuddy 都是「直接对话」，不要中间再套一层协议。本机实测（2.189.0）：

| 观察 | 结果 |
|---|---|
| 同一进程两轮 | 第一轮「记住 41」→ 第二轮答 `41`；stdin 每行一条 `{"type":"user","message":{"role":"user","content":"…"}}`，每轮以 `result` 收尾，进程不退出 |
| 事件族 | `system/init`（`session_id` / `cwd` / `tools` / `model` / `permissionMode` / `slash_commands`）、`system/status`、`system/usage_update`、`assistant`、`user`（tool_result）、`control_request`、`result` |
| 审批 | 默认权限下 CLI 主动发 `control_request{subtype:"can_use_tool", tool_name, input, tool_use_id}`；回 `{"type":"control_response","response":{"subtype":"success","request_id":…,"response":{"allowed":true,"updatedInput":{…}}}}` 才执行；拒绝回 `{"allowed":false,"reason":…}` |
| 踩过的坑 | 按 ACP 习惯回 `{"behavior":"allow"}` 会被当成拒绝（`Permission denied by SDK`）；字段是 `allowed` |
| 模型目录 / 切换 | `control_request{get_available_models}` → `availableModels[{modelId,name}]`（23 个）；`control_request{set_model, session_id, model}` |
| 取消 | `control_request{interrupt, session_id, reason}`；`control_response` 只是 ACK |
| 历史 | CLI 不回放；`--resume` 只续上下文。读 `~/.codebuddy/projects/<cwd 转义>/<id>.jsonl`（`message` / `reasoning` / `function_call` / `function_call_result` / `ai-title`） |
| 附件 | stdin content 支持 base64 image block |

代价：要自己管子进程与 stdin（原生加一组 `cbChat*` 方法，复用 `dsh web` 的 proot 启动前缀）。
好处：没有端口、没有 token、没有 SSE；审批就是一问一答；一会话一进程，退出即干净。

**未采用**（2026-12-13）：功能面为零——插件列表、市场、装卸、模组、终端、文件、git、统计、
定时任务在 CLI 上都没有结构化接口（`/plugin` 只是当文本交给模型）；也没有自带 Web UI。
与 DSH 的「常驻 server + 客户端协议」形状也不同。留档备查。

### 5.4 Luma 参照

- 仓库：<https://github.com/modao7067/luma>（GPL-3.0，Android + Kotlin + PRoot Debian，支持 CodeBuddy 等多家 CLI）
- 最值得照抄的四份（`apps/gui/app/src/main/assets/cli_bridge/luma_cli/`）：
  | 文件 | 内容 |
  |---|---|
  | `codebuddy_http.py` | HTTP/SSE 传输、认证头、连接恢复 |
  | `codebuddy_owner.py` | 启动 `--serve`、随机端口与密码、进程回收 |
  | `acp.py` | ACP 通用层：new/load/prompt/cancel、request_permission、set_config_option |
  | `codebuddy.py` | CodeBuddy 适配：事件 → 对话行、子代理、用量、命令 |
- 会话入口：`apps/gui/app/src/main/java/io/github/modao7067/luma/gui/session/SessionController.kt`
- 它把 ACP 的 `agent_message_chunk` 等事件折成 UI 行；审批用 `optionId` 回包；这与我们原生聊天页要的东西一一对应。

### 5.5 端点枚举（已产出）与 S3

- **产出**：`docs/DSH-端点枚举.md`。109 个静态端点按前缀分组；聊天最小集定为
  **Tier 0 八端点**（`session/list`、`create`、`page`、`follow`、`prompt`、`cancel`、
  `modelCatalog`、`selectModel`）**+ `$events` / `$events/result`**；其余分 Tier 1（聊天周边）
  与 Tier 2（设置/插件/终端等功能面）。
- 缺口清单见该文档 §6：会话列表、seq、事件翻译、审批 optionId、configOptions、附件、标题。
- **S3 的设计**：`docs/DSH-S3-垫片.md`（载体、两条流、事件翻译表、切片顺序），按 **5.2 的 serve 形态** 写。
- S3 的垫片映射：
- `session/create` → ACP `session/new`；`session/prompt` → `session/prompt`；`session/cancel` → `session/cancel`；
  `$events` → `session/request_permission`；`session/list` → `GET /api/v1/sessions?cwd=*`；
  `session/page` → `GET /api/v1/sessions/{id}/replay`（事件就是 `sessionUpdate`，与实时共用翻译器）。
- 服务放 guest（与 `dsh web` 同一启动前缀，路径和挂载一致）；启动加 `DISABLE_AUTOUPDATER=1`。

## 6. 原始材料在哪

- **恢复的会话（2026-12-02 导出，13 MB）**：`/storage/emulated/0/DSHAE/恢复的会话/`
  - `按时间排序/`：01–09，文件名带日期与首句。
  - `dshgo-ACP-01a232c3.jsonl`：ACP 那段对话。
  - `01a23463-…jsonl`、`session-77466c33-…jsonl`：大删除事件当天的两个会话。
- **12-04 22:59 / 23:02 的原文**：`/root/.codebuddy/projects/root-workspace/01a240cd-7b61-7347-b890-d0b360c6ec55.jsonl`
  - 第 639 行 = 用户消息（22:59:29）
  - 第 694 行 = 回答（23:02:04）
  - 行号按 2026-12-13 的文件内容；每行一条 JSON，用 `sed -n '639p'` 或 `python3` 读。
- **本工作区的会话**：`/root/.codebuddy/projects/sdcard-DSHAE/*.jsonl`。
- **DSH 引擎自己的会话**：`/root/.dsh/sessions/--sdcard-DSHAE--/session-*/session.v4.jsonl.zstd`（zstd 压缩）。

## 7. 引用关系

- 总索引：`/sdcard/DSHAE/docs/索引.md`（A 简化线 / B 防护线 / C 同步线 / D CodeBuddy 线）。
- 防护线交接：`docs/DSH-LSP-交接.md` §9（2026-12-04 23:02 修订块）。
- 工作文档：`docs/工作文档.md` 线状态表。
- 简化台账：`docs/removed-features.md`。
- 最新过程交接：`/sdcard/DSHAE/docs/DSH-交接-2026-12-13.md`。
