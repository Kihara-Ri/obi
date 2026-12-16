// Both workers use a separate IndexedDB. Only artwork goes here, never ledger or photo responses.
const coverDisk = (() => {
  const limit = 500 * 1024 * 1024;
  let opened;
  function open() {
    return opened ||= new Promise((resolve, reject) => {
      const request = indexedDB.open('obi-artwork', 1);
      request.onupgradeneeded = () => {
        const db = request.result;
        db.createObjectStore('refs').createIndex('hash', 'hash');
        db.createObjectStore('images');
        db.createObjectStore('meta');
      };
      request.onerror = () => { opened = null; reject(request.error); };
      request.onsuccess = () => {
        const db = request.result;
        db.onversionchange = () => { db.close(); opened = null; };
        resolve(db);
      };
    });
  }
  const result = req => new Promise((resolve, reject) => {
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
  async function run(write, fn) {
    const db = await open();
    const tx = db.transaction(['refs','images','meta'], write ? 'readwrite' : 'readonly', {durability: 'strict'});
    const done = new Promise((resolve, reject) => {
      tx.oncomplete = resolve;
      tx.onabort = () => reject(tx.error);
    });
    const [value] = await Promise.all([fn(...['refs','images','meta'].map(n => tx.objectStore(n))), done]);
    return value;
  }
  async function read(keys) {
    return run(false, async (refs, images) => {
      for (const key of keys) {
        const row = await result(refs.get(key));
        if (!row) continue;
        if (!row.hash) { if (key === keys[0]) return row; continue; }
        const data = await result(images.get(row.hash));
        if (data) return {...row, data};
      }
    });
  }
  async function unref(refs, images, key, old) {
    refs.delete(key);
    if (old.hash && !await result(refs.index('hash').count(old.hash))) images.delete(old.hash);
  }
  async function trim(refs, images, meta) {
    const rows = await result(refs.getAll());
    const pins = new Set(await result(meta.get('pins')));
    let total = 0;
    for (const row of rows.sort((a,b) => b.used - a.used)) {
      if (pins.has(row.family)) continue;
      total += row.size;
      if (total > limit || (!row.hash && row.expires < Date.now())) await unref(refs, images, row.key, row);
    }
  }
  async function save(row, data, active) {
    if (data) row.hash = Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', data)),
      b => b.toString(16).padStart(2, '0')).join('');
    await run(true, async (refs, images, meta) => {
      if (!active()) return;
      const old = await result(refs.get(row.key));
      if (old?.hash && !data) return;
      if (old && old.hash !== row.hash) await unref(refs, images, row.key, old);
      if (data && !await result(images.count(row.hash))) images.put(data, row.hash);
      refs.put(row, row.key);
      const size = (await result(meta.get('added')) || 0) + row.size;
      if (size >= 8 * 1024 * 1024) await trim(refs, images, meta);
      meta.put(size >= 8 * 1024 * 1024 ? 0 : size, 'added');
    });
  }
  return {
    read, save,
    fresh: keys => run(false, async refs => {
      for (const key of keys) {
        const row = await result(refs.get(key));
        if (row?.expires > Date.now() && (row.hash || key === keys[0])) return true;
      }
      return false;
    }),
    touch: key => run(true, async refs => {
      const row = await result(refs.get(key));
      if (row) refs.put({...row, used: Date.now()}, key);
    }),
    pin: keys => run(true, async (_, __, meta) => { meta.put(keys, 'pins'); }),
    clear: () => run(true, async (...stores) => { for (const store of stores) store.clear(); }),
  };
})();
