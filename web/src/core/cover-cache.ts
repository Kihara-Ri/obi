// Decoded artwork stays in the page. The worker owns the persistent bytes and simultaneous requests.
import type {AppState} from '../types';
import {itemsOf, reservationsOf} from './reservations';

export const COVER_CACHE_NAME = 'album-covers';
const decoded = new Map<string, {image: HTMLImageElement; cost: number}>();
let bytes = 0;
let exiting = false;
const limit = 64 * 1024 * 1024;

export function hasCover(src: string): boolean {
  try { return !!src && decoded.has(new URL(src, location.href).href); }
  catch { return false; }
}

export function rememberCover(img: HTMLImageElement): void {
  const src = img.currentSrc || img.src;
  if (exiting || !src || !img.naturalWidth || decoded.has(src)) return;
  const url = new URL(src, location.href);
  if (url.origin === location.origin ? !/^\/api\/(cover|artists\/artwork)\//.test(url.pathname)
    : !/^https:\/\/([\w.-]+\.)?(coverartarchive\.org|archive\.org|mzstatic\.com|dzcdn\.net|bcbits\.com)\//.test(src)) return;
  const cost = img.naturalWidth * img.naturalHeight * 4;
  if (cost > limit) return;
  // Detached node: retaining the rendered element would keep its entire React tree alive.
  const image = new Image();
  image.src = src;
  decoded.set(src, {image, cost});
  bytes += cost;
  for (const [key, entry] of decoded) {
    if (bytes <= limit) break;
    decoded.delete(key); bytes -= entry.cost;
  }
}

export function pinCovers(state: AppState) {
  if (exiting || !navigator.serviceWorker?.controller) return;
  const doc = reservationsOf(state.settings);
  const urls = [...doc.mine, ...doc.people.flatMap(itemsOf)].map(i => i.cover ||
    (i.source === 'musicbrainz' && i.albumId ? `https://coverartarchive.org/release-group/${i.albumId}/front-250` : ''));
  for (const r of state.records) if (r.cover && !r.cover.startsWith('data:')) urls.push(r.cover);
  navigator.serviceWorker.controller.postMessage({type: 'artwork-pin', urls: [...new Set(urls.filter(Boolean))]});
}

export async function clearCoverCache(): Promise<void> {
  exiting = true;
  decoded.clear(); bytes = 0;
  const controller = navigator.serviceWorker?.controller;
  if (controller) await new Promise<void>(resolve => {
    const channel = new MessageChannel();
    const done = () => { channel.port1.close(); resolve(); };
    channel.port1.onmessage = done;
    window.setTimeout(done, 1800);
    controller.postMessage({type: 'artwork-clear'}, [channel.port2]);
  });
  if ('indexedDB' in window) await new Promise<void>(resolve => {
    const req = indexedDB.deleteDatabase('obi-artwork');
    req.onsuccess = req.onerror = req.onblocked = () => resolve();
  }).catch(() => {});
  try {
    if ('caches' in window) await caches.delete(COVER_CACHE_NAME);
  } catch { /* 清理失败不阻断退出 */ }
}
