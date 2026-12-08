// 艺人头像：没有艺人照片来源，用他的专辑封面拼——4 张以上拼 2×2，不足 4 张用第一张，一张都读不到时显示名字首字。
// 读不出来的封面剔除后重新挑，每张图读到后淡入（头像框本身尺寸不变，换图只是图层淡入）。尺寸 / 圆角由调用方的 className 定。
import {useState} from 'react';
import './ArtistAvatar.css';

export function ArtistAvatar({name, covers, className = ''}: {name: string; covers: string[]; className?: string}) {
  const [failed, setFailed] = useState<ReadonlySet<string>>(new Set());
  const ok = [...new Set(covers.filter(Boolean))].filter(c => !failed.has(c));
  const shown = ok.length >= 4 ? ok.slice(0, 4) : ok.slice(0, 1);
  return (
    <span className={`artist-avatar${shown.length === 4 ? ' mosaic' : ''}${className ? ` ${className}` : ''}`} aria-hidden="true">
      {shown.length ? shown.map(c => <img key={c} src={c} alt="" loading="lazy" decoding="async"
        onLoad={e => e.currentTarget.classList.add('is-loaded')}
        onError={() => setFailed(f => new Set(f).add(c))}/>) : <b>{name.slice(0, 1)}</b>}
    </span>
  );
}
