// 导出清单的「算价示例」（2026-12-26 用户：导出设置想直观，但一屏开关、分段和一段公式说明显得乱）：
// 拿清单里成本居中的一张，把「成本 →（+人工费）→ 对外成本 →（+利润）→ 售价」画成一条链，改比例、固定费、利润时数字当场跟着变，
// 取代原来那段公式文字。只开「对外成本」时链到对外成本为止。iOS 对照 ios/Obi/Shelf/ExportPriceChain.swift。
import type {PriceExample} from '../core/price-list';

const yuan = (v: number) => `¥${Number(v.toFixed(2)).toLocaleString('zh-CN')}`;

export function ExportPriceChain({example, showPrice, missing}: {example: PriceExample | null; showPrice: boolean; missing: string}) {
  if (!example) return <p className="price-chain-empty">清单里还没有已知成本的专辑，价格会写「{missing}」</p>;
  const step = (label: string, value: number, final = false) =>
    <li className={'price-chain-step' + (final ? ' is-final' : '')}><small>{label}</small><b key={value}>{yuan(value)}</b></li>;
  const op = (label: string, value: number) =>
    <li className="price-chain-op" aria-label={`加${label} ${yuan(value)}`}><small>+{label}</small><span>{yuan(value)}</span></li>;
  return <figure className="price-chain">
    <ol aria-label="算价示例">
      {step('成本', example.own)}
      {op('人工', example.labor)}
      {step('对外成本', example.shown, !showPrice)}
      {showPrice ? <>{op('利润', example.profit)}{step('售价', example.price, true)}</> : null}
    </ol>
    <figcaption>以「{example.title}」为例 · 都进到整元，缺成本的写「{missing}」</figcaption>
  </figure>;
}
