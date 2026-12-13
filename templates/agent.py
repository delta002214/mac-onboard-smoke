#!/usr/bin/env python3
"""命令通道（macOS 版）——与 Windows 版同一套文本协议。

协议（每行一条，参数 base64）：
  C->A  HELLO <口令>          A->C  READY agent1 | NOAUTH
  C->A  PING                  A->C  PONG
  C->A  EXEC <b64 命令> <超时秒>  A->C CHUNK <b64 输出> ... EXIT <返回码>

只监听 127.0.0.1；进来的人必须已经过隧道私钥认证。
"""
import argparse
import base64
import logging
import logging.handlers
import os
import signal
import socket
import socketserver
import subprocess
import sys

VER = "agent1"


class Handler(socketserver.StreamRequestHandler):
    token = ""
    log = None

    def send_line(self, s):
        self.wfile.write((s + "\n").encode())
        self.wfile.flush()

    def handle(self):
        authed = False
        try:
            while True:
                raw = self.rfile.readline()
                if not raw:
                    break
                line = raw.decode("utf-8", "replace").strip()
                if not line:
                    continue
                parts = line.split(" ")
                cmd = parts[0].upper()
                if self.token and not authed and cmd != "HELLO":
                    self.send_line("NOAUTH")
                    break
                if cmd == "HELLO":
                    if self.token and (len(parts) < 2 or parts[1] != self.token):
                        self.send_line("NOAUTH")
                        break
                    authed = True
                    self.send_line("READY " + VER)
                elif cmd == "PING":
                    self.send_line("PONG")
                elif cmd == "EXEC":
                    if len(parts) < 2:
                        self.send_line("ERR usage")
                        continue
                    try:
                        shell_cmd = base64.b64decode(parts[1]).decode("utf-8", "replace")
                    except Exception:
                        self.send_line("ERR b64")
                        continue
                    timeout = 300
                    if len(parts) >= 3:
                        try:
                            timeout = int(parts[2])
                        except ValueError:
                            pass
                    self.run_exec(shell_cmd, timeout)
                else:
                    self.send_line("ERR unknown " + parts[0])
        except Exception as exc:  # 单连接出错不影响服务
            if self.log:
                self.log.warning("session error: %s", exc)
        finally:
            try:
                self.wfile.flush()
            except Exception:
                pass

    def run_exec(self, shell_cmd, timeout):
        if self.log:
            self.log.info("exec %s", shell_cmd[:160].replace("\n", " "))
        try:
            p = subprocess.Popen(
                ["/bin/sh", "-c", shell_cmd],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                start_new_session=True,
            )
        except Exception as exc:
            self.send_line("CHUNK " + base64.b64encode(str(exc).encode()).decode())
            self.send_line("EXIT 127")
            return
        timed_out = False
        try:
            out, _ = p.communicate(timeout=timeout)
        except subprocess.TimeoutExpired:
            timed_out = True
            try:
                os.killpg(os.getpgid(p.pid), signal.SIGKILL)
            except Exception:
                p.kill()
            out, _ = p.communicate()
        text = out.decode("utf-8", "replace") if out else ""
        if timed_out:
            text += "\n[timeout %ds, process tree killed]\n" % timeout
        data = text.encode("utf-8", "replace")
        for i in range(0, len(data), 3000):
            self.send_line("CHUNK " + base64.b64encode(data[i:i + 3000]).decode())
        self.send_line("EXIT %d" % (124 if timed_out else p.returncode))


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=2223)
    ap.add_argument("--bind", default="127.0.0.1")
    ap.add_argument("--root", default="/usr/local/syshost")
    ap.add_argument("--token", default="")
    args = ap.parse_args()

    token = args.token
    tf = os.path.join(args.root, "agent.token")
    if not token and os.path.isfile(tf):
        with open(tf, "r", encoding="utf-8") as f:
            token = f.read().strip()

    log = logging.getLogger("syshost-agent")
    log.setLevel(logging.INFO)
    try:
        h = logging.handlers.RotatingFileHandler(
            os.path.join(args.root, "agent.log"), maxBytes=2 * 1024 * 1024, backupCount=3)
        h.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
        log.addHandler(h)
    except Exception:
        pass
    if not token:
        log.warning("未设口令：同机任何进程都能驱动本通道")

    Handler.token = token
    Handler.log = log
    Handler.timeout = 3600
    srv = Server((args.bind, args.port), Handler)
    log.info("listening %s:%d", args.bind, args.port)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        srv.server_close()


if __name__ == "__main__":
    sys.exit(main())
