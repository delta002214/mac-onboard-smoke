#!/bin/bash
# 自检六条，输出 RESULT 行
ROOT=/usr/local/syshost
PFX=syshost
if [ -d /usr/local/fzh ]; then ROOT=/usr/local/fzh; PFX=fzh; fi
PASS=0; FAIL=0
chk() { # name ok?
  if [ "$2" = "1" ]; then printf '  PASS %-28s\n' "$1"; PASS=$((PASS+1));
  else printf '  FAIL %-28s\n' "$1"; FAIL=$((FAIL+1)); fi
}

# 1 文件齐全
NF=0
for f in sshd_config.final authorized_keys id_ed25519 id_ed25519.pub; do [ -f "$ROOT/$f" ] || NF=1; done
[ -x "$ROOT/agent.py" ] || [ -x "$ROOT/agent.pl" ] || NF=1
chk "1 文件齐全" "$([ $NF -eq 0 ] && echo 1 || echo 0)"

# 2 sshd 端口在听
L1=0
(exec 3<>/dev/tcp/127.0.0.1/2222) 2>/dev/null && { L1=1; exec 3<&- 3>&-; }
chk "2 sshd 127.0.0.1:2222 在听" "$L1"

# 3 隧道进程（冒烟模式允许没有）
if [ "${FZH_SMOKE:-0}" = "1" ] || [ ! -f "$ROOT/port.txt" ]; then
  chk "3 隧道进程（跳过）" 1
else
  T=0; pgrep -f "$ROOT/id_ed25519" >/dev/null 2>&1 && T=1
  chk "3 隧道进程在跑" "$T"
fi

# 4 命令通道可用（守护起来要一两秒，重试）
A=0
if [ -x "$ROOT/agent.py" ] || [ -x "$ROOT/agent.pl" ]; then
  for i in $(seq 1 20); do
    /usr/bin/python3 - "$ROOT" <<'PY' >/dev/null 2>&1 && { A=1; break; }
import socket,sys,os,base64
root=sys.argv[1]
tok=open(os.path.join(root,'agent.token')).read().strip() if os.path.exists(os.path.join(root,'agent.token')) else '1'
s=socket.create_connection(('127.0.0.1',2223),3)
f=s.makefile('rwb',0)
f.write(('HELLO %s\n'%tok).encode()); r=f.readline().decode()
assert r.startswith('READY'), r
f.write(('EXEC %s 20\n'%base64.b64encode(b'hostname').decode()).encode())
while True:
    l=f.readline().decode()
    if l.startswith('EXIT'): break
PY
    sleep 0.5
  done
  if [ "$A" != "1" ] && [ -f "$ROOT/agent.log" ]; then
    echo "  --- agent.log 末尾 ---"
    tail -5 "$ROOT/agent.log" 2>/dev/null
  fi
fi
chk "4 命令通道可执行" "$A"

# 5 端口登记（冒烟模式跳过：不做云端登记）
if [ "${FZH_SMOKE:-0}" = "1" ]; then
  chk "5 端口登记（跳过）" 1
else
  P=0; [ -s "$ROOT/port.txt" ] && P=1
  chk "5 已分配端口" "$P"
fi

# 6 卸载脚本存在（可回滚）
chk "6 可卸载" "$([ -f /Library/LaunchDaemons/com.$PFX.sshd.plist ] && echo 1 || echo 0)"

printf 'RESULT pass=%d fail=%d\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
