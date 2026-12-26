// 顶部通知的文字拆分与灵动岛判断（网页 Toast 与 iOS IslandNotice 同一口径，见 ios/Obi/Components/IslandNotice.swift）。
// 拆分：「动作 · 对象」拆成两段（iOS 待发送操作的摘要都是这个格式）；没有「 · 」时，短的（约 7 个汉字宽以内）当动作放在岛的左侧，
// 长的当正文放在岛下面一行。灵动岛：手机竖屏、安全区顶部 ≥ 51px（灵动岛机型 59 / 62，刘海机型 44–50）。

/** 文字的大致显示宽度，以一个汉字为 1：ASCII 按 0.55 计 */
export const noticeWidth = (text: string) => [...text].reduce((n, ch) => n + (ch.charCodeAt(0) < 128 ? 0.55 : 1), 0);

/** 岛左侧放得下的动作宽度（约 7 个汉字） */
export const LEAD_FITS = 7;

export function splitNotice(text: string): {lead: string; detail: string} {
  const at = text.indexOf(' · ');
  if (at > 0 && noticeWidth(text.slice(0, at)) <= LEAD_FITS) return {lead: text.slice(0, at), detail: text.slice(at + 3)};
  return noticeWidth(text) <= LEAD_FITS ? {lead: text, detail: ''} : {lead: '', detail: text};
}

/** 灵动岛的位置与大小（CSS 像素 = pt）；不同机型相差 1–2pt，岛形通知盖得住就行 */
export const ISLAND = {top: 11, width: 126, height: 37} as const;
export const ISLAND_INSET = 51;

/** 当前页面是否画在灵动岛下面：独立窗口（主屏幕 App / 安卓外壳）才有安全区，Safari 里为 0，回到普通胶囊 */
export function hasIsland(): boolean {
  if (typeof document === 'undefined' || !matchMedia('(pointer:coarse) and (orientation:portrait)').matches) return false;
  const probe = document.createElement('div');
  probe.style.cssText = 'position:fixed;top:0;left:0;visibility:hidden;padding-top:env(safe-area-inset-top)';
  document.body.appendChild(probe);
  const inset = parseFloat(getComputedStyle(probe).paddingTop) || 0;
  probe.remove();
  return inset >= ISLAND_INSET;
}
