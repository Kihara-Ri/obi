// 上架文案（详情的二级页）与它在专辑详情里的入口行。文案由 Agent 经 MCP 按副本保存，这里只看和复制；没有文案不显示入口。
// 复制内容 = 标题 + 空行 + 正文（闲鱼只有一个描述框，标题即第一行）。
import {listingLines} from '../../core/listing-lines';
import {Collapse} from '../../components/ui/Collapse';
import {DetailSection} from './DetailSection';
import {CopyButton} from '../../components/CopyButton';
import {ModuleIcon} from '../../components/moduleIcons';
import {NavRow} from '../../components/ui/NavRow';
import {useApp} from '../../state/AppContext';
import type {AppCtx} from '../../state/AppContext';
import type {AlbumRecord} from '../../types';
import './ListingCopyPage.css';

export function openListingCopyPage(app: AppCtx, id: string) {
  app.openDrawer({title: '上架文案', content: <ListingCopyBody id={id}/>,
    footer: <ListingFooter id={id}/>,
    back: {label: '返回专辑详情', run: () => { app.backDrawer(); }}});
}

function ListingFooter({id}: {id: string}) {
  const copy = useApp().rec(id)?.salesCopy;
  return copy ? <CopyButton variant="primary" label="复制文案"
    text={copy.title + '\n\n' + listingLines(copy.body).join('\n')}/> : null;
}

function ListingCopyBody({id}: {id: string}) {
  const copy = useApp().rec(id)?.salesCopy;
  if (!copy) return null;
  const lines = listingLines(copy.body);
  return <div className="listing-copy">
    <Collapse open={!!copy.needsReview}>
      <p className="listing-copy-review">资料或照片改过，发布前请复核</p>
    </Collapse>
    <div className="detail-page">
      <DetailSection icon={<ModuleIcon name="tag" size={16}/>} title="标题"
        action={<CopyButton variant="section" label="复制标题" text={copy.title}/>}>
        <p className="listing-copy-title">{copy.title}</p>
      </DetailSection>
      <DetailSection icon={<ModuleIcon name="list" size={16}/>} title="正文"
        action={<CopyButton variant="section" label="复制正文" text={lines.join('\n')}/>}>
        {lines.map((line, i) => <p className="listing-copy-line" key={i}>{line}</p>)}
      </DetailSection>
    </div>
  </div>;
}

export function ListingCopyEntry({r}: {r: AlbumRecord}) {
  const app = useApp();
  if (!app.modules.trading || !r.salesCopy) return null;
  return <NavRow icon={<ModuleIcon name="tag" size={20}/>} title="上架文案" value={r.salesCopy.needsReview ? '待复核' : undefined}
    onClick={() => openListingCopyPage(app, r.id)}/>;
}
