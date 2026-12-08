// 导出清单里「调整个别价格」：逐张列出自己的成本、自动算的售价，可手动定价（2026-12-08 用户：取整，允许个别专辑手动调整）。
// 留空 = 用自动算的；填了就覆盖（价格框描边，下面出「恢复自动 ¥x」一键清空），导出时存到这张专辑（record.askPrice），下次导出照用，清空即恢复自动。
// 这里显示的「成本」是自己的采购运输成本，只在抽屉里给自己看，不进 PDF。
import type {AlbumRecord} from '../types';
import {pricing, type ListOptions} from '../core/price-list';
import {Details} from '../components/ui/Details';
import {AmountInput} from './fields';

const yuan = (v: number | null) => v === null ? '待定' : `¥${Number(v.toFixed(2)).toLocaleString('zh-CN')}`;

export function ExportPrices({records, asks, onAsk, options}: {
  records: AlbumRecord[]; asks: Record<string, string>; onAsk: (id: string, v: string) => void; options: ListOptions;
}) {
  if (!records.length) return null;
  const custom = records.filter(r => asks[r.id]).length;
  return <Details className={`export-prices${custom ? ' has-custom' : ''}`} summary={<>
    <span className="export-prices-head"><span>调整个别价格</span>
      <small>{custom ? `${custom} 张手动定价，其余按自动价` : `${records.length} 张都按自动价，点开可逐张改`}</small></span>
    {custom ? <b className="export-prices-badge">{custom}</b> : null}
  </>}>
    <ul>
      {records.map(r => {
        const p = pricing({cost: r.cost, askPrice: ''}, options), own = asks[r.id];
        return <li key={r.id} className={own ? 'is-custom' : undefined}>
          <span className="export-price-name"><strong>{r.title}</strong>
            <small>成本 {yuan(p.own)} · 对外 {yuan(p.shown)}{own ? null : ` · 自动 ${yuan(p.auto)}`}</small>
            {own ? <button type="button" className="export-price-reset" onClick={() => onAsk(r.id, '')}>恢复自动 {yuan(p.auto)}</button> : null}</span>
          <span className="export-price-input">
            <span className="unit" aria-hidden="true">¥</span>
            <AmountInput integer zeroOnEmpty={false} inputMode="numeric" value={own ?? ''} onValue={v => onAsk(r.id, v)}
                         placeholder={p.auto === null ? '待定' : String(p.auto)} aria-label={`${r.title} 的售价，留空用自动算的`}/>
          </span>
        </li>;
      })}
    </ul>
  </Details>;
}

/** 草稿里和专辑上存的不一样的：导出前一次存好 */
export const changedAsks = (records: AlbumRecord[], asks: Record<string, string>) =>
  records.filter(r => (asks[r.id] ?? '') !== (r.askPrice ? String(Math.round(Number(r.askPrice))) : ''))
    .map(r => ({id: r.id, revision: r.revision, askPrice: asks[r.id] ?? ''}));

export const asksOf = (records: AlbumRecord[]) =>
  Object.fromEntries(records.filter(r => r.askPrice).map(r => [r.id, String(Math.round(Number(r.askPrice)))]));
