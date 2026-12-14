# DSH 会话迁移：/Users/lin/Desktop/压缩包软件 → /Users/lin/project/压缩包软件

这个目录里的脚本把 DSH 中绑定在**旧路径**上的会话，连日志、缓存、工作区登记一起迁到**新路径**，迁完后旧路径（含临时符号链接）可以彻底删掉。

## 当前状态（2026-11-19 20:2x，迁移已完成 ✅）

| 项目 | 状态 |
|---|---|
| 文件实体 | ✅ `/Users/lin/project/压缩包软件`（77 文件 / 27 目录 / 12 MB，无失效软链） |
| `/Users/lin/Desktop/压缩包软件` | ✅ 已删除（软链也没了） |
| 会话目录 | ✅ `~/.dsh/sessions/--Users-lin-project-~538B~…--/`，旧的 Desktop 编码目录已清空删除 |
| 会话日志头 cwd | ✅ 两段日志解码后均为 `/Users/lin/project/压缩包软件`（1666 帧 / 3041 行完整，0 帧解压失败） |
| `workspace.json` | ✅ 工作区「压缩包软件」→ `/Users/lin/project/压缩包软件` |
| `session_projcache` 元数据 | ✅ 两个会话 `identity.cwd` 已是新路径 |
| 聊天正文里的旧路径 | 保留不改（历史记录，已确认只出现在消息正文，非元数据） |
| 备份 | `~/dsh-migrate-backup-20261119-202617/`（回滚用 `--restore`） |

> 自检口径说明：早期版本用 `grep` 整份缓存文件判断“是否还有旧路径”，会把**聊天正文里的历史字样**误报成失败。
> 现已改为只检查元数据字段（`identity.cwd` / `workingDirectory` / `forgeWorktree.cwd`），正文命中只作为提示。

## 为什么需要这一刀

DSH 的会话不是按"工作区名字"存的，而是按**启动时的绝对路径**存的：

- 日志目录名是路径的编码：`~/.dsh/sessions/--Users-lin-Desktop-~538B~...--/`
- 日志第一行（会话头）里也写着 `"cwd":"/Users/lin/Desktop/压缩包软件"`，加载时会用头里的 cwd 反推它应该在哪个目录，不一致就报 `corrupt session log`
- 界面侧还有两处副本：`session_projcache/sessions/<id>.json` 的 `identity.cwd`、`workingDirectory`、`forgeWorktree.cwd`，以及 `storages/workspace.json` 里工作区的 `path`

所以"彻底摆脱旧路径"= 改日志头 + 移目录 + 同步这三处元数据，缺一不可。

## 前置条件（必须）

1. **完全退出 DSH**：菜单 → 退出（⌘Q），确认 Dock 里图标消失。
   关窗口不算退出。可以在终端确认：

   ```bash
   # 主进程的可靠查法（pgrep -f 对全路径不可靠，用 ps 看 comm）
   ps -Ao comm | grep -F "/Applications/DSH NEXT.app/Contents/MacOS/DSH NEXT" || echo "已完全退出"
   ```

2. 新路径存在：`/Users/lin/project/压缩包软件`（已确认存在）

## 操作步骤

### 方式一：双击（推荐）

在 Finder 里双击 **`run-migration.command`**。它会：

1. 检查 DSH 是否真的退出了 —— 没退就提示你 ⌘Q，按回车可**反复重测**（不必重开脚本），输入 `q` 放弃；
2. 跑一遍**只读检查**，打印将要迁移的内容；
3. 问你 `y` 才真正执行；
4. 执行完**自动自检**（新路径 / 旧软链 / 会话目录 / 工作区登记 / 缓存残留 / 备份），逐项打勾或打叉；
5. 自检有问题会直接告诉你怎么回滚。

脚本还有两个可单用的开关：

```bash
./run-migration.command --verify-only   # 任何时候只看自检结果，不改任何东西
./run-migration.command --restore       # 回滚到最近一次备份（先 ⌘Q 退出 DSH）
```

> 关于退出检测：本机 `pgrep -f` 对主进程的全路径匹配不可靠（只能命中 Helper 子进程），
> 所以脚本用 `ps -Ao comm` 精确匹配主进程 + `pgrep` 片段兜底，两者任一命中就判定为"仍在运行"。

> 如果双击提示"无法打开，因为无法验证开发者"：右键 → 打开 → 仍要打开；或在"系统设置 → 隐私与安全性"里允许。

### 方式二：终端

```bash
cd "/Users/lin/project/压缩包软件/tools/dsh-migrate"

# 1) 只看计划，不改任何东西
ELECTRON_RUN_AS_NODE=1 "/Applications/DSH NEXT.app/Contents/MacOS/DSH NEXT" migrate.mjs --dry-run

# 2) 执行
ELECTRON_RUN_AS_NODE=1 "/Applications/DSH NEXT.app/Contents/MacOS/DSH NEXT" migrate.mjs --apply
```

（用 DSH 自带的 Electron 当 Node，是因为系统没有 node，而改写 zstd 日志需要支持 zstd 的运行时。）

## 脚本做了什么

| 步骤 | 动作 |
|---|---|
| 备份 | 复制到 `~/dsh-migrate-backup-<时间戳>/`（旧会话目录 + workspace.json + 两份会话缓存） |
| 日志 | 逐帧解压 `session.v4.jsonl.zstd`，只改写**会话头**的 `cwd`，其余帧按原字节保留；写临时文件→自检（帧数、行数、头 cwd）→原子改名 |
| 目录 | 把两个会话目录搬到新路径编码的目录；删掉旧目录（旧目录空了就一并删除） |
| 缓存 | `session_projcache` 里的 `identity.cwd` / `workingDirectory` / `forgeWorktree.cwd`，以及 goal 目标文字里的旧路径 |
| 工作区 | `workspace.json` 中工作区 `77e4c367-…`（标题「压缩包软件」）的 `path` 改为新路径 |
| 收尾 | 删除 `/Users/lin/Desktop/压缩包软件` 符号链接；最后再解码一遍做校验 |

**不动的**：聊天正文里出现过的旧路径字样（那是历史记录）、本对话（它不属于旧工作区）、其他工作区。

## 回滚

```bash
cd "/Users/lin/project/压缩包软件/tools/dsh-migrate"
./run-migration.command --restore
# 等价于：
# ELECTRON_RUN_AS_NODE=1 "/Applications/DSH NEXT.app/Contents/MacOS/DSH NEXT" migrate.mjs --restore
```

（同样要先用 ⌘Q 退出 DSH；会使用最近一次备份，并把旧路径符号链接恢复回来。）

## 迁移后检查清单

1. 重新打开 DSH，侧边栏「压缩包软件」工作区路径应为 `/Users/lin/project/压缩包软件`；
2. 两个旧聊天都能打开继续对话（`session-30dadf4e…` 那个长会话、`session-97c1f4f4…`）；
3. 在聊天里发一句"pwd"或让它跑个只读命令，确认工作目录是新路径；
4. `/Users/lin/Desktop/压缩包软件` 已不存在；
5. 一切正常后，可以删除 `~/dsh-migrate-backup-*` 备份与本目录 `tools/dsh-migrate/`。

## 风险说明

- 改写的是 DSH 私有存储格式，**不是官方支持的迁移**；脚本已对两段真实日志做过只读演练（帧数/行数/头 cwd 全部一致），并有自动备份与 `--restore`。
- 迁移期间如果 DSH 被重新打开，可能出现会话被双写；脚本已用进程检测挡住这种情况——**请务必等它跑完再开 DSH**。
- 若迁移后 DSH 提示某个会话损坏：立刻退出 DSH，执行 `--restore`，把输出发给助手。
