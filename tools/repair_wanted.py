"""Preview an explicit private manifest. Never infer cleanup from a current list or a photograph."""
import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from tools.obi_device import Client, Failure, post


def run(call, manifest, confirm=None):
    if not isinstance(manifest, dict) or set(manifest) != {'revision', 'items'}:
        raise Failure('需要 revision 与明确的 items 清单')
    rows = manifest['items']
    if not isinstance(rows, list) or not 1 <= len(rows) <= 20:
        raise Failure('每次 1–20 条')
    current = call('list_wanted', status='all')
    if current['revision'] != manifest['revision']:
        raise Failure('清单版本变化，请人工核对')
    live = {i['id']: dict(i, personId=i['owner']['personId']) for i in current['items']}
    requests, lookups = [], []
    for row in rows:
        if set(row) - {'expected', 'clear', 'lookup'} or type(row.get('lookup', False)) is not bool:
            raise Failure('修复字段无效')
        old = row['expected']
        item = live.get(old['id'])
        if not item or any(item.get(k) != v for k, v in old.items()):
            raise Failure('原值或归属变化，已停止')
        if row.get('lookup'): lookups.append(len(requests))
        requests.append(dict(expected=old, clear=row.get('clear', [])))
    if lookups:
        queries = [{k: requests[i]['expected'][k] for k in ('artist', 'title')} for i in lookups]
        results = call('resolve_albums', items=queries)['results']
        if len(results) != len(queries): raise Failure('目录返回不完整')
        for index, result in zip(lookups, results):
            if result['status'] == 'matched':
                requests[index]['candidate'] = result['candidate']
            else:
                print(f"第 {index + 1} 条目录跳过 ({result['status']})，仅预览明确指定的清理。", file=sys.stderr)
    preview = call('repair_wanted_metadata', revision=current['revision'], items=requests, dryRun=True)
    if confirm is None or not confirm(preview['changes']):
        return dict(dryRun=True, changes=preview['changes'])
    done = call('repair_wanted_metadata', plan=preview['plan'])
    check = call('list_wanted', status='all')
    actual = {i['id']: i for i in check['items']}
    if check['revision'] != done['revision'] or any(actual.get(i['id']) != i for i in done['items']):
        raise Failure('提交后清单有变化，请人工核对，不要重复提交')
    return dict(dryRun=False, revision=done['revision'], changes=done['changes'])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('origin')
    parser.add_argument('manifest', type=Path)
    parser.add_argument('--apply', action='store_true', help='先显示差异，再由终端确认本次提交')
    args = parser.parse_args()
    client = Client(args.origin, repair=True)

    def call(name, **params):
        reply = post(client.root, '/mcp', dict(jsonrpc='2.0', id=1, method='tools/call',
                     params=dict(name=name, arguments=params)), client.access())
        result = reply.get('result', {})
        if result.get('isError', True): raise Failure(result.get('structuredContent', {}).get('message', '调用失败'))
        return result['structuredContent']

    def confirm(changes):
        if not sys.stdin.isatty(): raise Failure('请在交互终端核对')
        print(json.dumps(changes, ensure_ascii=False, indent=2))
        return input('确认仅应用以上差异？输入 APPLY 继续：') == 'APPLY'

    manifest = json.loads(args.manifest.read_text(encoding='utf-8'))
    result = run(call, manifest, confirm if args.apply else None)
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    try:
        main()
    except Failure as exc:
        sys.exit(str(exc))
    except (OSError, ValueError, KeyError, TypeError):
        sys.exit('文件或连接异常，请先回读核对。')
