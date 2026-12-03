# DSH-LSP 交接（2026-12-03 重建）

> 基线：`sync/v1.4` @ `5113783`（versionName 1.4.1）。
> 这份文档是事故后按 GitHub 提交、5 份对话导出和 12-03 的复盘记录重建的；旧《DSH-LSP-交接》《总账》《下次开工》已随 `/sdcard` 丢失。
> 证据等级：提交与安装包信息是硬的；对话导出是当时的一手记录；推断会写明“推断”。

---

## §0 现状（先看这一段）

| 项 | 现在 |
|---|---|
| 产品线 | GitHub `sync/v1.4`，HEAD `5113783`，1.4.1，4336 个提交 |
| 本地产品克隆 | `/root/workspace/DSHM-Epsilon-product`，10,474 个条目，工作树与 HEAD 逐文件一致 |
| 防护分支 | 本地 `fix/storage-delete-guard-sync14`，从 `5113783` 拉出，55 个文件改动 + 新增 `ProtectedDeleteTest` |
| 防护验证 | Kotlin 主代码/测试代码编译通过；`ProtectedDeleteTest` 2/2 通过 |
| 复盘 | 断档命令 2501 tests / 48 failed / 8 skipped；48 条均为环境或分支陈旧断言，见 `docs/red-2026-12-03.txt` |
| 手机 DSH ε | 1.4.1 / `12020709` / 232,501,202 B，原产品包，未动 |
| 手机 DSH Go | 1.0.16 / `12030515` / 316,213,354 B，12-03 的 guard debug 包（已覆盖官方包，数据还在） |
| APK 备份 | `/storage/emulated/0/Download/DSH ε_1.4.1.apk`（232,501,202 B） |
| 断档点 | 12-02 06:17 最后一次提交；07:09 装 1.4.1；08:12:56 跑单测；08:16:37–45 文件被删 |

**下一步只有一件：把防护合进产品线并出 ε 1.4.1+guard 的包，然后才继续 R7 → S3。**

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
| R7（重置对话框说明 CodeBuddy CLI 会一起重置） | 未做，一句话文案 |
| S3（垫片：端点表 → Tier 0 八端点+流 → 原生选路） | **未开始**，下一段主菜 |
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
2. **新增 `removeLegacyShortcut()`**：升级后启动时主动删掉旧版本留下的这个 symlink。
3. **`deleteRecursivelySafely()` 加固**：
   - 遇到 symlink：只 unlink，不跟进去；
   - 路径落在 `/storage/emulated`、`/sdcard`、`/storage`、`/data/media` 等共享存储别名下：直接 `SecurityException`；
   - 返回值改为 `Boolean`，兼容原有 `assertTrue(...)`。
4. **生产代码 4 处**不安全 `deleteRecursively()` 全部替换：`TarExtractor`、`LinkCopySlots`、`LinksPlugin`、`ShareNames`。
5. **测试代码**：47 个文件、127 处清理全部换成 `deleteRecursivelySafely()`，并补 import。
6. **新增 `ProtectedDeleteTest`**：
   - 指向共享存储的 symlink 只被 unlink，目标文件不动；
   - `/storage/emulated/0`、`/sdcard`、`/storage`、`/data/media/0` 都被识别为受保护。

### 验证结果

- `:app:compileArm64DebugUnitTestKotlin`：**BUILD SUCCESSFUL**（只有仓库原有警告）。
- `ProtectedDeleteTest`：**tests=2, failures=0, errors=0**。
- 全量 `:app:testArm64DebugUnitTest`：**2501 tests, 48 failed, 8 skipped**。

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
| GitHub `fix/storage-delete-guard-20261203` | `3cb36a1`，1.0.16，包名 `io.github.ccch1mneyyy.dsh_app`。`main` + 防护 + debug CI |
| GitHub `main` | `72da9aa`，1.0.16（上游） |
| GitHub `Epsilon-MOD` | `2719d1d`，1.2.0 |
| 本地 `DSHM-Epsilon-product` | 产品线完整克隆：4,715 个提交（所有分支）/ 10,474 个文件，工作树校验干净 |
| 本地 `DSHM-Epsilon-product` 的 `fix/storage-delete-guard-sync14` | 本次移植分支 |
| 本地 `dshm-full` | 旧的 guard 分支浅克隆（1.0.16 基线），只作参考 |
| 本地 `dshm-epsilon` | `baseline` + 50 文件防护 WIP，无远端，不是完整树 |
| 本地 `dsh-storage-guard` | Zygisk 模块源码 |

**包名与版本：**

- ε：`io.github.kcdshichen.dshmepsilon` / 1.4.1 / `12020709` / 232,501,202 B。
- DSH Go：`io.github.ccch1mneyyy.dsh_app` / 1.0.16 / `12030515` / 316,213,354 B（guard debug）。

**签名：**

- ε 现装包是旧机器的 debug 签名（`e03ef7…`）；本机 debug key 是 `3bdcbe…`，和 DSH Go 的证书一致。
- 你的设备可以无签名/核心破解安装，所以签名不阻塞覆盖安装；但**不要卸载**，卸载会清 App 数据。

---

## §7 构建环境（本机）

| 项 | 路径/版本 |
|---|---|
| JDK | 21.0.13.1 |
| Gradle | 9.3.1（`/root/.gradle/wrapper/dists/gradle-9.3.1-all/…/bin/gradle`） |
| Flutter | 3.47.7（`/root/workspace/flutter-sdk`） |
| Android SDK | `/opt/android-sdk` |
| NDK | 28.2.13676358 |
| aapt2 | `/opt/android-sdk/arm64-tools/build-tools/aapt2`（必须覆盖，Maven 的 aapt2 是 x86_64） |
| 代理 | v2rayNG SOCKS5 `127.0.0.1:10808`；Gradle 用 `-DsocksProxyHost/-DsocksProxyPort` |

本机跑 Gradle 需要临时改两处（**不要提交**）：

- `app/android/gradle.properties` 加 `android.aapt2FromMavenOverride=…`；
- 把 `disable-abi-filtering` 临时设为 `false`，只编 arm64，否则会去下 x64 的 sqlite3 资源。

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

1. **合防护**：把 `fix/storage-delete-guard-sync14` 的 56 个文件改动提交到本地分支（不 push，等你发话）。
2. **出 ε 包**：`sync/v1.4` + 防护，1.4.1，arm64，覆盖安装（不卸载）。
3. **真机验四件**：
   - 升级后 `rootfs/root/手机存储` 不存在；
   - 老包留下的链接会被启动时清掉；
   - 正常读写 `/sdcard/Download/DSH-Go` 不受影响；
   - 递归删除一个含 symlink 的临时目录，目标不被删。
4. **复盘断档命令（已完成）**：在克隆里跑 `:app:testArm64DebugUnitTest`，结果 2501 tests / 48 failed / 8 skipped；48 条全部是环境或分支陈旧断言，防护自身 2/2 通过。清单见 `docs/red-2026-12-03.txt`。
5. **R7** 一句话文案。
6. **S3**：枚举 App 真调的端点 → Tier 0 八端点+流 → 原生选路。
7. **S2** 继续不排期。

---

## §10 规矩（上一轮踩过的坑）

- **一次只做一段**：S1 收干净 → S3 → S2 没排期；不许自己重排，也不许“顺手”做下一段。
- **做完出包、给判据、等人验**：没验完不开始第二段。
- **不用排除法写法**：默认值、能力、启动方式都用正面属性，两半（Dart/Kotlin）同一套解码。
- **危险删除只在克隆/临时目录跑**：不在手机 `/sdcard`、不在旧 `/root/up/up` 跑测试清理。
- **不卸载 DSH ε**：覆盖安装；签名问题用你的核心破解解决。
- **不把“网页还能打开”当进程还活着**：service worker 会缓存外壳；判进程看 `/proc`。
