"""换绑发行版时，核对副本原有编号、条码与目录是否一致（D-069）。

编号只差大小写、空格或连字符算同一个，并保留实物上的写法。条码须完全一致。
"""
from domain import ValidationError
from .catalog_numbers import catalog_number_keys
from server.inventory.record_requirements import metadata_needs

NAMES = {'catalogNumber': '唱片编号', 'barcode': '条码'}


def _same(key, old, new):
    if old == new:
        return True
    keys = catalog_number_keys(old)
    return key == 'catalogNumber' and bool(keys) and keys == catalog_number_keys(new)


def compare(previous, base, given):
    """返回 (保留实物写法后的发行资料, 冲突说明)。given 是本次已明确提交的字段。"""
    conflicts = []
    for key, name in NAMES.items():
        if not previous.get(key) or key in given:
            continue
        if _same(key, previous[key], base.get(key)):
            base = {**base, key: previous[key]}
        else:
            conflicts.append(f"{name}（{key}）原为 {previous[key]}，所选发行版为 {base.get(key) or '空'}")
    return base, conflicts


def require_settled(conflicts, record):
    """连同还缺的必填项一次说完，免得 Agent 改一处再撞下一处。"""
    if not conflicts:
        return
    needs = metadata_needs(record)
    raise ValidationError('；'.join(conflicts) + '。请核实后在 changes 明确提交实物值'
                          + ('。另外还差：' + '、'.join(needs) if needs else ''))
