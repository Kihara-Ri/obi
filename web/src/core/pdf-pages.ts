// 极简 PDF：每页一张整页 JPEG（DCTDecode 直接嵌入，不重新编码）。导出清单在页面里把每页画在画布上，
// 中文、封面都由浏览器画好，这里只负责装订成 PDF——不依赖任何库，也不需要服务器（红线 1；本机模式同样可用）。
// 代价是文字不可选中；清单是给人在手机上翻看的，可以接受。
// 封面和实物照片另作高清图片叠在整页图上（images，圆角裁切），放大看比整页图清楚得多（2026-12-08 用户：图片要尽可能清楚）。

/** 叠在页面上的一张图：box 是显示框（圆角 radius 裁切），place 是图片铺放的位置（可比框大，超出的被裁掉）；都以 pt、左上角为原点 */
export interface PdfImage {jpeg: Uint8Array; width: number; height: number; box: Rect; place: Rect; radius: number}
type Rect = [x: number, y: number, w: number, h: number];
export type Jpeg = Pick<PdfImage, 'jpeg' | 'width' | 'height'>;
/** 画页时先记下要叠的图，装订那页时才读出 JPEG */
export type PendingImage = Omit<PdfImage, keyof Jpeg> & {jpeg: () => Promise<Jpeg>};
export interface PdfPage {jpeg: Uint8Array; width: number; height: number; images?: PdfImage[]}

/** pages：每页 JPEG 与像素尺寸；size：页面大小（pt，1pt = 1/72 英寸） */
export function jpegPagesToPdf(pages: PdfPage[], size: {width: number; height: number}, title = ''): Blob {
  const enc = new TextEncoder();
  const chunks: Uint8Array[] = [];
  const offsets: number[] = [];
  let length = 0;
  const put = (part: string | Uint8Array) => {
    const bytes = typeof part === 'string' ? enc.encode(part) : part;
    chunks.push(bytes); length += bytes.length;
  };
  const object = (n: number, body: string) => { offsets[n] = length; put(`${n} 0 obj\n${body}\nendobj\n`); };
  const w = fix(size.width), h = fix(size.height);
  // 对象编号：1 目录、2 页树、3 信息，之后每页：页、内容、整页图、再是叠加的各张图
  const refs: number[] = [];
  let count = 4;
  for (const p of pages) { refs.push(count); count += 3 + (p.images?.length ?? 0); }
  const image = (n: number, img: {jpeg: Uint8Array; width: number; height: number}) => {
    offsets[n] = length;
    put(`${n} 0 obj\n<< /Type /XObject /Subtype /Image /Width ${img.width} /Height ${img.height} /ColorSpace /DeviceRGB ` +
      `/BitsPerComponent 8 /Filter /DCTDecode /Length ${img.jpeg.length} >>\nstream\n`);
    put(img.jpeg);
    put('\nendstream\nendobj\n');
  };
  put('%PDF-1.4\n%âãÏÓ\n');
  object(1, '<< /Type /Catalog /Pages 2 0 R >>');
  object(2, `<< /Type /Pages /Count ${pages.length} /Kids [${refs.map(n => `${n} 0 R`).join(' ')}] >>`);
  object(3, `<< /Title <${utf16Hex(title)}> /Producer (Obi) >>`);
  pages.forEach((p, i) => {
    const n = refs[i], extra = p.images ?? [];
    const names = [`/Im0 ${n + 2} 0 R`, ...extra.map((_, k) => `/Im${k + 1} ${n + 3 + k} 0 R`)].join(' ');
    object(n, `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${w} ${h}] /Resources << /XObject << ${names} >> >> /Contents ${n + 1} 0 R >>`);
    const draw = [`q ${w} 0 0 ${h} 0 0 cm /Im0 Do Q`, ...extra.map((m, k) => {
      const [px, py, pw, ph] = m.place.map(fix);
      return `q ${roundRect(m.box, m.radius, h)} W n ${pw} 0 0 ${ph} ${px} ${fix(h - py - ph)} cm /Im${k + 1} Do Q`;
    })].join('\n');
    object(n + 1, `<< /Length ${draw.length} >>\nstream\n${draw}\nendstream`);
    image(n + 2, p);
    extra.forEach((m, k) => image(n + 3 + k, m));
  });
  const xref = length;
  put(`xref\n0 ${count}\n0000000000 65535 f \n`);
  for (let n = 1; n < count; n++) put(`${String(offsets[n]).padStart(10, '0')} 00000 n \n`);
  put(`trailer\n<< /Size ${count} /Root 1 0 R /Info 3 0 R >>\nstartxref\n${xref}\n%%EOF\n`);
  return new Blob(chunks as BlobPart[], {type: 'application/pdf'});
}

const fix = (v: number) => Number(v.toFixed(2));

/** 圆角矩形路径（左上角原点的框换成 PDF 的左下角原点）；四分之一圆用贝塞尔近似 */
function roundRect([x, top, w, hh]: Rect, r: number, pageH: number): string {
  const y = pageH - top - hh, k = r * 0.4477;   // 1 − 0.5523
  const n = (v: number) => fix(v);
  return [`${n(x + r)} ${n(y)} m`, `${n(x + w - r)} ${n(y)} l`, `${n(x + w - k)} ${n(y)} ${n(x + w)} ${n(y + k)} ${n(x + w)} ${n(y + r)} c`,
    `${n(x + w)} ${n(y + hh - r)} l`, `${n(x + w)} ${n(y + hh - k)} ${n(x + w - k)} ${n(y + hh)} ${n(x + w - r)} ${n(y + hh)} c`,
    `${n(x + r)} ${n(y + hh)} l`, `${n(x + k)} ${n(y + hh)} ${n(x)} ${n(y + hh - k)} ${n(x)} ${n(y + hh - r)} c`,
    `${n(x)} ${n(y + r)} l`, `${n(x)} ${n(y + k)} ${n(x + k)} ${n(y)} ${n(x + r)} ${n(y)} c`, 'h'].join(' ');
}

/** PDF 文本串（UTF-16BE 带 BOM）的十六进制写法，标题里可以有中文 */
function utf16Hex(text: string): string {
  let hex = 'FEFF';
  for (let i = 0; i < text.length; i++) hex += text.charCodeAt(i).toString(16).padStart(4, '0').toUpperCase();
  return hex;
}
