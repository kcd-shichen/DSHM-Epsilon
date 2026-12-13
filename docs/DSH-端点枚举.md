# DSH 端点枚举（S3 垫片的输入）

> 「大简化 → 双引擎设置框架 → **端点枚举** → S3」第三步的产出。
> 目的：S3 的垫片只关心聊天协议。先把 App 真正调用的 DSH 端点固定下来，再谈 ACP 怎么接。
> 行号按 2026-12-13 的 `simplify/core`（`788eca410`）；复核方法见 §8。

## 0. 结论

- 客户端包（`packages/dsh_client/lib/src`）里能数出 **109 个静态 Typert 端点**，另有动态拼接的
  `$_path/...` 与 HTTP 路由（`session/uploadFileBinary`、`session.export`、`/dsh-go/v1/...`）。
- 聊天跑起来的最小集（**Tier 0**）：**8 个端点 + `$events` / `$events/result`**，见 §2。
- 聊天周边（**Tier 1**）：历史分页、附件、命令、文件、子代理、跨会话状态，见 §3。
- 设置 / 插件 / 终端 / 计划任务等功能面（**Tier 2**）：CodeBuddy 暂无对应，先不接，见 §4。
- 简化后已无调用的组：companion、DSBot、Cordis、思维翻译、客户端清单、消息反馈，见 §5。
- 难点不在端点名，而在**会话列表**与**事件翻译**，见 §6。

## 1. 线格式（从客户端代码读出）

- 一元调用：`POST /api/<namespace>/<method>`，信封 `{ok: true, value?}` /
  `{ok: false, error: {code, message, details}}`。端点名就是 `<namespace>/<method>`，`$events` 是字面量。
- 流：`/api/remote.mux`，帧 `open / item / end / error / cancel`。每一代连接先开 `$events`，
  `ready` 帧带 `clientId`；`$events/result` 的回包要带这个 `clientId`。
- 载体：`DshHttpCarrier`（本机 / SSH 隧道）与 `package:dsh_remote`（加密中继）。
  S3 加第三个载体：ACP。**UI、`DshRpc`、`DshMux` 都不动**，只实现一个 `DshCarrier`，
  把 `call(endpoint, args)` 与 `openLink()` 的帧翻译成 ACP 请求/通知。

## 2. Tier 0：八端点 + `$events`

| # | 端点 | App 用在哪 | 作用 | ACP 对应 | 缺口 |
|---|---|---|---|---|---|
| 1 | `session/list` | `app/lib/state/sessions_state.dart:279` | 会话列表 | REST `GET /api/v1/sessions/across-projects`（2026-12-13 实测返回 `id / name / createdAt / updatedAt / messageCount / projectId / cwd / status`） | 摘要映射成 `SessionSummary`；`updatedAt` 是浮点毫秒，要取整 |
| 2 | `session/create` | `sessions_state.dart:618` → `workspaces_state.dart:554` | 新建会话 | `session/new` | `workspaceId` / `cwd` / `agentPreset` 无对应字段；用 CodeBuddy 自己的工作目录 |
| 3 | `session/page` | `app/lib/state/chat_state.dart:2099` | 历史窗口 | `session/load` / `session/resume` 返回的历史 + `session/update` | ACP 是消息，DSH 要 `SessionLogEvent` 且带 `seq`；`seq` 只能本地编号，`throughSeq` / `beforeSeq` 的语义要自洽 |
| 4 | `session/follow` | `chat_state.dart:806` | 实时流（先 snapshot，再增量） | SSE `session/update` | **最大的一块**：把 `agent_message_chunk` 等折成 `turn/start`、`step/start`、`assistant/message`、`tool/call`、`tool/result`、`turn/end` |
| 5 | `session/prompt` | `chat_state.dart:1565` | 发消息 | `session/prompt`（text / image block） | 文件 receipt 没有 ACP 对应；走 App 已有的「工作区路径提示」分支（`chat_state.dart:1564`） |
| 6 | `session/cancel` | `chat_state.dart:1670` | 停止本轮 | `session/cancel` | 无 |
| 7 | `session/modelCatalog` | `app/lib/state/models_state.dart:37` | 模型目录 | `session/new` 的 `models.availableModels` 与 `config_option_update` | `configOptions` → `ModelCatalog`（provider / model / effort）的映射 |
| 8 | `session/selectModel` | `chat_state.dart:2002` | 切模型 | `session/set_config_option` | 按 `configId`；每会话一份，不是全局默认 |
| + | `$events` | `app/lib/state/commands_state.dart:278`、`features_state.dart:13` 等 | 审批 / 提问 / 会话状态 | `session/request_permission` 等 ACP 请求 | 折成 `waterfall` 帧（`event: approval/request`），`optionId` 存进请求，供回包 |
| + | `$events/result` | `packages/dsh_client/lib/src/session_api.dart:730` | 回答审批 / 提问 | JSON-RPC response 带 `optionId` | DSH 还有 `next` / `rejected` 两种结局，要映射 |

八端点之外的聊天端点（`session/projections`、`session/control`、`session/updateQueue`、
`fileUploads/upload`、`workspaceFiles/*`）都放 Tier 1：没有它们也能聊，只是少状态、少附件、少文件页。

## 3. Tier 1：聊天周边

| 组 | 端点 | App 用在哪 | 说明 |
|---|---|---|---|
| 会话 | `session/projections` | `sessions_state.dart:425` | 标题 / blank / 状态；ACP 的 `session_info_update` 可能够 |
| 会话 | `session/rename` | `sessions_state.dart:847` | ACP 无；REST `POST /api/v1/sessions/:id/rename` 有（§5.1） |
| 会话 | `workspace/archiveSession` / `unarchiveSession` | `sessions_state.dart:735`、`833` | ACP 无；REST `DELETE :id` 是删除，不是归档 |
| 会话 | `session/fork` | `chat_state.dart:2218`（`forkAt`） | ACP 无 |
| 会话 | `session/updateQueue` | `chat_state.dart`（队列编辑） | ACP 没有队列；CodeBuddy 侧先禁用 |
| 附件 | `fileUploads/upload` / `session/attachment` | `chat_state.dart:1522`、`app/lib/state/attachments.dart:407` | ACP 的 prompt 支持 image block；其它文件走路径提示 |
| 附件 | `session/uploadFileBinary`（HTTP） | 大文件回退 | ACP 无 |
| 文件 | `workspaceFiles/list` `read` `readBytes` `stat` `changes` | 文件页 / 对话详情 | ACP 无；CodeBuddy 在同一 guest，可考虑走宿主文件能力 |
| 引用 | `fileReferences/list` / `sessionReferenceResolver/candidates` | `@` 引用 | ACP 无；可改成 App 侧列工作区 |
| 文件 | `officeToPdf/render` | Office 预览 | 宿主侧能力，与 ACP 无关 |
| 命令 | `commands/execute` | 斜杠命令、`/permission` | ACP 有 `available_commands_update`；执行仍是一条 prompt |
| 权限 | `permissionPresets/catalog` | 权限页 | ACP 的 mode `configOptions` 可映射 |
| 凭据 | `credentials/describe` / `set` / `unset` | API Key 页 | CodeBuddy 用自己的登录；CodeBuddy 模式下这些页不出现 |
| 模型 | `llm/listProviders` | 模型页 | 同上 |
| 跨会话 | `session/control` | `agents_state.dart:316` | 团队页；ACP 无 |
| 跨会话 | `workspace/follow` | `sessions_state.dart:253` | 归档列表变化；ACP 无 |
| 子代理 | `subagents/prompt` / `interruptByParent` | 经 `prompt` / `cancel` 路由（`agents_state.dart:484`） | ACP 无；团队功能先不接 |
| 提问 | `userQuestions/answer` / `attachWait` | App 当前用 `$events/result`，这两个没有直接调用 | 可以不做 |

## 4. Tier 2：功能面（CodeBuddy 暂无对应）

| 组 | 端点数 | 端点 | App 页面 |
|---|---|---|---|
| `schedule/*` | 6 | catalog / history / update / edit / delete / run | 自动化任务 |
| `job/*` | 1 | `job/kill`（`job/follow` 在流里） | 后台任务 |
| `skills/*` | 1 | `skills/list` | 技能 |
| `agentPresets/*` | 3 | list / read / select | Agent 预设 |
| `settings/*` | 3 | describe / mutate / update | 引擎参数 |
| `pluginManager/*` | 10 | list / install / enable / inspect / registries … | 插件 |
| `pluginInventory/*` | 1 | list | 插件清单 |
| `terminal/*` | 11 | attach / follow / write / resize / create / close … | 终端 |
| `goals/*` | 7 | get / create / edit / pause / resume / complete / clear | 目标 |
| `speech/*` | 5 | catalog / prepare / configure / transcribe / cancelPreparation | 语音输入 |
| `appAuth/*` | 7 | list / begin / poll / answer / cancel / signOut / usage | 账户 / 订阅 |
| `workspace/*` | 9 | create / rename / delete / pin / insertBefore / follow … | 工作区 |
| `directoryPicker/*` | 2 | list / createDirectory | 选目录 |

这些页面在 CodeBuddy 模式下已经被 `engineScope` 隐藏（设置线三片），垫片第一版不需要接。
将来要接，优先终端与工作区（CodeBuddy 也在同一个 guest 里跑，路径和挂载一致）。

## 5. 简化后已无调用的组（不要接）

在 `app/lib` 里 grep 不到调用：

- `companion/*`、`companion_auxiliary/*`、`companion_host_tasks/*`、`companion_recall/*`（伙伴）
- `dsBot/*`（DSbot）
- `cordis/*`、`dynamicCordisRunner/*`（Cordis）
- `cotTranslation/*`（思维翻译）
- `client-inventory/*`（客户端清单）
- `messageFeedback/*`（消息反馈；`session/fork` 仍经 `forkAt` 使用，不在这一组）
- `session/search` 只有 `app/lib/dev/remote_p2p_probe_main.dart:73` 这个探针在用，UI 不用

客户端包里这些代码还在，是同步上游留下的；S3 的载体不需要实现它们。

## 6. 缺口清单（S3 真正要写的）

1. **会话列表**：ACP 没有 list。要么读 REST `across-projects`，要么在垫片里维护
   `CodeBuddy sessionId ↔ DSH sessionId` 的注册表（重启后要能恢复）。
2. **seq**：DSH 的 `session/page` / `session/follow` 用 `seq` 串起历史与增量；ACP 没有。
   垫片要自己发号，保证 snapshot 与后续增量连续，`beforeSeq` 才能翻页。
3. **事件翻译**：ACP 的 `session/update` 粒度比 DSH 粗。`assistant/message` 要按 chunk 累积，
   `tool/call` / `tool/result` 要从 `tool_call` / `tool_call_update` 合成，`turn/start` / `turn/end`
   要按 prompt 的生命周期补。`ChatTranscript` 只认 DSH 事件，所以这一层不能省。
4. **审批**：ACP 的 `session/request_permission` 带 `options[].optionId`；DSH 的审批结局是
   `allow_once` / `allow_session` / `deny` 等。两边要一张固定映射表，未知 option 不猜。
5. **模型与权限**：`configOptions` 的 `model` / `mode` 目录 ↔ `ModelCatalog` /
   `permissionPresets`；切换走 `session/set_config_option`，按会话。
6. **附件**：图片直接进 prompt；其它文件用工作区路径提示（App 已有该分支）。
7. **标题**：`session_info_update` 的标题 ↔ `session/title` 事件；没有就等 `session/list` 的摘要。

## 7. 附录：109 个端点（按前缀）

> 提取命令见 §8。Tier 是该组的默认归属，个别端点在上文有例外。

| 前缀 | 数量 | 端点 | Tier |
|---|---|---|---|
| `session` | 15 | attachment, cancel, control, create, follow, fork, list, modelCatalog, page, projections, prompt, rename, search, selectModel, updateQueue | 0/1 |
| `workspace` | 9 | archiveSession, create, delete, follow, insertBefore, pinSession, rename, unarchiveSession, unpinSession | 1/2 |
| `workspaceFiles` | 5 | changes, list, read, readBytes, stat | 1 |
| `fileUploads` | 1 | upload | 1 |
| `fileReferences` | 1 | list | 1 |
| `sessionReferenceResolver` | 1 | candidates | 1 |
| `officeToPdf` | 1 | render | 1 |
| `commands` | 1 | execute | 1 |
| `permissionPresets` | 1 | catalog | 1 |
| `credentials` | 3 | describe, set, unset | 1 |
| `llm` | 2 | listProviders, listConfigurableProviders | 1 |
| `subagents` | 2 | prompt, interruptByParent | 1 |
| `userQuestions` | 2 | answer, attachWait | 1 |
| `messageFeedback` | 3 | delete, list, put | 不接 |
| `schedule` | 6 | catalog, delete, edit, history, run, update | 2 |
| `job` | 1 | kill | 2 |
| `skills` | 1 | list | 2 |
| `agentPresets` | 3 | list, read, select | 2 |
| `settings` | 3 | describe, mutate, update | 2 |
| `pluginManager` | 10 | cancelInstall, inspect, installBundle, listBundles, listPlugins, registries, removeBundle, setBundleEnabled, setPluginEnabled, waitForInstall | 2 |
| `pluginInventory` | 1 | list | 2 |
| `terminal` | 11 | attach, close, create, environment, follow, list, rename, resize, retain, shells, write | 2 |
| `goals` | 7 | clear, complete, create, edit, get, pause, resume | 2 |
| `speech` | 5 | cancelPreparation, catalog, configure, prepare, transcribe | 2 |
| `appAuth` | 7 | answer, begin, cancel, list, poll, signOut, usage | 2 |
| `directoryPicker` | 2 | createDirectory, list | 2 |
| `cotTranslation` | 2 | limits, translate | 不接 |
| `dynamicCordisRunner` | 3 | inventory, stopFromPanel, undefineFromPanel | 不接 |

合计 109。另有 `$events`、`$events/result` 两条流端点，和三条 HTTP 路由
（`session/uploadFileBinary`、`session.export`、`/dsh-go/v1/sessions/*`）。

## 8. 方法与证据

- 端点提取：扫 `packages/dsh_client/lib/src/*.dart` 里 `rpc.call('…')` / `mux.open('…')` /
  `_resilient('…')` 的字面量，按前缀分组；动态拼接（`$_path/...`）不计入 109。
- App 调用：在 `app/lib` 里数高层方法（`client.prompt`、`client.watch` 等）的调用点；
  行号见 §2 / §3。`watch`、`cancel` 这类词在别处也有，计数只作线索，结论以行号为准。
- 已剔除：companion / DSBot / Cordis / 思维翻译 / 客户端清单 / 消息反馈（`app/lib` 无调用）。
- 复核命令（在仓库根执行）：

```bash
python3 - <<'PY'
import re, glob
pat = re.compile(r"(?:rpc\.call|mux\.open|_resilient|_open|openStream)\(\s*'([^']+)'")
eps = set()
for f in glob.glob('packages/dsh_client/lib/src/*.dart'):
    for m in pat.finditer(open(f, encoding='utf-8').read()):
        if '/' in m.group(1):
            eps.add(m.group(1))
print(len(eps))
for e in sorted(eps):
    print(e)
PY
```
