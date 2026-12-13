# S3 垫片：CodeBuddy 走 CLI 直连，原生聊天页不动

> 「大简化 → 双引擎设置框架 → 端点枚举 → **S3**」最后一步的设计。
> 端点清单见 `docs/DSH-端点枚举.md`；预研与协议实测见 `docs/DSH-CodeBuddy-路线.md` §5.2。
> **2026-12-13 用户定方向：CLI 直接对话**（`--input-format stream-json`），不走 ACP。
> 本页写「怎么接」：进程、帧、事件翻译、审批、会话列表、seq。
> 协议形状全部来自 2026-12-13 本机实测（CodeBuddy 2.189.0），见 §2。

## 0. 为什么是 CLI，不是 ACP

| | CLI 直连（选定） | ACP over HTTP（弃用） |
|---|---|---|
| 传输 | 进程 stdin/stdout，ndjson 一行一帧 | HTTP + SSE，响应与通知混在同一条流 |
| 认证 | 无（就是本机进程） | 每请求带 `acp-connection-id` |
| 审批 | `control_request` → `control_response{allowed}` | `session/request_permission` → `optionId` |
| 模型 | `control_request{get_available_models}` / `set_model` | `session/set_config_option` |
| 历史 | 读 `~/.codebuddy/projects/<cwd>/<id>.jsonl` | `session/load` 回放 |
| 进程模型 | 一会话一进程，退出即干净 | 一个 server 常驻，多会话共享 |

ACP 版留档在 git 历史（`72a930457` 及之前）；Luma 用的是 ACP（`/tmp/luma/codebuddy_http.py` + `acp.py`），不是我们要的形状。
DSH 自己也不是 ACP：`dsh web` 的 Typert RPC + `/api/remote.mux`；ACP 只是可选的 `@deepseek-ai/dsh-acp-app`。

## 1. 目标与不动的东西

- 原生聊天页、`DshRpc`、`DshMux`、`ChatTranscript` **都不改**。
- 只加一个 `DshCarrier`：`call(endpoint, args)` 与 `openLink()` 的帧翻译成 CLI 进程的 stdin/stdout。
- App 只加一处接线：`activeConnectionProvider` 在选中 CodeBuddy 时，用
  `DshClient.withCarrier(CodeBuddyCliCarrier(...))` 代替 `DshHttpCarrier`。
- 新代码放新包 `packages/dsh_codebuddy`（纯 Dart，不依赖 Flutter），与 `dsh_client` 平级。

## 2. 本机实测（2026-12-13，2.189.0）

启动（长驻、多轮）：

```
codebuddy -p --input-format stream-json --output-format stream-json \
  --model fast-model --permission-mode default [--session-id <uuid>]
```

| 观察 | 结果 |
|---|---|
| 同一进程两轮 | 第一轮「记住 41」→ 第二轮答 `41`；stdin 每行一条 `{"type":"user","message":{"role":"user","content":"…"}}`，每轮以 `result` 收尾，**进程不退出** |
| stdout 事件族 | `system/init`（`session_id` / `cwd` / `tools` / `model` / `permissionMode` / `slash_commands`）、`system/status`、`system/usage_update`、`assistant`、`user`（tool_result）、`control_request`、`result` |
| 审批 | 默认权限下，工具调用前 CLI **主动**在 stdout 发 `control_request`：`{subtype:"can_use_tool", tool_name, input, tool_use_id}`；App 回 `{"type":"control_response","response":{"subtype":"success","request_id":…,"response":{"allowed":true,"updatedInput":{…}}}}` 才执行；拒绝回 `{"allowed":false,"reason":"…"}` |
| 踩过的坑 | 按 ACP 习惯回 `{"behavior":"allow"}` 会被当成拒绝（工具结果 `Permission denied by SDK`）——字段是 `allowed`，不是 `behavior` |
| 模型目录 | `control_request{subtype:"get_available_models"}` → `{"availableModels":[{modelId,name}]}`，实测 23 个 |
| 切模型 | `control_request{subtype:"set_model", session_id, model}`；还没开会话时报 `Session not found: current`，要先有 `system/init` |
| 切权限 | `control_request{subtype:"set_permission_mode", mode}` |
| 取消 | `control_request{subtype:"interrupt", session_id, reason}`；`control_response` 只是 ACK，终态看本轮的 `result` |
| 免费模型 | `--model fast-model` 实测 `result success`、`total_cost_usd: 0`；`hy3` / `hy4-preview` 在目录里但报 `400 model [...] service info not found`（该账号用不了）。**429 只发生在 `deepseek-v4.1-flash` 这个免费模型上，不是账号限流** |
| 会话落盘 | `~/.codebuddy/projects/<cwd 转义>/<sessionId>.jsonl`；转义 = 去掉开头 `/`、`/` 换 `-`（`/root/workspace` → `root-workspace`）。guest 里 `HOME=$rootfs/root` |
| 落盘行型 | `message`（role + content：`input_text` / `output_text` / `image_blob_ref`）、`reasoning`（`rawContent[].reasoning_text`）、`function_call`（`name` / `callId` / `arguments` 是 JSON 字符串）、`function_call_result`（`name` / `callId` / `status` / `output`）、`ai-title`（`aiTitle`）、`summary`、`session-meta`、`context-usage` |
| 历史回放 | CLI 本身不回放历史；`--resume <id>` 只续上下文。历史由 App 读 jsonl（§7） |
| 附件 | stdin 的 content 支持 `{"type":"image","source":{"type":"base64","media_type":…,"data":…}}` |

## 3. 包结构

```
packages/dsh_codebuddy/
  lib/dsh_codebuddy.dart          # export
  lib/src/cli_process.dart        # 进程抽象（native 通道的薄壳，测试可换假进程）
  lib/src/cli_session.dart        # 一个会话的 turn 状态机：send / interrupt / approve
  lib/src/carrier.dart            # CodeBuddyCliCarrier implements DshCarrier
  lib/src/link.dart               # CodeBuddyMuxLink implements DshMuxLink
  lib/src/sessions.dart           # 读 jsonl：列表、标题、历史页
  lib/src/translate.dart          # CLI 事件 → DSH 事件
  test/...
```

`dsh_codebuddy` 依赖 `dsh_client`（用它的 `DshCarrier` / `DshMuxLink` / 事件常量），不反向依赖 App。
App 的 `pubspec.yaml` 加一行 path 依赖。

进程不直接由 Dart 起：走 `dsh/runtime` 通道的新方法（§8），与 `dsh web` 共用同一份 proot 启动前缀，
这样两个引擎看到同一个 rootfs、同一套挂载与环境。

## 4. 一元调用映射（Tier 0）

| DSH 端点 | 载体里的做法 |
|---|---|
| `session/list` | 原生 `cbSessions` 扫 `~/.codebuddy/projects`，每条取 `ai-title` / `session-meta` / 首末时间；映射成 `SessionSummary` |
| `session/create` | 起进程：`--session-id <新 uuid>`（App 生成），等 `system/init` 拿 `session_id` |
| `session/page` | 读 jsonl 折成 `records`；`throughSeq` / `beforeSeq` 按行号（§7） |
| `session/prompt` | 往 stdin 写一条 `user` 帧（text / image block）；`_meta` 带 `conversationRequestId` 便于关联 |
| `session/cancel` | `control_request{subtype:"interrupt"}` |
| `session/modelCatalog` | `control_request{subtype:"get_available_models"}`，缓存到进程生命周期结束 |
| `session/selectModel` | `control_request{subtype:"set_model"}`；成功后本地记住，下一次 `session/create` 用 `--model` 带上 |
| `$events/result` | 审批回包：`control_response{allowed, updatedInput|reason}`（§5.1） |
| 其它（Tier 1） | 有对应的照上表；没有的返回 `DshRemoteException('unavailable', …)`，UI 按现有错误处理 |

## 5. 两条流

### 5.1 `$events`

打开时先发一帧：

```json
{"type":"ready","clientId":"<本地 uuid>","host":{"home":"/root"}}
```

之后把 CLI 的 `control_request{can_use_tool}` 折成：

```json
{"type":"waterfall","event":"approval/request","eventId":"<control_request 的 request_id>",
 "agentId":"<sessionId>","request":{"toolName":"Bash","input":{...},"toolUseId":"..."}}
```

`$events/result` 回包时按 `eventId` 找挂起的请求，写一条
`{"allowed":true,"updatedInput":{...}}` 或 `{"allowed":false,"reason":"..."}`。
DSH 的 `allow_once` / `allow_session` / `deny` 映射：前两者都是 `allowed:true`（CLI 没有 session 级记忆，
由载体自己记「本会话已允许的工具」并在后续请求上直接 allow），`deny` 带 reason。

会话状态从 turn 状态机推：发 prompt → `api-session/status` running；`result` → idle。

### 5.2 `session/follow`

打开时先回一页历史（读 jsonl）做 snapshot：

```json
{"type":"snapshot","header":{...},"cursor":<seq>,"records":[{"event":{...}}],
 "hasMore":false,"projections":{...},"assistantStream":{"revision":0}}
```

之后每条 CLI stdout 事件折成一帧：

```json
{"type":"event","event":{"seq":n,"time":<epoch ms>,"type":"...","data":{...}}}
```

第一版把流式文本攒成完整的 `assistant/message`（CLI 的 `assistant` 事件本身就是整条消息，
不是 token 增量），少一层状态。

## 6. 事件翻译（CLI → DSH）

| CLI stdout | DSH 事件 | 说明 |
|---|---|---|
| `system/init` | 不进会话日志 | 记 `session_id` / `model` / `cwd` / `tools` / `slash_commands` |
| `assistant`，content `text` | `assistant/message` | `message.id` 去重 |
| `assistant`，content `thinking` | `assistant/message` 的 reasoning 段 | 与正文同一条消息，分开累积 |
| `assistant`，content `tool_use` | `tool/call` | `callId = id`，`arguments = input` |
| `user`，content `tool_result` | `tool/result` | `callId = tool_use_id`，`is_error` 决定成功/失败 |
| `system/usage_update` | 附在 `assistant/message.usage` | `_meta` 里还有 `contextUsed` / `usageByCategory` |
| `system/task_started|progress|updated|notification` | 后台任务行（Tier 1） | `task_type` 区分 Bash / Agent / Workflow |
| `result` | `turn/end` | `subtype: success` / `error_during_execution`；`usage` 为会话累计 |
| `control_request{can_use_tool}` | `$events` 的 `approval/request` | 不进会话日志 |
| `control_response` | 不进会话日志 | 内部 ACK |
| `system/status` | 不进会话日志 | 心跳 |

`turn/start` / `turn/end` / `step/*` CLI 没有，由载体按 prompt 生命周期补：
写 stdin 时发 `turn/start`，`result` 到达发 `turn/end`（`error_during_execution` + 用户取消 → `aborted`）。

## 7. 会话列表与 seq

- **列表**：原生扫 `~/.codebuddy/projects/*/*.jsonl`。每个文件取：`session-meta` 的 cwd/sessionId、
  `ai-title` 的 `aiTitle`（没有就取第一条 user 文本截断）、首末 `timestamp`、`message` 行计数。
  `updatedAt` 用文件 mtime，取整毫秒。
- **seq**：**jsonl 的行号**（只数会进日志的行：`message` / `reasoning` / `function_call` / `function_call_result`）。
  行号在文件里天然稳定，App 重启后同一个会话的 seq 不变，`session/page` 的分页与
  `session/follow` 的连续性检查都不会因为重开而对不上。
- **实时增量**：进程活着时，CLI 事件在内存里追加，seq 接着文件末尾往下发；进程退出后再打开，
  以文件为准重算（两条路径产出的记录形状一致，因为落盘的就是同一批事件）。
- **projections**：`title` 来自 `ai-title`；`model` 来自 `system/init` 或 `set_model` 的回包；
  `running` 来自 turn 状态机；`blank` 看有没有 user 行。

## 8. 原生增量（`dsh/runtime`）

现有 `CodeBuddyController` 管的是 `--serve` 那个 server。CLI 模式不需要它常驻，
但**启动前缀要复用**（`CodeBuddyProcess` 已经会把 proot / tawcroot / binds / `env -i` 拼好，
只换末尾脚本），所以新加一个聊天进程管理器，与 server 那个并列：

| 方法 | 作用 |
|---|---|
| `cbChatStart {cwd, sessionId?, model?, permissionMode?}` | 起 `codebuddy -p --input-format stream-json …`；`system/init` 到了才回 `{sessionId}` |
| `cbChatSend {frame}` | 往 stdin 写一行（App 侧组好 user 帧） |
| `cbChatControl {frame}` | 写一行 `control_request` / `control_response`（interrupt、审批） |
| `cbChatStop {}` | 关 stdin，等退出；超时再 kill |
| `cbSessions {}` | 扫 `~/.codebuddy/projects`，返回列表 |
| `cbHistory {sessionId, cwd, fromSeq?, limit?}` | 读 jsonl 的一段行 |

事件仍走 `dsh/runtime/codebuddy`，新增两种：

```json
{"type":"chat","event":{...}}      // stdout 的一行，已 JSON 解析
{"type":"chatExit","code":0}
```

设置页的「启动 / 停止」在 CLI 模式下没有常驻对象：保留「版本 / 安装状态」，启停降级为
「自检」（跑一次 `codebuddy --version`）。这条要在设置页那一刀里一起改，否则按钮点了没反应。

## 9. 测试

1. **假 CLI 进程**（`Process.start` 跑一个 echo 脚本，或直接注入 `CliProcess` 的假实现）：
   覆盖 init → assistant → control_request → result 的正常轮、`error_during_execution`、进程中途退出。
2. **事件翻译单测**：每种 CLI 事件一条，断言折出的 DSH 事件 JSON 能被 `SessionLogEvent.fromJson`
   解出正确的类型与字段。
3. **jsonl 读取单测**：用本机真实会话文件的裁剪样本（去掉隐私内容），断言列表、标题、seq 稳定。
4. **真机**：选 CodeBuddy，新建会话、发一句话、看回复、点一次审批（允许 + 拒绝各一次）、取消一次；
   杀掉 App 重开，确认会话列表与历史都在。

## 10. 切片顺序

1. `cli_process` + 原生 `cbChat*`：起进程、写一行、读一行、退出（假进程测试）。
2. `cli_session`：init / send / result 的 turn 状态机；`interrupt`。
3. `translate`：CLI 事件 → DSH 事件（单测）。
4. `sessions`：jsonl 列表与历史页（原生 `cbSessions` / `cbHistory`）。
5. `carrier` + `link`：`$events`、`session/follow`、Tier 0 一元调用、审批回包。
6. App 接线：`activeConnectionProvider` 一条分支；CodeBuddy 模式下设置页的启停语义（§8 末）。
