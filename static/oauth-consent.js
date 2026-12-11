// The request handle remains in the fragment during navigation and OAuth errors.
const id = new URLSearchParams(location.hash.slice(1)).get('request') || '';
const el = name => document.getElementById('consent-' + name);
const form = el('form');

async function load() {
  if (!/^[A-Za-z0-9_-]{43}$/.test(id)) throw new Error('授权申请已失效，请回客户端重新连接。');
  const response = await fetch('/api/oauth/consent?request=' + id);
  if (response.status === 401) {
    location.replace('/login#oauth-request=' + id);
    return;
  }
  const detail = await response.json();
  if (!response.ok) throw new Error(detail.error_description || '授权申请无法读取。');
  el('id').textContent = detail.clientId;
  el('redirect').textContent = detail.redirectUri;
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
    name.textContent = scope.label;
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
    const controls = [...form.querySelectorAll('button')];
    controls.forEach(control => { control.disabled = true; });
    el('error').textContent = '';
    try {
      const result = await fetch('/api/oauth/consent', {method: 'POST', headers: {'Content-Type': 'application/json'},
        body: JSON.stringify({request: id, csrf: detail.csrf, decision})});
      const saved = await result.json();
      if (!result.ok) throw new Error(saved.error_description || '授权未完成，请从客户端重新发起。');
      location.replace(saved.redirect);
    } catch (error) {
      el('error').textContent = error.message;
      controls.forEach(control => { control.disabled = false; });
    }
  };
  form.addEventListener('submit', event => {
    event.preventDefault();
    void decide(new FormData(form).get('duration'));
  });
  el('deny').addEventListener('click', () => void decide('deny'));
  const card = form.closest('.consent-card');
  const initial = card.getBoundingClientRect().height;
  el('status').hidden = true;
  el('request').hidden = false;
  if (!matchMedia('(prefers-reduced-motion: reduce)').matches) {
    const visible = card.getBoundingClientRect().height;
    card.animate([{height: initial + 'px', overflow: 'clip'}, {height: visible + 'px', overflow: 'clip'}],
      {duration: 220, easing: 'cubic-bezier(.2,.8,.3,1)'});
  }
}

load().catch(error => { el('status').textContent = error.message; });
