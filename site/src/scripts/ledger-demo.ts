// 首页账本演示。跨面保留采购成本，重新调整时清除模拟成交进度。
import { canChange, controls, initial, receipt } from '../lib/ledger-demo';

const root = document.querySelector<HTMLElement>('#ledger');
if (root) {
  const still = matchMedia('(prefers-reduced-motion: reduce)');
  let data = initial();
  const live = root.querySelector<HTMLElement>('[role=status]')!;
  const buttons = root.querySelectorAll<HTMLButtonElement>('[data-adjust]');
  const time = parseFloat(getComputedStyle(root).getPropertyValue('--dur-slow')) * 1000;

  function render() {
    const { text } = receipt(data);
    root.dataset.stage = String(data.stage);
    for (const node of root.querySelectorAll<HTMLElement>('[data-value]')) {
      const value = text[node.dataset.value!];
      if (node.textContent === value) continue;
      node.textContent = value;
      node.getAnimations().forEach(a => a.cancel());
      if (!still.matches) node.animate([
        { opacity: .3, transform: 'translateY(.18em)' }, { opacity: 1, transform: 'none' },
      ], { duration: time, easing: 'ease-out' });
    }
    buttons.forEach(b => {
      b.disabled = !canChange(data, +b.dataset.adjust!, +b.dataset.dir!);
    });
    live.textContent = [text.batch, text.count, text.total, text.state, text.balance, text.amount, text.result, text.income].join('，');
  }

  function visit(id: string) {
    const panel = root!.querySelector<HTMLElement>(id)!;
    panel.focus({ preventScroll: true });
    const box = panel.getBoundingClientRect();
    if (box.top < parseFloat(getComputedStyle(document.documentElement).scrollPaddingTop) || box.bottom > innerHeight) {
      panel.scrollIntoView({ block: 'start', behavior: still.matches ? 'instant' : 'smooth' });
    }
  }

  buttons.forEach(b => b.addEventListener('click', () => {
    const i = +b.dataset.adjust!, dir = +b.dataset.dir!;
    if (!canChange(data, i, dir)) return;
    data.values[i] += dir * controls[i].step;
    render();
    if (b.disabled) b.parentElement?.querySelector<HTMLButtonElement>('button:enabled')?.focus({ preventScroll: true });
  }));
  root.querySelector('[data-buy]')!.addEventListener('click', () => {
    data.stage = data.stage ? 0 : 1;
    render();
    visit(data.stage ? '#trade-demo' : '#buy-demo');
  });
  root.querySelector('[data-trade]')!.addEventListener('click', () => {
    if (data.stage === 4) data = initial();
    else data.stage = Math.max(2, data.stage + 1);
    render();
    if (!data.stage) visit('#buy-demo');
  });
  root.querySelector('[data-reset]')!.addEventListener('click', () => {
    data = initial();
    render();
  });
  render();
}
