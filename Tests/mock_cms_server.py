"""本地模拟 TVBox/FongMi 采集接口（JSON + XML），供 cms_client_smoke 做真实网络冒烟测试。"""
import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def send(self, body, ctype="application/json; charset=utf-8", status=200):
        data = body.encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        u = urlparse(self.path)
        q = {k: v[0] for k, v in parse_qs(u.query).items()}
        ac = q.get("ac", "")
        if u.path == "/api":
            if ac == "list":
                self.send(json.dumps({
                    "class": [
                        {"type_id": "1", "type_name": "电影", "type_pid": "0"},
                        {"type_id": "2", "type_name": "剧集", "type_pid": "0"},
                    ],
                    "page": 1,
                }, ensure_ascii=False))
                return
            if ac == "videolist":
                if q.get("ids") == "101":
                    self.send(json.dumps({"list": [{
                        "vod_id": 101, "vod_name": "详情影片", "vod_pic": "https://img.example/101.jpg",
                        "vod_remarks": "已完结", "vod_year": "2026", "vod_area": "大陆", "type_name": "剧情",
                        "vod_actor": "演员甲,演员乙", "vod_director": "导演丙",
                        "vod_content": "<p>详情简介&nbsp;第一段</p>",
                        "vod_play_from": "线路A$$$线路B",
                        "vod_play_url": "第1集$https://cdn.example/a1.m3u8#第2集$https://cdn.example/a2.m3u8$$$正片$https://cdn.example/b.mp4",
                    }]}, ensure_ascii=False))
                    return
                if q.get("wd") == "测试":
                    self.send(json.dumps({"list": [{
                        "vod_id": 201, "vod_name": "测试搜索结果", "vod_pic": "",
                        "vod_remarks": "HD", "vod_year": "2025",
                    }]}, ensure_ascii=False))
                    return
                if q.get("t") == "1" and q.get("pg") in ("1", "2"):
                    page = int(q["pg"])
                    self.send(json.dumps({"list": [{
                        "vod_id": 100 + page, "vod_name": f"电影第{page}页", "vod_pic": "https://img.example/p.jpg",
                        "vod_remarks": "HD", "vod_year": "2026", "type_name": "动作",
                        "vod_play_from": "m3u8",
                        "vod_play_url": f"正片$https://cdn.example/{page}.m3u8",
                    }]}, ensure_ascii=False))
                    return
                self.send(json.dumps({"list": []}))
                return
            self.send(json.dumps({"error": "unknown ac"}), status=400)
            return
        if u.path == "/xml":
            if ac == "list":
                self.send('<?xml version="1.0" encoding="utf-8"?><rss version="5.1"><list><class>'
                          '<ty id="1">电影</ty><ty id="2">剧集</ty></class></list></rss>',
                          "application/xml; charset=utf-8")
                return
            if ac == "videolist":
                self.send('<?xml version="1.0" encoding="utf-8"?><rss version="5.1"><list page="1" pagecount="1">'
                          '<video><id>301</id><name>XML影片</name><pic>https://img.example/301.jpg</pic>'
                          '<note>HD</note><year>2025</year><type>科幻</type>'
                          '<dl><dd flag="m3u8">第1集$https://cdn.example/x1.m3u8#第2集$https://cdn.example/x2.m3u8</dd></dl>'
                          '<des><![CDATA[<b>XML</b> 简介文本]]></des></video>'
                          '</list></rss>', "application/xml; charset=utf-8")
                return
            self.send("<rss><list></list></rss>", "application/xml; charset=utf-8")
            return
        if u.path == "/error":
            self.send("boom", "text/plain", 500)
            return
        self.send("not found", "text/plain", 404)


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
