#!/bin/bash
# DSH 会话迁移一键脚本（双击运行）
# 把 DSH 中绑定在旧路径上的会话、工作区登记从 /Users/lin/Desktop/压缩包软件
# 迁到 /Users/lin/project/压缩包软件，并在结束后自检。
#
# 用法：
#   双击运行              —— 完整流程：退出检测 → 只读检查 → 确认 → 执行 → 自检
#   ./run-migration.command --verify-only
#                         —— 只做自检，不修改任何东西（迁移后随时可复查）
#   ./run-migration.command --restore
#                         —— 回滚到最近一次备份（同样需先退出 DSH）
set -u

DIR="$(cd "$(dirname "$0")" && pwd)"
DSH_BIN="/Applications/DSH NEXT.app/Contents/MacOS/DSH NEXT"
MIGRATE="$DIR/migrate.mjs"

OLD="/Users/lin/Desktop/压缩包软件"
NEW="/Users/lin/project/压缩包软件"
DSH_HOME="$HOME/.dsh"
OLD_SESS="$DSH_HOME/sessions/--Users-lin-Desktop-~538B~7F29~5305~8F6F~4EF6--"
NEW_SESS="$DSH_HOME/sessions/--Users-lin-project-~538B~7F29~5305~8F6F~4EF6--"
WORKSPACE_JSON="$DSH_HOME/storages/workspace.json"
PROJCACHE="$DSH_HOME/storages/session_projcache"
SESSIONS="session-30dadf4e-5128-4801-891e-ec1e2c878bf1 session-97c1f4f4-1aca-4396-9cc7-9d09f90409ff"

MODE="${1:-}"

cd "$DIR" || exit 1

pause_exit() {
  if [ -t 0 ]; then
    echo
    read -r -n 1 -p "按任意键关闭此窗口…" _
    echo
  fi
  exit "${1:-0}"
}

hr() { printf '%s\n' "------------------------------------------------------------"; }

# 注意：本机 pgrep -f 对主进程 /Applications/DSH NEXT.app/Contents/MacOS/DSH NEXT
# 匹配不到（只能匹配到 Helper 子进程），所以优先用 ps 的 comm 精确匹配主进程，
# 再用 pgrep 片段兜底，两者任一命中即视为运行中。
dsh_running() {
  if ps -Ao comm= 2>/dev/null | /usr/bin/grep -qF "/Applications/DSH NEXT.app/Contents/MacOS/DSH NEXT"; then
    return 0
  fi
  /usr/bin/pgrep -f "MacOS/DSH NEXT" >/dev/null 2>&1
}

# ---------- 自检 ----------
FAILED=0
ok()   { printf '  ✅ %s\n' "$1"; }
bad()  { printf '  ❌ %s\n' "$1"; FAILED=$((FAILED + 1)); }
warn() { printf '  ⚠️  %s\n' "$1"; }

verify() {
  FAILED=0
  echo "== 自检 =="
  echo

  # 1) 新路径
  if [ -d "$NEW" ]; then ok "新路径存在：$NEW"
  else bad "新路径不存在：$NEW"; fi

  # 2) 旧路径已清理（不再是软链、也不是目录）
  if [ -e "$OLD" ] || [ -L "$OLD" ]; then
    if [ -L "$OLD" ]; then bad "旧路径仍是符号链接（应已被删除）：$OLD -> $(readlink "$OLD")"
    else bad "旧路径仍然存在：$OLD"; fi
  else ok "旧路径已彻底删除：$OLD"; fi

  # 3) 会话目录已改名
  target_sess="$NEW_SESS"
  if [ ! -d "$target_sess" ]; then
    alt="$(ls -d "$DSH_HOME"/sessions/*project*538B* 2>/dev/null | head -1)"
    [ -n "$alt" ] && target_sess="$alt"
  fi
  if [ -d "$target_sess" ]; then ok "会话目录已在新路径编码下：$(basename "$target_sess")"
  else bad "找不到新路径编码的会话目录（${NEW_SESS}）"; fi

  # 4) 两个会话日志都在
  if [ -d "$target_sess" ]; then
    for s in $SESSIONS; do
      if [ -d "$target_sess/$s" ]; then ok "会话日志已迁移：$s"
      else bad "会话日志缺失：$s"; fi
    done
  fi

  # 5) 旧会话目录应已清空
  if [ -d "$OLD_SESS" ]; then
    if [ -z "$(ls -A "$OLD_SESS" 2>/dev/null)" ]; then warn "旧会话目录仍存在但已空（可手动删除）：$OLD_SESS"
    else bad "旧会话目录仍有内容：$OLD_SESS"; fi
  else ok "旧会话目录已删除"; fi

  # 6) workspace.json 中工作区路径
  if [ -f "$WORKSPACE_JSON" ]; then
    out="$(/usr/bin/python3 - "$WORKSPACE_JSON" "$OLD" "$NEW" <<'PY'
import json,sys
path,old,new=sys.argv[1],sys.argv[2],sys.argv[3]
try: d=json.load(open(path,encoding='utf-8'))
except Exception as e: print("ERR|读取失败: %s"%e); raise SystemExit
hits_old=hits_new=0
def walk(o):
    global hits_old,hits_new
    if isinstance(o,dict):
        for k,v in o.items():
            if k in ("path","cwd","workingDirectory","forgeWorktree") and isinstance(v,str):
                pass
            if isinstance(v,dict) and "cwd" in v and isinstance(v["cwd"],str) and v["cwd"]==old: hits_old+=1
            walk(v)
        if isinstance(o.get("path"),str):
            if o["path"]==old: hits_old+=1
            elif o["path"]==new: hits_new+=1
    elif isinstance(o,list):
        for i in o: walk(i)
walk(d)
print("OLD|%d"%hits_old if hits_old else "NEW|%d"%hits_new if hits_new else "NONE|0")
PY
)"
    case "$out" in
      NEW*)  ok "工作区登记已指向新路径" ;;
      OLD*)  bad "工作区登记仍指向旧路径（${WORKSPACE_JSON}）" ;;
      NONE*) warn "工作区登记里没有匹配的路径字段，请人工看一眼 $WORKSPACE_JSON" ;;
      *)     warn "工作区登记检查异常：$out" ;;
    esac
  else
    warn "找不到 $WORKSPACE_JSON"
  fi

  # 7) session_projcache 里两个会话的缓存
  #    只看元数据字段（identity.cwd / workingDirectory / forgeWorktree.cwd），
  #    聊天正文里出现旧路径属于历史记录，迁移有意不改，不能算失败。
  if [ -d "$PROJCACHE/sessions" ]; then
    for s in $SESSIONS; do
      f="$PROJCACHE/sessions/$s.json"
      if [ ! -f "$f" ]; then bad "会话缓存缺失：$(basename "$f")"; continue; fi
      out="$(/usr/bin/python3 - "$f" "$OLD" <<'PY'
import json,sys
path,old=sys.argv[1],sys.argv[2]
try: d=json.load(open(path,encoding='utf-8'))
except Exception as e: print("ERR|读取失败: %s"%e); raise SystemExit
rec=d.get("record",d)
bad=[]
for key in ("identity","forgeWorktree"):
    v=rec.get(key)
    if isinstance(v,dict):
        for k in ("cwd","path","workingDirectory"):
            if v.get(k)==old: bad.append("%s.%s"%(key,k))
for key in ("workingDirectory","cwd"):
    if rec.get(key)==old: bad.append(key)
hist=json.dumps(rec.get("rows"),ensure_ascii=False).count(old) if rec.get("rows") is not None else 0
print(("META_OLD|"+",".join(bad)) if bad else "META_OK|%d"%hist)
PY
)"
      case "$out" in
        META_OK*)
          n="${out#META_OK|}"
          if [ "${n:-0}" -gt 0 ]; then
            ok "会话缓存元数据已指向新路径：$(basename "$f" .json)（正文仍有 $n 处旧路径，属历史记录）"
          else
            ok "会话缓存元数据已指向新路径：$(basename "$f" .json)"
          fi ;;
        META_OLD*) bad "会话缓存元数据仍指旧路径：$(basename "$f")（${out#META_OLD|}）" ;;
        ERR*)      warn "会话缓存检查异常：$(basename "$f")（${out#ERR|}）" ;;
        *)         warn "会话缓存检查返回异常：$out" ;;
      esac
    done
    # 其他会话：只提示，不判定失败
    if /usr/bin/grep -rqs "Desktop/压缩包软件" "$PROJCACHE"/sessions 2>/dev/null; then
      others=$(/usr/bin/grep -rls "Desktop/压缩包软件" "$PROJCACHE"/sessions 2>/dev/null | /usr/bin/grep -v -e "$SESSIONS" | wc -l | tr -d ' ')
      [ "${others:-0}" -gt 0 ] && warn "另有 $others 个会话的缓存出现旧路径字样（多为聊天正文，非本次迁移对象）"
    fi
  else
    warn "找不到 $PROJCACHE/sessions"
  fi

  # 8) 备份
  bk="$(ls -dt "$HOME"/dsh-migrate-backup-* 2>/dev/null | head -1)"
  if [ -n "${bk:-}" ]; then ok "备份存在：$(basename "$bk")（回滚用 --restore）"
  else warn "没有找到备份目录（若执行过 apply 应存在）"; fi

  echo
  if [ "$FAILED" -eq 0 ]; then
    echo "🎉 自检通过：迁移完整。现在可以重新打开 DSH，检查侧边栏「压缩包软件」工作区与两个旧聊天。"
    return 0
  else
    echo "✗ 自检有 $FAILED 项未通过。若刚执行过 apply，可先退出 DSH 再运行："
    echo "  \"$0\" --restore"
    return 1
  fi
}

# ---------- 回滚 ----------
if [ "$MODE" = "--restore" ]; then
  if dsh_running; then
    echo "✗ 检测到 DSH 仍在运行。请先用 ⌘Q 完全退出，再运行本脚本。"
    pause_exit 1
  fi
  echo "== 回滚到最近一次备份 =="
  ELECTRON_RUN_AS_NODE=1 "$DSH_BIN" "$MIGRATE" --restore
  pause_exit $?
fi

# ---------- 仅自检 ----------
if [ "$MODE" = "--verify-only" ]; then
  hr
  verify
  rc=$?
  hr
  pause_exit $rc
fi

# ---------- 完整流程 ----------
hr
echo "DSH 会话迁移：  $OLD"
echo "             ->  $NEW"
hr

if [ ! -x "$DSH_BIN" ] || [ ! -f "$MIGRATE" ]; then
  echo "✗ 找不到 DSH 可执行文件或 migrate.mjs："
  echo "  $DSH_BIN"
  echo "  $MIGRATE"
  pause_exit 1
fi

# 第 0 步：等 DSH 退出（可反复重测，不必重开脚本）
while dsh_running; do
  echo
  echo "✗ 检测到 DSH 仍在运行（改写会话日志时若 DSH 在跑会被双写）。"
  echo "  请用 ⌘Q（菜单 → 退出 DeepSeek Harness）完全退出 DSH —— 关窗口不算退出。"
  echo
  if [ ! -t 0 ]; then
    echo "  当前不是交互终端，无法等待。请退出 DSH 后重新运行本脚本。"
    pause_exit 1
  fi
  read -r -p "  已退出？按回车重新检测（输入 q 放弃）：" answer
  case "$answer" in
    q|Q) echo "已取消，未做任何修改。"; pause_exit 0 ;;
  esac
done
echo "✅ DSH 已退出"

# 第 1 步：只读检查
echo
echo "== 第 1 步：只读检查（不会修改任何东西）=="
echo
ELECTRON_RUN_AS_NODE=1 "$DSH_BIN" "$MIGRATE" --dry-run
status=$?
echo
if [ $status -ne 0 ]; then
  echo "✗ 检查未通过（退出码 $status），未做任何修改。请把上面的输出发给助手。"
  pause_exit 1
fi

# 第 2 步：确认
echo
if [ -t 0 ]; then
  read -r -p "确认按上面的计划执行迁移？输入 y 回车继续，其他任意键取消：" answer
else
  answer="n"
fi
if [ "$answer" != "y" ] && [ "$answer" != "Y" ]; then
  echo "已取消，未做任何修改。"
  pause_exit 0
fi

# 第 3 步：执行
echo
echo "== 第 2 步：执行迁移 =="
echo
ELECTRON_RUN_AS_NODE=1 "$DSH_BIN" "$MIGRATE" --apply
status=$?
echo
if [ $status -ne 0 ]; then
  echo "✗ 迁移中断（退出码 $status）。"
  echo "  如需回滚，退出 DSH 后执行：  \"$0\" --restore"
  pause_exit 1
fi

# 第 4 步：自检
echo
hr
verify
rc=$?
hr
if [ $rc -eq 0 ]; then
  echo
  echo "下一步："
  echo "  1. 重新打开 DSH；"
  echo "  2. 侧边栏「压缩包软件」路径应为 ${NEW}；"
  echo "  3. 两个旧聊天都能打开继续；在聊天里发「pwd」确认工作目录。"
  echo "  4. 确认无误后可删除备份与该 tools/dsh-migrate 目录。"
fi
pause_exit $rc
