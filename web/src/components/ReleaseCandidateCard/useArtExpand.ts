// 卡片内封面放大：封面在头部框内长到整行宽，右侧文字落到封面下面，框随之拉长；再点还原。
// 先切换布局再量「前后」位置（FLIP）：封面按宽高、文字按位移、头部按高度做 WAAPI 过渡，减少动态效果时直接切换。
import {useRef, useState} from 'react';
import {flushSync} from 'react-dom';

const MS = 340;
const EASE = 'cubic-bezier(.2,.7,.3,1)';

export function useArtExpand<H extends HTMLElement = HTMLButtonElement, A extends HTMLElement = HTMLImageElement>(movingSelector = '.rcc-main,.rcc-toggle,.rcc-source',
  fixedTracks = false) {
  const [big, setBig] = useState(false);
  const head = useRef<H>(null);
  const art = useRef<A>(null);
  const running = useRef<Animation[]>([]);

  const toggle = () => {
    const h = head.current, a = art.current;
    if (!h || !a) { setBig(b => !b); return; }
    const moving = Array.from(h.querySelectorAll<HTMLElement>(movingSelector));
    const box = (el: HTMLElement) => el.getBoundingClientRect();
    const before = {head: box(h), art: box(a), moving: moving.map(box)};
    running.current.forEach(x => x.cancel());
    flushSync(() => setBig(b => !b));
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const after = {head: box(h), art: box(a), moving: moving.map(box)};
    const opts = {duration: MS, easing: fixedTracks ? 'cubic-bezier(.3,0,.55,1)' : EASE};
    // 网格行的轨道已排到终点，按当前视觉矩形反推起点，避免图片逐帧改宽把文字挤到下一行。
    const scale = after.art.width ? before.art.width / after.art.width : 1;
    // 从图右侧绕到下方，先让出封面区域。反向时先把图收小，然后文字再回到右侧。
    const opening = before.moving[0]?.left >= before.art.right - 1;
    const closing = after.moving[0]?.left >= after.art.right - 1;
    const corner = fixedTracks && opening !== closing;
    const offset = opening ? .26 : .74;
    const small = opening ? before : after;
    const large = opening ? after : before;
    const artFrames: Keyframe[] = fixedTracks ? [
      {transformOrigin: 'top left', transform: `translate(${before.art.left - after.art.left}px,${before.art.top - after.art.top}px) scale(${scale})`,
       borderRadius: 8 / scale + 'px'},
      {transformOrigin: 'top left', transform: 'translate(0px,0px) scale(1)', borderRadius: '8px'},
    ] : [{width: before.art.width + 'px', height: before.art.height + 'px'},
         {width: after.art.width + 'px', height: after.art.height + 'px'}];
    if (corner) artFrames.splice(1, 0, {...artFrames[opening ? 0 : 1], offset});
    const anims = [
      h.animate([{height: before.head.height + 'px', overflow: 'hidden'}, {height: after.head.height + 'px', overflow: 'hidden'}], opts),
      a.animate(artFrames, opts),
      ...moving.map((el, i) => el.animate([
        {transform: `translate(${before.moving[i].left - after.moving[i].left}px,${before.moving[i].top - after.moving[i].top}px)`},
        ...(corner ? [{offset, transform: `translate(${small.moving[i].left - after.moving[i].left}px,${small.art.bottom + large.moving[i].top - large.art.bottom - after.moving[i].top}px)`}] : []),
        {transform: 'none'}], opts))];
    running.current = anims;
  };
  return {big, toggle, head, art};
}
