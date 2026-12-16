import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {runInNewContext} from 'node:vm';

const worker = readFileSync(new URL('../../static/sw.js', import.meta.url), 'utf8');

function loadWorker({fetch, caches, skipWaiting} = {}) {
  const listeners = new Map();
  runInNewContext(worker, {
    URL, fetch, caches,
    self: {skipWaiting, addEventListener: (name, callback) => listeners.set(name, callback)},
  });
  return listeners;
}

function intercept(listeners, path, mode = 'navigate') {
  let response;
  listeners.get('fetch')({
    request: {url: new URL(path, 'https://example.test').href, method: 'GET', mode},
    respondWith: promise => { response = promise; },
  });
  return response;
}

test('CD Hunter uses normal browser requests under the Obi worker', () => {
  const listeners = loadWorker({
    fetch: () => assert.fail('the Obi worker must pass this request to the browser'),
  });
  for (const path of ['/cd-hunter', '/cd-hunter/?q=REQUEST', '/cd-hunter/index.html']) {
    assert.equal(intercept(listeners, path), undefined, path);
  }
  for (const path of ['/cd-hunter/api/comparison', '/cd-hunter/assets/app.js']) {
    assert.equal(intercept(listeners, path, 'same-origin'), undefined, path);
  }
});

test('Obi still shows its own offline page if its navigation fails', async () => {
  const listeners = loadWorker({
    fetch: async () => { throw new Error('network unavailable'); },
    caches: {match: async path => path},
  });
  for (const path of ['/', '/login', '/cd-hunter-other']) {
    assert.equal(await intercept(listeners, path), '/offline.html');
  }
});

test('the upgraded worker activates while old tabs are open after caching the offline shell', async () => {
  const steps = [];
  const listeners = loadWorker({
    caches: {open: async () => ({addAll: async paths => { steps.push(...paths); }})},
    skipWaiting: async () => { steps.push('activate'); },
  });
  let finished;
  listeners.get('install')({waitUntil: promise => { finished = promise; }});
  await finished;
  assert.deepEqual(steps, ['/offline.html', '/offline.css', '/theme.js', 'activate']);
});

test('OAuth navigation keeps browser redirects and navigation headers', () => {
  const listeners = loadWorker({fetch: () => assert.fail('browser handles OAuth directly')});
  for (const path of ['/oauth/authorize?response_type=code', '/oauth/consent#request=sample']) {
    assert.equal(intercept(listeners, path), undefined);
  }
});
