"""Cross-client library workflows over real JSON-RPC and disposable ledgers."""
import unittest
from contextlib import closing
from unittest.mock import patch

from device_fixture import DeviceFixture
from mcp_fixture import McpCase
from server.auth.oauth_device import LIBRARY
from tools.obi_device import Client
from tools.obi_codex import dispatch
from tools.seed_samples import open_store


class LibraryTests(McpCase):
    def setUp(self):
        super().setUp()
        self.enable_reviews()
        self.t = self.token('library', *LIBRARY.split())
        self.rid = self.ids['lift-fists']
        self.complete(self.rid)

    def test_listing_style_reaches_drafting_and_saving(self):
        from server.mcp.mcp_prompts import LISTING_STYLE
        token = self.token('listing', 'listing:read', 'copy:write', 'trading:write')
        tools = self.rpc(token, 'tools/list')['result']['tools']
        descriptions = {t['name']: t['description'] for t in tools}
        prompt = self.rpc(token, 'prompts/get', {'name': 'xianyu_listing', 'arguments': {'record': self.rid}})
        for entry in (descriptions['get_listing_package'], descriptions['save_listing_copy'],
                      prompt['result']['messages'][0]['content']['text']):
            self.assertIn(LISTING_STYLE, entry)
        for rule in ('个人卖家', '收藏价值', '原发行无侧标', '首压', '不逐图描述', '定价建议另列'):
            self.assertIn(rule, LISTING_STYLE)

    def test_browser_listing_requires_authorization_and_online_verification(self):
        from server.mcp.mcp_prompts import XIANYU_BROWSER
        token = self.token('browser', 'listing:read', 'listing:sync', 'trading:write')
        tools = self.rpc(token, 'tools/list')['result']['tools']
        receipt = next(t for t in tools if t['name'] == 'record_listing_receipt')
        prompt = self.rpc(token, 'prompts/get', {'name': 'xianyu_listing', 'arguments': {'record': self.rid}})
        self.assertIn(XIANYU_BROWSER, prompt['result']['messages'][0]['content']['text'])
        self.assertIn(XIANYU_BROWSER, receipt['description'])
        for rule in ('明确授权发布', '禁止盲目重发', '商品页核实在线后', '已删除', 'update_listing_status', '不标在线', '不再发布'):
            self.assertIn(rule, XIANYU_BROWSER)

    def ok(self, name, **args):
        result, data = self.call(self.t, name, args)
        self.assertFalse(result['isError'], (name,data))
        if data.get('approvalRequired'):
            self.approve(data['plan'])
        return data

    def write(self,name,/,**args):
        plan = self.ok(name,input=args)
        self.assertFalse(plan['committed'])
        receipt = self.ok(name,plan=plan['plan'])
        self.assertTrue(receipt['committed'])
        self.assertEqual(receipt,self.ok(name,plan=plan['plan']))
        return receipt

    def copy(self):
        return self.ok('inspect_copies',id=self.rid)['items'][0]

    def test_edition_copy(self):
        old = self.copy()
        self.write('update_edition',id=self.rid,revision=old['revision'],changes=dict(
            manufacturedIn='JP',matrix='A-01',evidence=dict(manufacturedIn='盘面 Made in Japan',matrix='内圈 A-01')))
        row = self.copy()
        self.assertEqual(row['manufacturedIn'],'JP')
        self.assertEqual(row['releaseInfo']['matrix'],'A-01')
        self.assertEqual(row['evidence']['matrix']['source'],'内圈 A-01')
        get = lambda: self.ok('get_listing_package',id=self.rid,photos=False)
        self.assertEqual(get()['facts']['copy']['manufacturedIn'],'JP')
        listed = get()['listed']
        self.write('save_listing_copy',id=self.rid,revision=row['revision'],title='测试',body='日本制造')
        open_store(self.root).migrate()
        current = get()
        self.assertEqual(current['salesCopy'],dict(title='测试',body='日本制造',needsReview=False))
        self.assertEqual(current['listed'],listed)
        self.write('update_edition',id=self.rid,revision=current['revision'],changes=dict(
            condition='有划痕',evidence={'condition':'盘面照片'}))
        self.assertTrue(get()['salesCopy']['needsReview'])

    def test_copy_saved_on_legacy_record_needs_no_review(self):
        # 旧记录缺少后来新增的发行字段，保存时会补齐；补齐不算资料变更
        store = open_store(self.root)
        with closing(store.connect()) as db, db:
            row = store.get(db, 'records', self.rid)
            for key in ('pendingRelease', 'catalogKind', 'barcodeConfirmedByUser'):
                row['releaseInfo'].pop(key, None)
            store.put(db, 'records', row)
        get = lambda: self.ok('get_listing_package', id=self.rid, photos=False)
        saved = self.write('save_listing_copy', id=self.rid, revision=get()['revision'], title='测试', body='旧记录')
        self.assertEqual((saved['verified'], saved['needsReview']), (True, False))
        current = get()
        self.assertFalse(current['salesCopy']['needsReview'])
        self.write('update_edition', id=self.rid, revision=current['revision'], changes=dict(
            condition='有划痕', evidence={'condition': '盘面照片'}))
        self.assertTrue(get()['salesCopy']['needsReview'])

    def test_evidence_and_stale(self):
        args = dict(id=self.rid,revision=self.copy()['revision'])
        for changes in [dict(manufacturedIn='JP',evidence={'manufacturedIn':'日文'}),
                        dict(title='猜测',evidence={}),dict(price='1',evidence={'price':'x'}),
                        dict(candidate='forged',evidence={'candidate':'test'})]:
            self.assertTrue(self.call(self.t,'update_edition',dict(input=dict(args,changes=changes)))[0]['isError'])
        request = dict(args,changes=dict(pressing='核对',evidence={'pressing':'实物'}))
        plan = self.ok('update_edition',input=request)['plan']
        other = self.token('another',*LIBRARY.split())
        self.assertTrue(self.call(other,'update_edition',dict(plan=plan))[0]['isError'])
        self.write('update_edition',**request)
        self.assertEqual(self.call(self.t,'update_edition',dict(plan=plan))[1]['code'],'conflict')

    def buy(self):
        album = dict(artist='Test artist',title='Test album',manualRelease='1',country='JP',format='CD',
                     packaging='Jewel Case',obi='无侧标')
        album['evidence'] = dict.fromkeys(album,'测试实物')
        item = dict(album=album,price='10',date='2026-01-01',currency='CNY',location='测试',status='overseas')
        return self.write('record_purchases',items=[item,item])['ids']

    def test_flow(self):
        ids = self.buy()
        rows = self.ok('inventory_report',q='Test artist',issue='duplicate')['items']
        self.assertEqual(len(rows),2)
        ship = self.write('manage_shipment',action='create',ids=ids[:1],cost='4',currency='CNY',
                          date='2026-01-02',method='测试')['id']
        self.write('manage_shipment',action='update',id=ship,add=ids[1:])
        self.assertEqual(self.ok('ledger_report',kind='shipments',id=ship)['total'],2)
        self.write('manage_shipment',action='arrive',id=ship,date='2026-01-05')
        sale = self.write('manage_sale',action='sell',ids=ids,gross='50',channel='店面',currency='CNY',date='2026-01-06')['id']
        self.write('manage_sale',action='update',id=sale,fees='1')
        self.write('manage_sale',action='receive',id=sale,date='2026-01-07')
        profit = self.ok('ledger_report',kind='profit',id=sale)
        self.assertEqual(profit['knownProfit'],'25.00')
        self.assertEqual(profit['net'],'49.00')

    def test_catalog_identity_and_cover(self):
        ident = '12345678-1234-1234-1234-123456789abc'
        info = dict(musicBrainzReleaseId='', catalogNumber='XYZ-123', format='CD', country='JP',
                    releaseDate='1998-01-01', label='Sample', tracklist=['Track 1'])
        album = dict(title='Test album',artist='Test artist')
        rows = [dict(album, id=ident, releaseInfo=info)]
        self.rid = self.buy()[0]
        with patch('server.catalog.release_catalog.ReleaseCatalog.catalog',return_value=rows), \
                patch('server.catalog.release_catalog.ReleaseCatalog.release_details',return_value=info):
            ref = self.ok('search_editions',**album)['candidates'][0]['candidate']
            details = self.ok('get_edition',candidate=ref)['releaseInfo']
            self.assertEqual((details['label'], details['musicBrainzReleaseId']), ('Sample', ident))
            self.assertEqual(info['musicBrainzReleaseId'], '')
            with patch('server.catalog.release_catalog.ReleaseCatalog.release_details',
                       return_value=dict(info, discogsReleaseId='1234')):
                change = dict(candidate=ref, evidence={'candidate':'背标 XYZ-123'})
                args = dict(id=self.rid, revision=self.copy()['revision'], changes=change)
                self.assertTrue(self.call(self.t, 'update_edition', dict(input=args))[0]['isError'])
            revision = self.copy()['revision']
            self.write('update_edition',id=self.rid,revision=revision,
                       changes=dict(candidate=ref,packaging='Jewel Case',
                                    evidence={'candidate':'背标 XYZ-123 和曲序一致','packaging':'实物外盒'}))
        self.assertEqual(self.copy()['releaseInfo']['musicBrainzReleaseId'],ident)
        with patch('covers.CoverService.search', return_value=dict(candidates=[dict(album,token='verified')])):
            art = self.ok('search_covers',**album)['candidates'][0]['coverCandidate']
        with patch('covers.CoverService.download',return_value=dict(cover='/api/cover/0123456789abcdef.jpg')) as download:
            self.write('update_edition',id=self.rid,revision=self.copy()['revision'],
                       changes=dict(coverCandidate=art,evidence={'coverCandidate':'封面与实物一致'}))
            download.assert_called_once_with('verified')
        self.assertTrue(self.copy()['hasCover'])

    def test_rebinding_number_spelling_and_full_error(self):
        store = open_store(self.root)
        def legacy(**info):
            with closing(store.connect()) as db, db:
                row = store.get(db, 'records', self.rid)
                row['releaseInfo'].update(info)
                row['obi'] = ''
                store.put(db, 'records', row)
        self.rid = self.buy()[0]
        ident = '12345678-1234-1234-1234-123456789abc'
        info = dict(catalogNumber='cst003', barcode='', format='Vinyl', country='CA', releaseDate='1998', label='Sample',
                    tracklist=['Track 1'])
        album = dict(title='Test album', artist='Test artist')
        with patch('server.catalog.release_catalog.ReleaseCatalog.catalog', return_value=[dict(album, id=ident, releaseInfo=info)]), \
                patch('server.catalog.release_catalog.ReleaseCatalog.release_details', return_value=info):
            ref = self.ok('search_editions', **album)['candidates'][0]['candidate']
            def bind(**extra):
                changes = dict(candidate=ref, **extra)
                return dict(id=self.rid, revision=self.copy()['revision'],
                            changes=dict(changes, evidence=dict.fromkeys(changes, '实物核对')))
            legacy(catalogNumber='CST999', barcode='4988000000001')
            result, data = self.call(self.t, 'update_edition', dict(input=bind()))
            self.assertTrue(result['isError'])
            for part in ('catalogNumber', 'CST999', 'cst003', 'barcode', '4988000000001', '还差：包装、侧标'):
                self.assertIn(part, str(data))
            legacy(catalogNumber='CST 003', barcode='')
            self.write('update_edition', **bind(obi='无侧标', packaging='Gatefold'))
        saved = self.copy()['releaseInfo']
        self.assertEqual((saved['musicBrainzReleaseId'], saved['catalogNumber']), (ident, 'CST 003'))

    def test_permissions_and_refund(self):
        narrow = self.token('narrow','copy:write','sale:write','shipment:write','customer:write')
        self.assertEqual(self.rpc(narrow,'tools/list')['result']['tools'],[])
        self.assertEqual(self.call(narrow,'manage_sale',{})[1]['code'],'insufficient_scope')
        sale = self.write('manage_sale',action='sell',ids=self.buy(),gross='50',channel='店面',
                          currency='CNY',date='2026-01-06')['id']
        self.write('manage_sale',action='refund',id=sale,refund='50',unshipped=True,date='2026-01-07')
        self.assertEqual(self.ok('ledger_report',kind='profit',id=sale)['knownProfit'],'0.00')

    def test_customer(self):
        rev = self.ok('customer_orders')['revision']
        self.write('manage_customer',revision=rev,name='测试客户')
        doc = self.ok('customer_orders',q='测试客户')
        person = doc['items'][0]['id']
        open_store(self.root).change_reservations(dict(action='new_order',customer={'id':person},order={},
            items=[dict(artist='Test',title='Album')],expectedRevision=doc['revision']))
        doc = self.ok('customer_orders',q='测试客户')
        order = doc['items'][0]['orders'][0]
        self.write('manage_customer',revision=doc['revision'],personId=person,orderId=order['id'],
                   itemId=order['items'][0]['id'],deposit='30')
        order = self.ok('customer_orders',q='测试客户')['items'][0]['orders'][0]
        self.assertEqual(order['items'][0]['deposit'],'30.00')
        rid = self.buy()[0]
        self.ok('update_wanted_status',itemId=order['items'][0]['id'],status='found',recordId=rid,
                revision=self.ok('customer_orders')['revision'])
        self.write('manage_sale',action='sell',ids=[rid],channel='店面',reservation=person,
                   currency='CNY',gross='60',date='2026-01-05')
        item = self.ok('customer_orders',q='测试客户')['items'][0]['orders'][0]['items'][0]
        self.assertEqual(item['status'],'delivered')


class LibraryDevice(DeviceFixture, unittest.TestCase):
    def test_approval(self):
        old = self.mac.file.name
        self.mac = Client(self.origin, library=True)
        self.assertNotEqual(old,self.mac.file.name)
        self.start()
        detail = self.decide('remember')
        self.assertEqual([s['id'] for s in detail['scopes']], LIBRARY.split())
        self.now += 5
        token = self.poll()
        self.assertEqual(token['scope'], LIBRARY)
        tools = dispatch(self.mac,dict(method='tools/list'))['result']['tools']
        self.assertIn('update_edition',[t['name'] for t in tools])
        self.assertNotIn('repair_wanted_metadata',[t['name'] for t in tools])
