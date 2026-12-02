// 点开作品后的就地详情：待确认副本（一键「是这张」或「换一部作品」）→ 我的副本（注明怎么对上的）→ 关联其他副本 → 来源外链。
// 各区块出现 / 消失都用 Collapse 平滑收放，区块里的副本增删由 CopyList 平滑进出（例：「是这张」后那张从待确认移到我的副本）。
import type {ReactNode} from 'react';
import type {ArtistWork, CollectionRecord} from '../../core/artists';
import type {PendingCopy, WorkOwnership} from '../../core/work-ownership';
import {statusName} from '../../core/modules';
import {labelTags, type ModuleFlags} from '../../types';
import {useLatched} from '../../hooks/useLatched';
import {Collapse} from '../ui/Collapse';
import {AskIcon, CheckIcon} from './WorkBadge';
import {CopyList} from './CopyList';

export interface WorkDetailActions {
  modules: ModuleFlags;
  unlinked: CollectionRecord[];
  linking: boolean;
  busy: string | null;
  onToggleLinker(): void;
  onOpenRecord(id: string): void;
  onLink(record: CollectionRecord, work: ArtistWork): void;
  onUnlink(record: CollectionRecord): void;
  /** 进入「为这张副本选作品」：目录里点哪部就关联到哪部 */
  onPickFor(record: CollectionRecord): void;
}

function CopyRow({record, modules, tag, children}: {record: CollectionRecord; modules: ModuleFlags; tag?: string; children: ReactNode}) {
  return (
    <div className="copy-row">
      <span className="copy-info"><b>{record.title}</b>
        <small>{[statusName(record.status, modules), ...labelTags(record)].join(' · ')}</small>
        {tag ? <small className="copy-how">{tag}</small> : null}</span>
      <span className="copy-actions">{children}</span>
    </div>
  );
}

/** 为什么没能自动对上（逐张写在副本下）。 */
function pendingReason({changed, check}: PendingCopy): string {
  if (changed) return '改过名或换过艺人，需重新确认';
  if (check === 'unchecked') return '专辑名对上了，发行版还在核对';
  if (check === 'ambiguous') return '条码对到多部作品，需要你选';
  if (check === 'unmatched') return '专辑名对上了，资料库查不到这张的发行版或条码';
  return '专辑名对上了，副本没有发行版或条码可核对';
}

export function WorkDetail({work: w, own, ...a}: WorkDetailActions & {work: ArtistWork; own: WorkOwnership}) {
  const others = a.unlinked.filter(r => !own.pending.some(p => p.record.id === r.id));
  // 区块清空时带着原内容收起（useLatched），不先变空再塌
  const pending = useLatched(own.pending, own.pending.length > 0);
  const copies = useLatched(own.copies, own.copies.length > 0);
  const linkable = useLatched(others, others.length > 0);
  return (
    <div className="work-detail">
      <Collapse open={own.pending.length > 0}>
        <div className="work-sec work-confirm" role="group" aria-label="待确认的副本">
          <p className="work-confirm-q">{AskIcon}{pending.length > 1 ? '这几张' : '这张'}是《{w.title}》吗？</p>
          <CopyList items={pending} keyOf={p => p.record.id} render={p => (
            <CopyRow record={p.record} modules={a.modules} tag={pendingReason(p)}>
              <button type="button" className="primary" disabled={a.busy === p.record.id}
                      onClick={() => a.onLink(p.record, w)}>{CheckIcon}是这张</button>
              <button type="button" className="quiet" onClick={() => a.onPickFor(p.record)}>换一部作品</button>
            </CopyRow>
          )}/>
        </div>
      </Collapse>
      <Collapse open={own.copies.length > 0}>
        <CopyList className="work-sec" label="我的副本" items={copies} keyOf={c => c.record.id} render={({record, link}) => (
          <CopyRow record={record} modules={a.modules} tag={link.state === 'release' ? '按发行版或条码对上' : '已手动确认'}>
            <button type="button" onClick={() => a.onOpenRecord(record.id)}>详情</button>
            {link.state === 'confirmed' ? (
              <button type="button" className="quiet" disabled={a.busy === record.id}
                      onClick={() => a.onUnlink(record)}>取消关联</button>
            ) : null}
          </CopyRow>
        )}/>
      </Collapse>
      <Collapse open={!own.copies.length && !own.pending.length}>
        <p className="work-sec small-note">还没有这部作品的副本。</p>
      </Collapse>
      <Collapse open={others.length > 0}>
        <div className="work-sec linker">
          <button type="button" className="quiet" aria-expanded={a.linking} onClick={a.onToggleLinker}>
            {a.linking ? '收起' : `关联其他副本 · ${linkable.length}`}
          </button>
          <Collapse open={a.linking}>
            <CopyList items={linkable} keyOf={r => r.id} render={r => (
              <CopyRow record={r} modules={a.modules}>
                <button type="button" disabled={a.busy === r.id} onClick={() => a.onLink(r, w)}>关联到这部</button>
              </CopyRow>
            )}/>
          </Collapse>
        </div>
      </Collapse>
      <p className="work-sec small-note">
        <a href={w.sourceUrl} target="_blank" rel="noopener noreferrer">在 MusicBrainz 打开这部作品 ↗</a>
      </p>
    </div>
  );
}
