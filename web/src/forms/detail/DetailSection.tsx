// 二级查看页（发行资料 / 管理）的分组卡片：图标 + 标题，右上角放这一组的编辑入口，内容在下面。
import type {ReactNode} from 'react';
import {PenIco} from '../../components/icons';

export function DetailSection({icon, title, edit, action, children}: {
  icon: ReactNode; title: string;
  /** 右上角「编辑」；label 是读屏用的完整名称，如「编辑买入信息」 */
  edit?: {label: string; run: () => void};
  action?: ReactNode;
  children: ReactNode;
}) {
  return <section className="detail-section">
    <header className="detail-section-head">
      <span className="detail-section-ico" aria-hidden="true">{icon}</span>
      <h3>{title}</h3>
      {action}
      {edit ? <button type="button" className="detail-section-edit" aria-label={edit.label} title={edit.label} onClick={edit.run}>
        {PenIco}<span>编辑</span></button> : null}
    </header>
    {children}
  </section>;
}
