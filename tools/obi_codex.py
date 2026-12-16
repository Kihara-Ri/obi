"""Run with python3 /path/to/tools/obi_codex.py login|serve|logout https://your.domain."""
import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from tools.obi_device import Client, Failure, post

TOOLS = ('list_wanted', 'add_wanted')


def dispatch(client, request):
    method = request['method']
    if method == 'initialize':
        from server.mcp_server import initialize
        info = initialize(request['params'])
        info['capabilities'] = {'tools': {}}
        info['instructions'] = '先用 list_wanted 查重。仅按用户明确指定的归属和最新 revision 调用 add_wanted。'
        return {'result': info}
    if method == 'ping':
        return {'result': {}}
    if method == 'tools/list':
        # Discovery works before mobile approval. Every call reads the latest credential under lock.
        from server.mcp_tools import BY_NAME
        return {'result': {'tools': [{k: v for k, v in BY_NAME[name].items() if k not in ('run', 'lock', 'scope')}
                                     for name in TOOLS]}}
    if method == 'tools/call' and request['params'].get('name') in TOOLS:
        params = request['params']
        payload = dict(jsonrpc='2.0', method=method, id=request['id'],
                       params=dict(name=params['name'], arguments=params.get('arguments', {})))
        return post(client.root, '/mcp', payload, client.access())
    return {'error': {'code': -32601, 'message': '此适配器只支持查委托和添加委托。'}}


def serve(client):
    for line in sys.stdin:
        rid = None
        try:
            request = json.loads(line)
            if 'id' not in request:
                continue
            rid = request['id']
            response = dispatch(client, request)
        except Exception as exc:
            message = str(exc) if isinstance(exc, Failure) else '请求失败，请检查连接及授权。写入前请重新查重。'
            response = {'error': {'code': -32000, 'message': message}}
        print(json.dumps({**response, 'id': rid, 'jsonrpc': '2.0'}, ensure_ascii=False), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['login', 'serve', 'logout'])
    parser.add_argument('origin')
    args = parser.parse_args()
    try:
        client = Client(args.origin)
        {'login': client.login, 'serve': lambda: serve(client), 'logout': client.logout}[args.action]()
    except Failure as exc:
        sys.exit(str(exc))
    except (Exception, KeyboardInterrupt):
        sys.exit('操作未完成，请检查网络和授权状态。')
