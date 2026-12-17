"""FRP Link 的本地 HTTP 测试页，只提供页面和检测接口。"""

import argparse
import errno
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import secrets
import time
import webbrowser


HOST = "127.0.0.1"
DEFAULT_PORT = 18765


class Handler(BaseHTTPRequestHandler):
    timeout = 5
    server_version = "FRP-Link-Demo"
    sys_version = ""

    def log_message(self, *args):
        # 不记录访问者地址、域名及 URL 参数。
        pass

    def do_GET(self):
        path = self.path.partition("?")[0]
        if path in ("/", "/index.html"):
            self.reply(200, "text/html", self.server.page)
        elif path == "/api/check":
            self.reply(200, "application/json", self.server.result)
            if self.command == "GET":
                print(time.strftime("%H:%M:%S"), "已响应一次检测", flush=True)
        else:
            self.reply(404, "text/plain", b"Not found")

    do_HEAD = do_GET

    def reply(self, status, content_type, body):
        self.send_response(status)
        self.send_header("Content-Type", content_type + "; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Security-Policy",
                         "default-src 'none'; connect-src 'self'; img-src data:; "
                         "style-src 'unsafe-inline'; script-src 'unsafe-inline'; "
                         "frame-ancestors 'none'; base-uri 'none'")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)


def main():
    parser = argparse.ArgumentParser(description="启动 FRP Link 穿透测试页")
    parser.add_argument("-p", "--port", default=str(DEFAULT_PORT), help="本地 HTTP 端口，默认 %(default)s")
    parser.add_argument("--interactive", action="store_true", help="询问端口并打开浏览器")
    args = parser.parse_args()
    page = Path(__file__).with_name("index.html").read_bytes()
    port = args.port
    while True:
        if args.interactive:
            port = input(f"请输入本地端口，直接回车使用 {args.port}：").strip() or args.port
        if not (port.isascii() and port.isdigit() and len(port) <= 5 and 1 <= int(port) <= 65535):
            error = "端口必须是 1 到 65535 之间的整数。"
        else:
            try:
                server = ThreadingHTTPServer((HOST, int(port)), Handler)
                break
            except OSError as exc:
                if exc.errno == errno.EADDRINUSE:
                    error = f"端口 {port} 已被占用，请换一个端口。"
                elif exc.errno == errno.EACCES:
                    error = f"没有权限监听端口 {port}，请换一个端口。"
                else:
                    raise
        if not args.interactive:
            parser.error(error)
        print(error)

    with server:
        code = secrets.token_hex(4).upper()
        code = f"{code[:4]}-{code[4:]}"
        server.page = page
        server.result = json.dumps({"port": server.server_port, "code": code}).encode()
        url = f"http://{HOST}:{server.server_port}/"
        print(f"\n本地测试页  {url}\n服务识别码  {code}\n保留此窗口，按 Ctrl+C 停止服务。\n", flush=True)
        if args.interactive:
            webbrowser.open(url)
        server.serve_forever()


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, EOFError):
        print("\n测试服务已停止。")
