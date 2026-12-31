// 这张副本的实物侧标：资料库无法推断，由用户选。所有地区都可以选；
// 日版（地区含 JP）必须明确选，其他地区默认「无侧标」，少数外版（如俄版）也带侧标，可改。
// 在「这一张」里是一行：没选时展开两段按钮，选定后收起只显示当前值。
import {CopyField} from './CopyField/CopyField';
import {Seg} from './ui/Seg';

export function CopyEditionFields({obi, japan, onChange}: {
  /** 当前生效的侧标（含外版默认的「无侧标」）；未定为空，两段都不高亮 */
  obi: string;
  japan: boolean;
  onChange: (change: {obi: string}) => void;
}) {
  return <CopyField label="侧标（OBI）" hint={japan ? '日本发行必选' : '其他地区如有侧标，选「带侧标」'} value={obi}>
    <Seg ariaLabel="侧标状态" options={[
      {value: '带侧标', label: '带侧标'}, {value: '无侧标', label: '无侧标'},
      ...(japan ? [{value: '原无侧标', label: '原无侧标'}] : []),
    ]} value={obi} onValue={value => onChange({obi: value})}/>
  </CopyField>;
}
