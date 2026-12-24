// 设置 · 数据 · 导出表格：把账本导成 CSV 给 Excel / Numbers 查看整理。只出不进，和完整备份是两回事（D-026）；
// 账本页、交易记录页顶栏的导出按钮下载的是同一份文件。每行就是一个下载按钮。
import {useLedger} from '../../state/AppContext';
import {DownloadButton} from '../../components/DownloadButton';
import {SettingsGroup, SI} from '../../components/SettingsList';

const Row = ({path, file, icon, title}: {path: string; file: string; icon: React.ReactNode; title: string}) =>
  <DownloadButton path={path} fileName={file} className="sg-row" ariaLabel={`导出${title}`}>
    <span className="sg-icon tone-gray" aria-hidden="true">{icon}</span>
    <span className="sg-text"><span className="sg-title">{title}</span><span className="sg-sub">{file}</span></span>
    <span className="sg-out" aria-hidden="true">↓</span>
  </DownloadButton>;

export function ExportSection() {
  const app = useLedger();
  return <SettingsGroup label="导出表格" note="表格用于查看和整理，不能用来恢复；要保存或搬迁数据，请用上面的「下载完整备份」。">
    <Row path="export" file="albums.csv" icon={SI.table} title="专辑 CSV"/>
    {app.modules.trading ? <Row path="export?scope=sales" file="sales.csv" icon={SI.receipt} title="交易 CSV"/> : null}
  </SettingsGroup>;
}
