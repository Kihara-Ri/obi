"""测试用的完整副本：补齐保存必填口径（server/record_requirements.py）里还缺的项，已有的值一律保留。

只给那些测别的东西（核对、照片、渠道图标…）却经过 /api/records 新建 / 编辑的用例用；
测必填口径本身的用例（tests/test_record_requirements.py）直接写缺项数据。
"""
from server.inventory.record_requirements import copy_region, packaging_known, physical_medium, release_settled

PURCHASE = {'price': '1000', 'currency': 'JPY', 'date': '2026-12-01', 'location': '示例店'}


def complete(record, *, purchase=True):
    out = dict(record)
    info = dict(out.get('releaseInfo') or {})
    if not release_settled(info): info['manualRelease'] = '1'
    if not physical_medium(info): info['format'] = 'CD'
    if not copy_region(info): info['countryOverride'] = 'JP'
    out['releaseInfo'] = info
    if not packaging_known(out): out['version'] = '标准塑料盒'
    if out.get('obi') not in ('带侧标', '无侧标'): out['obi'] = '无侧标'
    if purchase:
        for key, value in PURCHASE.items():
            if str(out.get(key) or '').strip() == '': out[key] = value
    return out


def metadata_fill(row):
    """编辑资料时要一起带上的补齐字段（只含被补的资料项）；旧记录缺项时编辑要补齐。"""
    done = complete(row, purchase=False)
    return {k: done[k] for k in ('releaseInfo', 'version', 'obi') if done.get(k) != row.get(k)}
