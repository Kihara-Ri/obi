// 售出单的收款与发货进度（服务端 domain_sale_progress.py 同口径，iOS 见 ObiTrade/SaleProgress.swift）。
// 等尾款 balance → 待发货 ship → 已发出 sent。没有这些字段的旧单一律算已发出、款项已清。
import type {Sale} from '../types';
import {daysSince, dayText, today} from './format';

export type SaleStage = 'balance' | 'ship' | 'sent';

/** 发出超过这么多天还没确认收货，天数徽标变提醒色 */
export const LONG_WAIT_DAYS = 7;

/** 已收定金：委托交付以委托为准，其余看销售单 */
export const depositOf = (s: Sale) => Number(s.deposit || s.reservation?.deposit || 0);

/** 还没收到的尾款；没有定金或尾款已收 = 0 */
export function owedOf(s: Sale): number {
  const deposit = depositOf(s);
  return deposit && !s.balancePaid ? Number(Math.max(0, Number(s.gross) - deposit).toFixed(2)) : 0;
}

/** 钱已到账的交易：收货后只退了一部分款的也算 */
export const isSettled = (s: Sale): boolean => s.status === 'complete' || (s.status === 'refunded' && !!s.receivedDate);

export const stageOf = (s: Sale): SaleStage => !s.awaitingShip ? 'sent' : owedOf(s) ? 'balance' : 'ship';

export const customerOf = (s: Sale) => s.buyer ?? s.reservation;


/** 卡片左上角的徽标；urgent = 提醒色（发出太久，或尾款到期） */
export function saleBadge(s: Sale, day = today()): {text: string; urgent: boolean; hint?: string} {
  const stage = stageOf(s);
  if (stage === 'balance') {
    const urgent = !!s.due && s.due <= day;
    return {text: `等尾款${s.due ? ` · ${dayText(s.due, day)}` : ''}`, urgent, hint: urgent ? '约定的尾款日到了，可以联系买家' : undefined};
  }
  if (stage === 'ship') return {text: s.buyer ? '待合并发货' : '待发货', urgent: false};
  const days = daysSince(s.shippedDate || s.date);
  return {text: `已 ${days} 天`, urgent: days > LONG_WAIT_DAYS, hint: days > LONG_WAIT_DAYS ? '等待较久，可以催买家确认收货' : undefined};
}

/** 同一位客户其余还没发出的交易，可以和这一单一起发 */
export const shipMates = (sales: Sale[], personId: string | undefined, exceptId = '') => !personId ? []
  : sales.filter(s => s.status === 'shipping' && s.awaitingShip && s.id !== exceptId && customerOf(s)?.personId === personId);

/** 合并发出时这一单分到的运费：整包运费（含各单已填的）按张数平摊，与服务端同口径 */
export function postageShare(postage: string, count: number, mates: Sale[]): string {
  if (!mates.length) return postage;
  const total = mates.reduce((n, s) => n + Number(s.postage || 0), Number(postage || 0));
  const all = mates.reduce((n, s) => n + s.items.length, count);
  return (total * count / all).toFixed(2);
}

/** 售出中统计：各阶段笔数、已收定金、待收尾款与需要催的笔数 */
export function progressTotals(sales: Sale[]) {
  const count = (stage: SaleStage) => sales.filter(s => stageOf(s) === stage).length;
  const add = (f: (s: Sale) => number) => Number(sales.reduce((n, s) => n + f(s), 0).toFixed(2));
  return {sent: count('sent'), ship: count('ship'), balance: count('balance'), deposit: add(depositOf), owed: add(owedOf),
    due: sales.filter(s => stageOf(s) === 'balance' && saleBadge(s).urgent).length,
    long: sales.filter(s => stageOf(s) === 'sent' && saleBadge(s).urgent).length};
}
