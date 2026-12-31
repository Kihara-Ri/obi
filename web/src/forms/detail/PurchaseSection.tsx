// 管理页「买入」：折合成本放大在最前，下面是怎么算出来的（买入、费用），日期 / 渠道 / 汇率收成一行图标短句。
import type {ReactNode} from 'react';
import {useApp} from '../../state/AppContext';
import {dayText, fmtJPY, jpyCost, rmb, yuan} from '../../core/format';
import {hasPurchaseExtras, paidOf} from '../../core/purchase';
import type {AlbumRecord} from '../../types';
import {ShopMark} from '../../components/ShopField';
import {CalendarIco} from '../../components/icons';
import {ModuleIcon} from '../../components/moduleIcons';
import {openPurchaseForm} from '../PurchaseForm';
import {DetailSection} from './DetailSection';
import {Rows} from './Rows';

export function PurchaseSection({r}: {r: AlbumRecord}) {
  const app = useApp();
  const jpy = r.currency === 'JPY', approx = jpyCost(r);
  const money = (x: string) => jpy ? fmtJPY(x) + ' 円' : yuan(x);
  const converted = approx ? <span className="rmb">{rmb(approx)}</span> : null;
  const extras = hasPurchaseExtras(r.buyPostage, r.coupon) && r.price !== '';
  // 国际运费已摊进额外费用，这里只说明其中多少是它
  const shipment = r.shipmentId ? app.state.shipments.find(s => s.id === r.shipmentId) : undefined;
  const share = shipment?.items.find(i => i.recordId === r.id);
  const freight = shipment?.currency === 'JPY' && share?.feeOriginal
    ? `含国际运费 ${fmtJPY(share.feeOriginal)} 円 ≈ ${yuan(share.fee)}` : '';
  const parts = [`金额 ${money(r.price)}`, Number(r.buyPostage || 0) > 0 && `+ 运费 ${money(r.buyPostage!)}`,
    Number(r.coupon || 0) > 0 && `− 优惠 ${money(r.coupon!)}`].filter(Boolean).join(' ');
  const facts: [string, ReactNode, string][] = [
    ['买入日期', CalendarIco, r.date ? dayText(r.date) : '日期待补'],
    ['购买渠道', <span key="shop" className="shop-mark-inline"><ShopMark name={r.location || ''}/></span>, r.location || ''],
    ['当日汇率', <ModuleIcon key="rate" name="yen" size={14}/>, jpy && r.rate ? `100 円 = ¥${Number(r.rate).toFixed(2)}` : ''],
  ];
  return <DetailSection icon={<ModuleIcon name="receipt" size={18}/>} title="买入"
      edit={{label: '编辑买入信息', run: () => openPurchaseForm(app, r.id)}}>
    <p className="detail-figure"><b>{r.cost !== null ? yuan(r.cost) : r.buyCost ? yuan(r.buyCost) : '待补'}</b>
      <span>{r.cost === null && r.buyCost ? '买入成本 · 运费待折算' : '折合成本'}</span></p>
    <Rows rows={[
      {label: extras ? '实付' : '金额', value: r.price === '' ? '待补' : <>
        {extras ? money(String(paidOf(r.price, r.buyPostage, r.coupon))) : money(r.price)}{converted ? <> {converted}</> : null}
        {extras ? <small className="detail-note">{parts}</small> : null}</>},
      (!!Number(r.fees || 0) || !!freight) && {label: '额外费用', value: <>{Number(r.fees || 0) ? yuan(r.fees) : '—'}
        {freight ? <small className="detail-note">{freight}</small> : null}</>},
    ]}/>
    <ul className="detail-facts">{facts.filter(([, , text]) => text).map(([label, icon, text]) =>
      <li key={label} title={label} aria-label={`${label} ${text}`}><i aria-hidden="true">{icon}</i>{text}</li>)}</ul>
  </DetailSection>;
}
