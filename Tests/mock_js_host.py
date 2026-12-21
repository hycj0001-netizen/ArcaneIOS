"""模拟 tvbox_js/host.js 的 /rpc HTTP 契约，供 js_bridge_smoke 做真实网络冒烟。"""
import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TOKEN = "test-token"


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        if self.path != "/rpc":
            self.send_response(404)
            self.end_headers()
            return
        if self.headers.get("x-catpaw-token") != TOKEN:
            self.send_response(403)
            self.end_headers()
            return
        length = int(self.headers.get("Content-Length", "0"))
        try:
            cfg = json.loads(self.rfile.read(length).decode("utf-8"))
        except Exception:
            self._json(500, {"error": "invalid json"})
            return
        if cfg.get("key") == "bad":
            self._json(500, {"error": "boom: source failed"})
            return
        # 回显关键字段，便于断言 Swift 侧传参正确
        self._json(200, {"data": {
            "method": cfg.get("method"),
            "key": cfg.get("key"),
            "api": cfg.get("api"),
            "args": cfg.get("args"),
            "extend": cfg.get("extend"),
            "identity": cfg.get("identity"),
        }})

    def _json(self, status, obj):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8766
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
