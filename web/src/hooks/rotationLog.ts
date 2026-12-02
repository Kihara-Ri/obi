// 转屏排查用的屏上日志（2026-12-02，临时）：本机模拟复现不了 iOS 转屏的事件时序，需要真机数据。
// 网址带 ?rotlog=1 开启（记在本机），?rotlog=0 关闭；默认关闭，关闭时 rotLog 什么都不做。
// 每条：距本次转屏开始的毫秒数、事件、视口宽×高、scrollY、顶部安全区。转完后在屏幕左上角显示，碰一下关闭。
const KEY = 'obi.rotlog';
let on = false;
try {
  const q = new URLSearchParams(location.search).get('rotlog');
  if (q === '1') localStorage.setItem(KEY, '1');
  if (q === '0') localStorage.removeItem(KEY);
  on = localStorage.getItem(KEY) === '1';
} catch { /* 无 localStorage */ }

let t0 = 0, last = 0;
let lines: string[] = [];
let box: HTMLElement | null = null;

function safeTop(): string {
  const probe = document.querySelector('.safe-probe');
  return probe ? String(Math.round(probe.getBoundingClientRect().height - 1)) : '?';
}

function show() {
  if (!box) {
    box = document.createElement('pre');
    box.className = 'rot-log';
    box.addEventListener('click', () => { box?.remove(); box = null; });
  }
  box.textContent = `rotlog 2026-12-02b\n${lines.join('\n')}`;
  if (!box.isConnected) document.body.appendChild(box);
}

export function rotLog(ev: string) {
  if (!on) return;
  const now = performance.now();
  if (now - last > 2000) { lines = []; t0 = now; }   // 距上一条超过 2 秒算新一次转屏
  last = now;
  lines.push(`${Math.round(now - t0)} ${ev} ${innerWidth}x${innerHeight} y${Math.round(scrollY)} s${safeTop()}`);
  if (lines.length > 40) lines = lines.slice(-40);
  if (ev === 'hold end' || ev === 'finish') show();
}
