// 查询结果列表：只差发行地区 / 日期的一组（同条码、同编号、同厂牌、同介质，core/release-group）合成一张组卡，
// 标「N 个地区」；展开后「按同一版保存」（以第一个为代表，地区记为「未细分」），或再展开「选具体地区」挑其中一个。
// 其余候选照常一张一张列出，组卡放在组里第一个候选原来的位置。
import {useState, type ReactNode} from 'react';
import {Chevron} from '../../components/ui/Chevron';
import {Collapse} from '../../components/ui/Collapse';
import {ReleaseCandidateCard} from '../../components/ReleaseCandidateCard/ReleaseCandidateCard';
import {commonDate, indistinctGroup} from '../../core/release-group';
import {regionCode} from '../../core/regions';
import type {MergedCandidate} from '../../core/release-merge';
import type {ReleaseCandidate} from '../../types';

const mergedTag = (c: MergedCandidate) => c.folded ? `已合并 ${c.folded + 1} 条` : undefined;

export function CandidateList({choices, busy, chosen, onGroup, choice}: {
  choices: MergedCandidate[]; busy: boolean; chosen?: string;
  onGroup: (representative: ReleaseCandidate, group: ReleaseCandidate[]) => void;
  choice: (c: ReleaseCandidate) => ReactNode;
}) {
  const group = indistinctGroup(choices);
  const inGroup = new Set(group.map(c => c.id));
  const card = (c: MergedCandidate) => <ReleaseCandidateCard key={c.id} c={c} fold initiallyOpen={choices.length === 1} tag={c.id === chosen ? '刚才选的' : mergedTag(c)}>{() => choice(c)}</ReleaseCandidateCard>;
  return <ul className="release-candidates" aria-label="选择发行版本">
    {choices.map(c => !inGroup.has(c.id) ? card(c)
      : c.id === group[0].id ? <RegionGroup key={'group:' + c.id} group={group} busy={busy} onGroup={onGroup} card={card}/> : null)}
  </ul>;
}

function RegionGroup({group, busy, onGroup, card}: {
  group: MergedCandidate[]; busy: boolean;
  onGroup: (representative: ReleaseCandidate, group: ReleaseCandidate[]) => void;
  card: (c: MergedCandidate) => ReactNode;
}) {
  const [each, setEach] = useState(false);
  const head = group[0];
  const regions = [...new Set(group.map(c => regionCode(c.releaseInfo.country)).filter(Boolean))];
  // 组卡显示共有资料：不写某一个地区，日期只留共有部分，地区栏显示「未细分（…）」
  const shown: ReleaseCandidate = {...head, releaseInfo: {...head.releaseInfo, country: '',
    releaseDate: commonDate(group.map(c => c.releaseInfo.releaseDate || '')), regionCandidates: regions.join(' / ')}};
  return <ReleaseCandidateCard c={shown} fold tag={`${regions.length || group.length} 个地区`}>{() => <div className="region-group">
    <button type="button" className="primary rcc-add" disabled={busy} onClick={() => onGroup(head, group)}>按同一版保存</button>
    <p className="region-group-hint">看不出地区时选这个，地区记为「未细分」</p>
    <button type="button" className="region-group-each" aria-expanded={each} onClick={() => setEach(!each)}>
      能看出地区？选具体的一个<Chevron open={each}/></button>
    <Collapse open={each}><ul className="release-candidates region-group-list" aria-label="这一组的各地区版本">{group.map(card)}</ul></Collapse>
  </div>}</ReleaseCandidateCard>;
}
