"""Catalog responses for the fixed sample copy; save and verification use the real routes."""
from contextlib import closing

from domain import ValidationError
from server.catalog.release_catalog import ReleaseCatalog
from tools.seed_samples import MODEL_SAMPLE_RELEASES, existing_ids, release_identification_samples


def install_release_fixture(services, data_dir):
    samples = release_identification_samples()
    record_id = existing_ids(data_dir)['illinois']
    title, artist = (samples['illinois'][key] for key in ('title', 'artist'))
    prior = samples['wywh']['releaseInfo']['barcode']
    reference = samples['dsotm-jp']['releaseInfo']['barcode']
    confirmed = samples['shall-we']['releaseInfo']['barcode']
    second = samples['red']['releaseInfo']['barcode']
    mbid = MODEL_SAMPLE_RELEASES['illinois']
    mb = {'barcode': prior, 'musicBrainzReleaseId': mbid, 'country': 'US', 'format': 'CD'}
    discogs = {'barcode': second, 'barcodes': [second, confirmed], 'country': 'US', 'format': 'CD',
               'packaging': 'Jewel Case', 'catalogNumber': samples['shall-we']['releaseInfo']['catalogNumber'],
               'discogsReleaseId': '7714607'}
    apple = {'barcode': reference, 'itunesId': '1458696389', 'label': 'Digital label',
             'releaseDate': '2026-01-01', 'discCount': '1', 'tracklist': ['1-1 Concerning the UFO Sighting']}

    def candidate(identifier, source, info):
        return {'id': identifier, 'source': source, 'releaseInfo': info, 'title': title, 'artist': artist,
                'identifierMatch': True, 'url': ''}

    class Digital:
        def search(self, barcode=''):
            return [candidate('itunes-1458696389', 'itunes', apple)] if barcode == reference else []

        def has_barcode(self, ident, barcode):
            return ident == 'itunes-1458696389' and barcode == reference

        def release_details(self, ident):
            return apple

    class Discogs:
        def search(self, barcode='', catno='', medium='auto'):
            return [candidate('discogs-7714607', 'discogs', discogs)] if barcode == confirmed else []

        def release_details(self, ident):
            return discogs

    class Catalog(ReleaseCatalog):
        def catalog(self, fields, medium):
            if fields['releaseInfo']['barcode'] == reference:
                raise ValidationError('MusicBrainz 暂时不可用')
            return []

        def release_details(self, ident, medium=None):
            return mb if ident == mbid else super().release_details(ident, medium)

    with closing(services.store.connect()) as db:
        record = services.store.get(db, 'records', record_id)
    services.store.save({'id': record_id, 'revision': record['revision'], 'pressing': '外版', 'releaseInfo': mb})
    services.releases = Catalog(itunes=Digital(), discogs=Discogs())
    services.artists = None
    services.shops = None
