# CodeBuddy 引擎：路线、已定顺序与原始记录

> **这份文档为什么存在**：2026-12-13 的一个新会话把 S3 当成 R7 之后的下一件，从头重推了一遍方案。
> 原因是 2026-12-04 23:02 定下的顺序没有进任何交接。把这条线固定在这里，后续会话先读这一份。
> 位置：仓库 `docs/DSH-CodeBuddy-路线.md`；总索引 `/sdcard/DSHAE/docs/索引.md`。

## 0. 一句话现状（2026-12-13）

S1 本机引擎和 R7 已完成并真机验收；简化线 2026-12-13 收口（`simplify16` 验收）；
**下一段是双引擎设置框架**，之后端点枚举，最后才是 S3。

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

**状态：未开始。** 2026-12-13 全仓库 `grep -rn "engineScope" app/lib` = 0 命中。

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

> 2026-12-13 读过 CodeBuddy 2.189.0 包内实现，结论留档，省得下次重查。

### 5.1 `/api/v1/*` 不能跑对话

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
**把 DSH 八端点映射到 `/api/v1/*` 走不通。**

### 5.2 真正的无头接口是 stream-json

```
codebuddy -p --input-format stream-json --output-format stream-json \
  --session-id <uuid> [--resume <id>] [--include-partial-messages]
```

控制协议（`dist-server/types/node/control-signal/control-signal-protocol.d.ts`）：

| CodeBuddy | 对应 App |
|---|---|
| stdin `{type:'user'}` | 发消息 |
| `control_request: interrupt` | 停止 |
| `control_request: steer` | 插话 |
| `can_use_tool` ↔ `control_response` | 审批卡 |
| `elicitation_create` ↔ response | 提问卡 |
| `set_permission_mode` / `get_available_modes` | 自动批准 / plan |
| `get_available_models` | 模型选择 |
| `initialize` | 斜杠命令、模型表、账号 |

输出（`cli/stream-json-protocol.d.ts`）：`system/init`、`system/compact_boundary`、`assistant`、`user`（工具结果）、`result`、`stream_event`（增量）。

### 5.3 到 S3 那一步再展开

- 枚举 App 真调的 DSH 端点（`session/*` 十几条、`workspace/*` 十条）。
- 定 Tier 0 的八端点 + `$events` 流（文档从没写死是哪八个，这是那一步的产出）。
- 定子进程放 guest 还是宿主（S1 的对称性倾向 guest）。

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

- 总索引：`/sdcard/DSHAE/docs/索引.md`（A 简化线 / B 防护线 / C 同步线）。
- 防护线交接：`docs/DSH-LSP-交接.md` §9（2026-12-04 23:02 修订块）。
- 工作文档：`docs/工作文档.md` 线状态表。
- 简化台账：`docs/removed-features.md`。
- 最新过程交接：`/sdcard/DSHAE/docs/DSH-交接-2026-12-13.md`。
