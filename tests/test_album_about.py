"""找专辑详情的「这张是什么」（server/album_about）：风格按票数取前几、评分、维基简介中文优先、搜索兜底只认对得上的、
限流短冷却重试、维基失败只标记不完整；全部用假的 MusicBrainz 与假的网络，不联网。"""
import unittest

from musicbrainz import RateLimited, SourceUnavailable
from server.catalog.album_about import album_about

RG = '4940b8aa-898b-3e60-9992-94e073bab6f6'


class FakeMB:
    def __init__(self, group=None, fail=0, cooldown=1.0, error=RateLimited):
        self.group, self.fail, self.cooldown, self.error, self.calls = group or {}, fail, cooldown, error, 0

    def get(self, path, params):
        self.calls += 1
        if self.calls <= self.fail: raise self.error('busy')
        return self.group

    def cooldown_remaining(self): return self.cooldown


def wiki(pages):
    seen = []

    def fetch(url, lang=None):
        seen.append(url)
        for key, value in pages.items():
            if key in url:
                if isinstance(value, Exception): raise value
                return value
        raise AssertionError('unexpected ' + url)
    fetch.seen = seen
    return fetch


GROUP = {'genres': [{'name': 'rock', 'count': 3}, {'name': 'progressive rock', 'count': 9}, {'name': 'x', 'count': 1}],
         'rating': {'value': 3.94, 'votes-count': 40},
         'relations': [{'type': 'wikidata', 'url': {'resource': 'https://www.wikidata.org/wiki/Q123'}}]}
SITELINKS = {'entities': {'Q123': {'sitelinks': {'enwiki': {'title': 'Some Album'}, 'zhwiki': {'title': '某专辑'}}}}}


class AlbumAboutTests(unittest.TestCase):
    def test_genres_rating_and_chinese_intro_first(self):
        fetch = wiki({'wikidata.org': SITELINKS, 'zh.wikipedia.org': {'extract': '一张专辑。', 'type': 'standard',
                      'content_urls': {'mobile': {'page': 'https://zh.m.wikipedia.org/wiki/x'}}}})
        out = album_about(FakeMB(GROUP), 'musicbrainz', RG, fetch=fetch)
        self.assertEqual(out['genres'], ['progressive rock', 'rock', 'x'])
        self.assertEqual(out['rating'], {'value': 3.9, 'votes': 40})
        self.assertEqual(out['intro'], {'text': '一张专辑。', 'lang': 'zh', 'url': 'https://zh.m.wikipedia.org/wiki/x'})
        self.assertTrue(out['complete'])

    def test_falls_back_to_english_when_chinese_is_disambiguation(self):
        fetch = wiki({'wikidata.org': SITELINKS, 'zh.wikipedia.org': {'extract': '可以指', 'type': 'disambiguation'},
                      'en.wikipedia.org': {'extract': 'An album. ' * 100, 'type': 'standard'}})
        intro = album_about(FakeMB(GROUP), 'musicbrainz', RG, fetch=fetch)['intro']
        self.assertEqual(intro['lang'], 'en')
        self.assertLessEqual(len(intro['text']), 601)
        self.assertTrue(intro['text'].endswith('…'))

    def test_search_only_accepts_the_matching_artist_album(self):
        hits = {'pages': [{'title': 'Pink (film)', 'description': '2000 film'},
                          {'title': 'Pink (Boris album)', 'key': 'Pink_(Boris_album)', 'description': '2005 studio album by Boris'}]}
        fetch = wiki({'search/page': hits, 'en.wikipedia.org/api/rest_v1': {'extract': 'Pink is an album.'}})
        out = album_about(FakeMB(), 'discogs', 'm123', 'Pink', 'Boris', fetch=fetch)
        self.assertEqual(out['intro']['text'], 'Pink is an album.')
        self.assertTrue(fetch.seen[-1].endswith('Pink_%28Boris_album%29'))
        none = album_about(FakeMB(), 'discogs', 'm1', 'Pink', 'Someone Else', fetch=wiki({'search/page': hits}))
        self.assertIsNone(none['intro'])

    def test_retries_short_rate_limit_then_gives_up_on_long_one(self):
        slept = []
        mb = FakeMB(GROUP, fail=2)
        fetch = wiki({'wikidata.org': {'entities': {}}})
        self.assertEqual(album_about(mb, 'musicbrainz', RG, fetch=fetch, sleep=slept.append)['genres'][0], 'progressive rock')
        self.assertEqual((mb.calls, len(slept)), (3, 2))
        out = album_about(FakeMB(GROUP, fail=1, cooldown=30), 'musicbrainz', RG, fetch=wiki({}), sleep=slept.append)
        self.assertEqual((out['genres'], out['complete']), ([], False))

    def test_wiki_failure_keeps_genres_but_marks_incomplete(self):
        out = album_about(FakeMB(GROUP), 'musicbrainz', RG, fetch=wiki({'wikidata.org': OSError('down')}))
        self.assertEqual((len(out['genres']), out['intro'], out['complete']), (3, None, False))
        down = album_about(FakeMB(fail=9, error=SourceUnavailable), 'musicbrainz', RG, 'A', 'B', fetch=wiki({'search/page': {}}))
        self.assertFalse(down['complete'])


if __name__ == '__main__':
    unittest.main()
