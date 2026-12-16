// 实物照片灯箱：监听全局点击（表单缩略图 / 详情照片墙 / 识别导入 / 展示页）打开；专辑封面（.cover-zoom，找专辑）同样可点开。
// 同一容器内的照片排在滑动轨道上连续翻看：触屏跟手拖动，松手沿用展示板块的
// 惯性物理（core/gallery-motion 的临界阻尼对齐，灯箱用更紧的归位速率落回整数张），
// 邻张随轨道提前挂载，不再有换图解码空窗；桌面另有左右按钮与方向键，连按会延展目标。
// 点照片本体以外的任何位置（背景、轨道、计数）或按 Esc 关闭（Esc 只关灯箱这一层）；
// 开合从被点缩略图的位置与尺寸放大/收回（WAAPI 过渡），减少动态效果时直接切换。
import {useEffect, useLayoutEffect, useRef, useState, type PointerEvent as ReactPointerEvent} from 'react';
import {LightboxBar} from './LightboxBar';
import {LightboxSlide} from './LightboxSlide';
import {ChevLeftIco, ChevRightIco} from '../icons';
import {clampGalleryPosition} from '../../core/gallery-motion';
import {useLightboxRail} from './useLightboxRail';
import {currentClip, thumbnailZoomFrames, thumbRadius} from '../../core/gallery-zoom';
import {useLightboxZoom} from './lightboxZoom';
import {lightboxSource} from './lightboxSource';
type Zoom = null | 'in' | 'out';
// 容器内每张照片对应的缩略图与其圆角（开合动画启动时再量位置，避免采集时机差异）
type Origin = {radius: number; thumbs: HTMLImageElement[]; button: HTMLElement | null};

const ZOOM_MS = 260;       // 开合缩放时长
const ZOOM_EASE = 'cubic-bezier(.2,.7,.3,1)';

export function Lightbox() {
  const [zoom, setZoom] = useState<Zoom>(null);
  const zoomRef = useRef<Zoom>(null);
  zoomRef.current = zoom;
  const origin = useRef<Origin | null>(null);
  const zoomAnim = useRef<Animation | null>(null);
  const pinchZoom = useLightboxZoom(() => currentImg());
  const {view, setView, latest, posRef, reduced, gesture, navTarget, step, stopMotion, onPointerDown, events}
    = useLightboxRail(pinchZoom);
  const currentImg = (): HTMLImageElement | null => {
    const cur = latest.current.view;
    const root = document.getElementById('lightbox');
    if (!cur || !root) return null;
    const index = clampGalleryPosition(Math.round(clampGalleryPosition(posRef.current, 0, cur.list.length - 1)), 0, cur.list.length - 1);
    return root.querySelector<HTMLImageElement>(`.lb-slide[data-index="${index}"] img`);
  };
  const teardown = () => {
    pinchZoom.reset();
    // 收起动画以 fill 定格末帧，随卸载结束即可，不再 cancel 以免闪回全尺寸。
    zoomAnim.current = null;
    setZoom(null);
    setView(null);
    origin.current?.button?.focus({preventScroll: true});
    origin.current = null;
  };
  const close = () => {
    const cur = latest.current.view;
    if (!cur || zoomRef.current === 'out') return;
    pinchZoom.reset(); // 收起动画以未缩放的落位矩形为基准
    stopMotion();
    gesture.current = null;
    const data = origin.current;
    const img = currentImg();
    const index = clampGalleryPosition(Math.round(clampGalleryPosition(posRef.current, 0, cur.list.length - 1)), 0, cur.list.length - 1);
    const thumb = data?.thumbs[index] ?? null;
    const box = thumb && thumb.isConnected ? thumb.getBoundingClientRect() : null;
    if (reduced.current || !data || !img || !box || !box.width || !box.height) {
      teardown(); // 缩略图已不在或减少动态效果：维持原有的直接关闭
      return;
    }
    // 收起：从当前视觉位置（含放大动画中途的插值）缩回这张照片自己的缩略图。
    // 变换始终以未变换的落位矩形为基准：先取当前插值、定格进行中的动画，再量落位。
    const fromTransform = window.getComputedStyle(img).transform;
    const fromClip = currentClip(img);
    zoomAnim.current?.cancel();
    zoomAnim.current = null;
    const rect = img.getBoundingClientRect();
    if (!rect.width || !rect.height) {teardown(); return;}
    const [thumbnailFrame] = thumbnailZoomFrames(rect, box, data.radius, window.getComputedStyle(img).borderRadius);
    const anim = img.animate(
      [{transform: fromTransform, clipPath: fromClip},
       thumbnailFrame],
      {duration: ZOOM_MS, easing: ZOOM_EASE, fill: 'forwards'});
    zoomAnim.current = anim;
    anim.finished.then(() => {
      if (zoomAnim.current === anim) teardown();
    }).catch(() => {});
    setZoom('out');
  };

  useEffect(() => {
    const onClick = (e: MouseEvent) => {
      const t = e.target as HTMLElement;
      const src = latest.current.view ? null : lightboxSource(t);
      if (src) {
        if (src.isLink) e.preventDefault();
        posRef.current = src.index;
        // 记录容器内逐张对应的缩略图与圆角；位置到动画启动时再量（见下）。
        const radius = thumbRadius(src.img); // 圆角常在外层容器上，img 自己是 0（否则收回时先变直角）
        origin.current = {radius: Number.isFinite(radius) ? radius : 0, thumbs: src.thumbs, button: src.img.closest('.cover-zoom')};
        setView({list: src.list, pos: src.index});
        return;
      }
      if (!latest.current.view) return;
      // 照片本体与导航键各守其义；轨道、背景与计数都算「照片以外」，点按即收起。
      if (t.closest('.lb-slide img,.lb-nav,.lb-bar button')) return;
      if (t.closest('#lightbox')) close();
    };
    // 捕获阶段先消费按键，避免底下的抽屉 / 展示页一起响应。
    const onKey = (e: KeyboardEvent) => {
      if (!latest.current.view) return;
      if (e.key === 'Escape') {e.preventDefault(); e.stopPropagation(); close();}
      else if (e.key === 'ArrowLeft') {e.preventDefault(); e.stopPropagation(); step(-1);}
      else if (e.key === 'Tab' && origin.current?.button) {
        const buttons = [...document.querySelectorAll<HTMLButtonElement>('#lightbox button:enabled')].filter(b => b.offsetWidth);
        const first = buttons[0], last = buttons.at(-1);
        if (document.activeElement === (e.shiftKey ? first : last)) {
          e.preventDefault(); (e.shiftKey ? last : first)?.focus();
        }
        e.stopPropagation();
      }
      else if (e.key === 'ArrowRight') {e.preventDefault(); e.stopPropagation(); step(1);}
    };
    document.addEventListener('click', onClick);
    document.addEventListener('keydown', onKey, true);
    return () => {
      document.removeEventListener('click', onClick);
      document.removeEventListener('keydown', onKey, true);
    };
  }, []);

  // 打开动画：把当前照片从被点缩略图的位置与尺寸放大到落位。灯箱 img 与缩略图
  // 同址（缓存命中），但元素是本帧新插入的，CSS transition 对新元素不生效，改用
  // WAAPI；缩略图位置在启动瞬间现量（点击后面板/滚动可能变化）。图片未解码、
  // 缩略图缺失或已开始手势时放弃动画，直接显示。
  useLayoutEffect(() => {
    if (!view || zoomRef.current) return;
    if (origin.current?.button) document.querySelector<HTMLButtonElement>('#lightbox .lb-btn')?.focus({preventScroll: true});
    if (reduced.current) return;
    const data = origin.current;
    const img = currentImg();
    if (!data || !img) return;
    const index = clampGalleryPosition(Math.round(clampGalleryPosition(posRef.current, 0, view.list.length - 1)), 0, view.list.length - 1);
    const thumb = data.thumbs[index] ?? null;
    // 入场只在挂载时播放。迟到的 load 和高清图切换都不重播。
    if (gesture.current || !img.complete || !img.naturalWidth || !img.isConnected || !thumb?.isConnected) return;
    const rect = img.getBoundingClientRect();
    const box = thumb.getBoundingClientRect();
    if (!rect.width || !rect.height || !box.width || !box.height) return;
    const [thumbnailFrame, fullFrame] = thumbnailZoomFrames(rect, box, data.radius,
      window.getComputedStyle(img).borderRadius);
    const anim = img.animate(
      [thumbnailFrame, fullFrame],
      {duration: ZOOM_MS, easing: ZOOM_EASE});
    zoomAnim.current = anim;
    anim.finished.then(() => {
      if (zoomAnim.current === anim) {zoomAnim.current = null; setZoom(null);}
    }).catch(() => {});
    setZoom('in');
  }, [view !== null]);
  // 过渡兜底：后台标签可能推迟动画结束事件，到点强制收尾（'out' 同时卸载灯箱）。
  useLayoutEffect(() => {
    if (!zoom) return;
    const timer = window.setTimeout(() => {
      if (zoom === 'out') teardown();
      else setZoom(null);
    }, ZOOM_MS + 250);
    return () => window.clearTimeout(timer);
  }, [zoom]);

  const startGesture = (e: ReactPointerEvent<HTMLDivElement>) => {
    if (zoomRef.current === 'out') return; // 收起动画期间不再接管
    if (zoomRef.current === 'in' && (e.target as Element).closest('.lb-slide img')) { // 放大动画让位给手势：定格到落位再接管
      zoomAnim.current?.cancel();
      zoomAnim.current = null;
      setZoom(null);
      zoomRef.current = null;
    }
    onPointerDown(e);
  };
  if (!view) return null;
  const n = view.list.length;
  const idx = clampGalleryPosition(Math.round(view.pos), 0, n - 1);
  const btnIdx = navTarget ?? idx;
  const base = Math.floor(view.pos);
  const covers = origin.current?.button ? origin.current.thumbs : null;
  const slides = [];
  for (let k = Math.max(0, base - 1); k <= Math.min(n - 1, base + 1); k++) {
    slides.push(<LightboxSlide key={k} src={view.list[k]} index={k} offset={k - view.pos} cover={covers?.[k]}/>);
  }
  return (
    <div id="lightbox" role="dialog" aria-modal="true" aria-label={covers ? '专辑封面' : '实物照片'}
         className={zoom === 'in' ? 'lb-intro' : zoom === 'out' ? 'lb-closing' : undefined}
         onPointerDown={startGesture} {...events}>
      <div className="lb-track">{slides}</div>
      <LightboxBar src={covers && new URL(view.list[idx], location.href).origin !== location.origin ? null : view.list[idx]} index={idx} count={n} onClose={close}/>
      {n > 1 && <>
        {btnIdx > 0 && <button type="button" className="lb-nav lb-prev" aria-label="上一张照片" onClick={() => step(-1)}>{ChevLeftIco}</button>}
        {btnIdx < n - 1 && <button type="button" className="lb-nav lb-next" aria-label="下一张照片" onClick={() => step(1)}>{ChevRightIco}</button>}
      </>}
    </div>
  );
}
