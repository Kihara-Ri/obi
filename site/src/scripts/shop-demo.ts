// 模拟本机查重和同码候选核对。扫码历史只在本页保留。
import { catalog, checkEdition, sampleId, sides, type Demo } from '../lib/ledger-demo';

// EAN-13 店内示例码，条纹和数字对应。
function barcode(id: number) {
  const body = '200100' + String(id).padStart(6, '0');
  const sum = [...body].reduce((n,d,i) => n + +d * (i % 2 ? 3 : 1), 0);
  const code = body + (10 - sum % 10) % 10;
  const left = ['0001101','0011001','0010011','0111101','0100011','0110001','0101111','0111011','0110111','0001011'];
  const invert = (s: string) => s.replace(/[01]/g, d => d === '0' ? '1' : '0');
  const digits = [...code.slice(1)].map(d => left[+d]);
  const start = digits.slice(0,6).map((s,i) => 'LLGGLG'[i] === 'L' ? s : [...invert(s)].reverse().join(''));
  const bits = '101' + start.join('') + '01010' + digits.slice(6).map(invert).join('') + '101';
  return { code, bars: [...bits].map((v,i) => v === '1' ? `M${i+5} 0h1v32h-1z` : '').join('') };
}

export function shopDemo(root: HTMLElement, current: () => Demo, redraw: () => void, proceed: () => void, visit: (id:string)=>void) {
  const button = (sel: string) => root.querySelector<HTMLButtonElement>(sel)!;
  const list = (sel: string) => Array.from(root.querySelectorAll<HTMLButtonElement>(sel));
  const visited = new Set<string>();
  const still = matchMedia('(prefers-reduced-motion: reduce)');
  const order = () => current().order!;
  const line = root.querySelector<HTMLElement>('.scanner i')!;
  const samples = () => {
    const o = order();
    return [o.cover, o.cover === 'red.png' ? 'spiderland.png' : 'red.png',
      o.cover === 'remain.png' ? 'carrie.png' : 'remain.png'];
  };
  const codeFor = (i: number) => barcode(sampleId(samples()[i]) * 10 + i);
  function text(key: string, value: string) {
    const el = root.querySelector<HTMLElement>(`[data-shop="${key}"]`)!;
    if (el.textContent === value) return;
    el.textContent = value;
    if (!still.matches) el.animate([{opacity:.25},{opacity:1}], {duration:200});
  }
  function render() {
    const d = current(), o = d.order;
    if (!o) return;
    const s = o.scan, target = s.disc === 0, read = target && s.scanned, locked = !!d.stage;
    const files = samples(), code = codeFor(s.disc);
    const version = sampleId(o.cover) % 2;
    const spine = catalog(o,version);
    const remaining = locked ? d.values[0] - 1 : 0;
    list('[data-disc]').forEach((el,i) => {
      const album = button(`[data-album="${files[i]}"]`);
      const img = el.querySelector('img')!, src = album.querySelector('img')!.src;
      if (img.src !== src) img.src = src;
      el.setAttribute('aria-pressed', String(s.disc === i));
      if (s.disc === i) text('album',album.querySelector('b')!.textContent!);
    });
    root.querySelector('[data-bars]')!.setAttribute('d',code.bars);
    text('barcode', code.code);
    text('spine',target ? `盒脊 ${spine}　实物${sides[o.offer ? 0 : 1]}` : '对照样本，不加入委托');
    text('count',`已查 ${visited.size} 张`);
    text('answer',!s.scanned ? '等待扫码' : !target ? s.disc === 1 ? '已有 1 张' : '以前买过'
      : remaining ? `已有 ${remaining} 张` : locked ? '以前买过' : '本机未查到');
    text('detail',!s.scanned ? '按条码查本机库存和售出记录。' : !target ? s.disc === 1 ? '同码唱片仍在库，留意是否重复购买。' : '同码唱片已售出，目前没有库存。'
      : locked ? `${o.customer}的委托已交付。` : `${o.customer}在找这张。本机未命中不代表从没买过。`);
    text('target',read ? `盒脊 ${spine}　${sides[o.offer ? 0 : 1]}` : `${o.customer}的委托盘`);
    text('scan', !s.scanned ? '模拟扫码' : target ? '查发行版 →' : '换回委托盘 →');
    text('check', !read ? '待扫码' : s.verified ? '已核版' : '2 个候选');
    for (const [attr,index] of [['version',s.version],['obi',s.obi]] as const) {
      list('[data-'+attr+']').forEach((el,i) => {
        el.disabled = !read || locked;
        el.setAttribute('aria-pressed', String(read && index === i));
        if (attr === 'version') text('code'+i, read ? catalog(o,i) : '—');
      });
    }
    const issue = checkEdition(o);
    text('message',issue || (s.verified ? '版本和侧标已记录。' : '编号和侧标相符，可以带入采购。'));
    text('confirm',locked ? '查看交易 →' : '确认版本，去采购 →');
    button('[data-confirm]').disabled = !!issue;
  }
  list('[data-disc]').forEach((b,i) => b.onclick = () => {
    const s = order().scan;
    if (s.disc === i) return;
    s.disc = i; s.scanned = false; render();
  });
  button('[data-scan]').onclick = () => {
    const s = order().scan;
    if (s.scanned && !s.disc) return visit('#edition-demo');
    if (s.scanned) { s.disc = 0; s.scanned = false; render(); return; }
    s.scanned = true; visited.add(codeFor(s.disc).code);
    if (!still.matches) line.animate([{opacity:0,top:'0%'},{opacity:1,offset:.25},{opacity:1,offset:.8},{opacity:0,top:'96%'}], { duration:480 });
    render();
  };
  for (const key of ['version','obi'] as const) list('[data-'+key+']').forEach((el,i) => el.onclick = () => {
    const s = order().scan;
    s[key] = i; s.verified = false; redraw();
  });
  button('[data-confirm]').onclick = () => {
    const o = order();
    if (checkEdition(o)) return;
    o.scan.verified = true; o.found = true; proceed();
  };
  return { render, reset: () => visited.clear() };
}
