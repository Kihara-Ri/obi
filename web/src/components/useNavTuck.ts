// 手机横屏时底栏随滚动收起：往下滚收到屏幕下方，往上滚或回到顶部、换页时滑回（2026-12-02）。
// 横屏只有约 430px 高，常驻的底栏要占掉七分之一；竖屏不收（高度够，且底栏是主要入口）。
// 只切一个类名，位移和过渡在 layout.css（.mobile-nav.is-tucked）。
import {useEffect, useState} from 'react';
import type {RefObject} from 'react';

export const LANDSCAPE_PHONE_QUERY = '(max-height:500px) and (pointer:coarse) and (orientation:landscape)';
const SLACK = 8;      // 小于这个位移不算方向改变，手指抖动不会让底栏来回闪
const TOP_ZONE = 80;  // 靠近页顶时始终显示

export function useNavTuck(navRef: RefObject<HTMLElement | null>, page: string): boolean {
  const [tucked, setTucked] = useState(false);
  useEffect(() => { setTucked(false); }, [page]);
  useEffect(() => {
    let mq: MediaQueryList;
    try { mq = matchMedia(LANDSCAPE_PHONE_QUERY); } catch { return; }
    let last = window.scrollY, frame = 0;
    const read = () => {
      frame = 0;
      const y = window.scrollY, dy = y - last;
      // 转屏中的滚动（浏览器夹紧、保住阅读位置的回滚）不是用户在滚，不收不放
      if (document.documentElement.classList.contains('is-rotating')) { last = y; return; }
      if (!mq.matches || y < TOP_ZONE) { setTucked(false); last = y; return; }
      if (Math.abs(dy) < SLACK) return;
      // 焦点在底栏里（键盘用户）时不收，免得焦点落在看不见的地方
      if (!navRef.current?.contains(document.activeElement)) setTucked(dy > 0);
      last = y;
    };
    const onScroll = () => { if (!frame) frame = requestAnimationFrame(read); };
    const onTurn = () => { last = window.scrollY; if (!mq.matches) setTucked(false); };
    window.addEventListener('scroll', onScroll, {passive: true});
    mq.addEventListener('change', onTurn);
    return () => { cancelAnimationFrame(frame); window.removeEventListener('scroll', onScroll); mq.removeEventListener('change', onTurn); };
  }, [navRef]);
  return tucked;
}
