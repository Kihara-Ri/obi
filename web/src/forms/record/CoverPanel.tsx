// 版本卡的封面区：状态一句话 + 查到的几张直接铺开点选 + 上传 / 网址 / 先不要。
// 平时收着，点卡片上的封面展开；没有封面时直接摆出来。出现与收起走 Collapse。
import {revealInput} from '../revealInput';
import {useRef, useState} from 'react';
import {isPlainEnter} from '../../core/ime';
import {Collapse} from '../../components/ui';
import {SpinIco} from '../../components/icons';
import {dropCandidate, type CoverCandidate, type CoverSearch} from './useCoverSearch';

const originOf = (c: CoverCandidate) => c.token.startsWith('CAAR-') ? '此版本'
  : /itunes/i.test(c.provider ?? '') ? 'iTunes' : c.provider || '同专辑';

export function CoverPanel({cover, busy, open, onClose}: {cover: CoverSearch; busy: boolean; open: boolean; onClose: () => void}) {
  const [urlOpen, setUrlOpen] = useState(false);
  const [url, setUrl] = useState('');
  const file = useRef<HTMLInputElement>(null);
  const found = cover.candidates.length > 0;
  const ways = open || found || !cover.hasCover;
  const applyUrl = () => {
    if (!url.trim()) return;
    void cover.coverFromUrl(url);
    setUrl(''); setUrlOpen(false);
  };
  return (
    <section className="cover-search">
      <Collapse open={ways || busy}>
        <p className={`cover-status${busy ? ' is-busy' : ''}`} role="status">{busy ? SpinIco : null}{found && cover.coverStatus.startsWith('找到') ? `找到 ${cover.candidates.length} 张，点一张使用` : cover.coverStatus}</p>
      </Collapse>
      <Collapse open={found}><ul className="cover-grid" aria-label="封面候选">
        {cover.candidates.map(c => <li key={c.token}>
          <button type="button" disabled={busy} title={[c.title, c.artist, c.year].filter(Boolean).join(' · ')}
            onClick={() => { onClose(); void cover.chooseCover(c.token, cover.coverKey()); }}>
            <img src={c.thumbnail} alt={c.title} onError={() => cover.setCandidates(list => dropCandidate(list, c.token))}/>
            <span>{originOf(c)}</span>
          </button>
        </li>)}
      </ul></Collapse>
      <Collapse open={ways && !busy}><div className="cover-ways">
        {found ? null : <button type="button" onClick={() => void cover.findCover()}>自动查找</button>}
        <button type="button" onClick={() => file.current?.click()}>上传图片</button>
        <button type="button" onClick={e => revealInput(e.currentTarget.form!, '.cover-url input', () => setUrlOpen(true))}>从网址</button>
        {found ? <button type="button" className="quiet" onClick={() => { cover.dismiss(); onClose(); }}>{cover.hasCover ? '不换了' : '先不要封面'}</button> : null}
      </div></Collapse>
      <input ref={file} type="file" accept="image/*,.heic,.heif" hidden
        onChange={e => {const f = e.target.files?.[0]; e.target.value = ''; if (f) { onClose(); void cover.uploadCover(f); }}}/>
      <Collapse open={urlOpen}><div className="cover-url">
        <input type="url" inputMode="url" autoComplete="off" aria-label="封面图片地址"
          placeholder="粘贴封面图片地址（专辑页右键封面 → 复制图片地址）"
          value={url} onChange={e => setUrl(e.target.value)}
          onKeyDown={e => { if (isPlainEnter(e)) { e.preventDefault(); applyUrl(); } }}/>
        <button type="button" disabled={busy || !url.trim()} onClick={applyUrl}>使用</button>
        <button type="button" className="quiet" onClick={() => { setUrlOpen(false); setUrl(''); }}>取消</button>
      </div></Collapse>
    </section>
  );
}
