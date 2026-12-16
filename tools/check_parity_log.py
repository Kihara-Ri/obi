#!/usr/bin/env python3
"""提交前检查（AGENTS.md 红线 7）：界面改动要网页与 iOS 同步，日志里写「三端检查」。

暂存区改了 web/src 或 ios/Obi、ios/ObiKit/Sources，就必须同时暂存一篇 docs/log/*.md，且有「## 三端检查」一节。
再按 ios/Design/components.json 的网页 ↔ SwiftUI 对照：一边的文件改了、另一边没改，
「三端检查」一节里必须写到另一边的文件名（说明改在哪里，或为什么不用改）。
安卓是网页版的 WebView 外壳（D-021），随网页走，只需在这一节写明是否等正式版下发。
"""
import json
import re
import subprocess
import sys
from pathlib import Path

HEADING = '三端检查'
ROOT = Path(__file__).resolve().parent.parent


def staged() -> list[str]:
    out = subprocess.run(['git', 'diff', '--cached', '--name-only', '--diff-filter=ACMRD'],
                         capture_output=True, text=True, check=True).stdout
    return [p for p in out.splitlines() if p]


def staged_text(path: str) -> str:
    return subprocess.run(['git', 'show', f':{path}'], capture_output=True, text=True).stdout


def section(text: str) -> str | None:
    match = re.search(rf'^##\s*{HEADING}\s*$(.*?)(?=^##\s|\Z)', text, re.M | re.S)
    return match.group(1) if match else None


def main() -> int:
    files = staged()
    ui = [p for p in files if p.startswith(('web/src/', 'ios/Obi/', 'ios/ObiKit/Sources/'))]
    if not ui:
        return 0
    logs = [p for p in files if p.startswith('docs/log/') and p.endswith('.md')]
    notes = [s for s in (section(staged_text(p)) for p in logs) if s is not None]
    if not notes:
        print(f'✗ 这次提交改了界面代码，但暂存的 docs/log/*.md 里没有「## {HEADING}」一节（AGENTS.md 红线 7）。\n'
              '  写明网页（服务器版与安卓共用）和 iOS 各改了什么、怎么验证；某一端不用改就写原因。', file=sys.stderr)
        return 1
    note = '\n'.join(notes)
    pairs = json.loads((ROOT / 'ios/Design/components.json').read_text(encoding='utf-8'))
    changed = set(files)
    missing = []
    for web, swift, _ in pairs:
        web, swift = 'web/src/' + web, 'ios/Obi/' + swift
        if (web in changed) != (swift in changed):
            other = swift if web in changed else web
            if Path(other).name not in note:
                missing.append(f'{web if web in changed else swift} → {other}')
    if missing:
        print(f'✗ 对照表里这些文件只改了一边，「{HEADING}」里也没写到另一边（AGENTS.md 红线 7）：', file=sys.stderr)
        for line in sorted(set(missing)):
            print('  ' + line, file=sys.stderr)
        print('  同步修改另一边，或在这一节写出另一边的文件名并说明为什么不用改。', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
