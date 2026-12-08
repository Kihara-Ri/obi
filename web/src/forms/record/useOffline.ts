// 当前是否离线（服务器部署且浏览器没网）：随系统联网状态实时变化。本机站点不算离线。
import {useEffect, useState} from 'react';
import {serverOffline} from '../../core/backend';

export function useOffline(): boolean {
  const [offline, setOffline] = useState(serverOffline);
  useEffect(() => {
    const update = () => setOffline(serverOffline());
    window.addEventListener('online', update);
    window.addEventListener('offline', update);
    return () => { window.removeEventListener('online', update); window.removeEventListener('offline', update); };
  }, []);
  return offline;
}
