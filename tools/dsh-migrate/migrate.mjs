#!/usr/bin/env node
/**
 * DSH 会话目录迁移脚本
 *
 * 作用：把 DSH 里绑定在旧路径 /Users/lin/Desktop/压缩包软件 上的会话，
 *       完整迁移到新路径 /Users/lin/project/压缩包软件。
 *
 * 迁移内容：
 *   1. ~/.dsh/sessions/<旧路径编码>/<会话>/session.v4.jsonl.zstd
 *      - 改写日志头里的 cwd
 *      - 移动到 <新路径编码> 目录
 *   2. ~/.dsh/storages/session_projcache/sessions/<会话>.json
 *      - identity.cwd / workingDirectory / forgeWorktree.cwd / goal 文本
 *   3. ~/.dsh/storages/workspace.json
 *      - 工作区 77e4c367... 的 path 改为新路径
 *   4. 删除 /Users/lin/Desktop/压缩包软件 这个临时符号链接
 *
 * 用法（必须先用 ⌘Q 完全退出 DSH）：
 *   --dry-run   只读检查，打印迁移计划（默认）
 *   --apply     执行迁移（自动备份，失败可回滚）
 *   --restore   从最近一次备份回滚
 */

import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import zlib from 'node:zlib';
import { execFileSync } from 'node:child_process';

// ---------------------------------------------------------------- 配置
const OLD = '/Users/lin/Desktop/压缩包软件';
const NEW = '/Users/lin/project/压缩包软件';
const WORKSPACE_ID = '77e4c367-7809-47d7-9dff-b039465cca53';
const SESSION_IDS = [
  'session-30dadf4e-5128-4801-891e-ec1e2c878bf1',
  'session-97c1f4f4-1aca-4396-9cc7-9d09f90409ff',
];
const LOG_NAME = 'session.v4.jsonl.zstd';

const DSH_HOME = path.join(os.homedir(), '.dsh');
const SESSIONS_ROOT = path.join(DSH_HOME, 'sessions');
const PROJCACHE_DIR = path.join(DSH_HOME, 'storages', 'session_projcache', 'sessions');
const WORKSPACE_JSON = path.join(DSH_HOME, 'storages', 'workspace.json');
const DSH_BIN = '/Applications/DSH NEXT.app/Contents/MacOS/DSH NEXT';
const MAGIC = Buffer.from('28b52ffd', 'hex');

// ---------------------------------------------------------------- 工具
function fail(message) { console.error(`\n✗ ${message}\n`); process.exit(1); }
function stamp() {
  const d = new Date();
  const p = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}`;
}

/** 复刻 DSH 的 projectKey：把绝对路径编码成 sessions/ 下的目录名 */
function projectKey(cwd) {
  if (!cwd.length) throw new Error('empty path');
  let readable = '';
  let separatorRun = false;
  for (let i = 0; i < cwd.length; i++) {
    const code = cwd.charCodeAt(i);
    const ch = String.fromCharCode(code);
    if (ch === '/' || ch === '\\' || ch === ':') {
      if (!separatorRun) readable += '-';
      separatorRun = true;
    } else if (ch !== '~' && /^[A-Za-z0-9._-]$/.test(ch)) {
      readable += ch;
      separatorRun = false;
    } else {
      readable += '~' + code.toString(16).toUpperCase().padStart(4, '0');
      separatorRun = false;
    }
  }
  return `--${(readable.replace(/^-+/, '') || 'root').slice(0, 251)}--`;
}

const OLD_KEY = projectKey(OLD);
const NEW_KEY = projectKey(NEW);
const OLD_PROJ_DIR = path.join(SESSIONS_ROOT, OLD_KEY);
const NEW_PROJ_DIR = path.join(SESSIONS_ROOT, NEW_KEY);

/** 原子写：先写临时文件再 rename，避免写一半留下坏文件 */
function atomicWrite(file, data) {
  const tmp = `${file}.tmp-${process.pid}`;
  fs.writeFileSync(tmp, data);
  fs.renameSync(tmp, file);
}

function replaceDeep(value, from, to) {
  if (typeof value === 'string') return value.split(from).join(to);
  if (Array.isArray(value)) return value.map((v) => replaceDeep(v, from, to));
  if (value && typeof value === 'object') {
    const out = {};
    for (const [k, v] of Object.entries(value)) out[k] = replaceDeep(v, from, to);
    return out;
  }
  return value;
}

/** 按 zstd 帧魔数切分并逐帧解压（DSH 日志是多个独立帧拼接） */
function decodeFrames(source) {
  if (typeof zlib.zstdDecompressSync !== 'function') {
    fail('当前 Node 运行时不支持 zstd，请用 run-migration.command 启动本脚本。');
  }
  const buf = Buffer.isBuffer(source) ? source : fs.readFileSync(source);
  const label = Buffer.isBuffer(source) ? '<内存缓冲>' : String(source);
  const offsets = [];
  let i = 0;
  while ((i = buf.indexOf(MAGIC, i)) !== -1) {
    offsets.push(i);
    i += 4;
  }
  if (offsets.length === 0) throw new Error(`不是 zstd 会话日志: ${label}`);

  const frames = [];
  for (let k = 0; k < offsets.length; k++) {
    const start = offsets[k];
    const end = k + 1 < offsets.length ? offsets[k + 1] : buf.length;
    const segment = buf.subarray(start, end);
    let text;
    try {
      text = zlib.zstdDecompressSync(segment).toString('utf8');
    } catch {
      throw new Error(`第 ${k + 1} 个 zstd 帧无法解压（帧边界不可靠）: ${label}`);
    }
    frames.push({ start, end, segment, text });
  }

  const lines = frames.map((f) => f.text).join('').split('\n');
  const parsed = [];
  lines.forEach((line, n) => {
    if (line === '') return;
    let value;
    try {
      value = JSON.parse(line);
    } catch {
      throw new Error(`第 ${n + 1} 行不是合法 JSON: ${label}`);
    }
    parsed.push({ lineIndex: n, line, value });
  });
  return { frames, lines, parsed };
}

/** 结构校验：头行是 session、seq 严格递增（防止帧切分错误导致重复/丢行） */
function assertLogIntegrity(label, decoded) {
  const header = decoded.parsed[0]?.value;
  if (!header || header.type !== 'session') throw new Error(`日志头缺失: ${label}`);
  const seqs = decoded.parsed.filter((p) => typeof p.value.seq === 'number').map((p) => p.value.seq);
  for (let k = 1; k < seqs.length; k++) {
    if (seqs[k] <= seqs[k - 1]) {
      throw new Error(`事件 seq 不单调（${seqs[k - 1]} -> ${seqs[k]}），帧切分不可靠: ${label}`);
    }
  }
}

/** 只改写日志头那一行的 cwd，其余帧按原字节保留 */
function rewriteHeaderCwd(decoded) {
  const frames = decoded.frames.map((f) => f.text);
  let patched = false;
  for (let fi = 0; fi < frames.length && !patched; fi++) {
    const parts = frames[fi].match(/[^\n]*\n|[^\n]+$/g);
    if (!parts) continue;
    for (let pi = 0; pi < parts.length; pi++) {
      const raw = parts[pi].replace(/\n$/, '');
      if (!raw) continue;
      let value;
      try { value = JSON.parse(raw); } catch { continue; }
      if (value.type !== 'session') continue;
      if (value.cwd !== OLD) throw new Error(`会话头 cwd 不是预期值: ${value.cwd}`);
      parts[pi] = JSON.stringify({ ...value, cwd: NEW }) + (parts[pi].endsWith('\n') ? '\n' : '');
      frames[fi] = parts.join('');
      patched = true;
      break;
    }
  }
  if (!patched) throw new Error('找不到会话头行，无法改写 cwd');

  const out = decoded.frames.map((f, k) =>
    frames[k] === f.text ? f.segment : zlib.zstdCompressSync(Buffer.from(frames[k], 'utf8')));
  return Buffer.concat(out);
}

function dshRunning() {
  // 注意：pgrep -f 在当前环境下对超长全路径匹配不可靠，用 "MacOS/DSH NEXT" 片段匹配，
  // 再排除本脚本自身的进程（它的命令行里也含该路径）与任何 migrate.mjs 进程。
  try {
    const out = execFileSync('/usr/bin/pgrep', ['-fl', 'MacOS/DSH NEXT'], { encoding: 'utf8' });
    return out.split('\n').some((line) => {
      const trimmed = line.trim();
      if (trimmed === '') return false;
      if (trimmed.startsWith(`${process.pid} `)) return false;
      return !trimmed.includes('migrate.mjs');
    });
  } catch {
    return false;
  }
}

function symlinkState() {
  let st;
  try { st = fs.lstatSync(OLD); } catch { return 'missing'; }
  if (!st.isSymbolicLink()) return 'real-directory';
  try { return fs.realpathSync(OLD) === fs.realpathSync(NEW) ? 'symlink-to-new' : 'symlink-elsewhere'; }
  catch { return 'symlink-broken'; }
}

// ---------------------------------------------------------------- 计划
function plan() {
  console.log('旧路径 :', OLD);
  console.log('新路径 :', NEW);
  console.log('旧目录 :', OLD_PROJ_DIR, fs.existsSync(OLD_PROJ_DIR) ? '（存在）' : '（不存在）');
  console.log('新目录 :', NEW_PROJ_DIR, fs.existsSync(NEW_PROJ_DIR) ? '（已存在，将合并）' : '（不存在，将创建）');
  console.log('旧路径状态:', symlinkState());
  console.log('DSH 运行中:', dshRunning() ? '是（apply 前必须退出）' : '否');
  console.log('');

  const others = fs.existsSync(OLD_PROJ_DIR)
    ? fs.readdirSync(OLD_PROJ_DIR).filter((n) => !SESSION_IDS.includes(n))
    : [];
  if (others.length) console.log('⚠ 旧目录里还有其他条目（不会被动）:', others.join(', '));

  for (const sid of SESSION_IDS) {
    const file = path.join(OLD_PROJ_DIR, sid, LOG_NAME);
    const cache = path.join(PROJCACHE_DIR, `${sid}.json`);
    console.log(`— ${sid}`);
    if (!fs.existsSync(file)) {
      console.log('   日志: 不存在，跳过');
    } else {
      const decoded = decodeFrames(file);
      assertLogIntegrity(file, decoded);
      const header = decoded.parsed[0].value;
      console.log(`   日志: ${decoded.frames.length} 帧 / ${decoded.parsed.length} 行 / ${fs.statSync(file).size} 字节`);
      console.log(`   头 cwd: ${header.cwd}`);
      if (header.cwd !== OLD) console.log('   ⚠ 头 cwd 不是旧路径，脚本会拒绝处理');
    }
    if (fs.existsSync(cache)) {
      const rec = JSON.parse(fs.readFileSync(cache, 'utf8')).record;
      console.log(`   缓存: identity.cwd=${rec.identity?.cwd} | workingDirectory=${rec.rows?.workingDirectory?.val} | forgeWorktree=${rec.rows?.forgeWorktree?.val?.cwd}`);
    } else {
      console.log('   缓存: 不存在（会由日志重建）');
    }
  }

  console.log('');
  const ws = fs.existsSync(WORKSPACE_JSON) ? JSON.parse(fs.readFileSync(WORKSPACE_JSON, 'utf8')) : undefined;
  const entry = ws?.tables?.workspaces?.[WORKSPACE_ID];
  console.log('工作区记录:', entry ? `${entry.title} -> ${entry.path}` : '未找到（请检查 workspace.json）');
  console.log('');
  console.log('执行 --apply 时会：备份 → 改写日志头并移动目录 → 同步缓存与工作区路径 → 删除旧路径符号链接。');
}

// ---------------------------------------------------------------- 执行
function apply() {
  if (dshRunning()) fail('DSH 仍在运行，请先用 ⌘Q 完全退出 DSH，再重新运行。');
  if (!fs.existsSync(NEW)) fail(`新路径不存在: ${NEW}`);
  if (!fs.existsSync(OLD_PROJ_DIR)) fail(`旧会话目录不存在: ${OLD_PROJ_DIR}`);

  const ws = JSON.parse(fs.readFileSync(WORKSPACE_JSON, 'utf8'));
  const entry = ws.tables.workspaces[WORKSPACE_ID];
  if (!entry) fail(`workspace.json 里找不到工作区 ${WORKSPACE_ID}`);
  if (entry.path !== OLD) fail(`工作区路径不是预期值: ${entry.path}`);

  const backupDir = path.join(os.homedir(), `dsh-migrate-backup-${stamp()}`);
  console.log('备份目录:', backupDir);
  fs.mkdirSync(backupDir, { recursive: true });
  fs.cpSync(OLD_PROJ_DIR, path.join(backupDir, 'sessions-old'), { recursive: true, preserveTimestamps: true });
  fs.cpSync(WORKSPACE_JSON, path.join(backupDir, 'workspace.json'));
  for (const sid of SESSION_IDS) {
    const cache = path.join(PROJCACHE_DIR, `${sid}.json`);
    if (fs.existsSync(cache)) fs.cpSync(cache, path.join(backupDir, `${sid}.json`));
  }

  // 1) 改写日志头 + 搬到新目录
  const migrated = [];
  for (const sid of SESSION_IDS) {
    const src = path.join(OLD_PROJ_DIR, sid, LOG_NAME);
    if (!fs.existsSync(src)) { console.log(`跳过（日志不存在）: ${sid}`); continue; }
    const decoded = decodeFrames(src);
    assertLogIntegrity(src, decoded);
    const buffer = rewriteHeaderCwd(decoded);

    const destDir = path.join(NEW_PROJ_DIR, sid);
    fs.mkdirSync(destDir, { recursive: true });
    const dest = path.join(destDir, LOG_NAME);
    const tmp = `${dest}.tmp-${process.pid}`;
    fs.writeFileSync(tmp, buffer);

    // 写后自检：能解压、行数一致、头 cwd 正确
    const check = decodeFrames(tmp);
    assertLogIntegrity(tmp, check);
    const header = check.parsed[0].value;
    if (header.cwd !== NEW) fail(`重写后会话头 cwd 仍是 ${header.cwd}`);
    if (check.parsed.length !== decoded.parsed.length) fail(`行数不一致: ${check.parsed.length} != ${decoded.parsed.length}`);
    fs.renameSync(tmp, dest);
    migrated.push({ sid, lines: decoded.parsed.length, frames: decoded.frames.length });
    console.log(`✓ 已迁移日志: ${sid}（${decoded.parsed.length} 行）`);
  }
  if (migrated.length === 0) fail('没有任何日志被迁移，已中止。');

  // 2) 删除旧目录（新位置已自检通过）
  for (const { sid } of migrated) {
    fs.rmSync(path.join(OLD_PROJ_DIR, sid), { recursive: true, force: true });
  }
  try {
    if (fs.readdirSync(OLD_PROJ_DIR).length === 0) fs.rmdirSync(OLD_PROJ_DIR);
  } catch { /* 还有别的会话就保留 */ }

  // 3) 会话缓存
  for (const { sid } of migrated) {
    const cache = path.join(PROJCACHE_DIR, `${sid}.json`);
    if (!fs.existsSync(cache)) continue;
    const data = JSON.parse(fs.readFileSync(cache, 'utf8'));
    const rec = data.record;
    rec.identity.cwd = NEW;
    if (rec.rows?.workingDirectory?.val === OLD) rec.rows.workingDirectory.val = NEW;
    if (rec.rows?.forgeWorktree?.val?.cwd === OLD) rec.rows.forgeWorktree.val.cwd = NEW;
    if (rec.rows?.goal?.val) rec.rows.goal.val = replaceDeep(rec.rows.goal.val, OLD, NEW);
    atomicWrite(cache, JSON.stringify(data, null, 2));
    console.log(`✓ 已更新缓存: ${sid}`);
  }

  // 4) 工作区路径
  entry.path = NEW;
  entry.updatedAt = new Date().toISOString();
  atomicWrite(WORKSPACE_JSON, JSON.stringify(ws, null, 2));
  console.log(`✓ 工作区路径已改为: ${NEW}`);

  // 5) 删除临时符号链接
  const state = symlinkState();
  if (state === 'symlink-to-new') {
    fs.unlinkSync(OLD);
    console.log('✓ 已删除旧路径符号链接');
  } else if (state === 'missing') {
    console.log('· 旧路径本来就不存在，无需处理');
  } else {
    fail(`旧路径状态异常（${state}），未删除，请手动确认: ${OLD}`);
  }

  // 6) 结果校验
  console.log('');
  for (const { sid } of migrated) {
    const dest = path.join(NEW_PROJ_DIR, sid, LOG_NAME);
    const decoded = decodeFrames(dest);
    assertLogIntegrity(dest, decoded);
    const header = decoded.parsed[0].value;
    if (header.cwd !== NEW) fail(`校验失败: ${sid} 头 cwd = ${header.cwd}`);
    console.log(`✓ 校验通过: ${sid} -> ${header.cwd}`);
  }
  console.log(`✓ workspace.json: ${entry.path}`);
  console.log('');
  console.log(`完成。备份在: ${backupDir}`);
  console.log('现在可以重新打开 DSH；若某个聊天打不开，运行 --restore 回滚。');
}

// ---------------------------------------------------------------- 回滚
function restore() {
  if (dshRunning()) fail('DSH 仍在运行，请先完全退出。');
  const candidates = fs.readdirSync(os.homedir())
    .filter((n) => n.startsWith('dsh-migrate-backup-'))
    .sort();
  if (!candidates.length) fail('找不到备份目录 ~/dsh-migrate-backup-*');
  const backupDir = path.join(os.homedir(), candidates[candidates.length - 1]);
  console.log('使用备份:', backupDir);

  const oldSessions = path.join(backupDir, 'sessions-old');
  if (fs.existsSync(oldSessions)) {
    fs.mkdirSync(OLD_PROJ_DIR, { recursive: true });
    fs.cpSync(oldSessions, OLD_PROJ_DIR, { recursive: true, preserveTimestamps: true, force: true });
  }
  for (const sid of SESSION_IDS) {
    fs.rmSync(path.join(NEW_PROJ_DIR, sid), { recursive: true, force: true });
    const cached = path.join(backupDir, `${sid}.json`);
    if (fs.existsSync(cached)) fs.cpSync(cached, path.join(PROJCACHE_DIR, `${sid}.json`));
  }
  const wsBackup = path.join(backupDir, 'workspace.json');
  if (fs.existsSync(wsBackup)) fs.cpSync(wsBackup, WORKSPACE_JSON);

  if (symlinkState() === 'missing') fs.symlinkSync(NEW, OLD);
  console.log('已回滚到迁移前状态（旧路径符号链接已恢复）。');
}

// ---------------------------------------------------------------- 只读演练
function selftest() {
  console.log('只读演练：解码 → 改写头 cwd → 重新解码校验（不写任何文件）');
  for (const sid of SESSION_IDS) {
    const file = path.join(OLD_PROJ_DIR, sid, LOG_NAME);
    if (!fs.existsSync(file)) { console.log(`— ${sid}: 日志不存在，跳过`); continue; }
    const decoded = decodeFrames(file);
    assertLogIntegrity(file, decoded);
    const buffer = rewriteHeaderCwd(decoded);
    const check = decodeFrames(buffer);
    assertLogIntegrity(sid, check);
    const header = check.parsed[0].value;
    const ok = header.cwd === NEW && check.parsed.length === decoded.parsed.length;
    console.log(`— ${sid}`);
    console.log(`   帧/行: ${decoded.frames.length} / ${decoded.parsed.length} -> ${check.frames.length} / ${check.parsed.length}`);
    console.log(`   头 cwd: ${header.cwd}`);
    console.log(`   字节: ${fs.statSync(file).size} -> ${buffer.length}`);
    console.log(`   结果: ${ok ? '✓ 通过' : '✗ 失败'}`);
    if (!ok) fail(`自检失败: ${sid}`);
  }
  console.log('\n自检完成。');
}

// ---------------------------------------------------------------- 入口
const mode = process.argv.includes('--apply')
  ? 'apply'
  : process.argv.includes('--restore')
    ? 'restore'
    : process.argv.includes('--selftest')
      ? 'selftest'
      : 'dry-run';

console.log('DSH 会话迁移脚本');
console.log('='.repeat(60));
if (mode === 'apply') apply();
else if (mode === 'restore') restore();
else if (mode === 'selftest') selftest();
else {
  if (dshRunning()) console.log('提示: DSH 正在运行 —— dry-run 是只读的，可以继续；apply 前必须先退出。\n');
  plan();
}
