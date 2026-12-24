"""按需加载插件与管理运行时生命周期。"""
import fcntl
import importlib.util
import importlib
import sys
import threading
from uuid import uuid4
from domain import ValidationError, ConflictError
from server.catalog.catalog_art import ArtClient


class RuntimeFacade:
    def __init__(self, manager):
        self.manager = manager
        self.art = ArtClient()
        self.wake = threading.Event()

    def index(self):
        return self.manager.store.twin_index() | {'configured':bool(self.manager.vision is not None and self.manager.vision.public_config().get('configured')), 'skill':self.manager.status().get('version') or ''}

    def start(self): self.manager.start()
    def stop(self): self.manager.stop()

    def __getattr__(self, name):
        def call(*args, **kwargs):
            with self.manager.locked():
                service = self.manager.service()
                try: return getattr(service, name)(*args, **kwargs)
                except service._host_errors.ConflictError as exc: raise ConflictError(str(exc)) from None
                except service._host_errors.ValidationError as exc: raise ValidationError(str(exc)) from None
        return call


class EngineRuntime:
    def service(self):
        installed = self._installed()
        if not installed: raise ValidationError('请先在设置中安装 Album Engine')
        if self._runtime is not None: return self._runtime
        root, manifest = installed
        namespace = '_obi_album_engine_' + uuid4().hex
        try:
            source = root / manifest['runtime']
            spec = importlib.util.spec_from_file_location(namespace, source / '__init__.py', submodule_search_locations=[str(source)])
            module = importlib.util.module_from_spec(spec)
            sys.modules[namespace] = module
            spec.loader.exec_module(module)
            worker = importlib.import_module(namespace + '.worker')
            errors = importlib.import_module(namespace + '.errors')
            from server.album_engine_adapter import TaskAdapter, VisionAdapter, CatalogAdapter
            runtime = worker.DigitalTwinService(TaskAdapter(self.store, errors=errors), VisionAdapter(self.vision, errors=errors), CatalogAdapter(self.mb, errors=errors))
            runtime._host_errors = errors
            self._runtime, self._namespace = runtime, namespace
            self.facade.wake = runtime.wake
            if self._started: runtime.start()
            return runtime
        except Exception as exc:
            self._runtime = None
            self._namespace = None
            for key in list(sys.modules):
                if key == namespace or key.startswith(namespace + '.'): sys.modules.pop(key, None)
            self._error = 'Album Engine 运行库无法载入，请重新安装'
            raise ValidationError(self._error) from exc

    def start(self):
        if self._started: return
        with self.locked():
            handle = (self.folder.parent / '.album-engine-owner.lock').open('a+b')
            try:
                fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                # Another live application owns recovery for this data folder.
                handle.close()
            else:
                try: self.store.interrupt_twin_tasks_on_startup()
                except Exception:
                    handle.close()
                    raise
                self._lifecycle_handle = handle
            self._started = True
        # Starting the host never imports or starts generation implicitly.

    def _unload(self):
        if self._runtime is not None: self._runtime.stop()
        self._runtime = None
        if self._namespace:
            for key in list(sys.modules):
                if key == self._namespace or key.startswith(self._namespace + '.'): sys.modules.pop(key, None)
        self._namespace = None

    def stop(self):
        self._started = False
        try: self._unload()
        finally:
            if self._lifecycle_handle is not None:
                self._lifecycle_handle.close()
                self._lifecycle_handle = None
