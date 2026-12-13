# S3 垫片：CodeBuddy 走 `--serve`（ACP 聊天 + REST 功能面 + 自带 Web UI）

> 「大简化 → 双引擎设置框架 → 端点枚举 → **S3**」最后一步的设计。
> 端点清单见 `docs/DSH-端点枚举.md`；协议实测见 `docs/DSH-CodeBuddy-路线.md` §5.2。
> **2026-12-13 定形态**：`codebuddy --serve` 常驻，聊天走 ACP，列表/历史/功能面走 REST，
> 官方 Web UI 可内嵌。CLI 直连（stdio）留作备选，见路线文档 §5.3。
> 本页写「怎么接」：载体、两条流、事件翻译、会话列表、seq、审批。

## 0. 为什么是 serve

判据是「能不能覆盖插件/模组等功能面」。实测（2.189.0）：

| | `--serve`（选定） | CLI 直连（备选） |
|---|---|---|
| 聊天 | ACP（会话、回放、工具调用、审批、模型/权限） | stdio ndjson（整条消息） |
| 插件列表 | `GET /api/v1/plugins` → 已装 mod（版本、状态、市场、路径） | 无结构化接口；`/plugin` 只是当文本交给模型 |
| 插件市场 / 装卸 / 启停 | `/plugins/marketplaces`、`install|uninstall|enable|disable|update` | 无 |
| 模组 HTTP | `/api/v1/mods/http/` | 无 |
| 设置 / 统计 / 终端 / 文件 / git / 定时任务 | REST 全有（`/settings`、`/stats`、`/pty`、`/fs/*`、`/git/*`、`/scheduled-tasks`） | 无 |
| 自带 Web UI | `GET /` 返回完整页面（200 text/html） | 没有 |
| 别人走过 | Luma（Android） | 没有参照 |

另外两条工程理由：

- **原生侧已经写好**：`CodeBuddyController` 现在就会起 `--serve`、挑空闲端口、等 `/api/v1/info` 答版本、
  给日志与启停。CLI 反而要新写一套进程管道与每会话进程生命周期。
- **双引擎对称**：DSH = 常驻 server + RPC；CodeBuddy = 常驻 server + REST/ACP。
  上层 `DshRpc` / `DshMux` / `ChatTranscript` 不动，ACP 只是 carrier 内部的线格式。

## 1. 目标与不动的东西

- 原生聊天页、`DshRpc`、`DshMux`、`ChatTranscript` **都不改**。
- 只加一个 `DshCarrier`：`call(endpoint, args)` 与 `openLink()` 翻成 ACP 请求 / REST 调用。
- App 只加一处接线：`activeConnectionProvider` 在选中 CodeBuddy 时，用
  `DshClient.withCarrier(CodeBuddyCarrier(...))` 代替 `DshHttpCarrier`。
- 新代码放新包 `packages/dsh_codebuddy`（纯 Dart，不依赖 Flutter），与 `dsh_client` 平级。

## 2. 本机实测（2026-12-13，2.189.0）

启动：`codebuddy --serve --host 127.0.0.1 --port <free> --auth none`（现有 `CodeBuddyProcess` 就是这个）。

| 观察 | 结果 |
|---|---|
| 公开接口 | 官方文档（`docs/cn/cli/http-api.md`）分两层：REST 是「无状态、管理操作」；ACP 是「有状态流式、构建完整 Agent 客户端」。`/api/openapi.json` 实测 **132 条路径** |
| 请求头 | 除豁免路径外都要 `X-CodeBuddy-Request: 1`；ACP 另需 `X-CodeBuddy-Web-Ui: 1` 与连接建立后的 `acp-connection-id` |
| 认证 | 默认 `password`（写进 `settings.json`，可 `?password=` 换 Cookie）；`--auth none` 实测可用。现有启动参数就是 `--auth none`（guest 内回环） |
| `POST /api/v1/acp/connect` | 返回 `{connectionId, sessionToken}` |
| `POST /api/v1/acp` | 响应是 **SSE**（`:ok` + `event: message` + `data:`），必须带 `Accept: application/json, text/event-stream` |
| `GET /api/v1/acp` | 观察流，通知也在这里；Luma 把两条流并进一个 reader 按 id 去重 |
| `initialize` | `protocolVersion:1`、`loadSession:true`、prompt 支持 image / embeddedContext |
| `session/new` | 返回 `{sessionId, models:{availableModels:[…]}}`，同时推 `config_option_update`（`mode` 与 `model` 的完整目录）。**`mode` 初值是 `bypassPermissions`**，要审批得显式设 `default` |
| `session/set_config_option` | `{sessionId, configId:"model", value:"fast-model"}` 生效，回新的 `configOptions` |
| `session/prompt` | 端到端跑通：`agent_message_chunk`（`"ok"`）→ `stopReason: end_turn`。**免费模型 `fast-model` 可用**；429 只出在 `deepseek-v4.1-flash` |
| `session/load` | 历史回放：`session_info_update`（`historyReplay: start`）→ `user_message_chunk` / `agent_message_chunk` |
| 列表 | `GET /api/v1/sessions?cwd=*`（`across-projects` 已标废弃），字段 `id/name/cwd/messageCount/createdAt/updatedAt/status` |
| 历史 | `GET /api/v1/sessions/{id}/replay` → `{sessionId, cwd, events:[…]}`，事件就是 **`sessionUpdate`**，与实时同一套形状 |
| 摘要 | `GET /api/v1/sessions/{id}/history` → `requests:[{userInput, finalReply}]`，太粗，只做预览 |
| 插件 | `GET /api/v1/plugins` 返回已装 mod（`productKind:"mod"`、`version`、`status`、`marketplace`、`installedPath`）；`/plugins/marketplaces` 实测 8 个市场 |
| 自带 Web UI | `GET /` → 200 `text/html`（SPA，bundle 里就是 `use-acp-*.js`） |
| 审批回包 | 必须带 `Accept: application/json, text/event-stream`，否则 **406**；成功是 202 + 空 body |
| 非 ASCII | 请求体要按 UTF-8 写（Dart 的 `request.write` 默认 Latin-1，中文 prompt 直接抛 `Invalid argument`） |
| initialize | 每连接一次，且必须先于其它方法：不调就 `-32000 Bad Request: Server not initialized`；transport 已按连接缓存 |
| `session/cancel` | **是通知**（无 id，202 空 body）；当请求发会 `-32601 Method not found`，但那一轮仍会被取消。取消后 prompt 回 `stopReason: "cancelled"`（`_meta` 里 `outcome: CANCELLED`） |
| `session/load` | 结果带 `models` / `modes` / `configOptions` / `multitaskOn`；历史回放是 `historyReplay start` → `user_message_chunk` / `tool_call` / `agent_message_chunk` → `historyReplay end` |
| 配置优先级 | `session/new` 流里的 `config_option_update` 比结果里的 `configOptions` 新，以流为准 |
| 自动更新 | `/api/v1/info` 的 `autoUpdate.state` 实测是 `installing`（`availableVersion 2.191.0`）——**必须设 `DISABLE_AUTOUPDATER=1`**，否则 App 里的引擎会被它自己换掉 |

## 3. 包结构

```
packages/dsh_codebuddy/
  lib/dsh_codebuddy.dart          # export
  lib/src/gateway.dart            # REST：sessions / replay / plugins / info（统一信封 data|error）
  lib/src/acp_transport.dart      # connect + initialize + POST(JSON-RPC over SSE) + 观察流
  lib/src/acp_session.dart        # new / load / prompt / cancel / setConfigOption
  lib/src/carrier.dart            # CodeBuddyCarrier implements DshCarrier
  lib/src/link.dart               # CodeBuddyMuxLink implements DshMuxLink
  lib/src/translate.dart          # sessionUpdate → DSH 事件（历史与实时共用）
  test/...
```

`dsh_codebuddy` 依赖 `dsh_client`（用它的 `DshCarrier` / `DshMuxLink` / 事件常量），不反向依赖 App。
App 的 `pubspec.yaml` 加一行 path 依赖。

## 4. 一元调用映射（Tier 0）

| DSH 端点 | 载体里的做法 |
|---|---|
| `session/list` | `GET /api/v1/sessions?cwd=*` → `SessionSummary`；`updatedAt` 是浮点毫秒，取整 |
| `session/create` | ACP `session/new`（`cwd`、`mcpServers: []`）；返回 `sessionId` 与 `configOptions` |
| `session/page` | `GET /api/v1/sessions/{id}/replay` → `events` 折成 `records`；`throughSeq` / `beforeSeq` 按事件序号（§7） |
| `session/prompt` | ACP `session/prompt`（text / image block）；文件走路径提示 |
| `session/cancel` | ACP `session/cancel` |
| `session/modelCatalog` | `session/new` 的 `models.availableModels`（带 `supportsImages` / `maxInputTokens` / `effortOptions`）+ `config_option_update` |
| `session/selectModel` | ACP `session/set_config_option`（`configId: "model"`） |
| `$events/result` | 审批回包：JSON-RPC response `{outcome:"selected", optionId}`（§5.1） |
| 其它（Tier 1） | 有 REST 对应的照上表；没有的返回 `DshRemoteException('unavailable', …)` |

## 5. 两条流

### 5.1 `$events`

打开时先发一帧：

```json
{"type":"ready","clientId":"<本地 uuid>","host":{"home":"/root"}}
```

之后把 ACP 的 `session/request_permission` 折成：

```json
{"type":"waterfall","event":"approval/request","eventId":"<ACP 请求 id>",
 "agentId":"<sessionId>","request":{...}}
```

`request` 保留 `toolCall`（title / rawInput / content）与 `options`（optionId / name）。
`$events/result` 回包按 `optionId` 回答；DSH 的 `allow_once` / `allow_session` / `deny`
与 ACP 的 option 用固定表映射，未知 option 不猜（`allow_session` 由载体记「本会话已允许的工具」，
后续同类请求直接 allow）。

会话状态从 `session_info_update` 的 `agentPhase`（`preparing` / `model_requesting` / `model_streaming` / `model_done` / `idle`）
折成 `{"type":"emit","event":"api-session/status","args":[sessionId, running]}`。

### 5.2 `session/follow`

打开时先取一页历史（`GET /sessions/{id}/replay`）做 snapshot：

```json
{"type":"snapshot","header":{...},"cursor":<seq>,"records":[{"event":{...}}],
 "hasMore":false,"projections":{...},"assistantStream":{"revision":0}}
```

之后每条 ACP `session/update` 折成一帧：

```json
{"type":"event","event":{"seq":n,"time":<epoch ms>,"type":"...","data":{...}}}
```

第一版把流式文本攒成完整的 `assistant/message`（ACP 的 chunk 只是同一 `messageId` 的增量），
少一层状态；`assistant-stream` 留到需要逐字动画时再接。

## 6. 事件翻译（ACP `sessionUpdate` → DSH）

| ACP | DSH 事件 | 说明 |
|---|---|---|
| `user_message_chunk` | `user/message` | 历史回放一条一条来；实时按 `messageId` 累积 |
| `agent_message_chunk` | `assistant/message` | 按 `messageId` 累积；结束时补 `usage` |
| `agent_thought_chunk` | `assistant/message` 的 reasoning 段 | 与正文同一条消息，分开累积 |
| `tool_call` | `tool/call` | `toolCallId` → `callId`；`rawInput` → `arguments` |
| `tool_call_update` | `tool/result` | `content` / `rawOutput` → 结果；`status` 决定成功/失败 |
| `session_info_update`（title） | `session/title` | 回放里也带标题 |
| `session_info_update`（agentPhase） | `api-session/status`（$events） | 运行中 / 空闲 |
| `config_option_update` | 不进会话日志 | 更新模型/权限缓存与当前选择 |
| `available_commands_update` | 不进会话日志 | 给斜杠命令菜单 |
| `usage_update` | 附在 `assistant/message.usage` | |
| `current_mode_update` | `permission/preset` | 权限模式变化 |

`turn/start` / `turn/end` / `step/*` ACP 没有，由载体按 prompt 生命周期补：
`session/prompt` 发出时 `turn/start`，JSON-RPC result 到达时 `turn/end`（`stopReason: cancelled` → `aborted`）。

实测后定下的四条规则（`packages/dsh_codebuddy/lib/src/translate.dart`）：

- **一个 `messageId` = 一个 step**。ACP 每个模型调用有自己的消息 id（thought 的在
  `_meta["codebuddy.ai/messageId"]`，text 的在顶层 `messageId`），换 id 就换 step。
- **`tool_call` 会来两次**：先一条 `status: in_progress`、`rawInput: {}` 的公告，再来一条带参数的。
  只在「有参数或已终态」时发一次 `tool/call`，避免 UI 出现空调用。
- **`usage_update` 按 `_meta["codebuddy.ai/messageId"]` 挂到对应 assistant 消息**；
  已经在工具调用处 flush 掉的中间消息可能拿不到 usage（可接受）。
- **回放里的 `user_message_chunk` 开新回合**：一条用户消息 = 一个 turn；同一条消息的后续 chunk
  按 `messageId` 续写。实时没有回显，由 App 自己用 `beginTurn(text:)` 补 `user/message`。
- **只有工具调用的 step 不发空消息**：模型这一步没产正文时，不造 `assistant/message`，
  也不发 `step/start`；`tool/call` 的 `step` 仍按调用次序编号。

## 7. 会话列表与 seq

- **列表**：`GET /api/v1/sessions?cwd=*`；`updatedAt` 浮点毫秒取整。字段不够时退回本地注册表。
- **seq**：`replay` 返回的事件数组**下标**就是 seq（只数进日志的事件：user/assistant/tool/title）。
  同一个会话重开后下标不变，分页与连续性检查都不会错位。实时事件接着末尾编号。
- **历史与实时共用翻译器**：`replay` 的 `events` 与 `session/update` 是同一种 `sessionUpdate` 形状，
  §6 那张表只写一遍。
- **projections**：`title` 来自 `session_info_update`；`model` 来自 `configOptions`；
  `running` 来自 `agentPhase`；`blank` 看历史里有没有 `user/message`。

## 8. 原生增量

现有 `CodeBuddyController` 已经够用（起 `--serve`、挑端口、等 `/api/v1/info`、日志、启停）。
这一刀只加两项：

1. **`DISABLE_AUTOUPDATER=1`** 加进启动脚本——实测服务会自己升级到 2.191.0，不能让它换掉 App 里的引擎。
2. 状态里回传 **端口**（已有）与**认证模式**（当前固定 `--auth none`）；Dart 侧据此拼 base URL 与请求头。
   以后要上密码，只改启动脚本与 `status()` 的一个字段，Dart 侧读 `auth` 决定加不加 `Authorization`。

CLI 方案需要的 `cbChat*` 进程管道**不再需要**。

## 8.1 载体的端点面

`allowsEndpoint` 只放行实现过的八个端点；其余在发请求前就以 `METHOD_NOT_ALLOWED` 拒掉，
App 不会为不支持的功能建 UI。`session/modelCatalog` 在没有缓存时开一个空会话读 `models`
（空会话不落盘，实测列表 38 → 38），读完即用，不留在列表里。

## 9. 测试

1. **假网关**（`HttpServer`）：实现 `/api/v1/acp/connect`、`POST /api/v1/acp`（SSE）、`/sessions`、`/replay`，
   覆盖成功、429、审批请求三条路径；载体的契约测试放 `packages/dsh_codebuddy/test`。
2. **事件翻译单测**：每种 `sessionUpdate` 一条，断言折出的 DSH 事件能被 `SessionLogEvent.fromJson` 解出。
3. **seq 单测**：同一段 replay 读两次，序号一致；实时事件接在末尾。
4. **真机**：选 CodeBuddy，新建会话、发一句话（`fast-model`）、看流式、审批允许与拒绝各一次、取消一次；
   杀掉 App 重开，确认列表与历史都在。

## 10. 切片顺序

1. **`acp_transport` + `gateway`：已完成（2026-12-13，`packages/dsh_codebuddy`）**——
   connect、initialize、POST over SSE、JSON-RPC 关联、审批回包、`/sessions`、`/replay`；
   10 条单测（假网关）+ `tool/smoke.dart` 对真实 `--serve` 跑通
   `initialize → session/new → set model/mode → prompt（中文，带一次审批）→ answer/end_turn`，
   并读回 `replay` 7 个事件与 31 条会话。
2. **`acp_session`：已完成（2026-12-13）**——`CodeBuddySession.create/load/prompt/cancel/setModel/setMode`，
   配置与运行态在会话内折叠；15 条单测；`tool/smoke.dart` 对真实 `--serve` 跑通
   `create（26 个模型）→ setModel/setMode → 带审批的一轮（hello / end_turn）→ 第二轮 cancel（cancelled）
   → 新连接 load（4 个历史 chunk）→ replay 11 事件`。
3. **`translate`：已完成（2026-12-13）**——`SessionTranslator`，历史与实时共用；
   25 条单测；真机把一段 11 个 `sessionUpdate` 的回放折成 17 个 DSH 事件
   （`turn/start` 2、`user/message` 2、`assistant/message` 2、`tool/call` 2、`tool/result` 2、`turn/end` 2），
   `SessionLogEvent.fromJson` 全部认得出（unknown=0），`ChatTranscript` 折出 6 条聊天项。
4. **`carrier` + `link`：已完成（2026-12-13）**——`CodeBuddyCarrier` / `_CodeBuddyLink`：
   `$events` 的 ready / waterfall / emit，`session/follow` 的 snapshot + 实时增量，
   Tier 0 八个端点与 `$events/result`。32 条单测（含用真 `DshClient` 驱动的整轮、
   存储会话 follow 的按需加载）；
   `tool/smoke.dart` 用 `DshClient.withCarrier` 对真实 `--serve` 跑通：
   `ready → list(39) → catalog(26) → create → setModel(fast-model) → prompt（审批 Bash）→ completed`
   → `ChatTranscript` 折出 3 项、回答 `hello`，`session/page` 11 个事件、`selectModel` 生效。

   两条与 DSH 不同、必须由载体吸收的语义：
   - **`session/prompt` 立即返回**：DSH 的 prompt 是「接受即返回、事件走 follow」；ACP 的 prompt
     本身就是事件流、跑完整轮才返回。载体接单后立刻回，把 ACP 的更新转发给 follow 订阅者。
   - **新会话权限模式**：`--serve` 给新会话的初值是 `bypassPermissions`，载体在 `session/create`
     后显式设成 `default`（`CodeBuddyCarrier.permissionMode`），否则审批永远不出现。
     已存在的会话保留它自己存的模式。
5. **App 接线：已完成（2026-12-13，`fbb92a855`）**——原生启动脚本加 `DISABLE_AUTOUPDATER=1`；
   `app/pubspec.yaml` 加 path 依赖；新文件 `app/lib/state/codebuddy_client.dart` 的
   `codeBuddyClientProvider`，在 `activeConnectionProvider` 的本机分支按选中引擎二选一。
   loopback 只在引擎运行时连、端口用引擎回报的（`_followPort` 的存储地址随后跟上）；
   另一台机器的地址按存的地址连。聊天页与抽屉的空态改读选中引擎，装好没跑时给「启动引擎」。
   真机验证待复测：`simplify17b-12140126` 已出包并安装（2026-12-14），第一次真机测试的三处已修，
   见交接 `docs/DSH-CodeBuddy-S3-交接-2026-12-13.md` §5.1/§5.2。
6. 功能面（后续）：插件页/市场、统计、终端——先 REST，能复用 App 已有页面的复用，不能的再决定是否内嵌 Web UI。
