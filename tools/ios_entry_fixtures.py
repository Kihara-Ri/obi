"""以服务端和网页的必填规则生成 iOS 新增录入契约样例。"""
from server.inventory.record_requirements import metadata_needs, purchase_needs


def build_record_needs():
    baseline = {
        'title': '示例专辑', 'artist': '示例艺人', 'version': 'Jewel Case', 'packaging': None,
        'obi': '无侧标', 'price': '1000', 'date': '2026-12-11', 'location': '示例店',
        'status': 'domestic',
    }
    bound = {'musicBrainzReleaseId': 'example-release', 'format': 'CD', 'country': 'JP'}
    rows = []

    def case(name, *, info=None, record=None, acquisition=True, circulation=True,
             web_stricter=(), effective_obi=None):
        raw = {**baseline, **(record or {}), 'releaseInfo': bound if info is None else info}
        # RecordForm 在发送正文前才把有效侧标写入，直接用 UI 的原值会误报外版缺侧标。
        normalized = {**raw, 'obi': raw['obi'] if effective_obi is None else effective_obi}
        metadata = metadata_needs(normalized)
        purchase = purchase_needs(normalized)
        web_metadata = metadata + list(web_stricter)
        rows.append({
            'name': name, 'record': raw, 'wireObi': normalized['obi'],
            'modules': {'acquisition': acquisition, 'circulation': circulation},
            'metadata': web_metadata, 'purchase': purchase,
            'needs': web_metadata + (purchase if acquisition else [])
            + (['入库位置'] if circulation and not raw['status'] else []),
            **({'webStricter': True} if web_stricter else {}),
        })

    case('bound')
    case('discogs-bound', info={'discogsReleaseId': '1', 'format': 'CD', 'country': 'US'})
    case('no-identity', info={'format': 'CD', 'country': 'JP'})
    case('manual-official', info={'manualRelease': '1', 'format': 'CD', 'countryOverride': 'JP'})
    case('manual-unofficial', info={'manualRelease': '1', 'unofficial': '1', 'format': 'CD', 'countryOverride': 'JP'})
    case('manual-pending', info={'pendingRelease': '1', 'format': 'CD', 'countryOverride': 'JP'})
    case('pending-ignores-catalog-country', info={'pendingRelease': '1', 'format': 'CD', 'country': 'JP'})
    digital = {'itunesId': '1', 'catalogKind': 'digital', 'format': 'Digital Media', 'country': 'US'}
    case('digital-no-physical-facts', info=digital)
    case('digital-with-physical-facts', info={**digital, 'format': 'CD', 'countryOverride': 'JP'})
    case('missing-medium', info={**bound, 'format': ''})
    case('disc-medium', info={**bound, 'format': '', 'media': [{'format': 'SACD'}]})
    case('unknown-medium', info={**bound, 'format': 'unspecified'})
    case('unknown-country', info={**bound, 'country': 'XU'})
    case('override-unknown', info={**bound, 'countryOverride': 'XU'})
    case('group-regions', info={**bound, 'country': '', 'regionCandidates': 'JP / XU / TW'})
    case('group-with-japan-needs-obi', info={**bound, 'country': '', 'regionCandidates': 'JP / TW'},
         record={'obi': ''})
    case('group-without-japan-defaults-obi', info={**bound, 'country': '', 'regionCandidates': 'US / XE / XU'},
         record={'obi': ''}, effective_obi='无侧标')
    case('japan-needs-obi', record={'obi': ''})
    case('overseas-default-obi', info={**bound, 'country': 'RU'}, record={'obi': ''}, effective_obi='无侧标')
    case('overseas-with-obi', info={**bound, 'country': 'RU'}, record={'obi': '带侧标'})
    case('unknown-region-and-obi', info={**bound, 'country': ''}, record={'obi': ''})
    case('custom-packaging', record={'version': '示例实物包装'})
    case('unknown-packaging', record={'version': '待核对'}, info={**bound, 'packaging': 'Jewel Case'})
    case('unknown-structure', record={'packaging': {'structure': 'unknown'}})
    case('catalog-packaging', record={'version': ''}, info={**bound, 'packaging': 'Jewel Case'})
    case('vinyl-stale-cd-packaging', record={'packaging': {'structure': 'jewel'}},
         info={**bound, 'format': '12" Vinyl'}, web_stricter=['包装'])
    case('vinyl-packaging', record={'version': 'Single Jacket'}, info={**bound, 'format': '12" Vinyl'})
    case('free-purchase', record={'price': '0'})
    case('blank-purchase', record={'price': '  ', 'date': '', 'location': '\t'})
    case('acquisition-disabled', record={'price': '', 'date': '', 'location': ''}, acquisition=False)
    case('circulation-disabled', record={'status': ''}, circulation=False)
    case('all-empty', info={}, record={
        'title': '', 'artist': '', 'version': '', 'obi': '', 'price': '', 'date': '', 'location': '', 'status': '',
    })
    return rows
