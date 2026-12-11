#!/bin/bash
# CI 组包：用一次性假钥匙拼出与发布包同结构的目录，供安装/卸载冒烟
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
OUT="${RUNNER_TEMP:-/tmp}/pkg"
rm -rf "$OUT"; mkdir -p "$OUT/MAC-V1/payload"
D="$OUT/MAC-V1"

sed 's|__ROOT__|/usr/local/fzh|g' "$ROOT/templates/sshd_config.in" > "$D/payload/sshd_config"
sed -e 's|__JUMP_USER__|administrator|g' -e 's|__JUMP_HOST__|127.0.0.1|g' \
    "$ROOT/templates/tunnel.sh.in" > "$D/payload/tunnel.sh"
sed -e 's|__VER__|1|g' -e 's|__DATE__|ci|g' -e 's|__JUMP__|127.0.0.1|g' \
    "$ROOT/templates/README.txt.in" > "$D/payload/README.txt"

cp "$ROOT/templates/install.command" "$D/install.command"
cp "$ROOT/templates/uninstall.command" "$D/uninstall.command"
cp "$ROOT/templates/selfcheck.sh" "$D/payload/selfcheck.sh"
cp "$ROOT/templates/agent.py" "$D/payload/agent.py"
cp "$ROOT/templates/agent.pl" "$D/payload/agent.pl"

# 假钥匙：bootstrap / 控制端公钥 / 口令
ssh-keygen -q -t ed25519 -N '' -f "$D/payload/id_bootstrap" -C ci-bootstrap
ssh-keygen -q -t ed25519 -N '' -f "$OUT/ctl" -C ci-control
cp "$OUT/ctl.pub" "$D/payload/authorized_keys"

python3 - "$D/config.json" <<'PY'
import json, sys
json.dump({"jump_host": "127.0.0.1", "jump_user": "administrator",
           "agent_token": "0" * 48}, open(sys.argv[1], "w"), indent=2)
PY

chmod 755 "$D/install.command" "$D/uninstall.command" \
          "$D/payload/tunnel.sh" "$D/payload/selfcheck.sh" \
          "$D/payload/agent.py" "$D/payload/agent.pl"
chmod 600 "$D/payload/id_bootstrap" "$D/config.json"
echo "组包完成：$D"
ls -l "$D" "$D/payload"
