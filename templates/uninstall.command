#!/bin/bash
# 卸载：停服务、撤钥匙行、删文件。可重复运行。
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT=/usr/local/syshost
[ -d /usr/local/fzh ] && ROOT=/usr/local/fzh
say() { printf '%s\n' "$*"; }

if [ "$(id -u)" -ne 0 ]; then exec sudo -- "$0" "$@"; fi

say "== 1/4 停后台服务"
for n in com.syshost.tunnel com.syshost.agent com.syshost.sshd com.fzh.tunnel com.fzh.agent com.fzh.sshd; do
  p="/Library/LaunchDaemons/$n.plist"
  if [ -f "$p" ]; then
    launchctl bootout system "$p" 2>/dev/null || launchctl unload -w "$p" 2>/dev/null
    rm -f "$p"
    say "   已移除 $n"
  fi
done
pkill -f "$ROOT/id_ed25519" 2>/dev/null
pkill -f "$ROOT/sshd_config.final" 2>/dev/null

say "== 2/4 撤销云端钥匙行"
PORT=""; TOK=""
[ -f "$ROOT/port.txt" ] && PORT="$(tr -dc '0-9' < "$ROOT/port.txt")"
[ -f "$ROOT/revoke.txt" ] && TOK="$(tr -dc '0-9a-f' < "$ROOT/revoke.txt")"
BOOT="$HERE/payload/id_bootstrap"; [ -f "$BOOT" ] || BOOT="$ROOT/id_bootstrap"
if [ -n "$PORT" ] && [ -n "$TOK" ] && [ -f "$BOOT" ]; then
  chmod 600 "$BOOT" 2>/dev/null
  OUT="$(/usr/bin/ssh -i "$BOOT" -o BatchMode=yes -o IdentitiesOnly=yes \
        -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15 \
        -o UserKnownHostsFile="$ROOT/known_hosts" administrator@124.71.189.198 \
        "revoke $PORT $TOK" 2>&1)"
  say "   云端返回：$(printf '%s' "$OUT" | tail -1)"
else
  say "   跳过（缺端口/令牌/bootstrap 钥）"
fi

say "== 3/4 删文件"
rm -rf "$ROOT"
[ "$ROOT" != /usr/local/syshost ] && rm -rf /usr/local/syshost || true
[ "$ROOT" != /usr/local/fzh ] && rm -rf /usr/local/fzh || true
rm -f /var/log/com.syshost.*.log /var/log/com.fzh.*.log
pmset -c sleep 1 2>/dev/null || true

say "== 4/4 检查残留"
left=0
[ -d "$ROOT" ] && left=1
for p in /Library/LaunchDaemons/com.syshost.*.plist /Library/LaunchDaemons/com.fzh.*.plist; do [ -e "$p" ] && left=1; done
if [ $left -eq 0 ]; then say "   干净：无残留"; else say "   WARN 仍有残留，请手工检查"; fi
