// 运输批次标签（2026-12-10 用户）：打包时贴在每张唱片包装上，运回国内由家里人按批次存放，发货时按编号找、找到撕掉。
// 画成 A4 不干胶 3 列 × 8 行（每格 70 × 37.125 毫米，无页边距，市面最常见的 24 格），每格：大号编号，下面艺人、专辑名各一行。
// 页面在画布上画好（中文由浏览器排版），交给 pdf-pages 装订，不依赖任何库；打印时要选「实际大小」，不能缩放到页面。
import {jpegPagesToPdf, type PdfPage} from './pdf-pages';
import {inkOf} from './list-ink';

export interface LabelItem {code: string; artist: string; title: string}

const COLS = 3, ROWS = 8, PAGE_W = 210, PAGE_H = 297, PX = 10;   // 毫米；每毫米 10 像素（约 254 dpi）
const CELL_W = PAGE_W / COLS, CELL_H = PAGE_H / ROWS, PAD = 5;
const MM_PT = 72 / 25.4;
export const LABELS_PER_PAGE = COLS * ROWS;

export async function renderLabelSheet(items: LabelItem[]): Promise<Blob> {
  const ink = inkOf();
  const canvas = document.createElement('canvas');
  canvas.width = PAGE_W * PX; canvas.height = PAGE_H * PX;
  const ctx = canvas.getContext('2d')!;
  ctx.textBaseline = 'top';
  const font = (mm: number, weight: number) => { ctx.font = `${weight} ${mm * PX}px ${ink.font}`; };
  const fit = (text: string, max: number) => {
    let t = text;
    if (ctx.measureText(t).width <= max) return t;
    while (t && ctx.measureText(t + '…').width > max) t = t.slice(0, -1);
    return t + '…';
  };
  const pages: PdfPage[] = [];
  for (let start = 0; start < items.length; start += LABELS_PER_PAGE) {
    ctx.fillStyle = ink.paper;
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    items.slice(start, start + LABELS_PER_PAGE).forEach((item, i) => {
      const x = (i % COLS) * CELL_W * PX, y = Math.floor(i / COLS) * CELL_H * PX;
      const inner = (CELL_W - PAD * 2) * PX, left = x + PAD * PX;
      // 浅色格线：普通纸打印时沿线剪开；不干胶预切好的格子上几乎看不见
      ctx.strokeStyle = ink.line; ctx.lineWidth = 2;
      ctx.strokeRect(x + 1, y + 1, CELL_W * PX - 2, CELL_H * PX - 2);
      // 编号放不下时整体缩小，不截断（截掉半串就找不到了）
      let size = 9;
      font(size, 800);
      while (size > 5 && ctx.measureText(item.code).width > inner) font(size -= 0.5, 800);
      const top = y + (CELL_H - (size + 3 + 3.2 + 1.6 + 3.2)) / 2 * PX;
      ctx.fillStyle = ink.ink;
      ctx.fillText(item.code, left, top);
      font(3.2, 600);
      ctx.fillText(fit(item.artist, inner), left, top + (size + 3) * PX);
      font(3.2, 400);
      ctx.fillStyle = ink.muted;
      ctx.fillText(fit(item.title, inner), left, top + (size + 3 + 3.2 + 1.6) * PX);
    });
    const jpeg = await new Promise<Uint8Array>((resolve, reject) => canvas.toBlob(async b => {
      if (!b) { reject(new Error('标签生成失败')); return; }
      resolve(new Uint8Array(await b.arrayBuffer()));
    }, 'image/jpeg', 0.92));
    pages.push({jpeg, width: canvas.width, height: canvas.height});
  }
  canvas.width = canvas.height = 0;
  return jpegPagesToPdf(pages, {width: PAGE_W * MM_PT, height: PAGE_H * MM_PT}, '运输标签');
}
