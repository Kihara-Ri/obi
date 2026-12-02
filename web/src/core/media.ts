// 「手机布局」只有这一份判定（2026-12-02）：竖屏按宽度（≤840px），横屏的手机按高度（≤500px 且触屏）。
// 横屏手机宽度可达 932px，只按宽度判断会在转屏时整页切到桌面侧栏布局；按此口径，手机转屏始终是同一套布局。
// CSS 里的 @media 必须写同一条件（web/tests/pwa-guards.test.mjs 机检）。
export const MOBILE_QUERY = '(max-width:840px),(max-height:500px) and (pointer:coarse)';
export const isMobileLayout = (): boolean => { try { return matchMedia(MOBILE_QUERY).matches; } catch { return false; } };
