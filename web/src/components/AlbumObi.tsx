// 灯箱封面左侧的侧标（帯）：只在副本明确「带侧标」时由 AlbumFlipCard 叠加。
// 仿日版 CD 侧标的版式：红色顶带竖排艺人、米白纸面竖排明朝体专辑名、底部编号（只用已核对的编号，未核对写年份）和 CD / LP 方框标。
// 颜色贴近这张唱片：顶带取封面里最鲜明的颜色，纸面带封面主色调，暗封面配深色纸（useCoverTone）。
// 质感靠 CSS：纸纹、覆膜高光、绕到盒脊的折痕阴影、投在封面上的影子。示意形制，不是该版本侧标的真实图样。
// 样式见同目录 AlbumObi.css。
import type {CSSProperties} from 'react';
import type {AlbumRecord} from '../types';
import {albumCatalog, albumYear} from '../core/album-back';
import {recordMedium} from '../core/medium';
import {toneVars, useCoverTone} from './useCoverTone';
import './AlbumObi.css';

/** 名字越长字号越小，避免竖排时大半截被省略 */
const lengthClass = (text: string) => text.length > 24 ? ' is-xlong' : text.length > 10 ? ' is-long' : '';

export function AlbumObi({record}: {record: AlbumRecord}) {
  const medium = recordMedium(record.releaseInfo) === 'vinyl' ? 'LP' : 'CD';
  const code = albumCatalog(record);
  const foot = code || albumYear(record);
  const tone = useCoverTone(record.cover);   // 配色取自这张封面；取不到时用默认红白
  // 配色读出来之前先不显示，读完淡入，避免先闪一下默认红色
  return <span className={'album-obi' + (tone?.dark ? ' is-dark' : '') + (tone === undefined ? ' is-toning' : '')} aria-hidden="true"
    style={toneVars(tone) as CSSProperties | undefined}>
    <span className="album-obi-head">
      <span className={'album-obi-artist' + lengthClass(record.artist)}>{record.artist}</span>
    </span>
    <span className="album-obi-body">
      <span className={'album-obi-title' + lengthClass(record.title)}>{record.title}</span>
    </span>
    <span className="album-obi-foot">
      {foot ? <span className={'album-obi-code' + (code ? ' is-code' : '')}>{foot}</span> : null}
      <span className="album-obi-mark">{medium}</span>
    </span>
  </span>;
}
