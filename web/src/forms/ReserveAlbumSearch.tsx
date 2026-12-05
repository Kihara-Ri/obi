// 预定选专辑：按专辑名 / 艺人搜（同查询页的文字搜索 /api/catalog/search，MusicBrainz 优先、Discogs 兜底），
// 结果按专辑列出（封面、专辑名、艺人、年份），点一下选中 / 取消。只确认是哪张专辑，不选版本；
// 版本等买到实物后扫条码定。ReserveCover 也给预定卡片的条目用。
import {useRef, useState} from 'react';
import {api} from '../core/api';
import {isPlainEnter} from '../core/ime';
import type {PickedAlbum, ReserveItem} from '../core/reservations';
import {failedSources} from './record/pickRelease';

interface Hit {id: string; title: string; artist: string; year: string; kind: string; source: string; cover: string}
const KIND: Record<string, string> = {ep: 'EP', single: '单曲'};
const TIMEOUT = 20000;

export const pickKey = (a: Pick<PickedAlbum, 'source' | 'albumId'>) => `${a.source}:${a.albumId}`;

/** 条目封面：存下的地址失败时，MusicBrainz 的退回 CAA 专辑封面，再不行显示占位 */
export function ReserveCover({item, className = 'reserve-cover'}: {item: Pick<ReserveItem, 'cover' | 'albumId' | 'source' | 'title'>; className?: string}) {
  const caa = item.source === 'musicbrainz' && item.albumId ? `https://coverartarchive.org/release-group/${item.albumId}/front-250` : '';
  const [src, setSrc] = useState(item.cover || caa);
  return <span className={className} aria-hidden="true">
    {src ? <img src={src} alt="" loading="lazy" onError={() => setSrc(s => s !== caa && caa ? caa : '')}/>
      : <i>{(item.title || '♪').slice(0, 1)}</i>}
  </span>;
}

export function ReserveAlbumSearch({picked, onToggle}: {picked: PickedAlbum[]; onToggle: (a: PickedAlbum) => void}) {
  const [text, setText] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [result, setResult] = useState<{text: string; hits: Hit[]; note: string} | null>(null);
  const abort = useRef<AbortController | null>(null);
  const chosen = new Set(picked.map(pickKey));
  const search = async () => {
    const query = text.trim();
    if (!query || busy) return;
    abort.current?.abort();
    const controller = abort.current = new AbortController();
    const timer = window.setTimeout(() => controller.abort(), TIMEOUT);
    setBusy(true); setError('');
    try {
      const r = await api<{albums: Hit[]; sources?: Record<string, string>}>('catalog/search', {text: query}, {signal: controller.signal});
      if (abort.current === controller) setResult({text: query, hits: r.albums, note: failedSources(r.sources)});
    } catch (err) {
      if (abort.current === controller) setError(controller.signal.aborted ? '搜索超时，请稍后重试' : err instanceof Error ? err.message : String(err));
    } finally {
      window.clearTimeout(timer);
      if (abort.current === controller) setBusy(false);
    }
  };
  const toPick = (h: Hit): PickedAlbum => ({title: h.title, artist: h.artist, albumId: h.id,
    source: h.source === 'discogs' ? 'discogs' : 'musicbrainz', year: h.year, cover: h.cover});
  return <div className="reserve-search">
    <div className="reserve-search-bar">
      <input type="search" name="reserve-search" enterKeyHint="search" placeholder="专辑名或艺人" aria-label="搜索专辑"
             value={text} onChange={e => setText(e.target.value)}
             onKeyDown={e => { if (isPlainEnter(e)) { e.preventDefault(); void search(); } }}/>
      <button type="button" onClick={() => void search()} disabled={busy || !text.trim()} aria-busy={busy}>{busy ? '搜索中' : '搜索'}</button>
    </div>
    {error ? <p className="reserve-hint is-error" role="alert">{error}</p> : null}
    {result ? <>
      {result.note ? <p className="reserve-hint">{result.note}</p> : null}
      {!result.hits.length ? <p className="reserve-hint">没有搜到「{result.text}」，换个写法，或在下面手动填写。</p>
        : <ul className="reserve-hits">{result.hits.map(h => {
          const pick = toPick(h), on = chosen.has(pickKey(pick));
          return <li key={pickKey(pick)}>
            <button type="button" className={`reserve-hit${on ? ' is-picked' : ''}`} aria-pressed={on} onClick={() => onToggle(pick)}>
              <ReserveCover item={pick}/>
              <span className="reserve-item-text"><strong>{h.title}</strong>
                <small>{[h.artist, h.year, KIND[h.kind]].filter(Boolean).join(' · ')}</small></span>
              <i className="reserve-check" aria-hidden="true">{on ? '✓' : '＋'}</i>
            </button>
          </li>;
        })}</ul>}
    </> : <p className="reserve-hint">只要确认是哪张专辑，版本等买到后扫条码确定。</p>}
  </div>;
}
