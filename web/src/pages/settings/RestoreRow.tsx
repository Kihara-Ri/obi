// 设置 · 数据 · 恢复：危险操作单独一组。点整行选备份文件；先认文件（core/backup-file.ts），
// 选错成 CSV 表格或旧 albums.json 时直接说明，不进确认框；认对了进确认抽屉。
import {useFeedback, useNavigation} from '../../state/AppContext';
import {inspectBackup} from '../../core/backup-file';
import {CONFIRM_TITLES, ConfirmForm} from '../../forms/ConfirmForm';
import {SettingsGroup, SettingsRow, SI} from '../../components/SettingsList';

export function RestoreRow() {
  const {toast} = useFeedback();
  const {openDrawer} = useNavigation();
  const onFile = async (file: File) => {
    try {
      const found = await inspectBackup(file);
      if (found.kind === 'wrong') { toast(found.message, 'err'); return; }
      openDrawer({title: CONFIRM_TITLES.restore, asForm: true, compact: true,
        content: <ConfirmForm kind="restore" restoreData={found.ledger} restoreFile={found.kind === 'archive' ? file : undefined}/>});
    } catch (err) {
      toast(err instanceof Error ? err.message : String(err), 'err');
    }
  };
  return <SettingsGroup label="恢复" note="恢复前会自动保存一份当前状态，之后仍可回到现在。">
    <SettingsRow icon={SI.restore} danger title="用备份文件恢复" sub="会替换当前账本和照片"
      file={{accept: '.zip,application/zip,.json,application/json', label: '选择完整备份', onFile: f => void onFile(f)}}/>
  </SettingsGroup>;
}
