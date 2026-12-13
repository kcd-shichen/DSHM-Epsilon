# S3 垫片：CodeBuddy 走 ACP，原生聊天页不动

> 「大简化 → 双引擎设置框架 → 端点枚举 → **S3**」最后一步的设计。
> 端点清单见 `docs/DSH-端点枚举.md`；ACP 预研见 `docs/DSH-CodeBuddy-路线.md` §5.2。
> 本页只写「怎么接」：载体、帧、事件翻译、会话列表、seq、审批。
> 协议形状来自 2026-12-13 本机实测（CodeBuddy 2.189.0，`--auth none`），见 §2。

## 1. 目标与不动的东西

- 原生聊天页、`DshRpc`、`DshMux`、`ChatTranscript` **都不改**。
- 只加一个 `DshCarrier`：`call(endpoint, args)` 与 `openLink()` 的帧翻译成 ACP。
- App 只加一处接线：`activeConnectionProvider` 在选中 CodeBuddy 且引擎在跑时，
  用 `DshClient.withCarrier(CodeBuddyAcpCarrier(...))` 代替 `DshHttpCarrier`。
- 新代码放新包 `packages/dsh_codebuddy`（纯 Dart，不依赖 Flutter），与 `dsh_client` 平级。

## 2. 本机实测（2026-12-13，2.189.0）

启动：`codebuddy --serve --host 127.0.0.1 --port 4611 --auth none`

| 观察 | 结果 |
|---|---|
| `GET /api/v1/auth/status` | `{"authEnabled":false,"authenticated":true}`；**`--auth none` 下 ACP 仍可用**，不需要改启动参数、不需要密码 |
| `POST /api/v1/acp/connect` | 返回 `connectionId`；之后所有请求带 `acp-connection-id` |
| `POST /api/v1/acp` 的响应 | **`text/event-stream`**，不是纯 JSON：先 `:ok`，再 `event: message` + `data:`；响应与通知混在同一条流里 |
| `GET /api/v1/acp` | 观察流；POST 响应本身也是 SSE，两条流都可能带通知，客户端按 JSON-RPC id 关联、按事件去重（Luma 把两条流并进同一个 reader） |
| `initialize` | `protocolVersion:1`；`loadSession:true`；prompt 支持 image / embeddedContext |
| `session/new` | 返回 `{sessionId, models:{availableModels}}`，同时推 `session_info_update` 与 `config_option_update`（`mode`、`model` 的完整目录） |
| `session/load` | 历史回放：`session_info_update`（`historyReplay: start/end`）→ `user_message_chunk` / `agent_message_chunk` → `available_commands_update`；结果里也带 `models` |
| `session/prompt` | 通知：`session_info_update`（agentPhase：idle/preparing/model_requesting）、`usage_update`；结束给 JSON-RPC result 或 error |
| `GET /api/v1/sessions/across-projects` | 返回 `{sessions:[{id,name,createdAt,updatedAt,messageCount,isCurrent,projectId,cwd,status,isPlayground,isUserDefinedTitle}]}`；`updatedAt` 是浮点毫秒，`status` 如 `pending` |
| 错误形状 | `{"jsonrpc":"2.0","id":3,"error":{"code":-32003,"message":"Quota exceeded: 429 …","data":{"statusCode":429,"category":"quota",…}}}` |

**当前阻塞**：本机账号被限流到 **2026-12-14 13:22（UTC+8）**，`session/prompt` 只能拿到 429，
拿不到 assistant chunk。所以：传输与历史可以先做，**真实对话的端到端验证要等限流解除**；
在那之前用假 ACP 服务器测。

## 3. 包结构

```
packages/dsh_codebuddy/
  lib/dsh_codebuddy.dart          # export
  lib/src/acp_transport.dart      # HTTP + SSE + JSON-RPC
  lib/src/acp_session.dart        # initialize / new / load / prompt / cancel / setConfigOption
  lib/src/carrier.dart            # CodeBuddyAcpCarrier implements DshCarrier
  lib/src/link.dart               # CodeBuddyMuxLink implements DshMuxLink
  lib/src/sessions.dart           # 会话列表（REST 或注册表）
  lib/src/translate.dart          # session/update → DSH 事件
  test/...
```

`dsh_codebuddy` 依赖 `dsh_client`（用它的 `DshCarrier` / `DshMuxLink` / 事件常量），
不反向依赖 App。App 的 `pubspec.yaml` 加一行 path 依赖。

## 4. 一元调用映射（Tier 0）

| DSH 端点 | 载体里的做法 |
|---|---|
| `session/list` | `GET /api/v1/sessions/across-projects`（REST，§5.1）映射成 `SessionSummary`；拿不到就退回本地注册表 |
| `session/create` | `session/new`（`cwd`、`mcpServers:[]`）；返回 `sessionId` |
| `session/page` | `session/load`，把回放折成 `records`；`throughSeq` / `beforeSeq` 由本地 seq 决定 |
| `session/prompt` | `session/prompt`（text / image block）；文件走路径提示 |
| `session/cancel` | `session/cancel` |
| `session/modelCatalog` | `session/new` 的 `models.availableModels` + `config_option_update` 的 `configOptions` |
| `session/selectModel` | `session/set_config_option`（`configId: model`） |
| `$events/result` | 审批回包：`{outcome:'selected', optionId}`，JSON-RPC response |
| 其它（Tier 1） | 有 ACP 对应的照上表；没有的返回 `DshRemoteException('unavailable', …)`，UI 按现有错误处理 |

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

`request` 里保留 `toolCall`（title / rawInput / content）与 `options`（optionId / name），
`$events/result` 回包时按 `optionId` 回答；DSH 的 `allow_once` / `allow_session` / `deny`
与 ACP 的 option 用一张固定表映射，未知 option 不猜。

会话状态（运行中/空闲）从 `session_info_update` 的 `agentPhase` 折成
`{"type":"emit","event":"api-session/status","args":[sessionId, running]}`。

### 5.2 `session/follow`

打开时先回一页历史（`session/load`）做 snapshot：

```json
{"type":"snapshot","header":{...},"cursor":<seq>,"records":[{"event":{...}}],
 "hasMore":false,"projections":{...},"assistantStream":{"revision":0}}
```

之后每条 ACP `session/update` 折成一帧：

```json
{"type":"event","event":{"seq":n,"time":<epoch ms>,"type":"...","data":{...}}}
```

流式文本也可以走 `{"type":"assistant-stream","frame":{...}}`，但第一版先攒成完整的
`assistant/message`，少一层状态。

## 6. 事件翻译（ACP → DSH）

| ACP `session/update` | DSH 事件 | 说明 |
|---|---|---|
| `user_message_chunk` | `user/message` | 历史回放时一条一条来；实时按 `messageId` 累积 |
| `agent_message_chunk` | `assistant/message` | 按 `messageId` 累积；结束时补 `usage`（来自 `usage_update`） |
| `agent_thought_chunk` | `assistant/message` 的 reasoning 段 | 与正文同一条消息，分开累积 |
| `tool_call` | `tool/call` | `toolCallId` → `callId`；`rawInput` → `arguments` |
| `tool_call_update` | `tool/result` | `content` / `rawOutput` → 结果；`status` 决定成功/失败 |
| `session_info_update`（title） | `session/title` | |
| `session_info_update`（agentPhase） | `api-session/status`（$events） | 运行中 / 空闲 |
| `config_option_update` | 不进会话日志 | 更新 `session/modelCatalog` 的缓存与当前选择 |
| `available_commands_update` | 不进会话日志 | 给斜杠命令菜单 |
| `usage_update` | 附在 `assistant/message.usage` | |
| `current_mode_update` | `permission/preset` | 权限模式变化 |

`turn/start` / `turn/end` / `step/start` / `step/end` ACP 没有，由载体按 prompt 生命周期补：
第一条 chunk 前发 `turn/start`，response 到达发 `turn/end`（`aborted` 当 cancel）。

## 7. 会话列表与 seq

- **列表**：`GET /api/v1/sessions/across-projects` **已实测可用**（2026-12-13），返回
  `id / name / createdAt / updatedAt / messageCount / projectId / cwd / status`，够拼
  `SessionSummary`；`updatedAt` 是浮点毫秒，要取整。字段不够时再退回本地注册表。
- **seq**：载体自己发号，从 0 开始；`session/page` 的 `throughSeq` / `beforeSeq` 按本地号解释。
  历史回放与实时增量共用一套号，保证 `session/follow` 的连续性检查不报 gap。
- **projections**：`title` 来自 `session_info_update`；`model` 来自 `configOptions`；
  `running` 来自 `agentPhase`；`blank` 看历史里有没有 `user/message`。

## 8. 测试

1. **假 ACP 服务器**（`HttpServer`）：实现 connect / initialize / new / load / prompt / SSE，
   覆盖成功、429、审批请求三条路径；载体对 `DshClient` 的契约测试放 `packages/dsh_codebuddy/test`。
2. **事件翻译单测**：每种 `session/update` 一条，断言折出的 DSH 事件 JSON 能被
   `SessionLogEvent.fromJson` 解出正确的类型与字段。
3. **真机**：限流解除后（2026-12-14 13:22 之后）用 App 选 CodeBuddy，新建会话、发一句话、
   看流式、点一次审批；再验证取消与重连。

## 9. 切片顺序

1. `acp_transport`：connect + initialize + SSE 解析 + JSON-RPC 关联（假服务器测试）。
2. `acp_session`：new / load / prompt / cancel / setConfigOption。
3. `translate`：session/update → DSH 事件（单测）。
4. `carrier` + `link`：`$events`、`session/follow`、Tier 0 一元调用。
5. App 接线：`activeConnectionProvider` 一条分支；CodeBuddy 模式下设置页已按引擎过滤，
   原生聊天页直接复用。
