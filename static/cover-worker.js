// Match only known album artwork. Local installations fetch public images without account credentials.
importScripts('/cover-disk.js');
const artwork = (() => {
  const day = 86400000, pending = new Map(), failed = new Map();
  let generation = 0, batch = 0;
  function describe(raw) {
    if (typeof raw !== 'string' || raw.length > 2048) return;
    const u = new URL(raw, self.location.origin);
    if (u.origin === self.location.origin) {
      if (/^\/api\/cover\/[a-f0-9]{16}\.(jpg|png|webp)$/.test(u.pathname))
        return {key: u.pathname, family: u.pathname, fixed: true};
      if (/^\/api\/artists\/artwork\/[a-f0-9-]{36}$/i.test(u.pathname))
        return {key: u.pathname, family: u.pathname};
      return;
    }
    if (u.protocol !== 'https:' || u.username || u.password || u.port) return;
    if (!/^(coverartarchive\.org|(.+\.)?archive\.org|.+\.mzstatic\.com|cdn-images\.dzcdn\.net|.+\.bcbits\.com)$/.test(u.hostname)) return;
    u.hash = '';
    const caa = u.hostname === 'coverartarchive.org' && u.pathname.match(/^\/(release-group|release)\/([a-f0-9-]{36})\/front(?:-(250|500|1200))?$/i);
    if (caa) {
      const family = 'mb:' + caa[1] + ':' + caa[2].toLowerCase(), size = Number(caa[3] || 0);
      return {key: family + ':' + size, family, remote: u.href,
        larger: size ? [500,1200].filter(n => n > size).concat(0).map(n => family + ':' + n) : []};
    }
    if (u.hostname.endsWith('.mzstatic.com')) {
      if (!u.pathname.startsWith('/image/')) return;
      const match = u.pathname.match(/\/(\d+)x\1bb\.(jpg|png)$/);
      if (match) {
        const size = Number(match[1]), marker = '/' + size + 'x' + size + 'bb.';
        const family = u.href.replace(marker, '/{size}bb.');
        const larger = [160,250,300,500,600,1000,1200,1400,1500,2000,3000].filter(n => n > size)
          .map(n => u.href.replace(marker, '/' + n + 'x' + n + 'bb.'));
        return {key:u.href, family, remote:u.href, larger};
      }
    }
    if (u.hostname.endsWith('archive.org') && !u.pathname.includes('/mbid-')) return;
    return {key: u.href, family: u.href, remote: u.href};
  }
  const response = row => row.data ? new Response(row.data, {headers: {'Content-Type':row.type,
    'Cache-Control':'no-store','X-Content-Type-Options':'nosniff'}}) : new Response(null, {status:404});
  async function download(desc, active) {
    const {key, family, fixed, remote} = desc;
    const local = typeof relay === 'function';
    let res;
    if (fixed && !local) res = await caches.match(key, {cacheName:'album-covers'}).catch(() => null);
    if (!res) {
      if (remote) res = local ? await fetch(remote, {credentials:'omit', mode:'cors'})
        : await fetch('/api/covers/artwork?url=' + encodeURIComponent(remote), {credentials:'same-origin'});
      else res = local ? await relay(new Request(new URL(key,self.location.origin))) : await fetch(key);
    }
    const now = Date.now(), row = {key, family, used:now, expires:fixed ? Infinity : now + 30 * day, size:0};
    if (res.status === 404 && remote) {
      await coverDisk.save({...row, expires:now+day}, null, active).catch(() => {});
      return res;
    }
    const type = res.headers.get('Content-Type')?.split(';')[0];
    if (res.status !== 200 || !/^image\/(png|jpeg|webp)$/i.test(type)) {
      if (active()) failed.set(key, now + 60000);
      return new Response(null, {status:res.ok ? 502 : res.status});
    }
    const data = await res.arrayBuffer();
    const bytes = new Uint8Array(data);
    if (!(bytes[0] === 255 && bytes[1] === 216 || bytes[0] === 137 && bytes[1] === 80 ||
        bytes[0] === 82 && bytes[8] === 87)) return new Response(null,{status:502});
    await coverDisk.save({...row, type, size:data.byteLength}, data, active).catch(() => {});
    return response({data,type});
  }
  function load(desc, event) {
    const {key} = desc, token = generation, active = () => generation === token;
    if (failed.size > 1024) failed.clear();
    const fetchOnce = () => {
      if (!active() || failed.get(key) > Date.now()) return Promise.resolve(new Response(null,{status:503}));
      if (!pending.has(key)) {
        failed.delete(key);
        const task = download(desc, active).catch(() => {
          if (active()) failed.set(key, Date.now()+60000);
          return new Response(null,{status:503});
        }).finally(() => { if (active()) pending.delete(key); });
        pending.set(key, task);
      }
      return pending.get(key).then(res => res.clone());
    };
    return coverDisk.read([key, ...desc.larger || []]).catch(() => null).then(hit => {
      if (!active()) return new Response(null,{status:401});
      if (!hit || (!hit.data && hit.expires <= Date.now())) return fetchOnce();
      if (hit.expires <= Date.now()) event.waitUntil(fetchOnce());
      if (Date.now()-hit.used > 3600000) event.waitUntil(coverDisk.touch(hit.key).catch(() => {}));
      return response(hit);
    });
  }
  self.addEventListener('message', event => {
    const msg = event.data;
    if (msg?.type === 'artwork-clear') {
      generation++; batch++; pending.clear(); failed.clear();
      event.waitUntil(coverDisk.clear().finally(() => event.ports[0]?.postMessage('done')));
    } else if (msg?.type === 'artwork-pin' && Array.isArray(msg.urls)) {
      const queue = msg.urls.flatMap(raw => {
        try { return describe(raw) || []; } catch { return []; }
      }), id = ++batch;
      const next = async () => {
        while (id === batch && queue.length) {
          const desc = queue.shift();
          if (await coverDisk.fresh([desc.key, ...desc.larger || []])) continue;
          if (id === batch) await load(desc, event).catch(() => {});
        }
      };
      event.waitUntil(coverDisk.pin([...new Set(queue.map(d => d.family))]).then(() => Promise.all([next(), next()]))
        .then(() => event.ports[0]?.postMessage('done')).catch(() => event.ports[0]?.postMessage('error')));
    }
  });
  return event => {
    const req = event.request;
    if (req.method !== 'GET' || req.mode === 'navigate' || req.headers.has('Range')) return false;
    const desc = describe(req.url);
    if (!desc || (desc.remote && req.destination !== 'image' && req.destination !== '')) return false;
    event.respondWith(load(desc, event).then(res => {
      if (desc.remote && typeof relay === 'function' && res.status === 503) return fetch(req);
      return res;
    }));
    return true;
  };
})();
