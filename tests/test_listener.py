"""监听队列：页面一次发出二十来个请求时，连接不能被丢弃或重置（浏览器验收曾因此卡在「加载中」）。"""
import socket
import threading
import unittest
from http.server import BaseHTTPRequestHandler

from server import Server

BURST = 40


class Ok(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200); self.send_header('Content-Length', '2'); self.end_headers(); self.wfile.write(b'ok')

    def log_message(self, *_):
        pass


class ListenerTests(unittest.TestCase):
    def test_burst_of_connections_all_answered(self):
        with Server(('127.0.0.1', 0), Ok) as server:
            # 先连上一批（全排在 listen 队列里，服务还没开始 accept），再开始服务
            clients = []
            for _ in range(BURST):
                c = socket.create_connection(server.server_address, timeout=2)
                c.sendall(b'GET / HTTP/1.0\r\n\r\n')
                clients.append(c)
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                for c in clients:
                    with c:
                        self.assertIn(b' 200 ', c.recv(64))
            finally:
                server.shutdown()


if __name__ == '__main__':
    unittest.main()
