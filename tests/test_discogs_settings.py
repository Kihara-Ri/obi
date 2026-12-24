"""设置里的 Discogs 访问令牌：核对后存 credentials/discogs.token（0600）并立即生效，移除后停用检索；不连网。"""
import json
import os
import stat
import tempfile
import unittest
from io import BytesIO
from pathlib import Path
from types import SimpleNamespace
from unittest import mock
from urllib.error import HTTPError

from domain import ValidationError
from server.catalog.discogs_catalog import DiscogsCatalog
from server.catalog.discogs_settings import api_discogs, api_discogs_token, load_token, token_path


class Opener:
    def __init__(self, *bodies): self.bodies, self.requests = list(bodies), []
    def open(self, request, timeout=None):
        self.requests.append(request)
        body = self.bodies.pop(0)
        if isinstance(body, int): raise HTTPError(request.full_url, body, 'x', {}, BytesIO())
        return BytesIO(json.dumps(body).encode())


class Reply:
    def send(self, data, status=200): self.data = data


class DiscogsSettingsTests(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp())
        self.opener = Opener({'username': 'me'})
        self.discogs = DiscogsCatalog(opener=self.opener, sleep=lambda s: None, clock=lambda: 0.0)
        self.svc = SimpleNamespace(store=SimpleNamespace(path=self.dir / 'albums.sqlite3'),
                                   releases=SimpleNamespace(discogs=self.discogs))

    def call(self, fn, *args):
        h = Reply(); fn(h, self.svc, *args); return h.data

    @mock.patch.dict(os.environ, {}, clear=True)
    def test_save_verifies_stores_private_and_enables(self):
        self.assertFalse(self.call(api_discogs)['enabled'])
        out = self.call(api_discogs_token, {'token': ' abcDEF123 '})
        self.assertEqual(self.opener.requests[0].get_header('Authorization'), 'Discogs token=abcDEF123')
        self.assertEqual(out, {'enabled': True, 'hint': 'F123', 'from': 'settings', 'username': 'me', 'editable': True})
        path = token_path(self.dir)
        self.assertEqual(path.read_text(), 'abcDEF123')
        self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
        self.assertTrue(self.discogs.searchable)
        self.assertEqual(load_token(self.dir), 'abcDEF123')
        self.assertNotIn('abcDEF123', json.dumps(out))

    @mock.patch.dict(os.environ, {}, clear=True)
    def test_rejected_token_is_not_saved(self):
        self.opener.bodies = [401]
        with self.assertRaisesRegex(ValidationError, '不认'): self.call(api_discogs_token, {'token': 'bad1'})
        self.assertFalse(token_path(self.dir).exists())
        self.assertFalse(self.discogs.searchable)
        with self.assertRaises(ValidationError): self.call(api_discogs_token, {'token': 'has space'})

    @mock.patch.dict(os.environ, {'DISCOGS_TOKEN': 'envtok9'}, clear=True)
    def test_remove_falls_back_to_environment(self):
        self.call(api_discogs_token, {'token': 'abc1'})
        out = self.call(api_discogs_token, {'token': ''})
        self.assertFalse(token_path(self.dir).exists())
        self.assertEqual((out['enabled'], out['from'], out['hint']), (True, 'env', 'tok9'))


class DiscogsArtistNameTests(unittest.TestCase):
    def test_strips_variant_star_and_number(self):
        from server.catalog.discogs_catalog import _artist
        self.assertEqual(_artist('Tatsu Yamashita*'), 'Tatsu Yamashita')
        self.assertEqual(_artist('Yes (2)'), 'Yes')
