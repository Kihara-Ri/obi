// 条目表单里的价格与利润两组行：价格、定金、尾款；买入成本、寄出运费和包装费的预估、毛利润。
// 价格留空按全款。交付后只显示销售单上的实际数。showProfit 跟随「购入记录」模块。
import {useApp} from '../state/AppContext';
import {itemProfit, percent, yuanShort} from '../core/reserve-profit';
import type {ReserveItem} from '../core/reservations';
import type {AlbumRecord} from '../types';
import {yuan} from '../core/format';
import {Collapse} from '../components/ui/Collapse/Collapse';
import {MoneyRow} from './fields';

export interface MoneyValues {price: string; deposit: string; postage: string; packing: string}

const Line = ({label, value, tone = ''}: {label: string; value: string; tone?: string}) =>
  <div className="row reserve-line"><label>{label}</label><div className={`row-value ${tone}`}>{value}</div></div>;

const money = {exchange: 'CNY' as const, min: '0', step: '0.01', inputMode: 'decimal' as const, zeroOnEmpty: false};

export function ReserveProfitRows({item, rec, value, onValue}: {
  item: ReserveItem; rec?: AlbumRecord; value: MoneyValues; onValue: (patch: Partial<MoneyValues>) => void;
}) {
  const app = useApp();
  const locked = item.status === 'delivered';
  const rest = value.price === '' ? null : Number(value.price) - Number(value.deposit || 0);
  const gain = itemProfit({...item, price: value.price || undefined, deposit: value.deposit || undefined,
    postage: value.postage || undefined, packing: value.packing || undefined}, rec, app.state.sales);
  const cost = !rec ? '入库后带入' : rec.cost !== null ? yuan(Number(rec.cost)) : rec.buyCost ? '运费待折算' : '成本待补';
  return <>
    <div className="row-group reserve-item-rows">
      <MoneyRow label="价格" {...money} id="ri-price" name="reserve-item-price" placeholder="留空按全款" disabled={locked}
        value={value.price} onValue={price => onValue({price})}/>
      <MoneyRow label={locked ? '定金　已抵扣' : '定金'} {...money} id="ri-deposit" name="reserve-item-deposit" placeholder="未定"
        disabled={locked} value={value.deposit} onValue={deposit => onValue({deposit})}/>
      <Collapse className="row-collapse" open={!locked && rest !== null && rest >= 0}>
        <Line label="尾款" value={yuan(Math.max(0, Number((rest ?? 0).toFixed(2))))}/>
      </Collapse>
    </div>
    {app.modules.acquisition ? <div className="row-group reserve-item-rows">
      {locked ? null : <>
        <Line label="买入成本" value={cost}/>
        <MoneyRow label="寄出运费（预估）" {...money} id="ri-postage" name="reserve-item-postage" placeholder="选填"
          value={value.postage} onValue={postage => onValue({postage})}/>
        <MoneyRow label="包装费（预估）" {...money} id="ri-packing" name="reserve-item-packing" placeholder="选填"
          value={value.packing} onValue={packing => onValue({packing})}/>
      </>}
      <Line label="毛利润" tone={gain ? (gain.profit < 0 ? 'negative' : 'positive') : ''}
        value={gain ? `${yuanShort(gain.profit)}${gain.rate === null ? '' : `　${percent(gain.rate)}`}` : locked || (rec && rec.cost !== null) ? '未定价' : '成本待定'}/>
    </div> : null}
  </>;
}
