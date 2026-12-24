"""Run with python3 /path/to/tools/obi_codex.py login|serve|logout https://your.domain."""
import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from tools.obi_device import Client, Failure, post

TOOLS = ('get_operation_receipts', 'list_wanted', 'list_wanted_targets', 'search_albums', 'get_album_details',
         'resolve_albums', 'prepare_wanted', 'add_wanted', 'edit_wanted')


REPAIR_TOOLS = ('get_operation_receipts', 'list_wanted', 'resolve_albums', 'search_albums', 'get_album_details', 'repair_wanted_metadata')


def dispatch(client, request):
    allowed = REPAIR_TOOLS if client.repair else TOOLS
    library = getattr(client, 'library', False)
    if library:
        from server.mcp_tools import visible
        allowed = [t['name'] for t in visible(client.scope.split()) if t['name'] not in
                   ('withdraw_wanted', 'choose_wanted_target', 'show_find', 'show_choices')]
    method = request['method']
    if method == 'initialize':
        from server.mcp.mcp_server import initialize
        info = initialize(request['params'], client.root)
        info['capabilities'] = {'tools': {}}
        from server.mcp.mcp_wanted_flow import INSTRUCTIONS
        from server.mcp.mcp_choices import NATIVE
        from server.mcp.mcp_receipts import GUIDE
        if library:
            from server.mcp.mcp_instructions import NATIVE_INSTRUCTIONS
            info['instructions'] = NATIVE_INSTRUCTIONS
            return {'result': info}
        info['instructions'] = ('只修复用户逐条指定的历史条目，先按原值 dry-run，确认差异后才传 plan。'
                                if client.repair else INSTRUCTIONS) + NATIVE + GUIDE
        return {'result': info}
    if method == 'ping':
        return {'result': {}}
    if method == 'tools/list':
        # Discovery works before mobile approval. Every call reads the latest credential under lock.
        from server.mcp_tools import BY_NAME, describe
        return {'result': {'tools': [{k: v for k, v in describe(BY_NAME[name]).items() if k != '_meta'}
                                     for name in allowed]}}
    if method == 'tools/call' and request['params'].get('name') in allowed:
        params = request['params']
        payload = dict(jsonrpc='2.0', method=method, id=request['id'],
                       params=dict(name=params['name'], arguments=params.get('arguments', {})))
        return post(client.root, '/mcp', payload, client.access())
    return {'error': {'code': -32601, 'message': '此连接未开放该操作。'}}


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
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument('--library', action='store_true', help='独立申请收藏和账本读写权限')
    modes.add_argument('--repair', action='store_true', help='独立修复授权和凭据，不允许添加')
    args = parser.parse_args()
    try:
        client = Client(args.origin, repair=args.repair, library=args.library)
        {'login': client.login, 'serve': lambda: serve(client), 'logout': client.logout}[args.action]()
    except Failure as exc:
        sys.exit(str(exc))
    except (Exception, KeyboardInterrupt):
        sys.exit('操作未完成，请检查网络和授权状态。')
