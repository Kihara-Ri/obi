// 上架文案（详情的二级页）与它在专辑详情里的入口行。文案由 Agent 经 MCP 按副本保存，这里只看和复制；没有文案不显示入口。
// 复制内容 = 标题 + 空行 + 正文（闲鱼只有一个描述框，标题即第一行）。
import {CopyButton} from '../../components/CopyButton';
import {ModuleIcon} from '../../components/moduleIcons';
import {NavRow} from '../../components/ui/NavRow';
import {useApp} from '../../state/AppContext';
import type {AppCtx} from '../../state/AppContext';
import type {AlbumRecord} from '../../types';
import './ListingCopyPage.css';

export function openListingCopyPage(app: AppCtx, id: string) {
  app.openDrawer({title: '上架文案', content: <ListingCopyBody id={id}/>,
    back: {label: '返回专辑详情', run: () => { app.backDrawer(); }}});
}

function ListingCopyBody({id}: {id: string}) {
  const copy = useApp().rec(id)?.salesCopy;
  if (!copy) return null;
  return <div className="detail-page listing-copy">
    {copy.needsReview ? <p className="listing-copy-review">资料或照片改过，发布前请复核</p> : null}
    <div className="listing-copy-head">
      <h3>{copy.title}</h3>
      <CopyButton text={`${copy.title}\n\n${copy.body}`} label="复制文案"/>
    </div>
    <p className="listing-copy-body">{copy.body}</p>
  </div>;
}

export function ListingCopyEntry({r}: {r: AlbumRecord}) {
  const app = useApp();
  if (!app.modules.trading || !r.salesCopy) return null;
  return <NavRow icon={<ModuleIcon name="tag" size={20}/>} title="上架文案" value={r.salesCopy.needsReview ? '待复核' : undefined}
    onClick={() => openListingCopyPage(app, r.id)}/>;
}
