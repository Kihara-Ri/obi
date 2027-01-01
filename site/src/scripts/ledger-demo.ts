// 官网试记一单。客户各自保留进度，切换演示面不会再次扣定金。
import { shopDemo } from './shop-demo';
import { emptyScan, canChange, controls, example, initial, receipt, records, type Demo } from '../lib/ledger-demo';

function setup(root: HTMLElement) {
  const one = <T extends HTMLElement = HTMLButtonElement>(s: string) => root.querySelector<T>(s)!;
  const all = (s: string) => Array.from(root.querySelectorAll<HTMLButtonElement>(s));
  const still = matchMedia('(prefers-reduced-motion: reduce)');
  const fresh = () => [example('小林','One Last Kiss','one-last-kiss.png'),example('阿岚','Red','red.png')];
  let customers = fresh(), person = 0, data: Demo = customers[0], page = 'find';
  const shop = shopDemo(root, () => data, render, () => show('sale'), visit);
  const search = one<HTMLInputElement>('input[type=search]');
  const albums = all('[data-album]');
  const time = parseFloat(getComputedStyle(root).getPropertyValue('--dur-slow')) * 1000;
  function flash(node: HTMLElement) {
    if (still.matches) return;
    node.getAnimations().forEach(a => a.cancel());
    node.animate([{ opacity: .35, transform: 'translateY(.2em)' }, { opacity: 1, transform: 'none' }],
      { duration: time, easing: 'ease-out' });
  }
  function filter() {
    const normalize = (v: string) => v.normalize('NFKC').toLowerCase().replaceAll('陈','陳').replace(/\s/g,'');
    const query = normalize(search.value);
    let n = 0;
    albums.forEach(b => {
      b.hidden = !normalize(b.querySelector('.info')!.textContent!).includes(query);
      if (!b.hidden) n++;
    });
    one('[data-matches]').textContent = n + ' 张';
    one('[data-empty]').hidden = !!n;
    one('.results').scrollTop = 0;
    flash(one('.results'));
  }
  function render() {
    const { text } = receipt(data);
    const o = data.order;
    const locked = data.stage > 0;
    root.dataset.stage = String(data.stage);
    one('[data-find]').inert = page !== 'find';
    one('[data-sale]').inert = page !== 'sale';
    one('[data-shop-panel]').inert = page !== 'shop';
    all('[data-page]').forEach(b => b.setAttribute('aria-pressed', String(b.dataset.page === page)));
    shop.render();
    all('[data-person]').forEach((b,i) => b.setAttribute('aria-pressed', String(i === person)));
    all('[data-offer]').forEach((b,i) => {
      b.setAttribute('aria-pressed', String(i === o?.offer));
      b.disabled = locked;
    });
    albums.forEach(b => {
      b.setAttribute('aria-pressed', String(b.dataset.album === o?.cover));
      b.disabled = locked || b.dataset.album === records[1].cover;
    });
    search.disabled = locked;
    const selected = albums.find(b => b.dataset.album === (o?.cover ?? records[0].cover))!;
    const art = selected.querySelector('img')!.src;
    one('[data-artist]').textContent = selected.querySelector('small')!.textContent;
    root.querySelectorAll<HTMLImageElement>('[data-art]').forEach(img => {
      if (img.src !== art) { img.src = art; flash(img); }
    });
    for (const node of root.querySelectorAll<HTMLElement>('[data-value]')) {
      const value = text[node.dataset.value!];
      if (node.textContent === value) continue;
      node.textContent = value;
      if (node.dataset.value === 'title') node.title = value;
      flash(node);
    }
    all('[data-adjust]').forEach(b => {
      b.disabled = !canChange(data, +b.dataset.adjust!, +b.dataset.dir!);
    });
    one('[data-trade]').disabled = !!o && !locked;
    one('[data-ledger-live]').textContent = [text.customer,text.title,text.status,text.remainder,text.count,text.total,text.state,text.income].join('，');
  }
  function visit(id: string) {
    const panel = one(id);
    panel.focus({ preventScroll: true });
    const box = panel.getBoundingClientRect();
    if (box.top < parseFloat(getComputedStyle(document.documentElement).scrollPaddingTop) || box.bottom > innerHeight)
      panel.scrollIntoView({ block: 'start', behavior: still.matches ? 'instant' : 'smooth' });
  }
  function reset() {
    customers = fresh(); person = 0; data = customers[0]; page = 'find'; shop.reset();
    search.value = ''; filter(); render();
  }
  function show(next: string) {
    page = next;
    if (page !== 'sale') data = customers[person];

    render();
    visit('.switcher');
  }
  search.addEventListener('input',filter);
  albums.forEach(b => b.onclick = () => {
    const o = data.order!;
    if (o.cover === b.dataset.album) return;
    o.cover = b.dataset.album!; o.title = b.querySelector('b')!.textContent!;
    o.found = false; o.offer = 0; o.scan = emptyScan();
    render();
  });
  all('[data-offer]').forEach((b,i) => b.onclick = () => {
    if (data.order!.offer === i) return;
    data.order!.scan = emptyScan(); data.order!.offer = i; data.order!.found = false; render();
  });
  all('[data-person]').forEach((b,i) => b.onclick = () => {
    person = i; data = customers[i]; search.value = ''; filter(); render();
  });
  one('[data-found]').onclick = () => {
    data.order!.found = true; render(); visit('#customer-demo');
  };
  one('[data-edit]').onclick = () => {
    data.stage = 0; data.order!.found = false; data.order!.scan = emptyScan();
    search.value = ''; filter(); render(); visit('#find-demo');
  };
  one('[data-forward]').onclick = () => show(data.order!.scan.verified ? 'sale' : 'shop');
  all('[data-page]').forEach(b => b.onclick = () => show(b.dataset.page!));
  one('[data-quick]').onclick = () => { data = initial(); show('sale'); };
  all('[data-adjust]').forEach(b => b.onclick = () => {
    const i = +b.dataset.adjust!, dir = +b.dataset.dir!;
    if (!canChange(data, i, dir)) return;
    data.values[i] += dir * controls[i].step;
    render();
    if (b.disabled) b.parentElement?.querySelector<HTMLButtonElement>('button:enabled')?.focus({ preventScroll: true });
  });
  one('[data-buy]').onclick = () => {
    if (data.order && !data.order.scan.verified) return show('shop');
    data.stage = data.stage ? 0 : 1;
    if (data.order) data.order.found = true;
    render(); visit(data.stage ? '#trade-demo' : '#buy-demo');
  };
  one('[data-trade]').onclick = () => {
    if (data.stage === 4) {
      if (data.order) {
        customers[person] = fresh()[person]; data = customers[person];
        search.value = ''; filter(); show('find');
      }
      else { data = initial(); render(); visit('#buy-demo'); }
      return;
    }
    data.stage = data.stage < 2 && !receipt(data).due ? 3 : Math.max(2, data.stage + 1);
    render();
  };
  one('[data-reset]').onclick = reset;
  render();
}
const demo = document.querySelector<HTMLElement>('#ledger');
if (demo) setup(demo);
