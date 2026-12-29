// 设置 · 数据：顶部备份概览卡（状态 + 下载完整备份），下面三组列表——导出表格（只读 CSV）、
// 记录（回收站、最近操作，点开在原地展开）、恢复（危险操作单独一组，红色）。
import {useLedger} from '../../state/AppContext';
import {auditVia} from '../../core/audit-via';
import {SettingsGroup, SettingsRow, SI} from '../../components/SettingsList';
import {BackupSection} from './BackupSection';
import {ExportSection} from './ExportSection';
import {RestoreRow} from './RestoreRow';
import './DataSettings.css';
import {momentText} from '../../core/format';

export function DataSettings() {
  const {state} = useLedger();
  const trash = state.records.filter(r => r.status === 'trash').length;
  const recent = state.audit.slice(-10).reverse();
  return <>
    <BackupSection/>
    <ExportSection/>
    <SettingsGroup label="记录">
      <SettingsRow icon={SI.trash} title="回收站" href="#trash" value={trash ? `${trash} 张` : '空'}/>
      {recent.length ? <SettingsRow icon={SI.history} title="最近操作" value={`${recent.length} 条`}>
        <ol className="data-audit">{recent.map((a, i) => <li key={i}><time>{momentText(a.at)}</time>{a.action}{viaTag(a.data)}</li>)}</ol>
      </SettingsRow> : <SettingsRow icon={SI.history} title="最近操作" value="暂无"/>}
    </SettingsGroup>
    <RestoreRow/>
  </>;
}

function viaTag(data: string | undefined) {
  const via = auditVia(data);
  return via ? <small className="data-audit-via">{via}</small> : null;
}
