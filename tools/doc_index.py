#!/usr/bin/env python3
"""生成 DECISIONS 与 KNOWN-ISSUES 顶部的一行一条索引（写在 index 标记之间）。

用法：python3 tools/doc_index.py         重新生成
      python3 tools/doc_index.py --check 只检查是否最新（check_docs.py 调用）
会话开始钩子只输出这两份索引，细节按编号再去读全文。
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
START, END = '<!-- index:start（tools/doc_index.py 生成，勿手改） -->', '<!-- index:end -->'


def decisions() -> str:
    lines = []
    for name, note in (('DECISIONS.md', ''), ('DECISIONS-归档.md', '已归档')):
        text = (ROOT / 'docs' / name).read_text(encoding='utf-8')
        for block in re.split(r'(?m)^(?=## D-\d{3} )', text)[1:]:
            title = block.split('\n', 1)[0][3:].strip()
            state = re.search(r'^- \*\*状态\*\*：(.+)$', block, re.M)
            state = note or (state.group(1).strip() if state else '')
            state = re.sub(r'^生效中（(.*)）$', r'\1', state)
            lines.append((title[:5], f'- {title}' + (f'（{state}）' if state and state != '生效中' else '')))
    return '\n'.join(line for _, line in sorted(lines))


def issues() -> str:
    text = (ROOT / 'docs/KNOWN-ISSUES.md').read_text(encoding='utf-8')
    out = []
    for block in re.split(r'(?m)^(?=## I-\d{3} )', text)[1:]:
        title = block.split('\n', 1)[0][3:].strip()
        if '已解决' in title:
            title = re.sub(r'（已解决[：:].*）$', '', title) + '（已解决）'
        out.append(f'- {title}')
    return '\n'.join(out)


TARGETS = {'docs/DECISIONS.md': decisions, 'docs/KNOWN-ISSUES.md': issues}


def render(path: str) -> tuple[str, str]:
    text = (ROOT / path).read_text(encoding='utf-8')
    block = f'{START}\n\n## 索引\n\n{TARGETS[path]()}\n\n{END}'
    if START in text:
        new = re.sub(re.escape(START) + r'.*?' + re.escape(END), lambda _: block, text, flags=re.S)
    else:
        first = re.search(r'(?m)^## [DI]-\d{3} ', text).start()
        new = text[:first] + block + '\n\n' + text[first:]
    return text, new


def main(argv: list[str]) -> int:
    stale = []
    for path in TARGETS:
        old, new = render(path)
        if old != new:
            if '--check' in argv:
                stale.append(path)
            else:
                (ROOT / path).write_text(new, encoding='utf-8')
    for path in stale:
        print(f'{path}: 索引过时 → 运行 python3 tools/doc_index.py')
    return 1 if stale else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
