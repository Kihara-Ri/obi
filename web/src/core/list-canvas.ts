// 把导出清单（price-list 的 ListDoc）画成手机比例的页面（9:16，480×852 逻辑像素 ×4.5 倍 = 2160 像素宽），再交给 pdf-pages 装订。2026-12-08 用户：内容再小一点、一页多放
// （逻辑页面从 360 宽加到 480，字号不变，一页约多放三成），图片尽可能清楚（封面、实物照片不画进整页图，各自作为高清图叠在页面上，见 pdf-pages 的 images）。
// 一行一张：封面、专辑名（长的折成两行）、艺人、版本标签（包装带图标）/ 定金，右侧价格；每段开头带色段头（图标见 forms/list-icons），跨页重复并标「续」；页脚说明在左、页码在右。
import {jpegPagesToPdf, type PdfImage, type PdfPage, type PendingImage} from './pdf-pages';
import type {ListDoc, ListRow, ListSection, SectionIcon} from './price-list';
import {closeThumbs, drawMasked, thumbJpeg, layStrip, loadThumbs, openThumbs, PHOTO_PX, STRIP, type Thumb} from './list-photos';
import {inkOf, loadCover, squareJpeg, wrapLines} from './list-ink';

const W = 480, H = 852, SCALE = 4.5, M = 20, ROW = 64, LINE = 17, COVER = 46, HEAD = 46, BOTTOM = 34;
const PT = 270 / W;   // 页面 270×479 pt（约 95×169 毫米），阅读器按宽度铺满手机屏

const yuan = (v: number) => `¥${Number(v.toFixed(2)).toLocaleString('zh-CN')}`;

/** 清单要用的图标：段的键 `s:图标:颜色`，包装的键 `p:种类`；读法在 forms/list-icons（要用组件层的图标） */
export type IconImages = Map<string, HTMLImageElement | null>;
export type IconLoader = (sections: {icon: SectionIcon; color: string}[], packaging: string[], color: string, px: number) => Promise<IconImages>;

type Block = {kind: 'section'; s: ListSection} | {kind: 'row'; r: ListRow; last: boolean} | {kind: 'totals'};

/** 逐页画出并装订成 PDF；onStatus 报告进度（读照片、第几页） */
export async function renderListPdf(doc: ListDoc, loadIcons: IconLoader, onStatus?: (text: string) => void): Promise<Blob> {
  const ink = inkOf();
  const covers = new Map<string, HTMLImageElement | null>();
  const all = doc.sections.flatMap(s => s.rows);
  await Promise.all([...new Set(all.map(r => r.cover))].map(async c => covers.set(c, await loadCover(c))));
  // 图标按画布倍数读入（段的图标用段色，包装用版本标签那行的浅灰）
  const icons = await loadIcons(doc.sections.map(s => ({icon: s.icon, color: ink.tone[s.tone][0]})),
    all.flatMap(r => r.pkg ? [r.pkg.kind] : []), ink.faint, 16 * SCALE);
  const sectionIcon = (s: ListSection) => `s:${s.icon}:${ink.tone[s.tone][0]}`;
  const photoUrls = all.flatMap(r => r.photos ?? []);
  const thumbs: Map<string, Thumb | null> = photoUrls.length
    ? await loadThumbs(photoUrls, PHOTO_PX, (n, total) => onStatus?.(`正在读取照片 ${n}/${total}…`)) : new Map();
  const shots = (r: ListRow) => (r.photos ?? []).map(u => thumbs.get(u)).filter((t): t is Thumb => !!t);
  const canvas = document.createElement('canvas');
  canvas.width = Math.round(W * SCALE); canvas.height = Math.round(H * SCALE);
  const ctx = canvas.getContext('2d')!;
  const font = (size: number, weight = 400) => { ctx.font = `${weight} ${size}px ${ink.font}`; };
  const fit = (text: string, max: number) => { let t = text; if (ctx.measureText(t).width <= max) return t;
    while (t && ctx.measureText(t + '…').width > max) t = t.slice(0, -1);
    return t + '…'; };
  /** 画一个图标：左边 x、垂直居中 cy、宽 w（高按图标比例） */
  const icon = (key: string, x: number, cy: number, w: number) => {
    const img = icons.get(key);
    if (!img) return;
    const h = w * img.naturalHeight / img.naturalWidth;
    ctx.drawImage(img, x, cy - h / 2, w, h);
  };
  const tx = M + COVER + 12, right = W - M, textW = right - tx - (doc.showPrice || doc.showCost ? 78 : 0);
  const titles = new Map<ListRow, string[]>();
  font(14, 700);
  for (const r of all) titles.set(r, wrapLines(r.title, textW, t => ctx.measureText(t).width));
  const extraOf = (r: ListRow) => (titles.get(r)!.length - 1) * LINE;
  const blocks: Block[] = doc.sections.flatMap(s => [{kind: 'section' as const, s},
    ...s.rows.map((r, i) => ({kind: 'row' as const, r, last: i === s.rows.length - 1}))]);
  if (doc.totals.length) blocks.push({kind: 'totals'});
  const heightOf = (b: Block) => b.kind === 'section' ? HEAD : b.kind === 'row' ? ROW + extraOf(b.r) + (shots(b.r).length ? STRIP + 10 : 0)
    : 24 + doc.totals.length * 30;

  const pages: PdfPage[] = [];
  let i = 0, page = 0, current: ListSection | null = null;
  const open = new Set<Thumb>();
  let marks: PendingImage[] = [];   // 这一页要叠上去的高清图（逻辑像素坐标），装订时换成 pt
  while (i < blocks.length || page === 0) {
    page++;
    ctx.setTransform(SCALE, 0, 0, SCALE, 0, 0);
    ctx.fillStyle = ink.paper; ctx.fillRect(0, 0, W, H);
    let y = page === 1 ? drawCover() : drawRunning();
    // 新页从段中间开始：重复段头
    if (blocks[i]?.kind === 'row' && current) y = drawSection(current, y, true);
    let placed = 0;
    while (i < blocks.length) {
      const b = blocks[i];
      // 段头至少要带一行一起放，不让段头孤零零留在页底
      const need = heightOf(b) + (b.kind === 'section' ? ROW : 0);
      if (placed && y + need > H - BOTTOM) break;   // 新页至少放一块，免得放不下的块卡死
      if (b.kind === 'section') { current = b.s; y = drawSection(b.s, y, false); }
      else if (b.kind === 'row') { const p = shots(b.r); await openThumbs(p); p.forEach(t => open.add(t)); y = drawRow(b.r, y, b.last); }
      else y = drawTotals(y);
      i++; placed++;
    }
    pages.push(await snapshot(page));
    closeThumbs(open); open.clear(); marks = [];
    onStatus?.(`正在生成第 ${page} 页…`);
    if (!blocks.length) break;
  }
  return jpegPagesToPdf(pages, {width: W * PT, height: H * PT}, doc.title);

  function drawCover() {
    ctx.fillStyle = ink.accent; ctx.fillRect(M, 26, 28, 4);
    font(23, 700); ctx.fillStyle = ink.ink; ctx.textBaseline = 'alphabetic';
    ctx.fillText(fit(doc.title, W - 2 * M), M, 60);
    font(12.5); ctx.fillStyle = ink.muted; ctx.fillText(doc.subtitle, M, 81);
    // 各段张数一行：段的图标 + 段名 + 张数
    let x = M;
    font(12, 500);
    for (const s of doc.sections) {
      const label = `${s.title} ${s.rows.length}`;
      icon(sectionIcon(s), x, 101.5, 14);
      ctx.fillStyle = ink.ink; ctx.fillText(label, x + 18, 106);
      x += 18 + ctx.measureText(label).width + 16;
    }
    return doc.sections.length ? 124 : 100;
  }
  function drawRunning() {
    font(11); ctx.fillStyle = ink.faint; ctx.textBaseline = 'alphabetic';
    ctx.fillText(fit(doc.title, W - 2 * M), M, 30);
    return 44;
  }
  function drawSection(s: ListSection, y: number, more: boolean) {
    const [fg, bg] = ink.tone[s.tone];
    ctx.fillStyle = bg; round(M, y + 6, W - 2 * M, 32, 8); ctx.fill();
    icon(sectionIcon(s), M + 10, y + 22, 16);
    font(14.5, 700); ctx.fillStyle = ink.ink; ctx.textBaseline = 'middle';
    const head = `${s.title}${more ? '（续）' : ''}`;
    ctx.fillText(head, M + 32, y + 22.5);
    const x = M + 32 + ctx.measureText(head).width + 6;
    font(12.5, 600); ctx.fillStyle = fg; ctx.fillText(`${s.rows.length} 张`, x, y + 22.5);
    return y + HEAD;
  }
  function drawRow(r: ListRow, y: number, last: boolean) {
    const top = y + (ROW - COVER) / 2, img = covers.get(r.cover);
    ctx.save(); round(M, top, COVER, COVER, 5); ctx.clip();
    if (img) {
      const box: PdfImage['box'] = [M, top, COVER, COVER];
      marks.push({jpeg: () => squareJpeg(img, 600), box, place: box, radius: 5});
    } else {
      ctx.fillStyle = ink.wash; ctx.fillRect(M, top, COVER, COVER);
      font(18, 600); ctx.fillStyle = ink.faint; ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
      ctx.fillText((r.title || '♪').slice(0, 1), M + COVER / 2, top + COVER / 2 + 1); ctx.textAlign = 'left';
    }
    ctx.restore();
    const more = extraOf(r);
    ctx.textBaseline = 'alphabetic';
    font(14, 700); ctx.fillStyle = ink.ink;
    titles.get(r)!.forEach((line, n) => ctx.fillText(line, tx, y + 24 + n * LINE));
    font(12); ctx.fillStyle = ink.muted; ctx.fillText(fit(r.artist || '未写艺人', textW), tx, y + 41 + more);
    drawMeta(r, tx, y + 56 + more, textW);
    ctx.textAlign = 'right';
    if (doc.showPrice) {
      if (r.price === null) { font(12.5, 500); ctx.fillStyle = ink.muted; ctx.fillText(doc.pending, right, y + 30); }
      else { font(16, 700); ctx.fillStyle = ink.ink; ctx.fillText(yuan(r.price), right, y + 31); }
      if (doc.showCost && r.cost !== null) { font(10.5); ctx.fillStyle = ink.faint; ctx.fillText(`成本 ${yuan(r.cost)}`, right, y + 47); }
    } else if (doc.showCost) {
      font(12.5, 500); ctx.fillStyle = ink.muted; ctx.fillText(r.cost === null ? '成本待补' : `成本 ${yuan(r.cost)}`, right, y + 31);
    }
    ctx.textAlign = 'left';
    const photos = shots(r);
    const tiles = layStrip(photos, tx, right, y + ROW + more - 2);
    for (const tile of tiles) {
      if (tile.masked) drawMasked(ctx, tile, photos.length - tiles.length, ink, `700 15px ${ink.font}`);
      else marks.push({jpeg: () => thumbJpeg(tile.t), box: tile.box, place: tile.place, radius: 4});
    }
    const h = ROW + more + (photos.length ? STRIP + 10 : 0);
    if (!last) { ctx.fillStyle = ink.line; ctx.fillRect(tx, y + h - 0.5, right - tx, 0.5); }
    return y + h;
  }
  /** 版本标签一行：版次 · [包装图标]包装名 · 定金；包装图标与应用列表里同一套 */
  function drawMeta(r: ListRow, x: number, base: number, max: number) {
    font(11); ctx.fillStyle = ink.faint; ctx.textBaseline = 'alphabetic';
    if (!r.pkg) { const t = [r.meta, r.note].filter(Boolean).join(' · '); if (t) ctx.fillText(fit(t, max), x, base); return; }
    const lead = r.meta ? `${r.meta} · ` : '';
    ctx.fillText(lead, x, base);
    let at = x + ctx.measureText(lead).width;
    icon(`p:${r.pkg.kind}`, at, base - 4, 14); at += 17;
    ctx.fillText(fit(r.pkg.name + (r.note ? ` · ${r.note}` : ''), x + max - at), at, base);
  }
  function drawTotals(y: number) {
    let ty = y + 14;
    ctx.fillStyle = ink.line; ctx.fillRect(M, ty, W - 2 * M, 1);
    ty += 8;
    for (const t of doc.totals) {
      ctx.textBaseline = 'middle';
      font(t.strong ? 15 : 13, t.strong ? 700 : 400); ctx.fillStyle = t.strong ? ink.ink : ink.muted;
      ctx.fillText(t.label, M, ty + 15);
      font(t.strong ? 19 : 14, 700); ctx.fillStyle = ink.ink; ctx.textAlign = 'right';
      ctx.fillText(t.value, W - M, ty + 15); ctx.textAlign = 'left';
      ty += 30;
    }
    return ty;
  }
  function round(x: number, y: number, w: number, h: number, r: number) {
    ctx.beginPath(); ctx.roundRect(x, y, w, h, r);
  }
  async function snapshot(n: number): Promise<PdfPage> {
    ctx.setTransform(SCALE, 0, 0, SCALE, 0, 0);
    font(10.5); ctx.fillStyle = ink.faint; ctx.textBaseline = 'alphabetic';
    if (doc.footer) {   // 说明靠左、页码靠右
      ctx.fillText(fit(doc.footer, W - 2 * M - 30), M, H - 16);
      ctx.textAlign = 'right'; ctx.fillText(String(n), W - M, H - 16);
    } else { ctx.textAlign = 'center'; ctx.fillText(String(n), W / 2, H - 16); }
    ctx.textAlign = 'left';
    const blob = await new Promise<Blob | null>(done => canvas.toBlob(done, 'image/jpeg', 0.9));
    if (!blob) throw new Error('页面生成失败');
    const pt = (v: number[]) => v.map(n => n * PT) as PdfImage['box'];
    const images = await Promise.all(marks.map(async m => ({...await m.jpeg(), box: pt(m.box), place: pt(m.place), radius: m.radius * PT})));
    return {jpeg: new Uint8Array(await blob.arrayBuffer()), width: canvas.width, height: canvas.height, images};
  }
}

