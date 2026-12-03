"""仅在固定样本上启动本机服务，供照片与历史上架资料浏览器验收。"""
import argparse
from http.server import ThreadingHTTPServer
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from app import build
from auth_fixture import enroll_test_owner
from release_identification_fixture import install_release_fixture
from server import make_handler
from server.catalog_numbers import catalog_number_key
from tools.seed_samples import barcode_confirmation_sample, check_target
from server.release_catalog import ReleaseCatalog


class NdlFixture:
    def search(self, catno=''):
        _, candidate, details = barcode_confirmation_sample()
        return [candidate] if catalog_number_key(catno) == catalog_number_key(details['catalogNumber']) else []

    def release_details(self, ident):
        _, candidate, details = barcode_confirmation_sample()
        assert ident == candidate['id']
        return details


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--data-dir', type=Path, required=True)
    parser.add_argument('--oauth-fixture', action='store_true')
    parser.add_argument('--barcode-fixture', action='store_true')
    parser.add_argument('--release-fixture', action='store_true')
    args = parser.parse_args()
    if check_target(args.data_dir):
        parser.error('请使用已准备好的固定样本实例')
    services = build(args.data_dir)
    if args.barcode_fixture:
        services.releases = ReleaseCatalog(ndl=NdlFixture())
        services.releases.catalog = lambda fields, medium: []
    if args.release_fixture:
        install_release_fixture(services, args.data_dir)
    if args.oauth_fixture:
        enroll_test_owner(services.auth)
    else:
        services.auth = None
    with ThreadingHTTPServer(('127.0.0.1', 0), make_handler(services)) as server:
        print(f'ACCEPTANCE_URL=http://127.0.0.1:{server.server_port}', flush=True)
        server.serve_forever()


if __name__ == '__main__':
    main()
