# job=smoke-intel run=49087965224 sha=e8dbd91
## 时区/时间
Sun Dec 13 08:36:35 UTC 2026
## 安装目录
total 128
drwx------  17 root  wheel   544 Dec 13 08:36 .
drwxr-xr-x  18 root  wheel   576 Dec 13 08:36 ..
-rw-r--r--   1 root  wheel   140 Dec 13 08:36 agent.log
-rwxr-xr-x   1 root  wheel  3442 Dec 13 08:36 agent.pl
-rwxr-xr-x   1 root  wheel  5399 Dec 13 08:36 agent.py
-rw-------   1 root  wheel    49 Dec 13 08:36 agent.token
-rw-------   1 root  wheel    92 Dec 13 08:36 authorized_keys
-rw-------   1 root  wheel   484 Dec 13 08:36 id_ed25519
-rw-r--r--   1 root  wheel   154 Dec 13 08:36 id_ed25519.pub
-rw-r--r--   1 root  wheel   237 Dec 13 08:36 install.log
-rwxr-xr-x   1 root  wheel  2279 Dec 13 08:36 selfcheck.sh
-rw-------   1 root  wheel   476 Dec 13 08:36 ssh_host_ed25519_key
-rw-r--r--   1 root  wheel   148 Dec 13 08:36 ssh_host_ed25519_key.pub
-rw-r--r--   1 root  wheel   634 Dec 13 08:36 sshd_config
-rw-------   1 root  wheel   632 Dec 13 08:36 sshd_config.final
-rw-r--r--   1 root  wheel     5 Dec 13 08:36 sshd.pid
-rwxr-xr-x   1 root  wheel   841 Dec 13 08:36 tunnel.sh
## 守护进程
--- com.syshost.sshd
system/com.syshost.sshd = {
	active count = 1
	path = /Library/LaunchDaemons/com.syshost.sshd.plist
	type = LaunchDaemon
	state = running

	program = /usr/sbin/sshd
	arguments = {
--- com.syshost.agent
system/com.syshost.agent = {
	active count = 1
	path = /Library/LaunchDaemons/com.syshost.agent.plist
	type = LaunchDaemon
	state = running

	program = /usr/bin/python3
	arguments = {
--- com.syshost.tunnel
Bad request.
Could not find service "com.syshost.tunnel" in domain for system
## 监听端口
sshd    8297 root    7u  IPv4 0x805217a1521607f1      0t0  TCP 127.0.0.1:2222 (LISTEN)
Python  8302 root    4u  IPv4 0x2623d08e558d3412      0t0  TCP 127.0.0.1:2223 (LISTEN)
## 账号
id: syshost: no such user
<dscl_cmd> DS Error: -14136 (eDSRecordNotFound)
## sshd 日志
## agent 日志
