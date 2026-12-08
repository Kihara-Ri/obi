// 点底栏「还差」里的一项：滚到那一项（居中），并聚焦它的第一个控件——文字框直接弹出键盘，按钮组可直接用键盘选。
// 减少动态效果时直接跳过去，不平滑滚动。
export function focusNeed(form: HTMLElement | null, anchor: string) {
  const el = form?.querySelector<HTMLElement>(anchor);
  if (!el) return;
  const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
  el.scrollIntoView({block: 'center', behavior: reduce ? 'auto' : 'smooth'});
  const target = el.matches('input, button, textarea') ? el
    : el.querySelector<HTMLElement>('input:not([type=hidden]), textarea, [role=combobox], [aria-pressed], [role=radio], button') ?? el;
  target.focus({preventScroll: true});
}
