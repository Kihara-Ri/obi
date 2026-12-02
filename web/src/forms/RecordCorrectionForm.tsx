// 纠正副本上的文字，保留打开表单时的副本版本，用于发现并发编辑。见 D-059。
import {useEffect, useState, type FormEvent} from 'react';
import {api} from '../core/api';
import type {RecordCorrectionSave} from '../core/record-metadata';
import {useApp, type AppCtx} from '../state/AppContext';
import type {AlbumRecord} from '../types';
import {FocusField} from './FocusField';
import {FormMessage} from './form-feedback';
import {useFormSubmit} from './shared';

export function openRecordCorrectionForm(app: AppCtx, record: AlbumRecord) {
  app.openDrawer({title: '更正标题和版号', asForm: true, initialFocus: 'close',
    back: {label: '返回管理', run: () => {app.backDrawer();}},
    content: <RecordCorrectionForm record={record}/>});
}

function RecordCorrectionForm({record}: {record: AlbumRecord}) {
  const app = useApp();
  const originalNumber = record.releaseInfo?.catalogNumber ?? '';
  const [title, setTitle] = useState(record.title);
  const [catalogNumber, setCatalogNumber] = useState(originalNumber);
  const {error, saving, run, setError} = useFormSubmit();
  const changeTitle = title !== record.title && title.trim() !== record.title;
  const changeNumber = catalogNumber !== originalNumber && catalogNumber.trim() !== originalNumber;
  const edited = changeTitle || changeNumber;
  useEffect(() => {app.setDrawerDirty(edited);}, [app.setDrawerDirty, edited]);

  const submit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (saving || !edited) return;
    if (!title.trim()) return setError('请填写专辑名');
    const patch = {id: record.id, revision: record.revision,
      ...(changeTitle ? {title: title.trim()} : {}),
      ...(changeNumber ? {catalogNumber: catalogNumber.trim()} : {})};
    void run(app, async () => {
      app.applyRecordMetadata(await api<RecordCorrectionSave>('records/correction', patch));
    }, '副本资料已更正', {backOnSave: true, refresh: false});
  };

  return <form id="record-correction-form" onSubmit={submit} noValidate>
    <div className="drawer-body">
      <div className="form-section">
        <FocusField label="专辑名" name="correction-title" required value={title} onValue={setTitle}/>
      </div>
      <div className="form-section">
        <FocusField label="唱片编号" name="correction-number" value={catalogNumber} onValue={setCatalogNumber}/>
      </div>
    </div>
    <div className="drawer-footer">
      <FormMessage error={error}/>
      <button type="button" onClick={() => app.backDrawer()}>取消</button>
      <button type="submit" className="primary" disabled={!edited || saving} aria-busy={saving}>保存</button>
    </div>
  </form>;
}
