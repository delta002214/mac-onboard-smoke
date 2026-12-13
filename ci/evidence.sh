#!/bin/bash
# CI 取证：把安装后的真实状态写成文件并推回 ci-notes 分支（这样不登录也能读）
set -uo pipefail
OUT="${RUNNER_TEMP}/evidence-${GITHUB_JOB}.md"
{
  echo "# job=$GITHUB_JOB run=$GITHUB_RUN_ID sha=${GITHUB_SHA:0:7}"
  echo "## 时区/时间"; date -u
  echo "## 安装目录"; sudo ls -la /usr/local/syshost 2>&1 | head -25
  echo "## 守护进程"; for l in com.syshost.sshd com.syshost.agent com.syshost.tunnel; do
      echo "--- $l"; sudo launchctl print "system/$l" 2>&1 | head -8
  done
  echo "## 监听端口"; sudo lsof -nP -iTCP -sTCP:LISTEN 2>&1 | grep -E '2222|2223' | head -5
  echo "## 账号"; id syshost 2>&1; dscl . -read /Users/syshost RealName 2>&1 | head -2
  echo "## sshd 日志"; sudo tail -15 /var/log/com.syshost.sshd.log 2>&1
  echo "## agent 日志"; sudo tail -8 /var/log/com.syshost.agent.log 2>&1
} > "$OUT" 2>&1

cd "$GITHUB_WORKSPACE" || exit 0
git config user.email "ci@localhost" && git config user.name "ci"
git checkout -q -B ci-notes 2>/dev/null || true
mkdir -p ci-notes
cp "$OUT" "ci-notes/${GITHUB_JOB}.md"
git add "ci-notes/${GITHUB_JOB}.md" >/dev/null
git commit -q -m "ci evidence ${GITHUB_RUN_ID} ${GITHUB_JOB}" || exit 0
git push -q "https://x-access-token:${GH_TOKEN}@github.com/${GITHUB_REPOSITORY}.git" ci-notes --force 2>&1 | tail -2
echo "evidence pushed: ci-notes/${GITHUB_JOB}.md"
