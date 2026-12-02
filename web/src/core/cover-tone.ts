// 从封面像素里取侧标的配色，让每条侧标贴近这张唱片的色调：
// - 顶带：封面里面积够大、又最鲜明的颜色（压暗到能放白字）；整张偏灰的封面用它的主色调做深灰。
// - 纸面：封面整体偏暗就做深色纸（浅色字），否则做带一点主色调的浅色纸（深色字）。
// 只做颜色计算，不碰 DOM；取像素见 components/useCoverTone.ts。
export interface CoverTone {
  band: string; bandDeep: string; onBand: string;
  paper: string; ink: string;
  dark: boolean;
}

interface Bin {n: number; r: number; g: number; b: number}

function hsl(r: number, g: number, b: number): [number, number, number] {
  r /= 255; g /= 255; b /= 255;
  const max = Math.max(r, g, b), min = Math.min(r, g, b), l = (max + min) / 2;
  if (max === min) return [0, 0, l];
  const d = max - min;
  const s = l > .5 ? d / (2 - max - min) : d / (max + min);
  const h = max === r ? (g - b) / d + (g < b ? 6 : 0) : max === g ? (b - r) / d + 2 : (r - g) / d + 4;
  return [h * 60, s, l];
}

export function hslHex(h: number, s: number, l: number): string {
  const k = (n: number) => (n + h / 30) % 12;
  const a = s * Math.min(l, 1 - l);
  const f = (n: number) => l - a * Math.max(-1, Math.min(k(n) - 3, 9 - k(n), 1));
  return '#' + [f(0), f(8), f(4)].map(v => Math.round(v * 255).toString(16).padStart(2, '0')).join('');
}

const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, v));

/** pixels：RGBA 字节（canvas getImageData 的 data）。像素太少或全透明时返回 null，调用方用默认配色。 */
export function coverTone(pixels: ArrayLike<number>): CoverTone | null {
  const bins = new Map<number, Bin>();
  // 强调色按色相分 12 组逐像素统计：同一块红字明暗不一，按 RGB 分格会被拆散、和暗灰混在一起（如 Red 的红字）
  const hues = Array.from({length: 12}, (): Bin & {w: number} => ({n: 0, r: 0, g: 0, b: 0, w: 0}));
  let total = 0, lumSum = 0;
  for (let i = 0; i + 3 < pixels.length; i += 4) {
    if (pixels[i + 3] < 128) continue;
    const r = pixels[i], g = pixels[i + 1], b = pixels[i + 2];
    total++; lumSum += .2126 * r + .7152 * g + .0722 * b;
    const key = (r >> 5) << 6 | (g >> 5) << 3 | b >> 5;
    const bin = bins.get(key) ?? {n: 0, r: 0, g: 0, b: 0};
    bin.n++; bin.r += r; bin.g += g; bin.b += b;
    bins.set(key, bin);
    const [h, s, l] = hsl(r, g, b);
    if (s < .3 || l > .88 || l < (s >= .5 ? .07 : .12)) continue;   // 灰、太亮、太暗不算；很纯的深色（暗红字）放宽
    const hue = hues[Math.floor(h / 30) % 12];
    hue.n++; hue.r += r; hue.g += g; hue.b += b; hue.w += s * s;
  }
  if (total < 16) return null;
  const avg = (bin: Bin) => hsl(bin.r / bin.n, bin.g / bin.n, bin.b / bin.n);

  let dominant: Bin | null = null;
  for (const bin of bins.values()) if (!dominant || bin.n > dominant.n) dominant = bin;
  let accent: Bin | null = null, accentScore = 0;
  for (const hue of hues) {
    if (hue.n < Math.max(4, total * .005) || hue.w <= accentScore) continue;   // 零星几点不算
    accentScore = hue.w; accent = hue;
  }
  const [dh, ds] = avg(dominant!);
  const dark = lumSum / total < 70;

  // 顶带：有足够鲜明的颜色就用它，否则用主色调的深灰
  const [ah, as] = accent ? avg(accent) : [dh, 0];
  const vivid = as > .22;
  const bandH = vivid ? ah : dh;
  const bandS = vivid ? clamp(as, .35, .72) : clamp(ds, 0, .12);
  const bandL = vivid ? .36 : dark ? .32 : .24;   // 灰顶带在深色纸上要亮一点，才分得出层次
  const paperS = clamp(ds * .5, .04, .16);
  return {
    band: hslHex(bandH, bandS, bandL),
    bandDeep: hslHex(bandH, bandS, bandL - .09),
    onBand: '#fff',
    paper: dark ? hslHex(dh, paperS, .12) : hslHex(dh, paperS, .92),
    ink: dark ? hslHex(dh, paperS, .86) : hslHex(dh, clamp(ds * .4, .05, .2), .17),
    dark,
  };
}
