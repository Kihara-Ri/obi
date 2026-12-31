// 合单售出逐件定价（2026-12-03）：每张专辑一行，左边专辑、右边这张的成交价。
// 记录售出与修改销售费用共用；平台扣费、寄出运费、打包费是整单共享的，另在表单里按张数平摊。
import type {AlbumRecord, Currency, RateQuote} from '../types';
import {AlbumLine} from '../components/AlbumLine';
import {AmountInput} from './fields';
import {PaidPrice} from './PaidPrice';
import './SalePrices.css';

export type Prices = Record<string, string>;

/** 逐件成交价合计（原币）；有空着的返回 null */
export function priceTotal(prices: Prices, ids: string[]): number | null {
  return ids.some(id => (prices[id] ?? '') === '') ? null : ids.reduce((t, id) => t + Number(prices[id]), 0);
}

/** 切日元时金额取整（与买入金额、运费的币种切换同一口径） */
export const roundPrices = (prices: Prices): Prices =>
  Object.fromEntries(Object.entries(prices).map(([id, x]) => [id, x === '' ? '' : String(Math.round(Number(x)))]));

export function SalePrices({day, frozen, rs, prices, paid = {}, due = {}, currency, showCost, onPrice}: {
  day: string; frozen?: RateQuote; rs: AlbumRecord[]; prices: Prices; currency: Currency; showCost: boolean;
  /** 委托交付里价格已定的几张 */ paid?: Prices; /** 其中还要收尾款的 */ due?: Prices;
  onPrice: (id: string, value: string) => void;
}) {
  const jpy = currency === 'JPY';
  return <div className="row-group sale-prices">
    {rs.map((r, k) => (
      <div className="row sale-price-row" key={r.id}>
        <AlbumLine r={r} showCost={showCost}/>
        <div className="row-value amount">
          <PaidPrice amount={paid[r.id]} due={due[r.id]} title={`${r.title} 成交价`}><AmountInput exchange={currency} day={day} frozen={frozen} id={`f-price-${k}`} name={`price-${k}`} required min="0" step={jpy ? 'any' : '0.01'}
                       inputMode={jpy ? 'numeric' : 'decimal'} integer={jpy} zeroOnEmpty={false}
                       aria-label={`${r.title} 成交价`} placeholder={jpy ? '0' : '0.00'}
                       value={prices[r.id] ?? ''} onValue={x => onPrice(r.id, x)}/></PaidPrice>
        </div>
      </div>
    ))}
  </div>;
}
