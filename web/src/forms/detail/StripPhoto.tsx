// 详情页照片条的一张：图从 core/photo-blobs 取（与「保存实物照片」预取同一份下载，每张原图只下一次，2026-12-09）。
// 读到之前只显示底色格子，读到后淡入；链接仍指向原地址，灯箱从格子里的图打开，读到前点按不跳走。
import {useEffect, useState} from 'react';
import {photoObjectUrl} from '../../core/photo-blobs';

export function StripPhoto({src, alt}: {src: string; alt: string}) {
  const [url, setUrl] = useState('');
  useEffect(() => {
    let alive = true;
    setUrl('');
    photoObjectUrl(src).then(u => { if (alive) setUrl(u); }, () => { if (alive) setUrl(src); });   // 读失败退回原地址，交给浏览器
    return () => { alive = false; };
  }, [src]);
  return <a href={src} target="_blank" rel="noopener" onClick={url ? undefined : e => e.preventDefault()}>
    {url ? <img src={url} alt={alt} className="strip-photo"/> : null}
  </a>;
}
