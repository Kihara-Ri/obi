// 设置 · 数据 · 备份概览卡：专辑数、服务器快照、状态标签与主操作「下载完整备份」（zip，含照片与封面，D-026）。
// 备份范围（有什么 / 没有什么）收成一行小字，点「备份里有什么」展开清单。
import {useState} from 'react';
import {useLedger} from '../../state/AppContext';
import {DownloadButton} from '../../components/DownloadButton';
import {Chevron} from '../../components/ui/Chevron';
import {Collapse} from '../../components/ui/Collapse';
import {isLocalSite} from '../../core/backend';

export function BackupSection() {
  const {state} = useLedger();
  const [scope, setScope] = useState(false);
  const backup = state.service?.backup;
  const albums = state.records.filter(r => r.status !== 'trash').length;
  const ok = !!backup?.last && !backup.error;
  // 本机模式（浏览器 / 安卓应用）没有服务器快照，也没有可单独复制的数据目录
  const local = isLocalSite();
  const pill = local ? {cls: 'is-warn', text: '只在这台设备上'} : ok ? {cls: 'is-on', text: '每日自动快照'} : {cls: 'is-warn', text: '还没有自动备份'};

  return <section className="data-hero" aria-label="备份">
    <div className="data-hero-top">
      <div>
        <p className="data-hero-num"><b>{albums}</b> 张专辑</p>
        <p className="data-hero-sub">{local ? '没有自动快照，请定期下载备份另存' : backup?.last
          ? `服务器快照 ${backup.count ?? 0} 份 · 最近 ${backup.last}` : `服务器快照 ${backup?.count ?? 0} 份`}</p>
      </div>
      <span className={`sg-pill ${pill.cls}`} role="status">{pill.text}</span>
    </div>
    {backup?.error ? <p className="error" role="alert">{backup.error}</p> : null}
    <DownloadButton path="backup" fileName="obi-backup.zip" className="primary data-hero-cta">下载完整备份</DownloadButton>
    <button type="button" className="data-hero-scope" aria-expanded={scope} onClick={() => setScope(!scope)}>
      .zip，含全部照片，可能几百 MB · 备份里有什么<Chevron open={scope}/></button>
    <Collapse open={scope}>
      <div className="data-scope">
        <div><h4>备份里有</h4><ul>
          <li>专辑、发行资料与上架记录</li><li>包裹与交易记录</li><li>实物照片、封面（含自己上传的）</li><li>数字实体文件</li></ul></div>
        <div><h4>备份里没有</h4><ul>
          <li>登录凭据与模型授权</li><li>插件程序（在设置里重新安装）</li></ul></div>
      </div>
    </Collapse>
  </section>;
}
