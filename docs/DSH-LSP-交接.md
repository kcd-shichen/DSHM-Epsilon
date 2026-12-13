# DSH-LSP 交接（2026-12-04 更新）

> 基线：`sync/v1.4` @ `5113783`（versionName 1.4.1）。
> 这份文档是事故后按 GitHub 提交、5 份对话导出和 12-03 的复盘记录重建的；旧《DSH-LSP-交接》《总账》《下次开工》已随 `/sdcard` 丢失。
> 证据等级：提交与安装包信息是硬的；对话导出是当时的一手记录；推断会写明“推断”。
> **§1–§10 主要是 12-03 的重建记录；最新状态以 §0 和 §11 为准。**

---

## §0 现状（先看这一段）

| 项 | 现在 |
|---|---|
| 产品线 | GitHub `sync/v1.4` @ `5113783`，1.4.1 |
| 工作分支 | `fix/storage-delete-guard-sync14` @ `bdbdd297a`，已推 `origin`，工作树干净 |
| 分支内容 | 防护 + DSH/CodeBuddy 共用启动组装 + 回退 47 个测试 + 新增 `ProtectedDelete.kt` + 同步规范 + Epsilon 终端入口修复 |
| 手机已装 | DSH ε `1.4.1+12041840`，232,505,210 B，sha256 `93519a6c…`（覆盖安装） |
| 防护验收 | 四条全过；CodeBuddy 对称现场验过（见 §11） |
| 同步规范 | `docs/同步上游.md`（285 行），已提交 |
| 下一步 | **S3**（R7 已于 21:43 真机验收，包 `12042029`） |


---

## §1 断档那一夜（12-01 22:00 → 12-02 08:17）

最后一段会话没有导出，只有 commit 和事故日志；以下按提交时间排。

| 时间（+08） | 提交 | 做了什么 |
|---|---|---|
| 12-01 21:17 | `1f2f833` | 别处停下的引擎，页面现在会知道（照 DSH 的状态流） |
| 12-01 22:08 | `39c7de3` | R3/R4/R5：本机状态、空态入口、登录不再拉 DSH |
| 12-01 23:29 | `7695db7` | 撤掉 R5（签名那条路不再认引擎选择） |
| 12-02 00:07 | `2f2d4d0` | 诊断 › 运行环境读选中的引擎 |
| 12-02 00:59 | `66cdb1f` | 回退“R3 收口” |
| 12-02 01:55 | `7fb2a50` + `6a94849` | 整棵树回到出包⑩ `a5f6e984`（R3 收口＋撤 R4 词条＋撤 R5） |
| 12-02 02:26 | `02afc22` | 《运行环境》按所在引擎取源 |
| 12-02 04:05 | `f48d7e6` | 两台引擎各报自己的启动方式；清理只收自己那一台的进程 |
| 12-02 04:43 / 05:03 | `2eaa31a` / `d4c33ca` | tawcroot 给 CodeBuddy 用 → 随即回退 |
| 12-02 05:08 | `0a50c78` | 启动方式搬进 `GuestProcess`，DSH 行为不变 |
| 12-02 05:41 | `84bf9a7` | CodeBuddy 的启动也交给 `GuestProcess` |
| 12-02 06:17 | `5113783` | 树什么时候能改写，规则只留一处（**sync/v1.4 的 HEAD**） |
| 12-02 07:09 | 装机 | `12020709` / 1.4.1 / 232,501,202 B |
| 12-02 08:12:56 | 命令 | `./gradlew :app:testArm64DebugUnitTest`，跑了 4m04s |
| 12-02 08:16:37–45 | 事故 | DSH Go 的 UID 通过 MediaStore 批量删除 `/storage/emulated/0` |
| 12-02 08:17:01 | 失败 | 构建失败；随后 shell 报 `/sdcard/DSH-LSP` 不存在 |

**断档时正在执行的命令就是 `./gradlew :app:testArm64DebugUnitTest`。**
删除发生在测试窗口内；具体是哪一个测试类已无法点名，因为 JUnit XML 和源码一起被删了。这正是为什么防护要把**所有测试清理**都换成安全删除，而不是只修某一处。

---

## §2 已完成（按 12-01 晚上的最终状态）

### S1：CodeBuddy 本机引擎

- `CodeBuddyProcess`：复用同一个 runtime 的 proot 前缀，只换末尾命令。
- `CodeBuddyController`：启停、端口顺延（4599→4600…）、健康轮询（`/api/v1/info` 必须带 `x-codebuddy-request`）、日志环、接管已在跑的实例。
- 停止按进程判：`/proc` 里找 `codebuddy --serve` + pid 文件第二句柄；端口/网页不再当判据。
- 状态流：新增 EventChannel `dsh/runtime/codebuddy`，通知里停止、服务恢复拉起，页面都会知道。
- 版本读镜像里的 `package.json`（停机也显示），和 DSH 读 manifest 同性质。
- 偏好：`LocalEnginePreference.load()` 进启动序列；三条早启动路径都认选择（`LaunchStart` 原生、`RootGate`、`EngineControl`）。
- 一个“打开 App 时自动启动”开关，两页共用，写同一个 `autoStartLocal`。
- 引擎页两页同构：共用 `_engineActionsPadding`；地址只在运行时出现；运行环境在“日志 → 更多”之下；DSH 页也有状态/地址，CodeBuddy 页也有架构。
- Epsilon 特性 → 主机 → 本机引擎：一条，点进去就是引擎页。
- R1/R2：`CodeBuddyService` 前台服务 + 唤醒锁 + `START_STICKY` + `CodeBuddyWanted` 恢复。

### R3

- 本机状态按选中的引擎作答（`watchLocalEngineStatus`）。
- 但“R3 收口”（设置/诊断也全部跟选择）在 00:59 被回退；随后只重做了**诊断页**（`2f2d4d0`、`02afc22`）。设置页是否完全跟随，S3 前要再核一遍。

---

## §3 已撤回 / 未做

| 项 | 状态 |
|---|---|
| R4（两个空态改“打开网页版”） | **已撤回**（回到出包⑩） |
| R5（登录 DeepSeek 不再拉 DSH） | **已撤回** |
| R7（重置对话框说明 CodeBuddy CLI 会一起重置） | **下一件**，一句话文案 |
| S3（垫片：端点表 → Tier 0 八端点+流 → 原生选路） | **R7 之后**，下一段主菜 |
| S2（CI 红变绿） | 不排期；S1 → S3 之后再谈 |
| R2b（引擎自崩不自动重启） | 单独记着，未做 |
| R6（两个引擎同时跑是否停一个） | 等你发话 |

---

## §4 事故与根因

**事实（有日志）：**

- 08:12:56 启动 `:app:testArm64DebugUnitTest`。
- 08:16:21 一个 CodeBuddy 会话启动，工作区 `/sdcard/DSH-LSP`，开始扫描。
- 08:16:37–08:16:45，MIUI `gallery.log` 记录 `ownerPackageName=io.github.ccch1mneyyy.dsh_app`、`ExternalDeleteTrashManager`、`ScanFileToTrashTask`，`Delete package is: …dsh_app`。
- 08:17:01 构建失败；随后 `/sdcard/DSH-LSP` 不存在；`/root/up/up` 源码也只剩空壳。

**根因（高置信，不是 100% 指认到具体测试类）：**

1. rootfs 里有 `/root/手机存储 -> /sdcard`（`PhoneStorage.syncShortcut()` 创建）。
2. Kotlin 的 `File.deleteRecursively()` 会跟随 symlink。
3. 测试清理对包含 `手机存储` 的父目录做递归删除 → 穿透到 `/sdcard` → 整个内部存储被删。
4. `Android/` 还在，是 Android 系统层保护，不是 App 白名单。

**不是模型层**：命令记录里只有 Gradle 测试；那条会话刚启动，第一条命令（08:17:06）就报工作目录不存在。

**存储不可恢复的原因**：FBE 文件级加密，删除时 inode 和密钥一起没了；`discard`/TRIM 也在持续清零。整盘雕刻救不回内容，不要再投入。

---

## §5 防护：这次移植了什么

新分支：`fix/storage-delete-guard-sync14`（从 `5113783` 拉出）。

### 软件层（已编译、已过防护单测）

1. **删掉 `PhoneStorage.syncShortcut()`**：不再创建 `/root/手机存储 -> /sdcard`。
2. **旧链接清理**：`ProtectedDelete.removeLegacyShortcut()`，升级后启动时主动删掉旧版本留下的这个 symlink。
3. **`ProtectedDelete.deleteRecursivelySafely()` 加固**（新文件 `runtime/ProtectedDelete.kt`）：
   - 遇到 symlink：只 unlink，不跟进去；
   - 路径落在 `/storage/emulated`、`/sdcard`、`/storage`、`/data/media` 等共享存储别名下：直接 `SecurityException`；
   - 返回值改为 `Boolean`，兼容原有 `assertTrue(...)`。
4. **生产代码 4 处**不安全 `deleteRecursively()` 全部替换：`TarExtractor`、`LinkCopySlots`、`LinksPlugin`、`ShareNames`。
5. **测试代码：47 个上游测试文件的批量替换已回退**（`6ea73e01`）。测试清理恢复 `deleteRecursively()`，只保留新测试 `ProtectedDeleteTest`。
   - 理由：测试文件也是上游文件；根因（`syncShortcut`）已移除，测试里没有指向 `/sdcard` 的链接，批量改 47 个只是给未来同步加 47 个冲突点。详见 `docs/同步上游.md` §5.1。
6. **新增 `ProtectedDeleteTest`**：
   - 指向共享存储的 symlink 只被 unlink，目标文件不动；
   - `/storage/emulated/0`、`/sdcard`、`/storage`、`/data/media/0` 都被识别为受保护。

**同步面**：防护逻辑全部在 `ProtectedDelete.kt`；`PhoneStorage` 只剩 `launchBinds` 8 行是我们的，`RuntimeInstaller` 只留调用点。

### 验证结果

- `:app:compileArm64DebugUnitTestKotlin`：**BUILD SUCCESSFUL**（只有仓库原有警告）。
- `ProtectedDeleteTest`：**tests=2, failures=0, errors=0**。
- 全量 `:app:testArm64DebugUnitTest`（12-03，测试回退之前）：**2501 tests, 48 failed, 8 skipped**。
- 12-04 回退测试、抽走 `ProtectedDelete.kt` 之后，只跑了定向测试（见 §11）；全量没有重跑。

### 复盘：断档命令的复跑结果（2026-12-03）

在克隆里跑的就是断档时那条 `:app:testArm64DebugUnitTest`。48 条红分三类：

| 类别 | 数量 | 说明 |
|---|---:|---|
| 环境：测试准备阶段 `Files.createSymbolicLink` → EPERM | 46 | 本机 proot 环境；用**未改动的原版** `TawcrootLinksTest` 单跑，同样在 `TawcrootLinksTest.kt:37` 红，证明与防护无关 |
| 分支自带的陈旧断言 | 1 | `LauncherManifestTest.thePhoneShowsTheAppAsDshGo`：分支默认包名/标签是 DSH ε，测试仍断言 DSH Go |
| 分支自带的陈旧白名单 | 1 | `ProcessLaunchGuardTest.nativeLaunchesOnlyUseTheReviewedJavaOwner`：白名单缺 `AndroidUtils.java:32`、`CodeBuddyProcess.kt:106`、`GuestProcess.kt:107` |

逐条清单：`docs/red-2026-12-03.txt`。

**结论**：防护没有新增红；这套单测在本机容器里本来就是红的（tawc 的符号链接/权限夹具需要真机或 CI 环境）。防护自身两条测试 2/2 通过。


### 边界（必须知道）

- 这层只挡**App 自己（Kotlin）发起的递归删除**。
- 挡不住 guest 里显式 `rm -rf /sdcard`，也挡不住用户自己新造的 symlink。
- 真正的硬边界是 Zygisk/KSU 模块（`/root/workspace/dsh-storage-guard`）：按 App 的 mount namespace 把受保护目录挂成空 tmpfs，App 没有 `CAP_SYS_ADMIN`，卸不掉。模块原型已构建过（`Download/DSH-Storage-Guard-debug.zip`），但**还没刷入验证**。

---

## §6 仓库地图

| 位置 | 内容 |
|---|---|
| GitHub `sync/v1.4` | `5113783`，1.4.1，包名 `io.github.kcdshichen.dshmepsilon`。**产品线** |
| GitHub `fix/storage-delete-guard-sync14` | `bdbdd297a`，从 `sync/v1.4` 拉出，6 个提交，已推送；防护 + 对等 + 测试回退 + 同步文档 + 终端入口修复 |
| GitHub `fix/storage-delete-guard-20261203` | `3cb36a1`，1.0.16，包名 `io.github.ccch1mneyyy.dsh_app`。旧 guard 分支，只作参考 |
| GitHub `main` | `72da9aa`，1.0.16（上游） |
| GitHub `Epsilon-MOD` | `2719d1d`，1.2.0 |
| 本地 `DSHM-Epsilon-product` | 产品线完整克隆；当前在 `fix/storage-delete-guard-sync14` |
| 本地 `dshm-full` | 旧的 guard 分支浅克隆（1.0.16 基线），只作参考 |
| 本地 `dshm-epsilon` | `baseline` + 50 文件防护 WIP，无远端，不是完整树 |
| 本地 `dsh-storage-guard` | Zygisk 模块源码 |

**包名与版本：**

- ε 已装：`io.github.kcdshichen.dshmepsilon` / 1.4.1 / `12041840` / 232,505,210 B / sha256 `93519a6c…`。
- DSH Go：`io.github.ccch1mneyyy.dsh_app` / 1.0.16 / `12030515` / 316,213,354 B（旧 guard debug）。

**签名：**

- CI 每次构建都会生成新的 debug keystore，覆盖安装靠你的核心破解；**不要卸载**，卸载会清 App 数据。

---

## §7 构建环境（本机）

| 项 | 路径/版本 |
|---|---|
| JDK | 21.0.13.1 |
| Gradle | 9.3.1（`/root/.gradle/wrapper/dists/gradle-9.3.1-all/…/bin/gradle`） |
| Flutter | 3.47.7（`/root/workspace/flutter-sdk`） |
| Android SDK | `/opt/android-sdk` |
| NDK | 28.2.13676358 |
| aapt2 | `/opt/android-sdk/build-tools/36.0.0/aapt2`（arm64；Maven 下的是 x86_64，必须覆盖） |
| 代理 | v2rayNG SOCKS5 `127.0.0.1:10808`；**12-04 时没有在监听**，需要时先启动 |

本机跑 Gradle（不修改仓库文件）：

```bash
cd app/android
./gradlew :app:compileArm64DebugUnitTestKotlin \
  -PskipDependencyChecks=true \
  -Pandroid.aapt2FromMavenOverride=/opt/android-sdk/build-tools/36.0.0/aapt2
```

`gradle.properties` 里 `disable-abi-filtering=true` 已经是现状，不要再改回 false。

**Flutter widget/golden 测试**：测试字体要求 `/usr/share/fonts/noto-cjk/NotoSansCJK-{Light,Regular,Bold}.ttc`，本机没有这个目录。12-04 用 `DSH_TEST_FONT_DIR=/tmp/testfonts` 指向 Roboto 顶替文件跑定向测试；**golden 会因为字形不同而红，不要提交新基线**。要跑 golden，需要真 CJK 字体。

`app/android/local.properties` 被 gitignore，保留即可。

---

## §8 恢复资料

| 资料 | 位置 |
|---|---|
| 5 份对话导出（21/22/25/26 + docs） | `/root/recovered/*.md`；原件在手机 `…dsh_app/cache/conversation/` |
| 9 个会话 `.jsonl` | `/root/recovered/sessions/`（其中 09 是事故复盘） |
| 161 张聊天图片 | `/root/recovered/photos/` |
| 95 个 Alight 工程文件 | `/root/recovered/alight_projects/` |
| 2 张 09:25 长截图 | `/root/recovered/dsh-go-20261202-09*.png` |
| DSH ε 1.4.1 APK | 手机 `Download/DSH ε_1.4.1.apk` |
| 分支 ZIP（sync/v1.4） | 手机 `Download/DSHM-Epsilon-sync-v1.4.zip`（382,563,333 B） |

注意：容器里的 `/root/recovered` 在只读 EROFS 上，部分文件本机 `head` 会 Permission denied；要读就用 MT MCP 读手机原件。

---

## §9 下一步（顺序固定，不跳）

**已完成（2026-12-04）：** 防护合进分支、ε `1.4.1+12041840` 出包并覆盖安装、真机四条验收、CodeBuddy 对称现场验收、同步规范成文。细节见 §11。
**R7 已完成（21:43 验收）：** 重置对话框加一句 CodeBuddy CLI 说明；CI 包 `12042029`，runtime 与已装一致，直接覆盖安装。细节见 §12 末尾。

接下来：

1. **R7**：重置对话框加一句说明——重置会连 CodeBuddy CLI 一起重置。只改文案，不动逻辑。
2. **S3**：枚举 App 真调的端点 → Tier 0 八端点+流 → 原生选路。

> **2026-12-04 23:02 修订（后来者必读）**：R7 验收后用户问「先枚举端点还是先大简化」，当时的回答把顺序定为
> **大简化 → 双引擎设置框架 → 端点枚举 → S3**。理由是：大简化会删掉双引擎矩阵里的一大半格子，先枚举等于给马上要删的功能做表。
> 双引擎设置的做法当时也定了：**通用层永远在，引擎层按选中引擎整块换，不做逐项开关**；实现用声明式
> `engineScope: common | dsh | codebuddy`，注册表只有一份，hub 与搜索按作用域过滤；会话「全部功能」同一套，不支持的条目不出现。
> 所以 S3 不是 R7 之后的第一件；简化线 2026-12-13 收口后，下一段是双引擎设置框架。
3. **同步到 1.6.1**：未排期。先看 `docs/同步上游.md` §8 的决策清单；**不要顺手 rebase**，那是一次 424 提交的同步。
4. **S2** 继续不排期；R2b / R6 等你发话。

---

## §10 规矩（上一轮踩过的坑）

- **一次只做一段**：S1 收干净 → S3 → S2 没排期；不许自己重排，也不许“顺手”做下一段。
- **做完出包、给判据、等人验**：没验完不开始第二段。
- **不用排除法写法**：默认值、能力、启动方式都用正面属性，两半（Dart/Kotlin）同一套解码。
- **危险删除只在克隆/临时目录跑**：不在手机 `/sdcard`、不在旧 `/root/up/up` 跑测试清理。
- **不卸载 DSH ε**：覆盖安装；签名问题用你的核心破解解决。
- **不把“网页还能打开”当进程还活着**：service worker 会缓存外壳；判进程看 `/proc`。
- **同步面**：新逻辑放新文件/新目录，上游文件只留最小接线；**测试文件也算上游文件**，批量替换先停下来；单笔改到 10 个以上上游文件要先说明。全文见 `docs/同步上游.md`。
- **同步规则以 `main` 上的 workflow 为准**：产品分支里的 `.github/workflows/` 副本可能更旧，不注册。

---

## §11 2026-12-04 这一轮（最新记录）

### 分支与提交

`fix/storage-delete-guard-sync14`，基线 `sync/v1.4` @ `5113783`，HEAD `bdbdd297a`，已推 `origin`，工作树干净。

| 提交 | 内容 |
|---|---|
| `3d014b94f` | 防护：拆掉 `/root/手机存储` 链接、安全递归删除 |
| `c441a0c63` | 对等：DSH/CodeBuddy 共用 `GuestLaunch`，CodeBuddy 拿到同一份 mounts |
| `6ea73e015` | 回退 47 个上游测试文件的批量替换 |
| `95e2fa223` | 防护逻辑抽到 `ProtectedDelete.kt`，`PhoneStorage`/`RuntimeInstaller` 只留调用点 |
| `5ac72c20c` | `docs/同步上游.md`：测试文件口径 + 单笔同步面预算 |
| `bdbdd297a` | Epsilon → 终端 回到完整设置页，主机顺序改为引擎 → 终端 |

### 构建与安装

- CI `47314622835`：`5ac72c20c`，success（不含最后的设置修复）。
- CI `47317218553`：第一次 build 红在 Gradle 镜像（`HTTP 616`，`gradle-9.3.1-all.zip`）；rerun 后 success，job log 确认 checkout `bdbdd297a`。
- APK：`/storage/emulated/0/DSHAE/DSH-epsilon-1.4.1-settings-12041840.apk`
  - 232,505,210 B，sha256 `93519a6cb1b09b0e9ce2eebdb394143f4fa8ab7d7bc3fb9d05ffb08cea91c900`
  - `1.4.1` / `12041840` / `io.github.kcdshichen.dshmepsilon` / tawcroot 在
- 已覆盖安装；诊断页：App `1.4.1+12041840`，手机存储 `true`，启动方式 `tawcroot`。

### 验收（全部通过）

- `rootfs/root/手机存储` 不存在（guest `/root` 与 `/data/user/0/…/rootfs/root` 都没有）。
- `/sdcard/Download/DSH-Go` 写入、读回、删除正常。
- `ProtectedDeleteTest` 2/2；`GuestLaunchTest` 4/4；`epsilon_features_test.dart` 7/7。
- CodeBuddy 引擎（`--serve --port 4604`，`DSH_GO_RUNTIME_ENGINE=codebuddy`）：
  - `fs/list /sdcard` 看到真实目录；
  - 从 CodeBuddy 写 `/sdcard/Download/DSH-Go/.cb-accept-*.txt`，DSH 侧读到同样内容，删除后 DSH 侧也消失；
  - CodeBuddy 里 `/root/手机存储` 为 `NOT_FOUND`。

### 同步规范

- `docs/同步上游.md`，285 行，已提交（未合到 `main`）。
- 当前分支相对 `sync/v1.4` 只碰 **10 个上游文件**；`3d014` 回退测试后从 55 降到 8。
- 三条最常用：新逻辑进新文件；**测试文件也算上游文件**；单笔 >10 个上游文件先停下来。

### 待办 / 决策

- **R7**：`engine_screen.dart:443` 的 `_ResetRow` / `_ResetDialog`，文案在 `phoneResetDeletes*`；加一句“CodeBuddy CLI 也会一起重置”。
- **S3**：端点表 → Tier 0 八端点+流 → 原生选路。
- `sync/v1.4` → 1.6.1：落后 424 提交、231 冲突候选、没有推送路径；先定 `docs/同步上游.md` §8 的决策，不要顺手 rebase。
- `UPSTREAM_APK_TAG` 仍 `v1.1.0`；B6 固定 keystore 未做；Zygisk 硬防护模块未刷入验证。
- `/root/recovered` 的 21/22/25/26 号导出仍 `Permission denied`（root 也 EACCES），要读用手机原件。

### 下个会话从这里开始

1. 先读 §0 和 §11；不要从头读 §1–§10。
2. 做 **R7**：只改文案，出包、真机看一眼。
3. R7 过了再开 **S3**；S3 没验完不碰同步。

---

## §12 构建路线与 CI 操作（2026-12-04 补记）

### 结论：能装的包只从 CI 出，本机只做编译和测试

| | CI（sync-check） | 本机（arm64 Linux） |
|---|---|---|
| 构建类型 | release + AOT | 只能 debug（JIT）；release 缺 `android-arm64` 的 linux-arm64 `gen_snapshot` |
| 运行时 | 从官方 `v1.1.0` APK 原样抽取，字节固定：`…5b876309ea7c` / baseId `4e5b05…` | `runtime/out` 是本机旧树构建：`…ea4703f908cd` / `0fd025…` |
| 覆盖安装 | 与手机已装版本同一运行时身份，可直接覆盖 | 运行时身份不同 → 被“新引擎与现有 Linux 环境不能确认兼容”拦下 |
| 工具链 | 官方 Flutter stable、JDK 21、SDK 36、x86_64 aapt2 | 手工 arm64 Flutter、x86_64 aapt2 覆盖、tawcroot 主机补丁 |
| 产物 | `app-arm64-release.apk`，artifact 保留 14 天 | 不可交付 |

本机唯一的优势是签名稳定（`~/.android/debug.keystore`）；CI 每次 runner 重新生成 debug keystore，签名每次都变。**但签名在这台手机上根本不是约束**，见下面的「签名」一节。

12-04 两次事故都出自这条路：本地 debug 包覆盖 1.4.1 触发兼容闸；本地 release 直接卡在 AOT。数据没丢是因为闸门先拦住了。

### 签名：不用管（机制已确认）

手机装了「包管理服务」模块（KSU/Magisk），在 PackageManagerService 层关掉了签名校验：

- **禁用 APK 签名验证** + **禁用软件包管理器签名验证**：同包名、不同签名可以直接覆盖安装；未签名也收。
- **允许降级安装**：versionCode 更小的包也能覆盖（回滚也靠它）。
- 所以重签、固定 keystore、`key.properties`、`signingConfig` 全都不需要；CI 每次 runner 换签名也无所谓。

当前 7 个常规开关里，真正有用的是四个：**启用、允许降级安装、禁用软件包管理器签名验证、禁用 APK 签名验证**。

可以关掉的三个（危险或与单 APK 无关）：

| 开关 | 为什么不用开 |
|---|---|
| 绕过共享用户签名验证 | 只有 `sharedUserId` 的应用需要；ε 不用，且模块自己标了「极度危险」 |
| 禁用分包签名匹配 | 只有 split APK（App Bundle 拆包）才需要；我们出的是单 APK |
| 安装时始终使用已安装应用的签名 | 「极度危险」，且与「禁用 APK 签名验证」重复；它会把安装器改成旧证书，反而制造签名不一致 |

代价是全局的：任何同包名的包都能顶掉任何 App。只装自己构建/自己下载的包，别装来源不明的 APK。

装机仍需核对三件与签名无关的事：包名、versionCode（不强制递增，但保持递增干净）、`assets/runtime/manifest.json` 的 runtime 身份与已装一致。

### 凭据

- `sed -n '2p' /storage/emulated/0/DSHAE/新建文件.txt`：classic `ghp_`，权限 admin（推代码、触发 workflow、下 artifact 都用它）。
- 同一文件第 1 行是 fine-grained PAT，权限较低，不要混用。
- 不要把 token 写进仓库、文档或对话；命令里用 `TOK=$(sed -n '2p' …)` 读。

### 触发一次出包（agent 可照抄）

```bash
TOK=$(sed -n '2p' "/storage/emulated/0/DSHAE/新建文件.txt" | tr -d '\r\n')
API=https://api.github.com/repos/kcd-shichen/DSHM-Epsilon

# 1) 触发：base=none 不 rebase，ref 是工作分支
curl -sS -o /dev/null -w '%{http_code}\n' -X POST \
  -H "Authorization: Bearer $TOK" -H "Accept: application/vnd.github+json" \
  -H "X-GitHub-Api-Version: 2022-11-28" \
  "$API/actions/workflows/sync-check.yml/dispatches" \
  -d '{"ref":"main","inputs":{"base":"none","ref":"fix/storage-delete-guard-sync14","native_term":"false"}}'

# 2) 拿 run id
curl -sS -H "Authorization: Bearer $TOK" "$API/actions/workflows/sync-check.yml/runs?per_page=3" \
 | python3 -c "import json,sys;[print(r['id'],r['status'],r.get('conclusion'),r['created_at']) for r in json.load(sys.stdin)['workflow_runs']]"

# 3) 轮询到 completed/success
curl -sS -H "Authorization: Bearer $TOK" "$API/actions/runs/<RUN_ID>" \
 | python3 -c "import json,sys;r=json.load(sys.stdin);print(r['status'],r.get('conclusion'))"

# 4) 列 artifact（名字 dsh-go-arm64-<base 短 sha>）
curl -sS -H "Authorization: Bearer $TOK" "$API/actions/runs/<RUN_ID>/artifacts" \
 | python3 -c "import json,sys;[print(a['id'],a['name'],a['size_in_bytes']) for a in json.load(sys.stdin)['artifacts']]"

# 5) 下载 zip（里面只有一个 app-arm64-release.apk）
curl -sSL -H "Authorization: Bearer $TOK" -H "Accept: application/vnd.github+json" \
  "$API/actions/artifacts/<ARTIFACT_ID>/zip" -o /tmp/artifact.zip
```

### 两个坑（2026-12-04 实际踩到）

1. **先 push 再 dispatch**：workflow 的 `build` job checkout 的是**远端** `ref`。本地提交没推，CI 编的就是旧 HEAD（今天 `12042010` 就是这样白跑一次，包里没有 R7 文案）。顺序永远是：commit → push → dispatch。
2. **release 包里的中文是 UTF-16-LE**：AOT 的 `lib/arm64-v8a/libapp.so` 里非 Latin-1 字符串按 UTF-16-LE 存，`grep`/`strings` 默认匹配不到。核对文案要用：

```bash
unzip -p app-arm64-release.apk lib/arm64-v8a/libapp.so > /tmp/libapp.so
python3 -c "d=open('/tmp/libapp.so','rb').read();print(d.find('要核对的文字'.encode('utf-16-le')))"
```

### 装机前必须核对（三条都过才给手机）

1. `aapt2 dump badging app-arm64-release.apk`：包名 `io.github.kcdshichen.dshmepsilon`，versionCode 比手机已装的大。
2. `unzip -p apk assets/runtime/manifest.json`：`runtimeVersion` 结尾必须是 `5b876309ea7c`、`baseId` 以 `4e5b05` 开头。
3. 文案类改动在 `lib/arm64-v8a/libapp.so` 里按 **UTF-16-LE** 查（见上面第 2 个坑），命中才算编进去了。

### MT MCP

- DSH 会话里有 MT MCP：可以读写手机文件，包括 `/data/user/0` 下 App 的私有目录（MT 有 root）。
- CodeBuddy 会话没有挂载它；要动 App 私有目录，在 DSH 里用 MT MCP，或走 App 内终端。
- 换体手术因此有第三条路：MT MCP 直接把 `transfer/*.tar` 解到 `/data/user/0/io.github.kcdshichen.dshmepsilon/files/runtime/rootfs/root`，不依赖 App 终端和 SELinux 标签。

### R7 产物（2026-12-04 20:48）

- `/storage/emulated/0/DSHAE/DSH-epsilon-1.4.1-r7-12042029.apk`
- 232,505,798 B，sha256 `e4e2d88f458ca504739ff4298517a6890eeac093231ed3c404449d5c0717af48`
- `io.github.kcdshichen.dshmepsilon` / 1.4.1 / versionCode `12042029`
- runtime `…5b876309ea7c` / baseId `4e5b05…`，与已装 1.4.1 一致 → 可直接覆盖安装，不清数据
- 包内 `libapp.so` 已按 UTF-16-LE 确认含中英文新文案
- **2026-12-04 21:43 真机确认通过**（对话框第三段），R7 收口
- 第一次 dispatch（`47331434227`）编的是远端旧 HEAD `510b433ed`（本地提交没推），产物 `12042010` 已移到 `rejected/`，不要装
