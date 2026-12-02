// 艺人资料面板（纯展示）：头部概况与收藏数字、候选确认、作品目录、未关联副本。
// 只接收 props 与回调，不做请求；打开、状态与详情往返由 forms/ArtistDrawer 负责。
// 收藏状态由 core/work-ownership 计算；「选作品」模式（为一张副本挑作品）是这里的界面状态。
// 手机单列；桌面左侧栏放头部，右侧放目录（封面网格）。未关联副本列表用 Collapse 收放、CopyList 平滑增删。
import {useRef, useState} from 'react';
import type {
  ArtistCandidate, ArtistWork, CatalogCategory, CollectionRecord, IdentityInfo,
  CopyCheck, ProfileResponse, ReleaseCheckStatus, ResolveResult, SourceState, WorkLinkInfo,
} from '../core/artists';
import {statusName} from '../core/modules';
import {workOwnership} from '../core/work-ownership';
import type {ModuleFlags} from '../types';
import {Chevron} from './ui/Chevron';
import {ArtistHero} from './ArtistHero/ArtistHero';
import {ArtistSource} from './ArtistHero/ArtistSource';
import {ArtistCatalog} from './ArtistCatalog/ArtistCatalog';
import {CopyList} from './ArtistCatalog/CopyList';
import {Collapse} from './ui/Collapse';
import type {ArtworkGate} from './ArtistCatalog/WorkCover';
import {ArtistResolution} from './ArtistResolution';

export type {ArtworkGate};

export interface ArtistProfileProps {
  artist: string;
  footerTarget?: HTMLElement | null;
  modules: ModuleFlags;
  profile: ProfileResponse['profile'];
  identities: IdentityInfo | null;
  identityInvalid: boolean;
  sourceState: SourceState;
  profileLoading: boolean;
  profileError: string | null;
  resolution: {phase: 'loading' | 'candidates' | 'not_found' | 'unavailable'; data?: ResolveResult; error?: string} | null;
  collection: {counts: {holding: number; shipping: number; sold: number}; records: CollectionRecord[]};
  works: ArtistWork[];
  catalogComplete: boolean;
  progress: {loaded: number; total: number | null; refreshing: boolean} | null;
  check: ReleaseCheckStatus;
  onRetryCheck(): void;
  copyChecks: Record<string, CopyCheck>;
  pageError: string | null;
  category: CatalogCategory;
  workLinks: Record<string, WorkLinkInfo>;
  expanded: string | null;
  linking: boolean;
  onCategory(v: CatalogCategory): void;
  onToggleWork(mbid: string): void;
  onToggleLinker(): void;
  unlinkedInitiallyOpen?: boolean;
  onOpenRecord(id: string, unlinkedOpen?: boolean): void;
  onLink(record: CollectionRecord, work: ArtistWork): void;
  onUnlink(record: CollectionRecord): void;
  onRetryPage(): void;
  onRefresh(): void;
  onChangeArtist(): void;
  onRetryProfile(): void;
  onPickCandidate(candidate: ArtistCandidate): void;
  onSearchName(name: string): void;
  busy: string | null;
  gate: ArtworkGate;
}

export function ArtistProfile(props: ArtistProfileProps) {
  const {
    artist, modules, profile, identities, identityInvalid, profileLoading, profileError,
    resolution, collection, works, workLinks, busy,
  } = props;
  const [unlinkedOpen, setUnlinkedOpen] = useState(props.unlinkedInitiallyOpen ?? false);

  const [picking, setPicking] = useState<CollectionRecord | null>(null);
  const catalogRef = useRef<HTMLDivElement>(null);
  const ownership = workOwnership(works, collection.records, workLinks, props.catalogComplete, props.copyChecks);
  const unlinked = ownership.unlinked;
  const link = (record: CollectionRecord, work: ArtistWork) => { setPicking(null); props.onLink(record, work); };
  const pickFor = (record: CollectionRecord) => {
    setPicking(record);
    catalogRef.current?.scrollIntoView({block: 'start', behavior: 'smooth'});
  };
  const ready = !!identities && !resolution;
  const openRecord = (id: string) => props.onOpenRecord(id, unlinkedOpen);

  return (
    <div className="artist-profile">
      <div className="artist-workspace">
        <aside className="profile-sidebar" aria-label="艺人概况与收藏">
          <ArtistHero artist={artist} profile={profile} identities={identities} modules={modules} collection={collection}
            source={<ArtistSource sourceState={props.sourceState} manageable={ready} identityInvalid={identityInvalid}
              busy={busy} onRefresh={props.onRefresh} onChangeArtist={props.onChangeArtist} onSearchName={props.onSearchName}/>}/>
          {identityInvalid ? <p className="profile-banner warn" role="alert">资料身份需重新确认，请更换艺人。</p> : null}
          {profileLoading && !profile && !resolution ? <p className="profile-note" role="status">正在读取艺人资料…</p> : null}
          {profileError && !profile ? <p className="profile-banner err" role="alert">
            {profileError} <button type="button" className="quiet" onClick={props.onRetryProfile}>重试</button>
          </p> : null}
          {!profile && !profileLoading && !profileError && !resolution ? <p className="profile-note">该艺人的详细资料暂未收录。</p> : null}
        </aside>
        <div className="profile-content">
          {resolution ? (
            <ArtistResolution artist={artist} resolution={resolution} footerTarget={props.footerTarget} busy={busy}
              onPickCandidate={props.onPickCandidate} onSearchName={props.onSearchName} onRetry={props.onRetryProfile}/>
          ) : null}
          {ready ? <div ref={catalogRef}>
            <ArtistCatalog works={works} complete={props.catalogComplete} progress={props.progress}
              check={props.check} onRetryCheck={props.onRetryCheck}
              pageError={props.pageError} category={props.category} expanded={props.expanded} ownership={ownership}
              onCategory={props.onCategory} onRetryPage={props.onRetryPage} onCancelPick={() => setPicking(null)}
              item={{modules, unlinked, linking: props.linking, busy, gate: props.gate, picking, onToggleWork: props.onToggleWork,
                onToggleLinker: props.onToggleLinker, onOpenRecord: openRecord, onLink: link, onUnlink: props.onUnlink,
                onPickFor: pickFor}}/>
          </div> : null}
          {ready && unlinked.length ? (
            <section className="profile-unlinked">
              <button type="button" className="quiet" aria-expanded={unlinkedOpen} onClick={() => setUnlinkedOpen(v => !v)}>
                未关联的本地副本 · {unlinked.length} 张 <Chevron open={unlinkedOpen}/>
              </button>
              <Collapse open={unlinkedOpen}>
                <CopyList items={unlinked} keyOf={r => r.id} render={r => (
                  <div className="copy-row">
                    <span className="copy-info"><b>{r.title}</b><small>{statusName(r.status, modules)}</small></span>
                    <span className="copy-actions">
                      <button type="button" onClick={() => openRecord(r.id)}>详情</button>
                      <button type="button" disabled={!props.catalogComplete} onClick={() => pickFor(r)}>选作品</button>
                    </span>
                  </div>
                )}/>
              </Collapse>
            </section>
          ) : null}
        </div>
      </div>
    </div>
  );
}
