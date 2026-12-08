// 「这一张」：发行版确定（选定资料库版本或手动录入）后，在一张卡里逐项确认这张实物。
// 手动录入：类型 → 介质 → 专辑名 → 艺人 → 地区 → 包装 → 侧标 → 版本说明；
// 已绑定版本：只问资料库没给的介质 / 地区，加上包装、侧标。各项出现 / 收起都走 Collapse。
import {Collapse} from '../../components/ui/Collapse';
import {Dropdown} from '../../components/ui/Dropdown';
import {Seg} from '../../components/ui/Seg';
import {CopyEditionFields} from '../../components/CopyEditionFields';
import {MEDIUM_OPTIONS, reportedMedium} from '../../core/medium';
import {copyObi, maybeJapan} from '../../core/record-requirements';
import {ENTRY_HINT, ENTRY_KINDS, MANUAL_AFTER, type EntryKind} from '../../core/release-flow';
import {copyPressing} from '../../core/release-metadata';
import {REGION_CHOICES} from '../../core/regions';
import {identityOf} from '../../core/release-source';
import type {ReleaseInfo} from '../../types';
import type {FormCtx} from './context';
import {PackageReview, RecordCredits} from './ReleaseDetails';
import type {ReleaseLookup} from './useReleaseLookup';

const REGION_PICK = [{value: '', label: '请选择地区', disabled: true}, ...REGION_CHOICES];

function Item({id, label, hint, children}: {id: string; label: string; hint?: string; children: React.ReactNode}) {
  return <section id={id} className="copy-item form-section" tabIndex={-1}>
    <div className="copy-item-head"><strong>{label}</strong>{hint ? <span key={hint}>{hint}</span> : null}</div>
    {children}
  </section>;
}

export function CopyCard({ctx, lookup: L, editing, credits, onTitle, onArtist}: {
  ctx: FormCtx; lookup: ReleaseLookup; editing: boolean;
  /** 显示专辑名 / 艺人输入（手动录入、编辑、只有书目资料的版本） */
  credits: boolean;
  onTitle: (value: string) => void; onArtist: (value: string) => void;
}) {
  const {v, set, dirty} = ctx;
  const info = v.releaseInfo;
  const entry = L.entry;
  const reference = !!entry && !!identityOf(info);   // 数字参考：只能待核对
  // 没网时进入的手动录入只能先按待核对，联网查过再改
  const lockPending = reference || (!!entry && !editing && L.flow.attempts < MANUAL_AFTER);
  const update = (patch: Partial<ReleaseInfo>) => {
    const next = {...info, ...patch};
    set({releaseInfo: next, pressing: copyPressing(next)}); dirty();
  };
  const japan = maybeJapan(info);
  return <>
    <Collapse open={!!entry}>
      <Item id="record-entry-kind" label="发行版类型" hint={entry ? ENTRY_HINT[entry] : undefined}>
        <Seg ariaLabel="发行版类型" value={entry || ''} onValue={kind => L.setEntryKind(kind as EntryKind)}
          options={ENTRY_KINDS.map(k => ({...k, disabled: lockPending && k.value !== 'pending'}))}/>
      </Item>
    </Collapse>
    <Collapse open={!!entry || L.ask.medium}>
      <Item id="record-medium" label="介质" hint={entry ? undefined : '资料库没写这一版的介质，按实物选'}>
        <Seg ariaLabel="实物介质" value={reportedMedium(info) || ''} options={MEDIUM_OPTIONS} onValue={L.chooseMedium}/>
      </Item>
    </Collapse>
    <RecordCredits show={credits} editing={editing} ctx={ctx} onTitle={onTitle} onArtist={onArtist}/>
    <Collapse open={!!entry || L.ask.region}>
      <Item id="record-region" label="地区" hint="看外壳背面或侧标上的发行商 / 价格">
        <Dropdown className="copy-region" label="地区" value={(info.countryOverride || '').toUpperCase() === 'XU' ? '' : info.countryOverride || ''}
          options={REGION_PICK} onPick={code => update({countryOverride: code})}/>
      </Item>
    </Collapse>
    <PackageReview ctx={ctx}/>
    <div id="record-obi" tabIndex={-1}>
      <CopyEditionFields obi={copyObi(v.obi, info)} japan={japan} onChange={change => { set(change); dirty(); }}/>
    </div>
    <Collapse open={!!entry}>
      <Item id="record-edition" label="版本说明" hint="选填：初回限定、再版、私版来源…">
        <input type="text" id="f-edition" aria-label="版本说明" value={info.edition || ''} onChange={e => update({edition: e.target.value})}/>
      </Item>
    </Collapse>
  </>;
}
