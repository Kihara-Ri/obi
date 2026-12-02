// 转屏排查用的屏上日志（2026-12-02，临时）：本机模拟复现不了 iOS 主屏幕应用转屏的时序，需要真机数据。
// 开关：网址带 ?rotlog=1 / ?rotlog=0；主屏幕应用打不了网址、存储也与 Safari 分开，所以设置页「高级」里
// 连点 5 下「版本」也能切换（toggleRotLog）。默认关闭，关闭时 rotLog 什么都不做。
// 每条：距本次转屏开始的毫秒数、事件、视口宽×高、scrollY、调用方给的现场（顶栏下沿 h、锚点离顶栏下沿 a）、顶部安全区 s。
// 转屏中逐帧记录（只记有变化的帧）。转完后显示在屏幕左上角，碰一下关闭。
const KEY = 'obi.rotlog';
let on = false;
try {
  const q = new URLSearchParams(location.search).get('rotlog');
  if (q === '1') localStorage.setItem(KEY, '1');
  if (q === '0') localStorage.removeItem(KEY);
  on = localStorage.getItem(KEY) === '1';
} catch { /* 无 localStorage */ }

let t0 = 0, last = 0, lastState = '';
let lines: string[] = [];
let box: HTMLElement | null = null;

export const rotLogOn = () => on;

/** 切换日志开关，返回切换后的状态 */
export function toggleRotLog(): boolean {
  on = !on;
  try { if (on) localStorage.setItem(KEY, '1'); else localStorage.removeItem(KEY); } catch { /* 无 localStorage */ }
  if (!on) { box?.remove(); box = null; }
  return on;
}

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
  box.textContent = `rotlog 2026-12-02c  h=顶栏下沿 a=锚点距顶栏\n${lines.join('\n')}`;
  if (!box.isConnected) document.body.appendChild(box);
}

/** 记一条；ev 为 'frame' 时只在现场有变化时记 */
export function rotLog(ev: string, state = '') {
  if (!on) return;
  const now = performance.now();
  if (now - last > 2000) { lines = []; t0 = now; }   // 距上一条超过 2 秒算新一次转屏
  const cur = `${innerWidth}x${innerHeight} y${Math.round(scrollY)} ${state} s${safeTop()}`;
  if (ev === 'frame' && cur === lastState) return;
  last = now; lastState = cur;
  lines.push(`${Math.round(now - t0)} ${ev} ${cur}`);
  if (lines.length > 60) lines = lines.slice(-60);
  if (ev === 'hold end' || ev === 'finish') show();
}
