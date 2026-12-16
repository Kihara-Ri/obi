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
  if (detail.bundles?.length) {   // 申请完整覆盖的常用场景；底下仍逐项列出
    el('bundles').textContent = '涵盖场景：' + detail.bundles.join(' · ');
    el('bundles').hidden = false;
  }
  for (const scope of detail.scopes) {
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
  if (detail.groups?.length) {
    const field = document.createElement('fieldset');
    const legend = document.createElement('legend');
    legend.textContent = '选择要开放的工具';
    const hint = document.createElement('small');
    hint.textContent = '不勾选只建立连接，客户端将显示“没有可用的工具”。';
    field.append(legend, hint);
    for (const group of detail.groups) {
      const label = document.createElement('label');
      const box = document.createElement('input');
      box.type = 'checkbox';
      box.name = 'group';
      box.value = group.id;
      box.autocomplete = 'off';
      label.append(box, group.label);
      if (group.write) {
        const badge = document.createElement('em');
        badge.className = 'consent-write';
        badge.textContent = '可写';
        label.append(' ', badge);
      }
      const effect = document.createElement('small');
      effect.textContent = group.effects.join(' ');
      label.append(document.createElement('br'), effect);
      field.append(label);
    }
    form.prepend(field);
  }
  const decide = async decision => {
    const extra = detail.groups?.length && decision !== 'deny' ? {groups: new FormData(form).getAll('group')} : {};
    const controls = [...form.querySelectorAll('button, input[name=group]')];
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
