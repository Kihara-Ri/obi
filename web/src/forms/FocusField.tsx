// 专辑名、艺人这类必须打字的重点字段：普通文本框，手机抽屉里同样就地输入（键盘与对齐由 Drawer 的 useInPlaceFields 负责，
// 2026-12-07 用户定案取消聚焦输入层）。保留这个名字，调用方不用改。
import {Field} from './fields';

export function FocusField({label, name, value, onValue, required, placeholder}: {
  label: string; name: string; value: string; onValue: (v: string) => void; required?: boolean; placeholder?: string;
}) {
  return <Field label={label} name={name} required={required} autoComplete="off" placeholder={placeholder} value={value}
                onChange={e => onValue(e.target.value)}/>;
}
