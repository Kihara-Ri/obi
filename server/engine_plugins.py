"""插件安装、卸载、版本状态与模型快照。"""
from contextlib import contextmanager
import fcntl
import hashlib
import json
from pathlib import Path
import shutil
import tempfile
import threading
from uuid import uuid4
from domain import ValidationError, ConflictError
from .engine_manifest import VERSION, DIGEST, PREFIX, safe_name, validate_manifest, validate_contract_files, extract_archive
from .engine_runtime import EngineRuntime, RuntimeFacade


class PluginManager(EngineRuntime):
    def __init__(self, store, vision, mb, catalog_dir=None):
        self.store, self.vision, self.mb = store, vision, mb
        self.catalog_dir = Path(catalog_dir or Path(__file__).resolve().parents[1] / 'plugins/album-engine')
        self.folder = store.path.parent / 'plugins/album-engine'
        self._lock = threading.RLock()
        self._runtime = None
        self._namespace = None
        self._started = False
        self._lifecycle_handle = None
        self._error = ''
        self.facade = RuntimeFacade(self)
        self.store.model_snapshot_provider = self.model_snapshot

    @contextmanager
    def locked(self):
        with self._lock:
            self.folder.parent.mkdir(parents=True, exist_ok=True)
            with (self.folder.parent / '.album-engine.lock').open('a+b') as handle:
                fcntl.flock(handle, fcntl.LOCK_EX)
                try: yield
                finally: fcntl.flock(handle, fcntl.LOCK_UN)

    def _catalog(self):
        try:
            data = json.loads((self.catalog_dir / 'catalog.json').read_text())
            item = data.get('album-engine', data)
            if isinstance(item.get('versions'), list): item = item['versions'][-1]
            version = item.get('version') or item.get('availableVersion')
            package = item.get('file') or item.get('archive') or f'album-engine-plugin-{version}.zip'
            digest = item.get('sha256')
            if not isinstance(version,str) or not VERSION.fullmatch(version) or not safe_name(package) or '/' in package or not isinstance(digest,str) or not DIGEST.fullmatch(digest): raise ValueError()
            path = self.catalog_dir / package
            if not path.is_file(): raise ValueError()
            return version, path, digest
        except (OSError, ValueError, TypeError, AttributeError):
            return None

    def _installed(self, state=None):
        state = state or self.store.plugin_state()
        version = state.get('version')
        if not version: return None
        if not isinstance(version,str) or not VERSION.fullmatch(version): raise ValidationError('已安装插件版本无效')
        root = self.folder / version
        try:
            if root.is_symlink(): raise ValueError('symlink')
            manifest = validate_manifest(json.loads((root / 'manifest.json').read_text()))
            if manifest['version'] != version: raise ValueError('version')
            for name, digest in manifest['sha256'].items():
                path = root / name
                if path.is_symlink() or not path.resolve().is_relative_to(root.resolve()) or not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != digest: raise ValueError('checksum')
            validate_contract_files(root, manifest)
            return root, manifest
        except (OSError, ValueError, TypeError): raise ValidationError('已安装 Album Engine 文件损坏，请重新安装') from None

    def status(self):
        state = self.store.plugin_state()
        catalog = self._catalog()
        installed = None
        error = self._error
        try: installed = self._installed(state)
        except ValidationError as exc: error = str(exc)
        manifest = installed[1] if installed else {}
        return {'installed':bool(installed), 'available':bool(catalog), 'version':manifest.get('version'),
                'availableVersion':catalog[0] if catalog else None, 'revision':state['revision'],
                'entryUrl':PREFIX + manifest['version'] + '/' + manifest['browserEntry'] if installed else None,
                'styleUrl':PREFIX + manifest['version'] + '/' + manifest['style'] if installed else None,
                'modelBaseUrl':PREFIX + manifest['version'] + '/' + manifest['models'] + '/' if installed else None,
                'busy':self.store.twin_busy(), 'error':error or None}

    def install(self, expected_revision=None):
        with self.locked():
            state = self.store.plugin_state()
            self.store.check_plugin_revision(state, expected_revision)
            catalog = self._catalog()
            if not catalog: raise ValidationError('没有可安装的 Album Engine 软件包')
            version, archive, digest = catalog
            if hashlib.sha256(archive.read_bytes()).hexdigest() != digest: raise ValidationError('Album Engine 安装包校验失败')
            if state.get('version') == version:
                try:
                    if self._installed(state): return self.status()
                except ValidationError: pass
            if self.store.twin_busy(): raise ConflictError('数字实体任务正在排队或生成，请等待完成后再更改插件')
            if state.get('version') and state['version'] != version:
                self.pin_published_models()
            self.folder.mkdir(parents=True, exist_ok=True)
            stage = Path(tempfile.mkdtemp(prefix='.staging-', dir=self.folder))
            target = self.folder / version
            previous = None
            try:
                manifest = extract_archive(archive, stage)
                if manifest['version'] != version: raise ValidationError('Album Engine 软件包版本与目录不匹配')
                base = manifest['models'] + '/'
                self.store.pin_published_twin_models({'version':version, 'modelSet':manifest['modelSet'],
                    'files':{name[len(base):]:stage / name for name in manifest['sha256'] if name.startswith(base)}})
                if target.exists():
                    previous = self.folder / ('.previous-' + uuid4().hex)
                    target.replace(previous)
                stage.replace(target)
                try: self.store.change_plugin_state(version, expected_revision=state['revision'])
                except Exception:
                    shutil.rmtree(target)
                    if previous: previous.replace(target)
                    raise
                self._unload()
                self._error = ''
                if previous: shutil.rmtree(previous)
            finally:
                if stage.exists(): shutil.rmtree(stage)
            return self.status()

    def uninstall(self, expected_revision=None):
        with self.locked():
            state = self.store.plugin_state()
            self.store.check_plugin_revision(state, expected_revision)
            if self.store.twin_busy(): raise ConflictError('数字实体任务正在排队或生成，请等待完成后再卸载')
            if not state.get('version'): return self.status()
            try: self.pin_published_models()
            except ValidationError:
                # A broken executable installation may be removed once every
                # published job already owns its durable model snapshot.
                if not self.store.published_twins_have_models(): raise
            self._unload()
            self.store.change_plugin_state(None, expected_revision=state['revision'])
            # This directory contains executable package files only. Entity and
            # model assets are owned by Store in sibling user-data directories.
            if self.folder.exists(): shutil.rmtree(self.folder)
            self._error = ''
            return self.status()

    def model_snapshot(self):
        installed = self._installed()
        if not installed: raise ValidationError('请先安装 Album Engine')
        root, manifest = installed
        base = manifest['models'] + '/'
        return {'version':manifest['version'], 'modelSet':manifest['modelSet'],
                'files':{name[len(base):]:root / name for name in manifest['sha256'] if name.startswith(base)}}

    def pin_published_models(self):
        if not self._installed(): return
        snapshot = self.model_snapshot()
        self.store.pin_published_twin_models(snapshot)

    def asset_digest(self, name):
        """清单里登记的 sha256：同一版本的资源内容固定，直接当强 ETag 用，不必每次请求再哈希。"""
        installed = self._installed()
        return installed[1]['sha256'].get(name) if installed else None

    def asset(self, name, version=None):
        if not safe_name(name): raise ValidationError('插件资源地址无效')
        installed = self._installed()
        if not installed: raise ValidationError('Album Engine 尚未安装')
        root, manifest = installed
        if version is not None and version != manifest['version']:
            raise ValidationError('插件版本已变化，请刷新页面')
        # Python and installation metadata are never exposed over HTTP.
        if name not in manifest['sha256'] or not (name.startswith('browser/') or name.startswith(manifest['models'] + '/')):
            raise ValidationError('插件资源不存在')
        return root / name
