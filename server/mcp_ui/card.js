// Obi 委托卡片（MCP Apps 视图）：经 postMessage JSON-RPC 与宿主通信，按工具结果显示「算谁的」或「确认找到的货」。
// 用户点选后调用 Obi 工具写入，再告诉模型选了什么；全程不加载外部资源。
(() => {
  const root = document.getElementById('root');
  const pending = new Map();
  let seq = 0, data = null, receipt = '';
  const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'}[c]));
  const send = msg => window.parent.postMessage({jsonrpc: '2.0', ...msg}, '*');
  const request = (method, params) => new Promise((resolve, reject) => {
    const id = ++seq;
    const timer = typeof setTimeout === 'function' && setTimeout(() => {
      if (pending.delete(id)) reject(new Error('未收到客户端回执，请先核对结果。'));
    }, method === 'tools/call' ? 60000 : 12000);
    pending.set(id, {resolve, reject, timer});
    send({id, method, params});
  });
  const notify = (method, params) => send({method, params});

  window.addEventListener('message', e => {
    if (e.source !== window.parent || !e.data || e.data.jsonrpc !== '2.0') return;
    const m = e.data;
    if (m.id !== undefined && pending.has(m.id) && !m.method) {
      const p = pending.get(m.id); pending.delete(m.id); if (p.timer) clearTimeout(p.timer);
      return m.error ? p.reject(new Error(m.error.message || '请求失败')) : p.resolve(m.result);
    }
    if (m.method === 'ui/notifications/tool-result') { receipt = receiptMarkup(m.params, esc); show(m.params?.structuredContent); }
    if (m.method === 'ui/notifications/tool-cancelled') { receipt = ''; paint('<p class="muted">↷ 已取消。</p>'); }
    if (m.method === 'ui/notifications/host-context-changed') theme(m.params);
    if (m.method === 'ui/resource-teardown' && m.id !== undefined) send({id: m.id, result: {}});
  });

  function theme(ctx) {
    if (!ctx) return;
    if (ctx.theme) document.documentElement.dataset.theme = ctx.theme;
    const vars = ctx.styles?.variables || {};
    for (const [k, v] of Object.entries(vars)) if (v && k.startsWith('--')) document.documentElement.style.setProperty(k, v);
  }

  async function call(name, args) {
    receipt = '';
    const res = await request('tools/call', {name, arguments: args});
    receipt = receiptMarkup(res, esc);
    const body = res?.structuredContent || {};
    if (res?.isError) { const err = new Error(body.message || '操作失败'); err.body = body; throw err; }
    return body;
  }
  const write = (name, args) => call(name, {...args, revision: data.revision});
  const tell = text => {
    request('ui/update-model-context', {content: [{type: 'text', text}]}).catch(() => {});
    request('ui/message', {role: 'user', content: [{type: 'text', text}]}).catch(() => {});
  };

  function resize(update) {
    const from = root.getBoundingClientRect().height;
    root.getAnimations().forEach(a => a.cancel());
    update();
    const to = root.getBoundingClientRect().height;
    if (from === to || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const style = getComputedStyle(root);
    root.animate([from, to].map(h => ({height: h + 'px', overflow: 'clip'})),
      {duration: parseFloat(style.getPropertyValue('--dur-slow')), easing: style.getPropertyValue('--ease').trim()});
  }
  function paint(html) { resize(() => { root.innerHTML = `<div class="view">${receipt}${html}</div>`; }); }
  function fail(e) {
    root.querySelector('.busy')?.classList.remove('busy');
    resize(() => {
      root.querySelector('.receipt')?.remove();
      root.firstElementChild.insertAdjacentHTML('afterbegin', receipt);
      root.querySelector('.error')?.remove();
      root.firstElementChild.insertAdjacentHTML('beforeend', `<p class="error">${receipt ? '' : '✕ '}${esc(e.message)}</p>`);
    });
  }
  async function act(run) {
    if (root.firstElementChild.classList.contains('busy')) return;
    root.firstElementChild.classList.add('busy');
    try { await run(); } catch (e) { fail(e); }
  }
  const head = (eyebrow, a) => `<p class="eyebrow">${esc(eyebrow)}</p>
    <p class="album">${esc(a.title)} <small>· ${esc(a.artist)}</small></p>${a.requirement ? `<p class="need">${esc(a.requirement)}</p>` : ''}`;
  const owner = o => o.kind === 'mine' ? '我自己想要' : `${o.name}的委托`;
  const initial = name => esc([...(name || '?')][0]);

  function show(d) {
    if (receipt && !d?.view) return paint('');
    if (d?.view === 'choices' || d?.view === 'review' || d?.committed) {
      return renderChoices(d, {root, esc, paint, request, act, call, tell, clear: () => { receipt = ''; }});
    }
    if (!d || !d.view) return paint(`<p class="muted">${esc(d?.message || '没有可显示的内容。')}</p>`);
    data = d;
    if (d.view === 'target') return target(d);
    if (d.view === 'find') return find(d);
    if (d.view === 'added') return added(d, false);
  }

  function target(d) {
    const a = d.album;
    const matches = d.matches.map((m, i) => `<button class="opt" data-match="${i}"><span class="avatar">${initial(m.owner.name)}</span>
      <span class="main"><span class="name">${esc(owner(m.owner))}</span><span class="sub">${esc(m.requirement || '不限版本')}</span></span>
      <span class="chip ${m.status === 'found' ? 'found' : ''}">${m.status === 'found' ? '已找到' : '在找'}</span></button>`).join('');
    const people = d.people.flatMap((p, i) => [...p.orders, null].map((o, j) => {
      const sub = o ? `加到 ${esc(o.createdAt.slice(0, 16))} 的委托 · ${o.wanted} 张在找` : '开一次新委托';
      return `<button class="opt" data-person="${i}" data-order="${j}"><span class="avatar">${initial(p.name)}</span>
        <span class="main"><span class="name">${esc(p.name)}</span><span class="sub">${esc(sub)}</span></span><span class="go">选择</span></button>`;
    })).join('');
    paint(`${head('这张算谁的？', a)}
      ${matches ? `<p class="section">委托里已经在找</p><div class="list">${matches}</div>` : ''}
      <p class="section">加进去</p>
      <div class="list"><button class="opt primary" data-mine><span class="avatar">我</span>
        <span class="main"><span class="name">我自己想要</span><span class="sub">记进「自己想要的」</span></span><span class="go">选择</span></button>
        ${people}
        <button class="opt" data-new><span class="avatar">＋</span><span class="main"><span class="name">新客户</span>
          <span class="sub">输入称呼，开一次新委托</span></span></button></div>
      <div class="more"><div><div class="row"><input maxlength="40" placeholder="客户称呼，如：小林" aria-label="客户称呼">
        <button class="btn primary" data-create>加入</button></div></div></div>`);
    const add = (target, label) => act(async () => {
      const {plan} = await write('prepare_wanted', {target, candidates: [d.candidate]});
      added(await call('add_wanted', {plan}), true, label);
    });
    root.querySelector('[data-mine]').onclick = () => add({kind: 'mine'}, '我自己想要');
    root.querySelectorAll('[data-person]').forEach(b => b.onclick = () => {
      const p = d.people[b.dataset.person], o = p.orders[b.dataset.order];
      return add(o ? {kind: 'order', personId: p.personId, orderId: o.orderId} : {kind: 'new_order', personId: p.personId}, `${p.name}的委托`);
    });
    root.querySelectorAll('[data-match]').forEach(b => b.onclick = () => {
      const m = d.matches[b.dataset.match];
      tell(`就是委托里已有的这条：${owner(m.owner)}的《${m.title}》（itemId ${m.id}），不用再加。`);
      paint(`<div class="done"><span class="tick">✓</span><div><p class="album">就是这条</p><p class="need">${esc(owner(m.owner))} · 没有重复添加</p></div></div>`);
    });
    const more = root.querySelector('.more'), field = more.querySelector('input');
    root.querySelector('[data-new]').onclick = () => { more.classList.toggle('open'); if (more.classList.contains('open')) setTimeout(() => field.focus(), 200); };
    const create = () => field.value.trim() ? add({kind: 'new_customer', name: field.value.trim()}, `新客户 ${field.value.trim()}`) : field.focus();
    root.querySelector('[data-create]').onclick = create;
    field.onkeydown = e => { if (e.key === 'Enter') create(); };
  }

  function added(r, chosen, label) {
    data.revision = r.revision;
    const where = r.target ? owner(r.target) : label;
    const n = r.added.length, names = [...r.added, ...r.existing].map(i => `《${i.title}》`).join('');
    paint(`<div class="done"><span class="tick">✓</span><div><p class="album">${n ? '已加入' : '已经在里面了'} · ${esc(where)}</p>
      <p class="need">${esc(names)}${r.created?.person ? ' · 新建了客户' : ''}</p></div></div>
      ${r.undo ? '<div class="actions"><button class="btn link" data-undo>撤销</button></div>' : ''}`);
    if (chosen) tell(`选好了：${names}${n ? '已加入' : '原本就在'}${where}。`);
    const undo = root.querySelector('[data-undo]');
    if (undo) undo.onclick = () => act(async () => {
      const w = await call('withdraw_wanted', {plan: r.undo});
      data.revision = w.revision;
      paint('<p class="album">已撤销</p><p class="need">刚加的专辑已从委托里删掉。</p>');
      tell(`撤销了：${names}没有加入${where}。`);
    });
  }

  function find(d) {
    const i = d.item, f = d.find || {};
    const price = f.price ? `${f.currency === 'CNY' ? '¥' : '￥'}${f.price}${f.currency === 'CNY' ? '' : '（日元）'}` : '';
    const facts = [['标价', price], ['店铺', f.location], ['品相', f.condition], ['编号', f.catalogNumber || f.barcode], ['备注', f.note]]
      .filter(x => x[1]).map(([k, v]) => `<dt>${k}</dt><dd>${esc(v)}</dd>`).join('')
      + (f.url ? `<dt>链接</dt><dd><a href="#" data-open>${esc(f.url.replace(/^https?:\/\//, '').slice(0, 48))}</a></dd>` : '');
    const draft = d.canDraft && f.price;
    paint(`${head(`为${i.owner.kind === 'mine' ? '自己' : i.owner.name}找到了？`, i)}
      ${facts ? `<dl class="facts">${facts}</dl>` : ''}
      <div class="actions">
        ${draft ? '<button class="opt primary" data-draft><span class="main"><span class="name">记一笔待确认买入</span><span class="sub">在 Obi 核对入账时，这条自动标记已找到</span></span></button>' : ''}
        <button class="opt ${draft ? '' : 'primary'}" data-found><span class="main"><span class="name">只标记已找到</span><span class="sub">委托里这条改成「已找到」</span></span></button>
        <button class="btn link" data-no>不是这张</button></div>`);
    root.querySelector('[data-open]')?.addEventListener('click', e => { e.preventDefault(); request('ui/open-link', {url: f.url}).catch(() => {}); });
    root.querySelector('[data-no]').onclick = () => { tell(`不是这张，《${i.title}》继续找。`); paint('<p class="need">好的，这条继续找。</p>'); };
    root.querySelector('[data-found]').onclick = () => act(async () => {
      const r = await write('update_wanted_status', {itemId: i.id, status: 'found'});
      data.revision = r.revision; foundDone(i);
    });
    root.querySelector('[data-draft]')?.addEventListener('click', () => act(async () => {
      const keep = ['currency', 'price', 'location', 'url', 'condition', 'catalogNumber', 'barcode', 'note'];
      const item = {artist: i.artist, title: i.title, wantedItemId: i.id};
      for (const k of keep) if (f[k]) item[k] = f[k];
      await call('draft_purchase', {items: [item]});
      paint(`<div class="done"><span class="tick">✓</span><div><p class="album">已记待确认买入</p>
        <p class="need">在 Obi 库存页「待确认买入」核对入账，${esc(owner(i.owner))}里的这条会同时标记已找到。</p></div></div>`);
      tell(`记了一笔待确认买入：《${i.title}》${price}，为${owner(i.owner)}。`);
    }));
  }

  function foundDone(i) {
    paint(`<div class="done"><span class="tick">✓</span><div><p class="album">已标记找到 · ${esc(owner(i.owner))}</p>
      <p class="need">《${esc(i.title)}》</p></div></div><div class="actions"><button class="btn link" data-undo>撤回待找</button></div>`);
    tell(`《${i.title}》已标记为找到（${owner(i.owner)}）。`);
    root.querySelector('[data-undo]').onclick = () => act(async () => {
      const r = await write('update_wanted_status', {itemId: i.id, status: 'wanted'});
      data.revision = r.revision; paint('<p class="album">已撤回</p><p class="need">这条回到「在找」。</p>');
      tell(`撤回了：《${i.title}》继续找。`);
    });
  }

  new ResizeObserver(() => notify('ui/notifications/size-changed',
    {width: Math.ceil(document.documentElement.scrollWidth), height: Math.ceil(document.documentElement.scrollHeight)})).observe(document.body);
  request('ui/initialize', {protocolVersion: '2026-01-26', appCapabilities: {availableDisplayModes: ['inline']},
    clientInfo: {name: 'obi-wanted-card', version: '2'}})
    .then(r => { theme(r?.hostContext); notify('ui/notifications/initialized', {}); })
    .catch(() => notify('ui/notifications/initialized', {}));
})();
