// Real worker + persistent browser profile. Fixture server counts network traffic independently of browser caching.
import {strict as assert} from 'node:assert';
import {createServer} from 'node:http';
import {mkdtempSync, readFileSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {chromium, webkit} from 'playwright';

const dir = mkdtempSync(join(tmpdir(), 'obi-art-'));
const hits = [];
const stock = '/api/cover/0123456789abcdef.png';
const album = 'https://coverartarchive.org/release-group/00000000-0000-0000-0000-000000000001/front-';
const warm = album.replace('000001/', '000002/') + '250';
const front = album.replace('release-group', 'release') + '250';
const icon = readFileSync(new URL('../../../static/icon-192.png', import.meta.url));
const server = createServer((req, res) => {
  res.setHeader('Cache-Control', 'no-store');
  const path = req.url;
  if (process.env.DEBUG_ART) console.log(path);
  if (['/sw.js','/cover-worker.js','/cover-disk.js'].includes(path)) {
    res.setHeader('Content-Type', 'application/javascript');
    return res.end(readFileSync(new URL('../../../static' + path, import.meta.url)));
  }
  if (path.startsWith('/api/')) {
    hits.push(path);
    res.setHeader('Content-Type', 'image/png');
    return setTimeout(() => res.end(icon), 60);
  }
  res.setHeader('Content-Type', 'text/html');
  res.end('<!doctype html><body></body>');
});
await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
const base = 'http://127.0.0.1:' + server.address().port;
let context;
async function open(engine) {
  context = await engine.launchPersistentContext(join(dir, engine.name()), {viewport:{width:390,height:844}});
  const page = await context.newPage();
  if (process.env.DEBUG_ART) {
    page.on('console', msg => console.log(msg.text()));
    page.on('pageerror', console.error);
    console.log('opened',engine.name());
  }
  await page.goto(base);
  await page.evaluate(async () => {
    await navigator.serviceWorker.register('/sw.js');
    await navigator.serviceWorker.ready;
    if (!navigator.serviceWorker.controller) await new Promise(resolve =>
      navigator.serviceWorker.addEventListener('controllerchange', resolve, {once:true}));
  });
  if (process.env.DEBUG_ART) console.log('ready');
  return page;
}
async function images(page, urls) {
  assert.deepEqual(await page.evaluate(sources => Promise.all(sources.map(async src => {
    const img = new Image();
    img.src = src;
    document.body.append(img);
    try { await img.decode(); } catch { throw Error("decode failed for " + src); }
    return img.naturalWidth;
  })), urls), urls.map(() => 192));
}
try {
  for (const engine of process.env.OBI_WEBKIT ? [chromium, webkit] : [chromium]) {
    hits.length = 0;
    let page = await open(engine);
    await images(page,[stock, album+'500', album+'500']);
    assert.equal(hits.length,2);
    await images(page,[album+'250',front]);
    assert.equal(hits.length,3);
    assert(hits.some(h => h.includes(encodeURIComponent(front))));
    assert.equal(await page.evaluate(url => new Promise(resolve => {
      const channel = new MessageChannel();
      channel.port1.onmessage = e => resolve(e.data);
      navigator.serviceWorker.controller.postMessage({type:'artwork-pin',urls:[url]}, [channel.port2]);
    }), warm), 'done');
    assert(await page.evaluate(async () => {
      const db = await new Promise(resolve => {
        const req = indexedDB.open('obi-artwork');
        req.onsuccess = () => resolve(req.result);
      });
      const count = store => new Promise(resolve => {
        const req = db.transaction(store).objectStore(store).count();
        req.onsuccess = () => resolve(req.result);
      });
      const ready = await count('refs') === 4 && await count('images') === 1;
      db.close();
      return ready;
    }));
    assert.equal(hits.length,4);
    await context.close();
    page = await open(engine);
    if (process.env.DEBUG_ART) console.log(await page.evaluate(() => new Promise(resolve => {
      const req = indexedDB.open('obi-artwork');
      req.onsuccess = () => {
        const db = req.result;
        const keys = db.transaction('refs').objectStore('refs').getAllKeys();
        keys.onsuccess = () => { db.close(); resolve(keys.result); };
      };
    })));
    await context.setOffline(true);
    await images(page,[stock,album+'250',front,warm]);
    assert.equal(hits.length,4);
    await context.setOffline(false);
    await page.evaluate(() => new Promise(resolve => {
      const channel = new MessageChannel();
      channel.port1.onmessage = () => resolve();
      navigator.serviceWorker.controller.postMessage({type:'artwork-clear'}, [channel.port2]);
    }));
    await page.reload();
    await images(page,[stock]);
    assert.equal(hits.length,5);
    console.log(engine.name(), 'cold 3 + prefetched 1, offline restart 0, after logout 1');
    await context.close();
  }
} finally {
  await context?.close();
  server.close();
  rmSync(dir,{recursive:true,force:true});
}
