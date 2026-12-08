// 导出清单里画的图标（2026-12-08 用户：说明状态时加图标，包装也沿用图标）：沿用应用里的同一套——
// 国内现货 = 底栏「库存」、在途 = 底栏「在途」的纸飞机、还在找 = 搜索，包装 = PackagingIcon；
// 海外应用里没有现成图标，按底栏同样的 24 栅格、1.8 描边画一个地球。
// 放在 forms 层（要用 components 的图标，core 不能往上引），由导出表单交给 renderListPdf。
// 画布不能直接画 React 元素：先在离屏节点里渲染成 SVG 标记，把 currentColor 换成要的颜色，再当图片读进来。
import type {ReactNode} from 'react';
import {flushSync} from 'react-dom';
import {createRoot} from 'react-dom/client';
import {NavIcon} from '../components/navIcons';
import {PackagingIcon} from '../components/PackagingIcon';
import {SearchIco} from '../components/icons';
import type {SectionIcon} from '../core/price-list';
import type {IconImages} from '../core/list-canvas';

const globe = <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
  <circle cx="12" cy="12" r="8.5"/><path d="M3.5 12h17"/><path d="M12 3.5c2.4 2.4 3.6 5.2 3.6 8.5s-1.2 6.1-3.6 8.5c-2.4-2.4-3.6-5.2-3.6-8.5S9.6 5.9 12 3.5z"/>
</svg>;

const SECTION: Record<SectionIcon, ReactNode> = {
  domestic: <NavIcon name="domestic"/>, transit: <NavIcon name="transit"/>, overseas: globe, search: SearchIco,
};

/** 一个 React 图标 → 指定颜色的图片（按 px 宽画清晰；高按图标原比例） */
function toImage(node: ReactNode, color: string, px: number): Promise<HTMLImageElement | null> {
  const host = document.createElement('div');
  const root = createRoot(host);
  flushSync(() => root.render(node));
  const svg = host.querySelector('svg');
  root.unmount();
  if (!svg) return Promise.resolve(null);
  const [, , vw, vh] = (svg.getAttribute('viewBox') || '0 0 24 24').split(/\s+/).map(Number);
  svg.setAttribute('xmlns', 'http://www.w3.org/2000/svg');
  svg.setAttribute('width', String(px)); svg.setAttribute('height', String(Math.round(px * vh / vw)));
  const markup = svg.outerHTML.replaceAll('currentColor', color);
  return new Promise(resolve => {
    const img = new Image();
    img.onload = () => resolve(img); img.onerror = () => resolve(null);
    img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(markup);
  });
}

/** 读入清单要用的全部图标：段的图标按各自颜色（键 `s:图标:颜色`），包装按一种颜色（键 `p:种类`） */
export async function loadListIcons(sections: {icon: SectionIcon; color: string}[], packaging: string[], pkgColor: string, px: number) {
  const out: IconImages = new Map();
  await Promise.all([
    ...sections.map(async s => out.set(`s:${s.icon}:${s.color}`, await toImage(SECTION[s.icon], s.color, px))),
    ...[...new Set(packaging)].map(async k => out.set(`p:${k}`, await toImage(<PackagingIcon kind={k}/>, pkgColor, px))),
  ]);
  return out;
}
