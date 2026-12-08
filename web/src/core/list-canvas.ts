// 把导出清单（price-list 的 ListDoc）画成手机比例的页面（9:16，360×640 逻辑像素 ×3 倍），再交给 pdf-pages 装订。
// 一行一张：封面、专辑名、艺人、版本标签 / 定金，右侧价格（可带成本）；每段开头一条带色的段头（现货绿、在途橙、海外灰），
// 跨页的段在新页重复段头并标「续」。颜色取 tokens.css 里固定浅色的 --print-*（纸面不随深色主题变）。
// 有实物照片的专辑（库存清单可选）在文字下面加一条照片：等高 64、保持原比例不裁，一行放得下几张放几张，
// 放不下的在最后一张上标「+N」；没照片的行高不变，免得手机上一屏看到的专辑太少。
import {jpegPagesToPdf, type PdfPage} from './pdf-pages';
import type {ListDoc, ListRow, ListSection, Tone} from './price-list';
import {loadThumbs, type Thumb} from './list-photos';

const W = 360, H = 640, SCALE = 3, M = 20, ROW = 64, COVER = 46, HEAD = 46, BOTTOM = 34, STRIP = 56, STRIP_GAP = 4;
const PT = 0.75;   // 360×640 逻辑像素 → 270×480 pt（约 95×169 毫米），阅读器按宽度铺满手机屏

interface Ink {paper: string; ink: string; muted: string; faint: string; line: string; wash: string; accent: string; font: string;
  tone: Record<Tone, [string, string]>}
function inkOf(): Ink {
  const css = getComputedStyle(document.documentElement), v = (n: string) => css.getPropertyValue('--' + n).trim();
  return {paper: v('print-paper'), ink: v('print-ink'), muted: v('print-muted'), faint: v('print-faint'), line: v('print-line'),
    wash: v('print-wash'), accent: v('print-accent'), font: v('font') || 'sans-serif',
    tone: {ready: [v('print-ready'), v('print-ready-wash')], wait: [v('print-wait'), v('print-wait-wash')], far: [v('print-far'), v('print-far-wash')]}};
}

function loadCover(src: string): Promise<HTMLImageElement | null> {
  if (!src) return Promise.resolve(null);
  return new Promise(resolve => {
    const img = new Image();
    if (new URL(src, location.href).origin !== location.origin) img.crossOrigin = 'anonymous';   // 外站封面要 CORS，否则画布被污染导不出
    img.onload = () => resolve(img); img.onerror = () => resolve(null);
    img.src = src;
  });
}

const yuan = (v: number) => `¥${Number(v.toFixed(2)).toLocaleString('zh-CN')}`;

type Block = {kind: 'section'; s: ListSection} | {kind: 'row'; r: ListRow; last: boolean} | {kind: 'totals'};

/** 逐页画出并装订成 PDF；onStatus 报告进度（读照片、第几页） */
export async function renderListPdf(doc: ListDoc, onStatus?: (text: string) => void): Promise<Blob> {
  const ink = inkOf();
  const covers = new Map<string, HTMLImageElement | null>();
  const all = doc.sections.flatMap(s => s.rows);
  await Promise.all([...new Set(all.map(r => r.cover))].map(async c => covers.set(c, await loadCover(c))));
  const photoUrls = all.flatMap(r => r.photos ?? []);
  const thumbs: Map<string, Thumb | null> = photoUrls.length
    ? await loadThumbs(photoUrls, STRIP * SCALE, (n, total) => onStatus?.(`正在读取照片 ${n}/${total}…`)) : new Map();
  const shots = (r: ListRow) => (r.photos ?? []).map(u => thumbs.get(u)).filter((t): t is Thumb => !!t);
  const canvas = document.createElement('canvas');
  canvas.width = W * SCALE; canvas.height = H * SCALE;
  const ctx = canvas.getContext('2d')!;
  const font = (size: number, weight = 400) => { ctx.font = `${weight} ${size}px ${ink.font}`; };
  const fit = (text: string, max: number) => {
    if (ctx.measureText(text).width <= max) return text;
    let t = text;
    while (t && ctx.measureText(t + '…').width > max) t = t.slice(0, -1);
    return t + '…';
  };
  const blocks: Block[] = doc.sections.flatMap(s => [{kind: 'section' as const, s},
    ...s.rows.map((r, i) => ({kind: 'row' as const, r, last: i === s.rows.length - 1}))]);
  if (doc.totals.length) blocks.push({kind: 'totals'});
  const heightOf = (b: Block) => b.kind === 'section' ? HEAD : b.kind === 'row' ? ROW + (shots(b.r).length ? STRIP + 10 : 0)
    : 24 + doc.totals.length * 30;

  const pages: PdfPage[] = [];
  let i = 0, page = 0, current: ListSection | null = null;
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
      else if (b.kind === 'row') y = drawRow(b.r, y, b.last);
      else y = drawTotals(y);
      i++; placed++;
    }
    pages.push(await snapshot(page));
    onStatus?.(`正在生成第 ${page} 页…`);
    if (!blocks.length) break;
  }
  return jpegPagesToPdf(pages, {width: W * PT, height: H * PT}, doc.title);

  function drawCover() {
    ctx.fillStyle = ink.accent; ctx.fillRect(M, 26, 28, 4);
    font(23, 700); ctx.fillStyle = ink.ink; ctx.textBaseline = 'alphabetic';
    ctx.fillText(fit(doc.title, W - 2 * M), M, 60);
    font(12.5); ctx.fillStyle = ink.muted; ctx.fillText(doc.subtitle, M, 81);
    // 各段张数一行：色点 + 段名 + 张数
    let x = M;
    font(12, 500);
    for (const s of doc.sections) {
      const label = `${s.title} ${s.rows.length}`;
      ctx.fillStyle = ink.tone[s.tone][0];
      ctx.beginPath(); ctx.arc(x + 4, 102, 4, 0, Math.PI * 2); ctx.fill();
      ctx.fillStyle = ink.ink; ctx.fillText(label, x + 13, 106);
      x += 13 + ctx.measureText(label).width + 16;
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
    ctx.fillStyle = fg; ctx.beginPath(); ctx.arc(M + 14, y + 22, 4, 0, Math.PI * 2); ctx.fill();
    font(14.5, 700); ctx.fillStyle = ink.ink; ctx.textBaseline = 'middle';
    const head = `${s.title}${more ? '（续）' : ''}`;
    ctx.fillText(head, M + 26, y + 22.5);
    let x = M + 26 + ctx.measureText(head).width + 6;
    font(12.5, 600); ctx.fillStyle = fg; ctx.fillText(`${s.rows.length} 张`, x, y + 22.5);
    x += ctx.measureText(`${s.rows.length} 张`).width + 10;
    font(11.5); ctx.fillStyle = ink.muted; ctx.textAlign = 'right';
    ctx.fillText(fit(s.hint, W - M - 12 - x), W - M - 12, y + 22.5);
    ctx.textAlign = 'left';
    return y + HEAD;
  }
  function drawRow(r: ListRow, y: number, last: boolean) {
    const top = y + (ROW - COVER) / 2, img = covers.get(r.cover);
    ctx.save(); round(M, top, COVER, COVER, 5); ctx.clip();
    if (img) {
      const side = Math.min(img.naturalWidth, img.naturalHeight);
      ctx.drawImage(img, (img.naturalWidth - side) / 2, (img.naturalHeight - side) / 2, side, side, M, top, COVER, COVER);
    } else {
      ctx.fillStyle = ink.wash; ctx.fillRect(M, top, COVER, COVER);
      font(18, 600); ctx.fillStyle = ink.faint; ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
      ctx.fillText((r.title || '♪').slice(0, 1), M + COVER / 2, top + COVER / 2 + 1); ctx.textAlign = 'left';
    }
    ctx.restore();
    const tx = M + COVER + 12, right = W - M, priceW = doc.showPrice || doc.showCost ? 78 : 0, textW = right - tx - priceW;
    ctx.textBaseline = 'alphabetic';
    font(14, 700); ctx.fillStyle = ink.ink; ctx.fillText(fit(r.title, textW), tx, y + 24);
    font(12); ctx.fillStyle = ink.muted; ctx.fillText(fit(r.artist || '未写艺人', textW), tx, y + 41);
    const extra = [r.meta, r.note].filter(Boolean).join(' · ');
    if (extra) { font(11); ctx.fillStyle = ink.faint; ctx.fillText(fit(extra, textW), tx, y + 56); }
    ctx.textAlign = 'right';
    if (doc.showPrice) {
      if (r.price === null) { font(12.5, 500); ctx.fillStyle = ink.muted; ctx.fillText('待定', right, y + 30); }
      else { font(16, 700); ctx.fillStyle = ink.ink; ctx.fillText(yuan(r.price), right, y + 31); }
      if (doc.showCost && r.cost !== null) { font(10.5); ctx.fillStyle = ink.faint; ctx.fillText(`成本 ${yuan(r.cost)}`, right, y + 47); }
    } else if (doc.showCost) {
      font(12.5, 500); ctx.fillStyle = ink.muted; ctx.fillText(r.cost === null ? '成本待补' : `成本 ${yuan(r.cost)}`, right, y + 31);
    }
    ctx.textAlign = 'left';
    const photos = shots(r), h = ROW + (photos.length ? drawStrip(photos, tx, right, y + ROW - 2) + 10 : 0);
    if (!last) { ctx.fillStyle = ink.line; ctx.fillRect(tx, y + h - 0.5, right - tx, 0.5); }
    return y + h;
  }
  /** 一条照片：从文字列左边起，等高不裁，放不下的在最后一张标「+N」；返回占的高度 */
  function drawStrip(photos: Thumb[], left: number, right: number, top: number) {
    let x = left, shown = 0, lx = left, lw = 0;
    for (const t of photos) {
      let w = t.width / t.height * STRIP;
      if (x + w > right) { if (shown) break; w = right - x; }   // 第一张就太宽（全景）时压到整行宽
      const sw = Math.min(t.width, w / STRIP * t.height);
      ctx.save(); round(x, top, w, STRIP, 4); ctx.clip();
      ctx.drawImage(t, (t.width - sw) / 2, 0, sw, t.height, x, top, w, STRIP);
      ctx.restore();
      lx = x; lw = w; x += w + STRIP_GAP; shown++;
    }
    if (shown < photos.length) {   // 最后一张蒙一层，写还有几张
      ctx.save(); round(lx, top, lw, STRIP, 4); ctx.clip(); ctx.globalAlpha = 0.55; ctx.fillStyle = ink.ink; ctx.fillRect(lx, top, lw, STRIP);
      ctx.restore(); font(15, 700); ctx.fillStyle = ink.paper; ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
      ctx.fillText(`+${photos.length - shown}`, lx + lw / 2, top + STRIP / 2); ctx.textAlign = 'left'; ctx.textBaseline = 'alphabetic';
    }
    return STRIP;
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
    font(10.5); ctx.fillStyle = ink.faint; ctx.textAlign = 'center'; ctx.textBaseline = 'alphabetic';
    ctx.fillText(String(n), W / 2, H - 16); ctx.textAlign = 'left';
    const blob = await new Promise<Blob | null>(done => canvas.toBlob(done, 'image/jpeg', 0.86));
    if (!blob) throw new Error('页面生成失败');
    return {jpeg: new Uint8Array(await blob.arrayBuffer()), width: canvas.width, height: canvas.height};
  }
}
