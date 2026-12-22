// MCP Apps choices and two-step ledger previews. Only fixed operations accept a plan.
function renderChoices(d, {root, esc, paint, request, act, call, tell, clear}) {
  const actions = new Map([
    ['update_edition', '更新实物资料'], ['save_listing_copy', '保存上架文案'],
    ['record_purchases', '买入入账'], ['manage_shipment', '变更包裹'],
    ['manage_sale', '变更销售单'], ['manage_copies', '调整库存或上架'], ['manage_purchase', '修改买入记录'],
    ['manage_copy_details', '修改副本资料'], ['manage_collection', '整理收藏与设置'], ['manage_customer', '修改客户或定金'],
  ]);
  const cancel = '<button class="btn link" data-cancel>取消</button>';
  const title = value => `<h2 class="album">${esc(value)}</h2>`;
  const done = (value, icon = '✓') => paint(`<div class="done"><span class="tick">${icon}</span>${title(value)}</div>`);
  const on = (key, fn) => { root.querySelector(key).onclick = fn; };
  if (d.committed) return d.verified === false ? done('核验异常，请回读核对', '⚠︎') : done('已保存');
  if (d.view === 'choices') {
    const selected = new Set();
    function reply(cancelled) {
      const positions = [...selected].sort((a,b) => a-b);
      const text = `Obi 选项 ${d.choiceId}：` + (cancelled ? '已取消，不执行。' : `选中第 ${positions.map(i => i+1).join('、')} 项。`);
      const label = cancelled ? '已取消' : positions.map(i => d.options[i].label).join('、');
      return act(async () => {
        const keep = !cancelled && d.options[positions[0]]?.action === 'keep_searching';
        const content = [{type:'text', text:keep ? text + '都不是，继续查找作品，不写入。' : text}];
        const result = await request('ui/message', {role:'user', content}).catch(() => ({isError:true}));
        if (result?.isError) {
          const fallback = await request('ui/update-model-context', {content}).catch(() => ({isError:true}));
          if (fallback?.isError) {
            paint(title('客户端未能接收选择') + '<button class="btn" data-retry>重新发送</button>');
            on('[data-retry]', () => reply(cancelled));
            return;
          }
          paint(title(label) + '<p class="need">已放入对话上下文，等待下一轮。</p>');
          return;
        }
        clear();
        done(label, cancelled ? '↷' : '✓');
      });
    }
    const items = d.options.map((o,i) => `<button type="button" class="opt" data-pick="${i}"
      ${d.multiple ? 'aria-pressed="false"' : ''}><span class="main"><span class="name">${esc(o.label)}</span>
      ${o.detail ? `<span class="sub">${esc(o.detail)}</span>` : ''}</span>
      <span class="go" aria-hidden="true">${d.multiple ? '○' : '›'}</span></button>`).join('');
    paint(`<p class="eyebrow">Obi · ${d.multiple ? '可多选' : '单选'}</p>${title(d.question)}
      <div class="list options">${items}</div><div class="actions">
      ${d.multiple ? '<button class="btn primary" data-ok disabled>确定</button>' : ''}${cancel}</div>`);
    const ok = root.querySelector('[data-ok]');
    root.querySelectorAll('[data-pick]').forEach((b,i) => b.onclick = () => {
      if (b.closest('.busy')) return;
      if (!d.multiple) { selected.add(i); return reply(false); }
      if (selected.has(i)) selected.delete(i); else selected.add(i);
      b.setAttribute('aria-pressed', String(selected.has(i)));
      b.querySelector('.go').textContent = selected.has(i) ? '✓' : '○';
      ok.disabled = !selected.size;
      ok.textContent = selected.size ? `确定（${selected.size}）` : '确定';
    });
    if (ok) ok.onclick = () => reply(false);
    on('[data-cancel]', () => reply(true));
    return;
  }

  if (d.view !== 'review') return;
  const operation = actions.get(d.operation);
  if (!operation || !d.plan || !d.input) return paint(title('无法核对操作，请重新预览'));
  const names = {
    title:'标题', artist:'艺人', body:'正文', releaseDate:'本版日期', releaseYear:'作品年份', label:'厂牌',
    format:'介质', edition:'版次', condition:'品相', manufacturedIn:'制造地', country:'发行地', countryOverride:'实物地区',
    catalogNumber:'唱片编号', barcode:'条码', matrix:'内圈', packaging:'包装', pressing:'压片', obi:'侧标',
    date:'日期', method:'运输方式', currency:'币种', price:'买入价', gross:'总价', fees:'费用', deposit:'定金',
    cost:'运费', packing:'打包费', postage:'寄出运费', channel:'渠道', duty:'关税', location:'店铺', id:'编号',
    name:'客户', personId:'客户编号', itemId:'委托条目', orderId:'订单', action:'操作', status:'状态',
    ids:'副本', add:'加入', remove:'移出', refund:'退款', version:'包装版本', buyPostage:'买入运费',
    candidate:'发行版', coverCandidate:'封面', changes:'修改', items:'买入明细', album:'专辑', evidence:'依据',
    prices:'逐张成交价', reservation:'交付客户', revision:'记录版本', actual:'实际支出', coupon:'优惠',
    returned:'退货', unshipped:'未发货', returnPostage:'寄回运费', urls:'商品链接', draftId:'草稿', purchaseDraft:'买入草稿', askPrice:'对外售价',
    note:'备注', noteAlbum:'专辑笔记', storage:'存放位置', photos:'照片', keep:'保留', upload:'新照片', vinyl:'黑胶规格',
    due:'约定日期', requirement:'版本要求', liked:'喜欢', groupId:'展示组', recordId:'副本', recordIds:'副本', modules:'模块',
    startPage:'首页', artistMbid:'艺人编号', releaseGroupMbid:'作品编号', twinId:'3D 实体', components:'配件', role:'盘面', calibration:'校准', packingCurrency:'打包费币种', dutyCurrency:'关税币种',
  };
  const verbs = {create:'打包',update:'修改',arrive:'签收',sell:'售出',receive:'到账',refund:'退款',undo_arrive:'撤销签收',cancel:'取消',undo_refund:'撤销退款',
    return_postage:'补填寄回运费',edit:'修改买入信息',discard_draft:'丢弃草稿',list:'标记上架',edit_listing:'改上架信息',unlist:'取消上架',
    delete:'移到回收站',restore:'恢复',to_overseas:'调回海外',undo_to_overseas:'撤销调回海外',to_domestic:'标为国内',undo_to_domestic:'撤销标为国内',
    edit_person:'修改客户', delete_person:'删除客户', edit_order:'修改委托', delete_order:'删除委托', edit_item:'修改条目', delete_item:'删除条目',
    set_favorite:'设置喜欢', create_group:'创建展示组', update_group:'修改展示组', delete_group:'删除展示组', set_modules:'调整功能模块',
    bind_artist:'确认艺人身份', link_work:'关联作品', unlink_work:'取消作品关联', retry_shop_icon:'重找店铺图标',
    set_accessories:'修改 3D 配件', set_disc_calibration:'校准 3D 盘面'};
  function rows(data, prefix='') {
    return Object.entries(data).map(([k,v]) => {
      const key = Array.isArray(data) ? String(Number(k)+1) : Object.hasOwn(names,k) ? names[k] : k;
      if (v && typeof v === 'object') return rows(v, prefix + key + ' · ');
      let value = k === 'action' ? verbs[v] : v;
      if (!prefix.includes('依据') && (k === 'candidate' || k === 'coverCandidate')) value = '使用所选候选';
      if (typeof value === 'boolean') value = value ? '是' : '否';
      return `<dt>${esc(prefix+key)}</dt><dd>${esc(value)}</dd>`;
    }).join('');
  }
  const preview = d.preview || {};
  // 多份文案：每份正文紧跟它所属的专辑
  const batch = d.operation === 'save_listing_copy' && d.input.items;
  const details = (preview.targets || []).map((target, i) => rows(target) + (batch ? rows(batch[i]) : '')).join('');
  const after = preview.after?.releaseInfo;
  const edition = after && d.input.changes?.candidate ? rows(Object.fromEntries(
    ['releaseDate','country','catalogNumber','label','edition','barcode'].filter(k => after[k]).map(k => [k,after[k]]))) : '';
  paint(`<p class="eyebrow">Obi · 尚未写入</p>${title(operation)}
    <dl class="facts options">${details}${edition}${batch ? '' : rows(d.input)}</dl>
    ${d.approvalRequired ? '<p>请先在 Obi 设置 → 高级 → MCP 服务 → 全部活动 中允许本次提交。</p>' : ''}
    <div class="actions"><button class="btn primary" data-ok>${d.approvalRequired ? '已在 Obi 允许，提交' : '确认' + esc(operation)}</button>${cancel}</div>`);
  on('[data-cancel]', () => {
    if (root.querySelector('.busy')) return;
    clear();
    paint(title('↷ 已取消，未提交'));
    tell(`已取消「${operation}」，不要提交这个计划。`);
  });
  on('[data-ok]', () => act(async () => {
    const result = await call(d.operation, {plan:d.plan});
    if (!result.committed) throw new Error('未收到写入回执，请先回读核对。');
    if (result.verified === false) return done('已提交，核验异常，请回读核对', '⚠︎');
    done(`${operation} · 已完成`);
    tell(`Obi 已完成「${operation}」，请回读核对，勿重复提交。`);
  }));
}

function receiptMarkup(response, esc) {
  let r = response?._meta?.['obi/receipt'];
  if (!r && response?.content?.[1]?.text) {
    try { r = JSON.parse(response.content[1].text).receipt; } catch { return ''; }
  }
  return r?.line ? `<p class="receipt">${esc(r.line)}</p>` : '';
}

// 调用摘要：左边唱片，右边做了什么，下面分栏列要点。宿主可能不转 _meta，所以也从第二段文字里取。
function summaryMarkup(response, esc) {
  let r = response?._meta?.['obi/receipt'], s = response?._meta?.['obi/summary'];
  if (!r || !s) {
    try { ({receipt: r, summary: s} = JSON.parse(response.content[1].text)); } catch { return ''; }
  }
  if (!r?.action || !s) return '';
  const plain = ['success', 'committed', 'preview'].includes(r.status);   // 说明里已写清结果的，不再重复状态
  const state = !s.subject ? r.outcome : plain ? r.action : `${r.action}，${r.outcome}`;
  const fields = (s.fields || []).map(f => `<div><dt>${esc(f.label)}</dt><dd>${esc(f.value)}</dd></div>`).join('');
  return `<div class="summary"><p class="album">${esc(s.subject || r.action)}</p>
    <p class="state"><span aria-hidden="true">${esc(r.icon)}</span> ${esc(state)}</p></div>
    ${fields ? `<dl class="fields">${fields}</dl>` : ''}${s.note ? `<p class="need">${esc(s.note)}</p>` : ''}`;
}

// 与宿主握手，完成后才上报尺寸。
// 规范的类型定义要 appInfo，正文示例写 clientInfo，两个都给；缺 appInfo 时严格的宿主会拒绝显示卡片。
function connectHost({request, notify, theme}) {
  const page = document.documentElement, app = {name: 'obi-wanted-card', version: '3'};
  const size = () => notify('ui/notifications/size-changed',
    {width: Math.ceil(page.scrollWidth), height: Math.ceil(page.scrollHeight)});
  request('ui/initialize', {protocolVersion: '2026-01-26', appCapabilities: {availableDisplayModes: ['inline']},
    appInfo: app, clientInfo: app})
    .then(r => theme(r?.hostContext)).catch(() => {})
    .then(() => { notify('ui/notifications/initialized', {}); new ResizeObserver(size).observe(document.body); });
}
