// PWA：注册 Service Worker、离线横幅状态、浏览器提供的安装入口（侧栏与「更多」页使用）。
import {useEffect, useState} from 'react';
import {isLocalSite} from '../core/backend';

import type {AppState} from '../types';
import {pinCovers} from '../core/cover-cache';

export function usePwa(state: AppState | null) {
  useEffect(() => {
    if (!state || !navigator.serviceWorker) return;
    const sync = () => pinCovers(state);
    const timer = window.setTimeout(sync, 600);
    navigator.serviceWorker.addEventListener('controllerchange', sync);
    window.addEventListener('online', sync);
    return () => {
      window.clearTimeout(timer);
      navigator.serviceWorker.removeEventListener('controllerchange', sync);
      window.removeEventListener('online', sync);
    };
  }, [state]);
  const [offline, setOffline] = useState(!navigator.onLine && !isLocalSite());
  const [installEvt, setInstallEvt] = useState<Event | null>(null);
  useEffect(() => {
    navigator.serviceWorker?.register('/sw.js').catch(() => { /* 离线壳不可用不影响使用 */ });
    const on = () => setOffline(false);
    const off = () => setOffline(!isLocalSite()); // 本机站点（安卓版）数据在本地，断网不是故障，不显示常驻横幅
    const bip = (e: Event) => { e.preventDefault(); setInstallEvt(e); };
    window.addEventListener('online', on);
    window.addEventListener('offline', off);
    window.addEventListener('beforeinstallprompt', bip);
    return () => {
      window.removeEventListener('online', on);
      window.removeEventListener('offline', off);
      window.removeEventListener('beforeinstallprompt', bip);
    };
  }, []);
  return {offline, installEvt, setInstallEvt};
}
