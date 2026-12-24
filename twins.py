"""Host task compatibility and appearance identity; entity rules belong to Album Engine."""
from vendor.album_data import contracts as _engine
from functools import wraps
from domain import ValidationError, ConflictError
from vendor.album_data import prepare_publication as _publish
from vendor.album_data.errors import ValidationError as EngineValidationError


def host_call(function):
    @wraps(function)
    def invoke(*args, **kwargs):
        try: return function(*args, **kwargs)
        except ValidationError: raise
        except EngineValidationError as exc: raise ValidationError(str(exc)) from None
    return invoke


TWIN_KEY = _engine.TWIN_KEY
SKILL_VERSION = _engine.SKILL_VERSION
ID = _engine.ID
ASSET = _engine.ASSET
UUID = _engine.UUID
clean_barcode = host_call(_engine.clean_barcode)
image_type = host_call(_engine.image_type)
clean_disc_calibration = host_call(_engine.clean_disc_calibration)
clean_accessories = host_call(_engine.clean_accessories)
entity_assets = _engine.entity_assets
clean_entity = host_call(_engine.clean_entity)
clean_registry = host_call(_engine.clean_registry)


def _appearance_packaging(value):
    """Empty optional bindings carry no material identity; preserve real maps."""
    if not isinstance(value, dict): return value
    normalized = dict(value)
    for key in ('photos', 'photoRegions'):
        if normalized.get(key) == {}: normalized.pop(key)
    return normalized


def appearance(record):
    keys = ('title', 'artist', 'version', 'pressing', 'obi', 'packaging', 'cover', 'photoCount', 'photoRevision')
    result = {key: record.get(key) for key in keys}
    result['packaging'] = _appearance_packaging(result['packaging'])
    result['releaseInfo'] = {key: record.get('releaseInfo', {}).get(key, '') for key in
                            ('barcode', 'catalogNumber', 'country', 'edition', 'packaging', 'label', 'releaseDate', 'discCount', 'format', 'matrix', 'musicBrainzReleaseId')}
    return result


def same_appearance(record, snapshot):
    # Tasks created before the release-UUID field was added have no such key
    # in their persisted appearance snapshot. Missing means "not confirmed",
    # not "appearance changed". Preserve old published entities without
    # rewriting the snapshot or touching their source assets.
    if not isinstance(snapshot, dict):
        return False
    current = appearance(record)
    snapshot = {**snapshot, 'packaging': _appearance_packaging(snapshot.get('packaging'))}
    old_release = snapshot.get('releaseInfo')
    if isinstance(old_release, dict) and 'packaging' not in old_release and not current['releaseInfo']['packaging']:
        # The packaging source was added after older 3D jobs were published.
        current['releaseInfo'].pop('packaging')
    if isinstance(old_release, dict) and 'musicBrainzReleaseId' not in old_release:
        if current['releaseInfo']['musicBrainzReleaseId']:
            return False  # A newly confirmed edition *is* a material change.
        current['releaseInfo'].pop('musicBrainzReleaseId')
    return current == snapshot


def runtime_call(function):
    @wraps(function)
    def invoke(*args, **kwargs):
        try:
            return function(*args, **kwargs)
        except (ValidationError, ConflictError):
            raise
        except Exception as exc:
            # Runtime packages are isolated namespaces; their exception classes
            # are intentionally not the persistence codec's class identities.
            names = {base.__name__ for base in type(exc).__mro__}
            if type(exc).__module__.endswith('.errors'):
                if 'ConflictError' in names: raise ConflictError(str(exc)) from None
                if 'ValidationError' in names: raise ValidationError(str(exc)) from None
            raise
    return invoke


prepare_publication = runtime_call(_publish)
