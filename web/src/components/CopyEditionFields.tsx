// 这张副本的实物侧标：资料库无法推断，由用户选。所有地区都可以选；
// 日版（地区含 JP）必须明确选，其他地区默认「无侧标」，少数外版（如俄版）也带侧标，可改。
import {Seg} from './ui/Seg';

export function CopyEditionFields({obi, japan, onChange}: {
  /** 当前生效的侧标（含外版默认的「无侧标」）；未定为空，两段都不高亮 */
  obi: string;
  japan: boolean;
  onChange: (change: {obi: string}) => void;
}) {
  return <section className="copy-item form-section" aria-label="实物侧标">
    <div className="copy-item-head">
      <strong>侧标（OBI）</strong>
      <span key={String(japan)}>{japan ? '日版必选' : '外版一般没有，有就改「带侧标」'}</span>
    </div>
    <Seg ariaLabel="侧标状态" options={[
      {value: '带侧标', label: '带侧标'}, {value: '无侧标', label: '无侧标'},
    ]} value={obi} onValue={value => onChange({obi: value})}/>
  </section>;
}
