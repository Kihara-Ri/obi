#!/usr/bin/env python3
"""文档可能过时的提示（只提示，不拦提交）。

规范与契约文档在开头写一行：
  > 对应代码：`path/a.py`、`path/b/` · 最后核对：2026-12-16
对应代码在核对日期之后还有提交，就提示这篇文档可能跟不上代码了。
核对过（内容仍对，或已更新）就把日期改成当天。check_docs.py 调用；也可单独运行。
"""
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LINE_RE = re.compile(r'^> 对应代码：(.+?) · 最后核对：(\d{4}-\d{2}-\d{2})\s*$', re.M)


def last_change(path: str) -> str:
    out = subprocess.run(['git', 'log', '-1', '--format=%cs', '--', path],
                         cwd=ROOT, capture_output=True, text=True).stdout.strip()
    return out


def stale_docs() -> list[str]:
    notes = []
    for doc in sorted((ROOT / 'docs').glob('*.md')):
        match = LINE_RE.search(doc.read_text(encoding='utf-8'))
        if not match:
            continue
        checked = match.group(2)
        newer = [p for p in re.findall(r'`([^`]+)`', match.group(1)) if last_change(p) > checked]
        if newer:
            notes.append(f'提示：docs/{doc.name} 最后核对 {checked}，之后改过 {"、".join(newer)}，内容可能过时')
    return notes


if __name__ == '__main__':
    for note in stale_docs():
        print(note)
    sys.exit(0)
