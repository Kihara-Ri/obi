// The request handle remains in the fragment during navigation and OAuth errors.
// Opening a second link in the same tab must not leave the previous request actionable.
window.addEventListener('hashchange', () => location.reload());
const hash = new URLSearchParams(location.hash.slice(1));
const device = hash.has('device');
const editing = hash.has('edit');
const kind = editing ? 'edit' : device ? 'device' : 'request';
const id = hash.get(kind) || '';
const endpoint = editing ? '/api/oauth/wanted-edit' : device ? '/api/oauth/device' : '/api/oauth/consent';
const el = name => document.getElementById('consent-' + name);
const form = el('form');

function change(update) {
  const card = form.closest('.consent-card');
  const initial = card.getBoundingClientRect().height;
  card.getAnimations().filter(a => a.id === 'consent-size').forEach(a => a.cancel());
  update();
  const visible = card.getBoundingClientRect().height;
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  const style = getComputedStyle(card);
  const time = style.getPropertyValue('--dur-slow').trim();
  card.animate([{height: initial + 'px', overflow: 'clip'}, {height: visible + 'px', overflow: 'clip'}],
    {id: 'consent-size', duration: parseFloat(time) * (time.endsWith('ms') ? 1 : 1000),
     easing: style.getPropertyValue('--ease-out').trim()});
}

function message(text) {
  change(() => {
    el('request').hidden = true;
    el('status').textContent = text;
    el('status').hidden = false;
  });
}

function chooseAccess({levels, options}) {
  const field = document.createElement('fieldset');
  field.className = 'access-levels';
  const legend = document.createElement('legend');
  legend.textContent = '访问权限';
  field.append(legend);
  const custom = document.createElement('div');
  custom.className = 'access-options';
  custom.hidden = true;
  const submit = form.querySelector('[type=submit]');
  const row = (type, option, parent) => {
    const label = document.createElement('label');
    const input = document.createElement('input');
    input.type = type;
    input.name = type === 'radio' ? 'level' : 'scope';
    input.autocomplete = 'off';
    input.value = option.id;
    const copy = document.createElement('span');
    const note = document.createElement('small');
    note.textContent = option.summary || option.effect || '';
    copy.append(option.label + (option.id === 'assist' ? ' · 推荐' : option.write ? ' · 可写' : ''), note);
    label.append(input, copy);
    parent.append(label);
    return input;
  };
  const boxes = options.map(option => row('checkbox', option, custom));
  for (const level of [...levels, {id:'custom', label:'自定义权限'}]) {
    const input = row('radio', level, field);
    const select = () => {
      if (level.scopes) boxes.forEach(box => { box.checked = level.scopes.includes(box.value); });
      change(() => { custom.hidden = !!level.scopes; });
    };
    input.addEventListener('change', select);
    if (level.id === 'assist') { input.checked = true; select(); }
  }
  field.append(custom);
  form.prepend(field);
  form.addEventListener('change', () => { submit.disabled = !boxes.some(box => box.checked); });
}

async function load() {
  if (!/^[A-Za-z0-9_-]{43}$/.test(id)) throw new Error('授权申请已失效，请回客户端重新连接。');
  const response = editing || device ? await fetch(endpoint, {method: 'POST',
    headers: {'Content-Type': 'application/json'}, body: JSON.stringify({request: id})})
    : await fetch(endpoint + '?request=' + id);
  if (response.status === 401) {
    location.replace('/login#oauth-' + kind + '=' + id);
    return;
  }
  const detail = await response.json();
  if (!response.ok) throw new Error(detail.error_description || '授权申请无法读取。');
  if (editing) {
    const d = detail.diff;
    el('title').textContent = '确认修改委托';
    el('request').querySelector('h2').textContent = '本次修改';
    form.querySelector('fieldset').hidden = true;
    form.querySelector('[type=submit]').textContent = '确认修改';
    el('callback').hidden = el('redirect').parentElement.hidden = true;
    el('id').parentElement.previousElementSibling.textContent = '归属与条目编号';
    el('purpose').parentElement.previousElementSibling.textContent = '专辑';
    detail.clientId = [d.name, d.orderCreatedAt, d.orderId, d.id].filter(Boolean).join(' · ');
    detail.purpose = d.artist + ' · ' + d.title;
    detail.scopes = Object.entries(d.after).map(([key, value]) => ({
      label: key === 'requirement' ? '版本要求' : '备注',
      effect: JSON.stringify(d.before[key]) + ' → ' + JSON.stringify(value)
    }));
  } else if (device) {
    el('device').hidden = false;
    el('code').textContent = detail.userCode;
    el('until').textContent = '申请截止 ' + new Date(detail.expiresAt * 1000).toLocaleString();
    el('callback').hidden = el('redirect').parentElement.hidden = true;
    el('id').parentElement.hidden = el('id').parentElement.previousElementSibling.hidden = true;
    el('purpose').parentElement.hidden = el('purpose').parentElement.previousElementSibling.hidden = true;
    el('name').parentElement.previousElementSibling.textContent = '客户端（公开标识，身份未经验证）';
    form.querySelector('[type=submit]').textContent = '核对一致，允许';
  }
  el('id').textContent = detail.clientId;
  el('redirect').textContent = detail.redirectUri || '';
  el('name').textContent = detail.name || '未提供';
  el('purpose').textContent = detail.purpose || '未提供';
  el('minutes').textContent = detail.onceSeconds / 60;
  el('remember').disabled = !detail.renewable;
  if (!detail.renewable) el('remember').parentElement.append(' · 此客户端不支持续期');
  if (detail.suggestRemember) el('remember').checked = true;
  if (detail.levels?.length) {
    el('title').textContent = '允许访问 Obi？';
    const info = el('request').querySelector('dl');
    const toggle = document.createElement('button');
    toggle.type = 'button';
    toggle.className = 'identity-toggle';
    toggle.textContent = '查看连接详情';
    toggle.setAttribute('aria-expanded', 'false');
    const client = document.createElement('p');
    client.textContent = (detail.name || '未署名客户端') + ' · ' + new URL(detail.redirectUri).host;
    info.before(client, toggle);
    info.hidden = true;
    toggle.onclick = () => change(() => {
      info.hidden = !info.hidden;
      toggle.textContent = info.hidden ? '查看连接详情' : '收起连接详情';
      toggle.setAttribute('aria-expanded', String(!info.hidden));
    });
    el('request').querySelector('h2').hidden = true;
    form.querySelector('[type=submit]').textContent = '允许连接';
    chooseAccess(detail);
  }
  for (const scope of detail.levels?.length ? [] : detail.scopes) {
    const item = document.createElement('li');
    const name = document.createElement('strong');
    const effect = document.createElement('small');
    name.textContent = scope.label + (device ? ' · ' + scope.id : '');
    effect.textContent = scope.effect;
    item.append(name);
    if (scope.write) {
      const badge = document.createElement('em');
      badge.className = 'consent-write';
      badge.textContent = '可写';
      item.append(' ', badge);
    }
    item.append(effect);
    el('scopes').append(item);
  }
  const decide = async decision => {
    const extra = detail.levels?.length && decision !== 'deny' ? {scopes: new FormData(form).getAll('scope')} : {};
    const controls = [...form.querySelectorAll('button, input[name=scope], input[name=level]')];
    controls.forEach(control => { control.disabled = true; });
    if (el('error').textContent) change(() => { el('error').textContent = ''; });
    try {
      const result = await fetch(endpoint, {method: 'POST', headers: {'Content-Type': 'application/json'},
        body: JSON.stringify({request: id, csrf: detail.csrf, decision, ...extra})});
      const saved = await result.json();
      if (!result.ok) throw new Error(saved.error_description || '授权未完成，请从客户端重新发起。');
      if (editing) {
        history.replaceState(null, '', location.pathname);
        return message(decision === 'deny' ? '已拒绝修改。' : '已保存修改。');
      }
      if (!device) return location.replace(saved.redirect);
      history.replaceState(null, '', location.pathname);
      message(decision === 'deny' ? '已拒绝。可以关闭此页。' : '已允许。Mac 会自动领取授权，可以关闭此页。');
    } catch (error) {
      change(() => { el('error').textContent = error.message; });
      controls.forEach(control => { control.disabled = false; });
      form.dispatchEvent(new Event('change'));
    }
  };
  form.addEventListener('submit', event => {
    event.preventDefault();
    void decide(new FormData(form).get('duration'));
  });
  el('deny').addEventListener('click', () => void decide('deny'));
  change(() => {
    el('status').hidden = true;
    el('request').hidden = false;
  });
}

load().catch(error => message(error.message));
