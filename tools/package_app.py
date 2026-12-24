"""Reproducible application-only archive; never includes private data/passwords.

打包内容 = 后端（app.py + server/ + 根模块）+ 已构建的 static/ 产物 + deploy/ 配置
+ VERSION（git describe 生成，/api/health 与设置页显示的就是它）。
前端源码（web/）与 node_modules 不进包：改前端后在 Mac 上重新 `npm run build` 再打包。
"""
import io
import json
import hashlib
import re
import subprocess
import sys
import tarfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
out = root / 'dist'


def manifest(root=root):
    """包内文件清单。根模块与业务包由运行时清单指定。"""
    runtime = json.loads((root / 'tools/runtime.json').read_text(encoding='utf-8'))
    files = [root / name for name in runtime['modules']]
    for name in runtime['packages']:
        files.extend((root / name).rglob('*.py'))
    if not all(path.is_file() for path in files):
        raise FileNotFoundError('运行时清单中存在缺失的 Python 模块')
    files += [root / n for n in ('README.md', '使用说明.md', '部署说明.md', 'CHANGELOG.md')]
    files += list((root / 'server' / 'mcp_ui').glob('*.*'))   # MCP Apps 对话卡片（html / css / js）
    files += [p for p in (root / runtime['vendor']).rglob('*') if p.is_file() and '__pycache__' not in p.parts and p.suffix not in ('.pyc', '.pyo')]
    files += [p for p in (root / 'static').rglob('*') if 'models/packaging' not in p.as_posix()]
    files += list((root / 'plugins' / 'album-engine').glob('*'))
    files += list((root / 'deploy').glob('*'))
    files += [root / 'tools' / name for name in ('deploy.sh', 'update_release.py', 'runtime.json')]
    # 发布入口 tools/deploy.sh 由 ai-kit 的 ship 执行：补丁更新器在服务器上运行时需要它和 deploy.toml
    files += [root / 'deploy.toml', root / '.ai-kit' / 'ship' / 'ship.py']
    return files


def main():
    out.mkdir(exist_ok=True)
    try:
        version = subprocess.run(['git', 'describe', '--tags', '--always', '--dirty'],
                                 capture_output=True, text=True, check=True,
                                 cwd=root).stdout.strip()
    except Exception:
        version = 'untagged'
    # 补丁版本不得改安卓原生外壳（D-023），否则装在手机上的旧外壳永远拿不到这些改动
    if re.fullmatch(r'v\d+\.\d+\.\d+', version):
        subprocess.run([sys.executable, str(root / 'tools' / 'check_android_line.py'), version], check=True, cwd=root)
    files = manifest()
    with tarfile.open(out / 'album-ledger.tar.gz', 'w:gz') as tar:
        for path in sorted(files):
            if path.is_file():
                tar.add(path, arcname=str(path.relative_to(root)))
        info = tarfile.TarInfo('VERSION')
        data = version.encode()
        info.size = len(data)
        tar.addfile(info, io.BytesIO(data))

    print(f'Application package: {out / "album-ledger.tar.gz"} (VERSION={version})')
    digest = hashlib.sha256((out / 'album-ledger.tar.gz').read_bytes()).hexdigest()
    (out / 'album-ledger.tar.gz.sha256').write_text(f'{digest}  album-ledger.tar.gz\n')
    print(f'SHA256: {digest}')


if __name__ == '__main__':
    main()
