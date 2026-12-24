"""插件清单、资源与压缩包校验。"""
import hashlib
import json
from pathlib import PurePosixPath
import re
import stat
import zipfile
from domain import ValidationError


VERSION = re.compile(r'^[0-9]+\.[0-9]+\.[0-9]+$')
DIGEST = re.compile(r'^[0-9a-f]{64}$')
PREFIX = '/api/plugins/album-engine/assets/'


def safe_name(value):
    if not isinstance(value, str) or not value or '\\' in value or any(ord(char) < 32 for char in value) or re.match(r'^[A-Za-z]:', value): return False
    path = PurePosixPath(value)
    return not path.is_absolute() and all(p not in ('', '.', '..') for p in value.split('/'))


def validate_manifest(value):
    if not isinstance(value, dict) or value.get('id') != 'album-engine' or (type(value.get('pluginProtocol')) is not int or value.get('pluginProtocol') != 1):
        raise ValidationError('Album Engine 插件协议不兼容')
    if not isinstance(value.get('version'), str) or not VERSION.fullmatch(value['version']):
        raise ValidationError('Album Engine 版本无效')
    if value.get('schemaVersion') != 2 or (type(value.get('rigVersion')) is not int or value.get('rigVersion') != 1) or value.get('modelSet') != 'album-rig-1':
        raise ValidationError('Album Engine 模型或文档协议不兼容')
    for key, expected in {'browserEntry':'browser/plugin.js', 'style':'browser/style.css', 'runtime':'runtime/album_engine', 'models':'models/packaging'}.items():
        if value.get(key) != expected: raise ValidationError('Album Engine 插件入口无效')
    hashes = value.get('sha256')
    if not isinstance(hashes, dict) or not hashes or any(not safe_name(k) or not isinstance(v,str) or not DIGEST.fullmatch(v) for k,v in hashes.items()):
        raise ValidationError('Album Engine 文件校验清单无效')
    required = [value['browserEntry'], value['style'], value['runtime'] + '/__init__.py', value['runtime'] + '/worker.py', value['runtime'] + '/runtime-manifest.json', value['models'] + '/manifest.json']
    if any(name not in hashes for name in required): raise ValidationError('Album Engine 插件文件不完整')
    return value


def validate_contract_files(root, manifest):
    runtime = json.loads((root / manifest['runtime'] / 'runtime-manifest.json').read_text())
    if not isinstance(runtime, dict) or any(runtime.get(key) != manifest[key] for key in ('version','modelSet','schemaVersion','rigVersion')):
        raise ValidationError('Album Engine 运行库与插件版本不匹配')
    models = json.loads((root / manifest['models'] / 'manifest.json').read_text())
    if not isinstance(models, dict) or models.get('rigVersion') != manifest['rigVersion'] or not isinstance(models.get('models'), dict) or not models['models']:
        raise ValidationError('Album Engine 模型与插件协议不匹配')
    for name in models['models']:
        if not safe_name(name) or '/' in name or manifest['models'] + '/' + name + '.glb' not in manifest['sha256']:
            raise ValidationError('Album Engine 模型文件不完整')


def extract_archive(archive, stage):
    try:
        with zipfile.ZipFile(archive) as bundle:
            entries = bundle.infolist()
            names = [entry.filename for entry in entries]
            if len(names) != len(set(names)) or len(names) > 10000: raise ValueError('duplicate')
            if sum(item.file_size for item in entries) > 512 * 1024 * 1024: raise ValueError('size')
            for item in entries:
                name = item.filename.rstrip('/')
                mode = item.external_attr >> 16
                if not safe_name(name) or stat.S_ISLNK(mode) or (stat.S_IFMT(mode) not in (0, stat.S_IFREG, stat.S_IFDIR)):
                    raise ValueError('path')
            manifest = validate_manifest(json.loads(bundle.read('manifest.json')))
            files = {e.filename for e in entries if not e.is_dir()}
            if files != set(manifest['sha256']) | {'manifest.json'}: raise ValueError('manifest')
            for name in files:
                raw = bundle.read(name)
                if name != 'manifest.json' and hashlib.sha256(raw).hexdigest() != manifest['sha256'][name]: raise ValueError('checksum')
                target = stage / name
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(raw)
            validate_contract_files(stage, manifest)
            return manifest
    except (zipfile.BadZipFile, KeyError, OSError, ValueError, TypeError):
        raise ValidationError('Album Engine 安装包校验失败') from None
