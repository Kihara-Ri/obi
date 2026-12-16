const CACHE='album-shell-v23';
if (typeof importScripts === 'function') importScripts('/cover-worker.js');
// 离线兜底页与其固定依赖：壳文件在服务器侧 no-store，浏览器缓存不可依赖，
// 全部随 SW 预缓存；其中任何文件改动后须递增 CACHE 版本，否则已装设备离线时仍用旧副本。
const OFFLINE_SHELL=['/offline.html','/offline.css','/theme.js'];
self.addEventListener('install',e=>{
  // 已打开的 Obi 标签页也能及时收到离线路由修复。
  e.waitUntil(caches.open(CACHE).then(c=>c.addAll(OFFLINE_SHELL)).then(()=>self.skipWaiting()));
});
self.addEventListener('activate',e=>{e.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith('album-shell-')&&k!==CACHE).map(k=>caches.delete(k)))).then(()=>self.clients.claim()));});
// Never cache sessions, transaction requests, or other private API responses.
// 封面单独走 cover-worker，退出登录时清空（D-009）。
self.addEventListener('fetch',e=>{
  if(e.request.method!=='GET')return;
  const p=new URL(e.request.url).pathname;
  // 跨站授权须由浏览器保留顶层导航语义并直接跟随重定向。
  if(p.startsWith("/oauth/"))return;
  // CD Hunter 有自己的入口，避免 Obi 离线页覆盖同域名的子应用。
  if(p==='/cd-hunter'||p.startsWith('/cd-hunter/'))return;
  if(typeof artwork === 'function' && artwork(e))return;
  // 导航失败（离线/服务器不可达）落兜底页；兜底页自身的依赖取不到网络时用预缓存兜底
  if(e.request.mode==='navigate')e.respondWith(fetch(e.request).catch(()=>caches.match('/offline.html')));
  else if(OFFLINE_SHELL.includes(p))e.respondWith(fetch(e.request).catch(()=>caches.match(e.request)));
});
