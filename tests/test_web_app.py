import unittest,tempfile,threading,json,http.client,sqlite3,gzip,base64
from pathlib import Path
from http.server import ThreadingHTTPServer
from backups import Backups
from covers import CoverService
from rates import RateService
from auth_fixture import current_code, enroll_test_owner
from security import Auth
from server import Services,make_handler
from storage import Store

from tests.record_fixture import complete, metadata_fill

class WebTests(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.root=Path(self.tmp.name);self.store=Store(self.root/'albums.sqlite3');self.auth=Auth(self.root/'auth.sqlite3');enroll_test_owner(self.auth);self.backups=Backups(self.store.path)
  services=Services(store=self.store,auth=self.auth,backups=self.backups,covers=CoverService(self.root/'covers.sqlite3'),rates=RateService(self.root/'rates.sqlite3'),public_origin='https://albums.example.test')
  self.server=ThreadingHTTPServer(('127.0.0.1',0),make_handler(services));threading.Thread(target=self.server.serve_forever,daemon=True).start()
 def tearDown(self):self.server.shutdown();self.server.server_close();self.tmp.cleanup()
 def req(self,path,body=None,cookie=None,origin=None,host=None,**extra):
  c=http.client.HTTPConnection('127.0.0.1',self.server.server_port);headers={}
  if cookie:headers['Cookie']=cookie
  if origin:headers['Origin']=origin
  if host:headers['Host']=host
  if extra:headers.update(extra)
  if body is not None:headers['Content-Type']='application/json'
  c.request('GET' if body is None else 'POST',path,None if body is None else json.dumps(body),headers);r=c.getresponse();out=(r.status,dict(r.getheaders()),r.read());c.close();return out
 def test_protected_data_and_session(self):
  for p in ['/api/state','/api/backup','/api/export']:self.assertEqual(self.req(p)[0],401)
  code=current_code()
  status,h,_=self.req('/api/login',{'code':code});self.assertEqual(status,200);cookie=h['Set-Cookie'];self.assertIn('HttpOnly',cookie);self.assertIn('Secure',cookie)
  self.assertEqual(self.req('/api/login',{'code':code})[0],400)
  self.assertEqual(self.req('/api/state',cookie=cookie)[0],200)
  self.assertEqual(self.req('/api/password',{},cookie=cookie)[0],404)
  self.assertEqual(self.req('/api/logout',{},cookie=cookie)[0],200)
  self.assertEqual(self.req('/api/state',cookie=cookie)[0],401)
 def test_legacy_setup_gate_and_password_rejection(self):
  with sqlite3.connect(self.auth.path) as db:db.execute('DELETE FROM owner_totp')
  self.assertTrue(self.auth.configured())
  self.assertEqual(self.req('/')[0],302)
  self.assertEqual(self.req('/api/state')[0],401)
  self.assertEqual(self.req('/api/login',{'password':'legacy-password'})[0],400)
  self.assertEqual(self.req('/api/login',{'code':current_code()})[0],503)
 def test_throttled_login_exposes_retry_delay(self):
  code=current_code()
  self.assertEqual(self.req('/api/login',{'code':code})[0],200)
  for _ in range(4):self.assertEqual(self.req('/api/login',{'code':code})[0],400)
  status,headers,_=self.req('/api/login',{'code':code})
  self.assertEqual(status,429)
  self.assertEqual(headers['Retry-After'],'900')
 def test_album_favorite_api_shares_state_between_copies(self):
  a=self.store.save({'title':'Kind of Blue','artist':'Miles Davis','date':'2026-10-10'})['ids'][0]
  b=self.store.save({'title':'Kind of Blue','artist':'Miles Davis','date':'2025-01-15'})['ids'][0]
  self.assertEqual(self.req('/api/album-favorites')[0],401)
  _,h,_=self.req('/api/login',{'code': current_code()});cookie=h['Set-Cookie']
  before=self.store.state()['records']
  status,_,body=self.req('/api/album-favorites',{'recordId':a,'liked':True},cookie=cookie)
  self.assertEqual(status,200)
  self.assertEqual(set(json.loads(body)['favorites']),{a,b})
  self.assertEqual(json.loads(body)['collectedAt'][a],'2025-01-15')
  self.assertEqual(self.store.state()['records'],before)
  self.assertEqual(self.req('/api/album-favorites',{'recordId':b,'liked':False},cookie=cookie)[0],200)
  self.assertEqual(json.loads(self.req('/api/album-favorites',cookie=cookie)[2])['favorites'],{})
 def test_module_settings_api_and_disabled_operation(self):
  flags={'acquisition':False,'trading':False,'circulation':False,'showcase':False}
  self.assertEqual(self.req('/api/modules',{'enabled':flags})[0],401)
  _,h,_=self.req('/api/login',{'code': current_code()});cookie=h['Set-Cookie']
  self.assertEqual(self.req('/api/modules',{'enabled':flags},cookie=cookie,origin='https://evil.test')[0],403)
  self.assertEqual(self.req('/api/modules',{'enabled':flags},cookie=cookie)[0],200)
  status,_,body=self.req('/api/state',cookie=cookie);self.assertEqual(status,200)
  self.assertEqual(json.loads(body)['modules']['enabled'],flags)
  _,_,body=self.req('/api/records',complete({'title':'收藏','artist':'艺人'},purchase=False),cookie=cookie)
  rid=json.loads(body)['ids'][0]
  self.assertEqual(self.req('/api/bulk',{'ids':[rid],'action':'list'},cookie=cookie)[0],400)
  self.assertEqual(self.req('/api/modules',{'enabled':{**flags,'circulation':True}},cookie=cookie)[0],400)
 def test_legacy_module_settings_request_and_home_page(self):
  _,h,_=self.req('/api/login',{'code': current_code()});cookie=h['Set-Cookie']
  legacy={'acquisition':False,'trading':False,'circulation':False}
  flags={**legacy,'showcase':True}
  status,_,body=self.req('/api/modules',{'enabled':flags,'startPage':'gallery'},cookie=cookie)
  self.assertEqual(status,200)
  self.assertEqual(json.loads(body),{'ok':True,'enabled':flags,'startPage':'gallery'})
  status,_,body=self.req('/api/modules',{'enabled':legacy},cookie=cookie)
  self.assertEqual(status,200)
  self.assertEqual(json.loads(body)['enabled'],{**legacy,'showcase':False})
  self.assertEqual(json.loads(body)['startPage'],'gallery')
  _,_,body=self.req('/api/state',cookie=cookie)
  self.assertEqual(json.loads(body)['modules']['startPage'],'gallery')
  before=self.store.backup()
  for start_page in (None,'settings',False):
   with self.subTest(start_page=start_page):
    self.assertEqual(self.req('/api/modules',{'enabled':flags,'startPage':start_page},cookie=cookie)[0],400)
    self.assertEqual(self.store.backup()['settings'],before['settings'])
    self.assertEqual(self.store.backup()['audit'],before['audit'])
 def test_origins_and_hosts(self):
  self.assertEqual(self.req('/api/login',{'code': current_code()},origin='https://evil.test')[0],403)
  self.assertEqual(self.req('/',host='evil.test')[0],403)
  # Host 正确但未登录：页面不返回应用本体，服务端 302 到登录页
  status,h,_=self.req('/',host='albums.example.test')
  self.assertEqual(status,302);self.assertEqual(h['Location'],'/login')
 def test_external_link_navigation_does_not_disable_csrf_protection(self):
  # Links opened from ChatGPT or another site advertise cross-site even when
  # they are a harmless GET navigation to the app's own HTML.
  navigation={'Sec-Fetch-Site':'cross-site','Sec-Fetch-Mode':'navigate','Sec-Fetch-Dest':'document'}
  status,headers,_=self.req('/',**navigation)
  self.assertEqual(status,302)
  self.assertEqual(headers['Location'],'/login')
  self.assertEqual(self.req('/login',**navigation)[0],200)
  # API requests, background asset fetches and spoofed navigation remain blocked.
  self.assertEqual(self.req('/api/health',**navigation)[0],403)
  self.assertEqual(self.req('/assets/index.js',**navigation)[0],403)
  self.assertEqual(self.req('/',**{'Sec-Fetch-Site':'cross-site'})[0],403)
  self.assertEqual(self.req('/',origin='https://evil.test',**navigation)[0],403)
  self.assertEqual(self.req('/api/login',{'code': current_code()},**navigation)[0],403)
 def test_sale_costs_update_api_auth_and_lifecycle(self):
  body={'fees':'2.10','postage':'5.56'}
  self.assertEqual(self.req('/api/sale-update',body)[0],401)
  _,h,_=self.req('/api/login',{'code': current_code()});cookie=h['Set-Cookie']
  rid=self.store.save({'title':'费用编辑测试','artist':'测试艺人','currency':'CNY','price':'80','date':'2026-09-07'})['ids'][0]
  sid=self.store.sell({'ids':[rid],'gross':'100','fees':'0','postage':'5','date':'2026-09-07'})['id']
  body['id']=sid
  self.assertEqual(self.req('/api/sale-update',body,cookie=cookie,origin='https://evil.test')[0],403)
  self.assertEqual(self.req('/api/sale-update',body,cookie=cookie)[0],200)
  self.store.sale_action({'id':sid,'action':'receive','date':'2026-09-20'})
  self.assertEqual(self.req('/api/sale-update',{**body,'fees':'3.10'},cookie=cookie)[0],200)
  _,_,out=self.req('/api/state',cookie=cookie);s=json.loads(out)['sales'][0]
  self.assertEqual(s['items'][0]['net'],'91.34');self.assertEqual(s['receivedDate'],'2026-09-20')
  self.store.set_modules({'acquisition':True,'trading':False,'circulation':False})
  self.assertEqual(self.req('/api/sale-update',body,cookie=cookie)[0],400)
 def test_loopback_port_remap_trusted(self):
  # Docker 端口映射：回环主机 + 任意端口可信；Origin 须与 Host 一致（挡 localhost 旁站 CSRF）
  status,h,_=self.req('/',host='127.0.0.1:18765')
  self.assertEqual(status,302);self.assertEqual(h['Location'],'/login')
  self.assertEqual(self.req('/api/login',{'code': current_code()},host='127.0.0.1:18765',origin='http://127.0.0.1:18765')[0],200)
  self.assertEqual(self.req('/api/login',{'code': current_code()},host='127.0.0.1:18765',origin='http://localhost:3000')[0],403)
 def test_artist_routes_guarded(self):
  status,h,_=self.req('/api/login',{'code': current_code()});cookie=h['Set-Cookie']
  # 艺人接口沿用登录与 Origin 校验：跨站 Origin 必须拒绝，未登录一律 401
  self.assertEqual(self.req('/api/artists/resolve',{'artist':'米津玄師'},cookie=cookie,origin='https://evil.test')[0],403)
  self.assertEqual(self.req('/api/artists/profile?artist=x')[0],401)
  # 写接口只收 application/json：text/plain（跨站表单 / no-cors fetch 能发的简单请求）一律 415
  c=http.client.HTTPConnection('127.0.0.1',self.server.server_port)
  c.request('POST','/api/logout','{}',{'Cookie':cookie,'Content-Type':'text/plain'});self.assertEqual(c.getresponse().status,415);c.close()
 def test_backup_restore_integrity_and_retention(self):
  for i in range(1,10):(self.backups.folder/f'2000-01-{i:02}.sqlite3').touch()
  self.backups.run();self.assertEqual(self.backups.status()['count'],7)
  p=sorted(self.backups.folder.glob('*.sqlite3'))[-1]
  with sqlite3.connect(p) as db:self.assertEqual(db.execute('PRAGMA integrity_check').fetchone()[0],'ok');self.assertIsNotNone(db.execute("SELECT name FROM sqlite_master WHERE name='records'").fetchone())
  stamp=p.stat().st_mtime;self.backups.run();self.assertEqual(stamp,p.stat().st_mtime)
 def test_health_public_and_versioned(self):
  status,_,body=self.req('/api/health');self.assertEqual(status,200)
  d=json.loads(body);self.assertTrue(d['ok']);self.assertIn('version',d);self.assertEqual(d['schema'],4)
 def test_pwa_assets_and_login_gate(self):
  status,_,body=self.req('/manifest.webmanifest');self.assertEqual(status,200);self.assertEqual(json.loads(body)['display'],'standalone')
  # 未登录：登录页自身、其渲染依赖与 PWA 壳元数据可取；其余一切路径 302 到登录页
  for p in ['/login','/login.js','/login.css','/theme.js','/assets/index.css','/favicon.svg','/favicon.ico','/favicon.png','/sw.js','/offline.html','/offline.css','/icon-192.png','/icon-512.png']:self.assertEqual(self.req(p)[0],200,p)
  for p in ['/','/index.html','/assets/index.js','/vendor/heic2any.min.js','/data/albums.sqlite3','/no-such-file']:
   status,h,_=self.req(p);self.assertEqual(status,302,p);self.assertEqual(h['Location'],'/login',p)
  # 登录后：应用本体与 vendor 可访问
  status,h,_=self.req('/api/login',{'code': current_code()});cookie=h['Set-Cookie']
  for p in ['/','/assets/index.js','/vendor/heic2any.min.js']:self.assertEqual(self.req(p,cookie=cookie)[0],200,p)
 def test_local_mode_serves_without_login(self):
  # auth=None（本机模式）：不设登录门，页面与资源直接可达
  services=Services(store=self.store,covers=CoverService(self.root/'covers.sqlite3'),rates=RateService(self.root/'rates.sqlite3'))
  s=ThreadingHTTPServer(('127.0.0.1',0),make_handler(services));threading.Thread(target=s.serve_forever,daemon=True).start()
  try:
   c=http.client.HTTPConnection('127.0.0.1',s.server_port)
   # HTTP/1.1 keep-alive：同一连接复用前必须读完上一响应体
   c.request('GET','/',None,{'Host':f'127.0.0.1:{s.server_port}'});self.assertEqual(c.getresponse().read()[:15],b'<!doctype html>')
   c.request('GET','/assets/index.js',None,{'Host':f'127.0.0.1:{s.server_port}'});self.assertGreater(len(c.getresponse().read()),1000)
   c.close()
  finally:s.shutdown();s.server_close()

 def test_cover_endpoint_auth_and_immutable_cache(self):
  # 未登录取封面 → 401：封面虽已落盘仍属个人数据，走 API 鉴权
  self.assertEqual(self.req('/api/cover/0123456789abcdef.png')[0],401)
  status,h,_=self.req('/api/login',{'code': current_code()});cookie=h['Set-Cookie']
  png='data:image/png;base64,'+base64.b64encode(b'\x89PNGtestcoverbytes').decode()
  self.assertEqual(self.req('/api/records',complete({'title':'T','artist':'A','date':'2026-09-07','price':'10','currency':'CNY','cover':png}),cookie)[0],200)
  _,_,body=self.req('/api/state',cookie=cookie);cover=json.loads(body)['records'][0]['cover']
  self.assertTrue(cover.startswith('/api/cover/'))
  status,h,img=self.req(cover,cookie=cookie)
  self.assertEqual(status,200);self.assertEqual(img,b'\x89PNGtestcoverbytes')
  self.assertEqual(h['Cache-Control'],'private, max-age=31536000, immutable')  # 内容寻址 → 可永久缓存
  self.assertEqual(self.req('/api/cover/zzzzzzzzzzzzzzzz.png',cookie=cookie)[0],404)
 def test_gzip_and_assets_etag(self):
  status,h,_=self.req('/api/login',{'code': current_code()});cookie=h['Set-Cookie']
  # gzip：声明 Accept-Encoding 的客户端拿压缩流（解压与原文一致）；未声明的拿原文
  status,h,body=self.req('/assets/index.js',cookie=cookie,**{'Accept-Encoding':'gzip'})
  self.assertEqual(status,200);self.assertEqual(h['Content-Encoding'],'gzip')
  status,h,raw=self.req('/assets/index.js',cookie=cookie)
  self.assertEqual(status,200);self.assertNotIn('Content-Encoding',h);self.assertGreater(len(raw),300000)
  self.assertEqual(gzip.decompress(body),raw)
  # ETag/304：未变更的构建产物第二次请求免重传；壳文件保持 no-store
  etag=h['ETag'];self.assertTrue(etag)
  status,h,_=self.req('/assets/index.js',cookie=cookie,**{'If-None-Match':etag})
  self.assertEqual(status,304);self.assertEqual(h['Cache-Control'],'no-cache')
  self.assertEqual(self.req('/theme.js')[1]['Cache-Control'],'no-store')
