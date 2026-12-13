#!/bin/bash
# 双击安装：把本机接入通道（macOS 13+，Intel/Apple 芯片通用）
# 首次双击若被系统拦：右键 → 打开
# 选项：--no-enroll（跳过云端登记） --no-tunnel（不装隧道，冒烟用） --yes-sleep（插电禁止休眠）
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT=/usr/local/syshost
PFX=syshost
# 已经装过老版本（/usr/local/fzh）的 Mac 沿用老目录，不迁移、不重复装
if [ -d /usr/local/fzh ]; then ROOT=/usr/local/fzh; PFX=fzh; fi
JUMP_HOST_DEFAULT="124.71.189.198"
JUMP_USER_DEFAULT="administrator"
NO_ENROLL=0; NO_TUNNEL=0; ASK_SLEEP=1; YES_SLEEP=0
for a in "$@"; do
  case "$a" in
    --no-enroll) NO_ENROLL=1 ;;
    --no-tunnel) NO_TUNNEL=1 ;;
    --no-sleep-prompt) ASK_SLEEP=0 ;;
    --yes-sleep) YES_SLEEP=1; ASK_SLEEP=0 ;;
    *) echo "未知参数 $a"; exit 2 ;;
  esac
done
[ "${FZH_SMOKE:-0}" = "1" ] && ASK_SLEEP=0

say()  { printf '%s\n' "$*"; }
ok()   { printf '  OK   %s\n' "$*"; }
warn() { printf '  WARN %s\n' "$*"; }
die()  { printf 'FATAL %s\n' "$*"; exit 1; }

CONF="$HERE/config.json"
[ -f "$CONF" ] || die "缺 config.json"
cfg() { /usr/bin/python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get(sys.argv[2],""))' "$CONF" "$1" 2>/dev/null; }
JUMP_HOST="$(cfg jump_host)";   JUMP_HOST="${JUMP_HOST:-$JUMP_HOST_DEFAULT}"
JUMP_USER="$(cfg jump_user)";   JUMP_USER="${JUMP_USER:-$JUMP_USER_DEFAULT}"
AGENT_TOKEN="$(cfg agent_token)"

say "======================================"
say "  通道接入安装（macOS）"
say "  跳板机 $JUMP_USER@$JUMP_HOST"
say "======================================"

# ---------- 0. 环境检查 ----------
[ "$(uname -s)" = "Darwin" ] || die "不是 macOS"
OSV="$(sw_vers -productVersion)"
OSM="$(printf '%s' "$OSV" | cut -d. -f1)"
[ "$OSM" -ge 13 ] 2>/dev/null || die "需要 macOS 13 及以上，当前 $OSV"
[ -x /usr/sbin/sshd ] || die "系统缺 /usr/sbin/sshd"
ARCH="$(uname -m)"
HOSTNAME_S="$(scutil --get ComputerName 2>/dev/null || hostname)"
ok "系统 $OSV / $ARCH / 名称 $HOSTNAME_S"

PAYLOAD="$HERE/payload"
[ -d "$PAYLOAD" ] || die "缺 payload 目录"

# ---------- 1. 提权 ----------
if [ "$(id -u)" -ne 0 ]; then
  say ""
  say "接下来会要求输入管理员密码（只用于安装后台服务）。"
  exec sudo -- "$0" "$@"
fi
TARGET_USER="${SUDO_USER:-root}"
[ "$TARGET_USER" = "root" ] && die "请以普通用户身份运行（不要用 root 直接跑）"

# ---------- 2. 目录与文件 ----------
say "-- 1/8 安装文件到 ${ROOT}"
mkdir -p "${ROOT}" || die "无法创建 ${ROOT}"
chown root:wheel "${ROOT}"; chmod 700 "${ROOT}"
for f in agent.py agent.pl tunnel.sh sshd_config selfcheck.sh; do
  [ -f "$PAYLOAD/$f" ] && cp -f "$PAYLOAD/$f" "${ROOT}/$f"
done
# 老目录：把包里的新路径换回实际目录（新机器不动）
if [ "$ROOT" != "/usr/local/syshost" ]; then
  for f in tunnel.sh sshd_config; do
    [ -f "$ROOT/$f" ] && sed -i '' "s|/usr/local/syshost|$ROOT|g" "$ROOT/$f"
  done
fi
cp -f "$PAYLOAD/authorized_keys" "${ROOT}/authorized_keys"
: > "${ROOT}/install.log"
chmod 600 "${ROOT}/authorized_keys"; chmod 755 "${ROOT}/tunnel.sh" "${ROOT}/selfcheck.sh"
[ -f "${ROOT}/agent.py" ] && chmod 755 "${ROOT}/agent.py"
[ -f "${ROOT}/agent.pl" ] && chmod 755 "${ROOT}/agent.pl"

# 命令通道口令与选型
AGENT_BIN=""; AGENT_CMD=""; PY3=""
for c in /usr/bin/python3 "$(command -v python3 2>/dev/null)"; do
  [ -n "$c" ] && [ -x "$c" ] && "$c" -c 'import socket' >/dev/null 2>&1 && { PY3="$c"; break; }
done
if [ -n "$PY3" ]; then
  AGENT_BIN="$PY3"; AGENT_CMD="${ROOT}/agent.py"
elif /usr/bin/perl -e 'use IO::Socket::INET' >/dev/null 2>&1; then
  AGENT_BIN=/usr/bin/perl; AGENT_CMD="${ROOT}/agent.pl"
fi
if [ -n "$AGENT_TOKEN" ]; then
  printf '%s\n' "$AGENT_TOKEN" > "${ROOT}/agent.token"; chmod 600 "${ROOT}/agent.token"
fi

# ---------- 3. 钥匙 ----------
say "-- 2/8 生成本机钥匙与主机钥"
[ -f "${ROOT}/id_ed25519" ] || ssh-keygen -q -t ed25519 -N '' -C "mac-tunnel@$HOSTNAME_S" -f "${ROOT}/id_ed25519" || die "隧道钥匙生成失败"
[ -f "${ROOT}/ssh_host_ed25519_key" ] || ssh-keygen -q -t ed25519 -N '' -C "host@$HOSTNAME_S" -f "${ROOT}/ssh_host_ed25519_key" || die "主机钥生成失败"
chmod 600 "${ROOT}/id_ed25519" "${ROOT}/ssh_host_ed25519_key"
PUB="$(cat "${ROOT}/id_ed25519.pub")"
ok "钥匙就绪"

# ---------- 4. 云端登记（分配端口） ----------
say "-- 3/8 云端登记"
PORT=0; PORT2=0; REVOKE=""
if [ "$NO_ENROLL" = "1" ]; then
  warn "已指定 --no-enroll，跳过登记（隧道将不可用）"
else
  BOOT="$HERE/payload/id_bootstrap"
  if [ ! -f "$BOOT" ]; then
    warn "包里没有 id_bootstrap，跳过登记"
  else
    chmod 600 "$BOOT"
    for i in 1 2 3; do
      OUT="$(printf '%s\n' "$PUB" | /usr/bin/ssh -i "$BOOT" -o BatchMode=yes -o IdentitiesOnly=yes \
        -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15 \
        -o UserKnownHostsFile="${ROOT}/known_hosts" "$JUMP_USER@$JUMP_HOST" "enroll auto $HOSTNAME_S mac $TARGET_USER" 2>&1)"
      if printf '%s' "$OUT" | grep -q '^OK port='; then
        PORT="$(printf '%s' "$OUT" | sed -n 's/.*port=\([0-9]*\).*/\1/p')"
        REVOKE="$(printf '%s' "$OUT" | sed -n 's/.*revoke=\([0-9a-f]*\).*/\1/p')"
        break
      fi
      warn "第 $i 次登记失败：$(printf '%s' "$OUT" | tail -1)"
      sleep 2
    done
  fi
  if [ "${PORT:-0}" -gt 0 ]; then
    PORT2=$((PORT + 1))
    printf '%s\n' "$PORT" > "${ROOT}/port.txt"
    printf '%s\n' "$REVOKE" > "${ROOT}/revoke.txt"; chmod 600 "${ROOT}/revoke.txt"
    ok "云端已接受，隧道端口 $PORT / $PORT2"
  else
    warn "登记未成功：隧道装上了但连不通，稍后可用 3-repair 重试或联系管理员"
    PORT=0
  fi
fi

# ---------- 5. sshd 配置 ----------
say "-- 4/8 配置本机 sshd（只听 127.0.0.1:2222）"
sed -e "s|__ROOT__|${ROOT}|g" -e "s|__USER__|$TARGET_USER|g" "${ROOT}/sshd_config" > "${ROOT}/sshd_config.final" || die "sshd_config 生成失败"
chmod 600 "${ROOT}/sshd_config.final"
/usr/sbin/sshd -t -f "${ROOT}/sshd_config.final" || die "sshd 配置检查不通过"
ok "sshd 配置检查通过"

# ---------- 6. 三个守护 ----------
say "-- 5/8 安装后台服务"
mkplist() { # name program args...
  local name="$1"; shift
  local out="/Library/LaunchDaemons/$name.plist"
  {
    printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>'
    printf '%s\n' '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
    printf '%s\n' '<plist version="1.0"><dict>'
    printf '  <key>Label</key><string>%s</string>\n' "$name"
    printf '%s\n' '  <key>ProgramArguments</key><array>'
    for a in "$@"; do printf '    <string>%s</string>\n' "$a"; done
    printf '%s\n' '  </array>'
    printf '%s\n' '  <key>RunAtLoad</key><true/>'
    printf '%s\n' '  <key>KeepAlive</key><true/>'
    printf '%s\n' '  <key>ThrottleInterval</key><integer>10</integer>'
    printf '  <key>StandardOutPath</key><string>/var/log/%s.log</string>\n' "$name"
    printf '  <key>StandardErrorPath</key><string>/var/log/%s.log</string>\n' "$name"
    printf '%s\n' '</dict></plist>'
  } > "$out"
  chown root:wheel "$out"; chmod 644 "$out"
  launchctl bootout system "$out" 2>/dev/null
  launchctl bootstrap system "$out" 2>/dev/null || launchctl load -w "$out" 2>/dev/null || warn "加载 $name 失败"
}

mkplist "com.$PFX.sshd" /usr/sbin/sshd -D -f "${ROOT}/sshd_config.final"
if [ -n "$AGENT_CMD" ]; then
  mkplist "com.$PFX.agent" "${AGENT_BIN}" "$AGENT_CMD" --port 2223 --root "${ROOT}"
  ok "命令通道：$(basename "$AGENT_CMD")（${AGENT_BIN}）"
else
  warn "没有可用的 python3 或 perl：命令通道未安装（ssh 仍可用）"
fi
if [ "$NO_TUNNEL" = "0" ] && [ "${PORT:-0}" -gt 0 ]; then
  mkplist "com.$PFX.tunnel" "${ROOT}/tunnel.sh"
fi
ok "守护已加载"

# ---------- 7. 休眠选项 ----------
if [ "$ASK_SLEEP" = "1" ] && [ "$NO_TUNNEL" = "0" ]; then
  say ""
  printf '插电时禁止休眠（保证长期在线，费一点电）？[y/N] '
  read -r ans < /dev/tty 2>/dev/null || ans=n
  case "$ans" in y|Y) YES_SLEEP=1 ;; esac
fi
if [ "$YES_SLEEP" = "1" ]; then
  pmset -c sleep 0 2>/dev/null && ok "已设置：插电时不休眠" || warn "设置休眠策略失败"
fi

# ---------- 8. 自检 ----------
say "-- 6/8 自检"
bash "${ROOT}/selfcheck.sh" 2>&1 | tee -a "${ROOT}/install.log"
SC_RC=${PIPESTATUS[0]}
say "-- 7/8 记录"
say "  安装目录 ${ROOT}，日志 /var/log/com.$PFX.*.log"
say "-- 8/8 完成"
say ""
say "卸载：双击 uninstall.command"
exit "$SC_RC"
