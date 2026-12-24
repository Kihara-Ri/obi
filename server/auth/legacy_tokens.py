"""旧的单功能令牌文件（listing-agent.token 等）→ 调用方清单里的手工令牌。

启动时自动执行：令牌原样记入 clients.json（只存摘要），Agent 无需改配置；原文件改名为
`<文件名>.migrated` 留作回滚依据（旧版本读 clients.json 同样认得这枚令牌）。格式无效的文件原样保留并打印提示。
"""
from pathlib import Path
import re
import sys

from . import agent_clients as ac

NAMES = {'listing-agent.token': '上架 Agent（旧令牌）', 'trading-agent.token': '交易同步 Agent（旧令牌）',
         'collection-read.token': '已购查询（旧令牌）'}


def _free_name(data, base):
    taken = {c['name'] for c in data['clients']}
    name, n = base, 2
    while name in taken:
        name, n = f'{base} {n}', n + 1
    return name


def migrate(data_dir):
    """返回已迁移的文件名列表。清单无效时不动任何文件。"""
    folder = Path(data_dir) / 'credentials'
    if not any((folder / f).exists() for f in ac.LEGACY):
        return []
    moved = []
    with ac.edit_lock(data_dir):
        try:
            data = ac.read(data_dir)
        except ValueError as e:
            print(f'旧令牌未迁移：{e}', file=sys.stderr)
            return []
        hashes = {c['sha256'] for c in data['clients']}
        for filename, (scope, prefix) in ac.LEGACY.items():
            path = folder / filename
            if not path.exists():
                continue
            token = path.read_bytes().strip()
            if not re.fullmatch(re.escape(prefix) + rb'[A-Za-z0-9_-]{43}', token):
                print(f'{filename} 格式无效，未迁移（该令牌已不可用）', file=sys.stderr)
                continue
            sha = ac.digest(token)
            if sha in hashes:                       # 以前用 import-legacy 迁过：只补改名
                for c in data['clients']:
                    if c['sha256'] == sha and scope not in c['scopes']:
                        c['scopes'] = ac.clean_scopes([*c['scopes'], scope])
            else:
                data['clients'].append({'name': _free_name(data, NAMES[filename]), 'scopes': [scope],
                                        'sha256': sha, 'createdAt': ac.now()})
                hashes.add(sha)
            moved.append(filename)
        if moved:
            ac.write(data_dir, data)
            for filename in moved:
                (folder / filename).replace(folder / (filename + '.migrated'))
    return moved
