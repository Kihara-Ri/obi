"""Evidence required by copy editing, adding, and the catalog verification endpoint."""
from domain import ValidationError, clean_release_info, digital_release, region_code
from twins import UUID, clean_barcode

from server.catalog.catalog_numbers import catalog_number_keys
from server.catalog.local_barcode import local_barcode_candidates
from server.catalog.release_catalog import barcode_twin


IDENTITY_FIELDS = (('musicBrainzReleaseId', ''), ('discogsReleaseId', 'discogs-'),
                   ('deezerId', 'deezer-'), ('itunesId', 'itunes-'), ('ndlBibId', 'ndl-'))
REFERENCE_FIELDS = ('country', 'releaseDate', 'label', 'discCount', 'catalogNumber',
                    'edition', 'packaging', 'regionCandidates', 'alternateReleaseIds')


def release_catalog(svc):
    if svc.releases is None:
        raise ValidationError('发行资料服务未启动，请重启 Obi')
    return svc.releases


def release_identity(info):
    """Catalog identity, whether it describes a physical release or a digital reference."""
    return next((prefix + info[key] for key, prefix in IDENTITY_FIELDS if info.get(key)), '')


def registered_barcodes(info):
    codes = set()
    for raw in [info.get('barcode'), *(info.get('barcodes') or ())]:
        try:
            code = clean_barcode(raw)
        except ValidationError:
            continue  # Some sources also index publisher or retailer labels.
        if code:
            codes.add(code.zfill(14))
    return codes


def _verified_details(svc, barcode, release_id):
    if not isinstance(release_id, str) or not release_id:
        raise ValidationError('请先查询并选择对应的发行版本')
    if release_id.startswith('ndl-'):
        raise ValidationError('国会图书馆（NDL）不登记条码，请核对实物条码或按编号保存')
    if release_id.startswith('itunes-'):
        catalog = release_catalog(svc).itunes
        if not catalog:
            raise ValidationError('iTunes 发行资料来源未启用')
        twin = barcode_twin(barcode)
        if not catalog.has_barcode(release_id, barcode) and not (twin and catalog.has_barcode(release_id, twin)):
            raise ValidationError('iTunes 中该条码不属于当前发行版本，请重新查询并选择正确版本')
        return {'catalogKind': 'digital'}
    if release_id.startswith('discogs-'):
        source = 'Discogs'
    elif release_id.startswith('deezer-'):
        source = 'Deezer'
    elif UUID.fullmatch(release_id):
        source = 'MusicBrainz'
    else:
        raise ValidationError('请先查询并选择对应的发行版本')
    details = release_catalog(svc).release_details(release_id)
    if barcode.zfill(14) not in registered_barcodes(details):
        raise ValidationError(f'{source} 中该条码不属于当前发行版本，请重新查询并选择正确版本')
    return details


def verify_barcode_release(svc, barcode, release_id):
    barcode = clean_barcode(barcode)
    if not barcode:
        raise ValidationError('请输入完整的条形码')
    _verified_details(svc, barcode, release_id)
    return {'barcode': barcode, 'releaseId': release_id, 'valid': True}


def prepare_release_update(svc, incoming, previous):
    """Normalize new evidence before saving. Unchanged legacy values do not require a catalog round trip."""
    info = clean_release_info(incoming)
    edition, old_edition = release_identity(info), release_identity(previous)
    old_code = previous.get('barcode') or ''
    if info['barcode'] != old_code or edition != old_edition:
        info['barcode'] = clean_barcode(info['barcode'])
    code = info['barcode']
    changed = (code, edition) != (old_code, old_edition)
    old_country = previous.get('country') or ''
    if info['regionCandidates'] != (previous.get('regionCandidates') or ''):
        codes = [region_code(code) for code in info['regionCandidates'].split(' / ')] if info['regionCandidates'] else []
        if '' in codes:
            raise ValidationError('请选择有效的发行地区')
        info['regionCandidates'] = ' / '.join(dict.fromkeys(codes))
    if not info['regionCandidates'] and not info['alternateReleaseIds'] and info['country'] != old_country:
        if info['country'] and not region_code(info['country']):
            raise ValidationError('请选择有效的发行地区')
        info['country'] = region_code(info['country'])
    if 'countryOverride' not in incoming and previous.get('countryOverride'):
        info['countryOverride'] = previous['countryOverride']

    confirmed_before = previous.get('barcodeConfirmedByUser') == '1'
    if not changed and confirmed_before:
        if incoming.get('barcodeConfirmedByUser', '1') != '1':
            raise ValidationError('如需取消用户确认，请重新选择发行版')
        info['barcodeConfirmedByUser'] = '1'
    published = None
    if info['barcodeConfirmedByUser']:
        if changed or not confirmed_before:
            saved = local_barcode_candidates(svc.store, code)
            published = next((entry['releaseInfo'] for entry in saved if entry['id'] == edition), None)
            if published is None:
                published = release_catalog(svc).release_details(edition, 'cd')
    elif changed and edition:
        published = (_verified_details(svc, code, edition) if code else
                     release_catalog(svc).release_details(edition))
        if not code:
            if old_code and registered_barcodes(published):
                raise ValidationError('该发行版在资料库中有条码，不能直接清除，请重新选择发行版')
            expected = catalog_number_keys(published.get('catalogNumber'))
            entered = catalog_number_keys(info['catalogNumber'])
            if expected and entered and not expected & entered:
                raise ValidationError('该唱片编号不属于当前发行版本，请重新查询')
    elif changed and info['manualRelease'] != '1' and info['pendingRelease'] != '1':
        raise ValidationError('条码或发行版本已修改，请重新查询并选择，或保存为待核对')

    digital = edition and (digital_release(info) or digital_release(published or {})
                           or edition == old_edition and digital_release(previous))
    if (not changed and edition and not digital and info['country'] and info['country'] != old_country
            and not info['regionCandidates'] and not info['alternateReleaseIds']):
        current = release_catalog(svc).release_details(edition)
        if region_code(current.get('country')) == info['country']:
            published = current
    if digital:
        info['catalogKind'] = 'digital'
        if edition != old_edition:
            for key in REFERENCE_FIELDS:
                info[key] = ''
            if 'media' in info:
                info['media'] = [{**disc, 'format': ''} for disc in info['media']]
        if info['format'] and digital_release({'format': info['format']}):
            info['format'] = ''
    elif edition:
        if info['pendingRelease']:
            raise ValidationError('保存待核对记录前请先取消实体发行版绑定')
        if published is not None and 'country' in published and not info['alternateReleaseIds'] and not info['regionCandidates']:
            info['country'] = region_code(published['country'])

    # A change to the country itself on an existing binding is a legacy client edit.
    # An explicit override field is also usable with unbound or reference-only copies.
    if not info['alternateReleaseIds'] and not info['regionCandidates'] and published is None and info['country'] != old_country:
        if not info['countryOverride']:
            info['countryOverride'] = info['country'] or 'XU'
        info['country'] = old_country if edition else ''
    return info
