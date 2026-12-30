// 版本卡底部一条：封面状态 + 「换封面」（展开三种方式：自动查找 / 上传图片 / 从网址）+ 调用方的工具按钮（「更正资料」）。
// 方式、网址输入、候选列表的出现 / 收起都走 Collapse。候选缩略图点选抓取。
import {revealInput} from '../revealInput';
import {useRef, useState, type ReactNode} from 'react';
import {isPlainEnter} from '../../core/ime';
import {Chevron, Collapse} from '../../components/ui';
import {SpinIco} from '../../components/icons';
import {useArtExpand} from '../../components/ReleaseCandidateCard/useArtExpand';
import {dropCandidate, type CoverSearch} from './useCoverSearch';

export function CoverPanel({cover, busy, tools}: {cover: CoverSearch; busy: boolean; tools?: ReactNode}) {
  const [open, setOpen] = useState(false);
  const [ways, setWays] = useState(false);
  const [urlOpen, setUrlOpen] = useState(false);
  const [url, setUrl] = useState('');
  const file = useRef<HTMLInputElement>(null);
  const many = cover.candidates.length > 1;
  const applyUrl = () => {
    if (!url.trim()) return;
    void cover.coverFromUrl(url);
    setUrl('');
  };
  const way = (run: () => void) => () => { setWays(false); run(); };
  return (
    <section className="cover-search">
      <div className="cover-bar">
        <span className={`cover-status${busy ? ' is-busy' : ''}`} role="status">{busy ? SpinIco : null}{cover.coverStatus}</span>
        <button type="button" className="cover-bar-btn" aria-expanded={ways} onClick={() => setWays(!ways)}>换封面<Chevron open={ways}/></button>
        {tools}
      </div>
      <Collapse open={ways}><div className="cover-ways">
        <button type="button" disabled={busy} onClick={way(() => cover.findCover())}>自动查找</button>
        <button type="button" disabled={busy} onClick={way(() => file.current?.click())}>上传图片</button>
        <button type="button" disabled={busy} onClick={e =>
          revealInput(e.currentTarget.form!, '.cover-url input', way(() => setUrlOpen(true)))}>从网址</button>
      </div></Collapse>
      <input ref={file} type="file" accept="image/*,.heic,.heif" hidden
        onChange={e => {const f = e.target.files?.[0]; e.target.value = ''; if (f) void cover.uploadCover(f);}}/>
      <Collapse open={urlOpen}><div className="cover-url">
        <input type="url" inputMode="url" autoComplete="off" aria-label="封面图片地址"
          placeholder="粘贴封面图片地址（专辑页右键封面 → 复制图片地址）"
          value={url} onChange={e => setUrl(e.target.value)}
          onKeyDown={e => { if (isPlainEnter(e)) { e.preventDefault(); applyUrl(); setUrlOpen(false); } }}/>
        <button type="button" disabled={busy || !url.trim()} onClick={() => { applyUrl(); setUrlOpen(false); }}>使用</button>
        <button type="button" className="quiet" onClick={() => { setUrlOpen(false); setUrl(''); }}>取消</button>
      </div></Collapse>
      {cover.candidates.length ? <>
        {many ? <button type="button" className="cover-deck" aria-expanded={open} onClick={() => setOpen(!open)}>
          <span className="cover-deck-stack" aria-hidden="true">
            {cover.candidates.slice(0, 5).map(c => <img key={c.token} src={c.thumbnail} alt=""/>)}</span>
          <span>{open ? '收起候选' : `${cover.candidates.length} 张候选，点开选择`}</span>
          <Chevron open={open}/>
        </button> : null}
        <Collapse open={open || !many}>
        <ul className="cover-list" aria-label="封面候选">
          {cover.candidates.map(c => <li key={c.token}><CoverPick c={c} cover={cover}/></li>)}
        </ul></Collapse>
      </> : null}
    </section>
  );
}

// 候选行：点缩略图放大（同查询页的 useArtExpand），点行其余部分「使用」
function CoverPick({c, cover}: {c: CoverSearch['candidates'][number]; cover: CoverSearch}) {
  const x = useArtExpand<HTMLButtonElement>('.cover-pick-text,.cover-pick-use');
  return <button type="button" ref={x.head} className={'cover-pick' + (x.big ? ' is-big' : '')}
    onClick={e => { if (!(e.target as Element).closest('.rcc-art-zoom')) cover.chooseCover(c.token, cover.coverKey()); }}>
    <img className="rcc-art-zoom" ref={x.art} src={c.thumbnail} alt="" onClick={x.toggle}
         onError={() => cover.setCandidates(list => dropCandidate(list, c.token))}/>
    <span className="rcc-break" aria-hidden="true"/>
    <span className="cover-pick-text"><b>{c.title}</b><small>{[c.artist, c.year].filter(Boolean).join(' · ')}{c.provider ? <em className="cover-src">{c.provider}</em> : null}</small></span>
    <em className="cover-pick-use">使用</em>
  </button>;
}
