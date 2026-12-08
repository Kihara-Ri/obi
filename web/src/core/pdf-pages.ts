// 极简 PDF：每页一张整页 JPEG（DCTDecode 直接嵌入，不重新编码）。导出清单在页面里把每页画在画布上，
// 中文、封面都由浏览器画好，这里只负责装订成 PDF——不依赖任何库，也不需要服务器（红线 1；本机模式同样可用）。
// 代价是文字不可选中；清单是给人在手机上翻看的，可以接受。

export interface PdfPage {jpeg: Uint8Array; width: number; height: number}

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
  // 对象编号：1 目录、2 页树、3 信息，之后每页三个（页、内容、图片）
  const first = 4, pageRef = (i: number) => first + i * 3;
  put('%PDF-1.4\n%âãÏÓ\n');
  object(1, '<< /Type /Catalog /Pages 2 0 R >>');
  object(2, `<< /Type /Pages /Count ${pages.length} /Kids [${pages.map((_, i) => `${pageRef(i)} 0 R`).join(' ')}] >>`);
  object(3, `<< /Title <${utf16Hex(title)}> /Producer (Obi) >>`);
  pages.forEach((p, i) => {
    const n = pageRef(i);
    object(n, `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${w} ${h}] /Resources << /XObject << /Im0 ${n + 2} 0 R >> >> /Contents ${n + 1} 0 R >>`);
    const draw = `q ${w} 0 0 ${h} 0 0 cm /Im0 Do Q`;
    object(n + 1, `<< /Length ${draw.length} >>\nstream\n${draw}\nendstream`);
    offsets[n + 2] = length;
    put(`${n + 2} 0 obj\n<< /Type /XObject /Subtype /Image /Width ${p.width} /Height ${p.height} /ColorSpace /DeviceRGB ` +
      `/BitsPerComponent 8 /Filter /DCTDecode /Length ${p.jpeg.length} >>\nstream\n`);
    put(p.jpeg);
    put('\nendstream\nendobj\n');
  });
  const count = first + pages.length * 3;
  const xref = length;
  put(`xref\n0 ${count}\n0000000000 65535 f \n`);
  for (let n = 1; n < count; n++) put(`${String(offsets[n]).padStart(10, '0')} 00000 n \n`);
  put(`trailer\n<< /Size ${count} /Root 1 0 R /Info 3 0 R >>\nstartxref\n${xref}\n%%EOF\n`);
  return new Blob(chunks as BlobPart[], {type: 'application/pdf'});
}

const fix = (v: number) => Number(v.toFixed(2));

/** PDF 文本串（UTF-16BE 带 BOM）的十六进制写法，标题里可以有中文 */
function utf16Hex(text: string): string {
  let hex = 'FEFF';
  for (let i = 0; i < text.length; i++) hex += text.charCodeAt(i).toString(16).padStart(4, '0').toUpperCase();
  return hex;
}
