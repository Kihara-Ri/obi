"""照片、封面、模型资产与插件。"""
import base64
import mimetypes
import re
from .http_params import query
from .write_control import WRITE_LOCK
from contextlib import closing
from domain import ValidationError, clean_medium
from urllib.parse import urlsplit


def api_photo(h, svc):
    """实物照片 /api/photo/<32位hex记录id>/<序号>；序号按文件名排序取第一个扩展名匹配。"""
    parts = urlsplit(h.path).path.split('/')
    ok = (len(parts) == 5 and len(parts[3]) == 32
          and all(c in '0123456789abcdef' for c in parts[3]) and parts[4].isdigit())
    expected = query(h).get('photoRevision')
    if expected is not None and ok:
        if not expected.isdigit(): raise ValidationError('照片版本无效')
        with WRITE_LOCK, closing(svc.store.connect()) as db:
            record = svc.store.get(db, 'records', parts[3])
            if int(expected) != record.get('photoRevision', 0): raise ValidationError('照片已变更，请重新打开')
            files = sorted((svc.store.photos_dir / parts[3]).glob(parts[4] + '.*'))
            if not files: return h.send({'error': '照片不存在'}, 404)
            raw = files[0].read_bytes()
        # 带版本号的地址内容固定（照片一换 photoRevision 就变），可长缓存：详情缩略图、灯箱大图、
        # 保存预取共用同一地址，打开大图不再整张重下（2026-11-19）
        return h.send(raw, mime=mimetypes.guess_type(files[0])[0] or 'image/jpeg', cache='private, max-age=31536000, immutable')
    folder = svc.store.photos_dir / parts[3] if ok else None
    files = sorted(folder.glob(parts[4] + '.*')) if folder and folder.exists() else []
    if not files: return h.send({'error': '照片不存在'}, 404)
    return h.send(files[0].read_bytes(), mime=mimetypes.guess_type(files[0])[0] or 'image/jpeg')


def api_cover(h, svc):
    """封面文件 /api/cover/<16位内容哈希>.<jpg|png|webp>；内容寻址 → 可 immutable 长缓存。"""
    name = urlsplit(h.path).path.split('/')[-1]
    if not re.fullmatch(r'[0-9a-f]{16}\.(jpg|png|webp)', name):
        return h.send({'error': '封面不存在'}, 404)
    path = svc.store.covers_dir / name
    if not path.is_file(): return h.send({'error': '封面不存在'}, 404)
    mime = {'jpg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp'}[name.rsplit('.', 1)[1]]
    return h.send(path.read_bytes(), mime=mime, cache='private, max-age=31536000, immutable')


def api_covers_search(h, svc, body):
    h.send(svc.covers.search(body.get('title', ''), body.get('artist', ''), body.get('country', 'AUTO'), body.get('releaseId')))


def api_covers_fallback(h, svc, body):
    """版本自己没有封面时的退路：同一张专辑的封面 → 同名 iTunes 数字封面（covers.fallback）。"""
    h.send({'candidate': svc.covers.fallback(body.get('title', ''), body.get('artist', ''), body.get('releaseId'),
                                             clean_medium(body.get('medium')))})


def api_covers_download(h, svc, body):
    result = svc.covers.download(body.get('token'))
    # stash（服务器模式的专辑表单带）：下载后立刻按内容哈希落盘，只回 /api/cover/ 短引用，
    # 保存时不必把整张图再从手机上传一遍。本机模式不带：下载在 net 引擎、账本在 main 引擎，文件系统不共享。
    if body.get('stash') is True:
        result = {**result, 'cover': svc.store.stash_cover({'cover': result['cover']})['cover']}
    h.send(result)


def catalog_art(svc):
    return getattr(svc, 'catalog_art', None) or twins(svc).art


_FRONT_MEMO = {}   # MB 发行版 id → 响应；入库自动配封面会再取一次，不必重复下载


def api_release_front_cover(h, svc):
    """Use ONLY the front of the confirmed MB release, not title-matched unrelated editions.
    直接取 /front-1200：CAA 对没有正面图的版本返回 404，省掉先读图集列表再下图的两次串行请求。"""
    from twins import UUID, image_type
    from server.catalog_art import ArtClient, ArtNotFound
    ident = query(h).get('id', '')
    if not isinstance(ident, str) or not UUID.fullmatch(ident):
        raise ValidationError('发行版本编号不正确')
    def reply(out):
        # stash=1（服务器模式的专辑表单）：落盘后只回短引用，保存时不再上传整张图；
        # 其余调用方与本机模式（net / main 引擎文件系统不共享）仍拿 data URL
        if query(h).get('stash') and out.get('cover'):
            out = {**out, 'cover': svc.store.stash_cover({'cover': out['cover']})['cover']}
        h.send(out)
    hit = _FRONT_MEMO.get(ident)
    if hit: return reply(hit)
    art = catalog_art(svc)
    try:
        if isinstance(art, ArtClient): raw = art.front(ident)
        else:   # 插件提供的图集接口：只有「列表 + 取图」，沿用两步
            images = art.catalog(ident).get('images', [])
            front = next((item for item in images if isinstance(item, dict) and str(item.get('id', '')).isdigit()
                          and 'Front' in item.get('types', [])), None)
            if front is None: return h.send({'cover': '', 'reason': 'no-front'})
            raw = art.image(ident, str(front['id']), preview=True)
    except ArtNotFound:
        return h.send({'cover': '', 'reason': 'no-front'})
    if len(raw) > 2500000: raise ValidationError('这一发行版的封面预览过大，请手动选择封面')
    _, mime = image_type(raw)
    out = {'cover': 'data:' + mime + ';base64,' + base64.b64encode(raw).decode('ascii'),
           'coverSource': {'title': '', 'artist': ''}}
    if isinstance(art, ArtClient):
        if len(_FRONT_MEMO) > 16: _FRONT_MEMO.pop(next(iter(_FRONT_MEMO)))
        _FRONT_MEMO[ident] = out
    reply(out)


def api_engine_plugin(h, svc): h.send(svc.plugins.status())


def api_engine_install(h, svc, body): h.send(svc.plugins.install(body.get('expectedRevision')))


def api_engine_uninstall(h, svc, body): h.send(svc.plugins.uninstall(body.get('expectedRevision')))


def api_engine_asset(h, svc):
    from urllib.parse import unquote
    tail = unquote(urlsplit(h.path).path[len('/api/plugins/album-engine/assets/'):])
    version, separator, name = tail.partition('/')
    if not separator: raise ValidationError('插件资源地址无效')
    path = svc.plugins.asset(name, version=version)
    # 资源地址带插件版本、内容由清单 sha256 固定：之前一律 no-store，每次点 3D 都要重下 Three.js 与数 MB 的 GLB。
    # 现在带强 ETag，一天内直接命中浏览器缓存，过期后 304 重新校验；同版本重装内容不变，不会读到旧文件。
    digest = svc.plugins.asset_digest(name)
    etag = f'"{digest}"' if digest else None
    cache = 'private, max-age=86400'
    if etag and h.headers.get('If-None-Match') == etag: return h.not_modified(etag, cache)
    h.send(path.read_bytes(), mime=mimetypes.guess_type(path.name)[0] or 'application/octet-stream', cache=cache if etag else None, etag=etag)


def api_twin_model_asset(h, svc):
    parts = urlsplit(h.path).path.split('/')
    if len(parts) != 5: raise ValidationError('模型资源地址无效')
    path = svc.store.published_twin_model_asset(parts[3], parts[4])
    h.send(path.read_bytes(), mime=mimetypes.guess_type(parts[4])[0] or 'application/octet-stream', cache='private, max-age=31536000, immutable')


def twins(svc):
    if svc.twins is None: raise ValidationError('数字实体服务未启动，请重启 Obi')
    return svc.twins


def api_twins(h, svc): h.send(twins(svc).index())


def api_twin_accessories(h, svc, body): h.send(twins(svc).update_accessories(body))


def api_twin_disc_calibration(h, svc, body):
    if getattr(svc, 'plugins', None): svc.plugins.service()
    h.send(svc.store.set_twin_disc_calibration(body))


def api_twin_review_asset(h, svc):
    parts = urlsplit(h.path).path.split('/')
    if len(parts) != 5: raise ValidationError('发行资料预览地址无效')
    path = svc.store.review_twin_asset(parts[3], parts[4])
    h.send(path.read_bytes(), mime=mimetypes.guess_type(path.name)[0] or 'image/jpeg', cache='private, max-age=31536000, immutable')


def api_twin_source_preview(h, svc):
    parts = urlsplit(h.path).path.split('/')
    if len(parts) != 5 or not parts[4].isdigit() or len(parts[4]) > 2:
        raise ValidationError('人工选图预览地址无效')
    raw = twins(svc).guided_image(parts[3], int(parts[4]), query(h).get('source'))
    from twins import image_type
    _, mime = image_type(raw)
    h.send(raw, mime=mime, cache='private, max-age=3600')


def api_twin_asset(h, svc):
    parts = urlsplit(h.path).path.split('/')
    if len(parts) != 5: raise ValidationError('数字实体资源地址无效')
    path = svc.store.published_twin_asset(parts[3], parts[4])
    h.send(path.read_bytes(), mime=mimetypes.guess_type(path.name)[0] or 'image/jpeg', cache='private, max-age=31536000, immutable')
