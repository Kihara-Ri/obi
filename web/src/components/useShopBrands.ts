// 购买渠道品牌图标的识别状态（服务端后台识别，见 docs/PI_SHOP_BRANDS.md）：未完成时轮询一次，可手动重试。
import {useEffect, useState} from 'react';
import {api} from '../core/api';
import {normShop} from '../core/shop-groups';

export type ShopBrand = {status: 'pending' | 'found' | 'no-icon' | 'unavailable'; name: string; icon?: string; domain?: string};

// 品牌图标识别状态：后台识别未完成时轮询一次；离线时图标可缺省，不影响录入
export function useShopBrands() {
  const [map, setMap] = useState<Record<string, ShopBrand>>({});
  const [reloadKey, setReloadKey] = useState(0);
  useEffect(() => {
    let active = true;
    let timer: number | undefined;
    const load = async () => {
      try {
        const response = await api<{brands: Record<string, ShopBrand>}>('shop-brands');
        if (!active) return;
        setMap(response.brands);
        if (Object.values(response.brands).some(item => item.status === 'pending')) {
          timer = window.setTimeout(() => void load(), 2500);
        }
      } catch { /* icons are optional: preserve regular shop entry if offline */ }
    };
    void load();
    return () => {active = false; window.clearTimeout(timer);};
  }, [reloadKey]);
  const retry = async (value: string) => {
    const name = value.trim();
    if (!name) return;
    try {
      const response = await api<{queued: boolean}>('shops/retry', {name});
      if (response.queued) {
        setMap(prev => ({...prev, [normShop(name)]: {name, status: 'pending'}}));
        setReloadKey(k => k + 1);
      }
    } catch { /* Keep the name editable if background model service is offline. */ }
  };
  return {map, retry};
}
