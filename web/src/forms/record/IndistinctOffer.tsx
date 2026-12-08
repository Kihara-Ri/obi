// 候选里有几个版本只差发行地区 / 日期（同条码、同编号、同厂牌、同介质）时，在候选列表上方给一个「按同一版保存」入口。
// 选它 = 以第一个为代表绑定，地区记为「未细分」并保留全部候选，不算「未核对」。
import {useId} from 'react';
import {Chevron} from '../../components/ui/Chevron';
import {indistinctGroup} from '../../core/release-group';
import type {ReleaseCandidate} from '../../types';

export function IndistinctOffer({candidates, busy, onChoose}: {
  candidates: ReleaseCandidate[]; busy: boolean; onChoose: (representative: ReleaseCandidate, group: ReleaseCandidate[]) => void;
}) {
  const hint = useId();
  const group = indistinctGroup(candidates);
  if (!group.length) return null;
  const all = group.length === candidates.length;
  return <div className="lookup-indistinct">
    <button type="button" className="lookup-offer" disabled={busy} aria-describedby={hint}
      onClick={() => onChoose(group[0], group)}>
      <span>看不出是哪一版？<b>{all ? `这 ${group.length} 个` : `其中 ${group.length} 个`}按同一版保存</b></span><Chevron dir="right"/>
    </button>
    <p id={hint} className="lookup-indistinct-hint">
      {all ? '它们' : '这几个'}只差发行地区或日期，地区记为「未细分」。外壳背面的发行商、价格标签或碟圈内圈刻码有时能分辨。
    </p>
  </div>;
}
