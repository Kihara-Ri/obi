"""监听套接字：线程化 HTTP 服务，等待队列放大到 128。

标准库 ThreadingHTTPServer 的 listen 队列只有 5。浏览器打开页面时会同时发出二十来个模块请求，
超出队列的连接被丢弃（客户端几秒后才重发 SYN，页面卡在「加载中」）或直接被重置（index.js 读不到，
应用起不来）。正式服务与浏览器验收服务都用这一个类。
"""
from http.server import ThreadingHTTPServer


class Server(ThreadingHTTPServer):
    request_queue_size = 128
