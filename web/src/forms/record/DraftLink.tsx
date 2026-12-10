// 从「待确认买入」打开的添加表单：顶部说明来源，按草稿的条码 / 唱片编号自动查一次发行版。
// 保存请求带 purchaseDraft，服务端在同一事务里清掉草稿（草稿已不在则拒绝，不会重复入账）。
import {useEffect} from 'react';
import {draftPrice, type PurchaseDraft} from '../../core/purchase-drafts';
import type {ReleaseLookup} from './useReleaseLookup';

export function useDraftLookup(lookup: ReleaseLookup, draft?: PurchaseDraft) {
  useEffect(() => {
    if (!draft) return;
    if (draft.barcode) { lookup.changeBarcode(draft.barcode); void lookup.search('barcode', draft.barcode); }
    else if (draft.catalogNumber) {
      lookup.setMode('catalog'); lookup.changeCatalogNumber(draft.catalogNumber);
      void lookup.search('catalog', draft.catalogNumber);
    }
  }, []);   // eslint-disable-line react-hooks/exhaustive-deps
}

export function DraftBanner({draft}: {draft?: PurchaseDraft}) {
  if (!draft) return null;
  return <div className="preview reserve-banner" role="note">
    <div className="line"><b>待确认买入</b><span>{draft.title} · {draftPrice(draft)}</span></div>
    <p>{draft.via ? `${draft.via} 记下的草稿。` : ''}核对发行版和金额后保存才入账，草稿随之清除。</p>
  </div>;
}
