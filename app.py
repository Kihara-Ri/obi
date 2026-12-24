#!/usr/bin/env python3
"""Obi 入口：命令行参数、服务组装、启动服务。

HTTP 细节在 server/ 包；业务逻辑在根目录模块
（domain / storage / covers / rates / security / backups）。

    python3 app.py [--host 0.0.0.0] [--port 8765] [--data-dir DIR] [--public-origin https://…]

所有参数均可用环境变量 HOST / PORT / DATA_DIR / PUBLIC_ORIGIN 提供（Docker 用）。
"""
import argparse, base64, getpass, os, secrets, signal, sys, threading
from pathlib import Path
from urllib.parse import urlsplit

from backups import Backups
from covers import CoverService
from musicbrainz import MusicBrainzClient
from server.catalog.discogs_catalog import DiscogsCatalog
from server.catalog.discogs_settings import load_token
from server.catalog.deezer_catalog import DeezerCatalog
from server.catalog.itunes_catalog import ItunesCatalog
from server.catalog.ndl_catalog import NdlCatalog
from rates import RateService
from security import Auth
from server import Server, Services, make_handler
from server.artists import ArtistService
from server.auth.auth_setup import AuthSetup
from server.write_control import WRITE_LOCK
from server.version import version
from server.catalog.release_catalog import ReleaseCatalog
from server.engine_plugins import PluginManager
from server.catalog.catalog_art import ArtClient
from server.cover_store import CoverStore
from server.shop_brands import ShopBrandService
from server.starter_albums import seed_starter
from storage import Store
from server.auth.legacy_tokens import migrate as migrate_legacy_tokens
from server.auth.agent_clients import ClientRegistry
from server.auth.oauth_store import OAuthStore
from server.mcp import mcp_activity

ROOT = Path(__file__).resolve().parent


def build(data_dir, public_origin=None):
    """从数据目录组装全部服务；无全局单例，测试可用临时目录构建。"""
    data = Path(data_dir)
    if moved := migrate_legacy_tokens(data):
        print('旧令牌文件已并入手工令牌：' + '、'.join(moved))
    rates = RateService(data / 'rates.sqlite3')
    store = Store(data / 'albums.sqlite3', rates)
    mb = MusicBrainzClient()
    covers = CoverService(data / 'cover-cache.sqlite3', mb=mb)
    releases = ReleaseCatalog(mb=mb, discogs=DiscogsCatalog(token=load_token(data)), deezer=DeezerCatalog(), itunes=ItunesCatalog(), ndl=NdlCatalog())
    plugins = PluginManager(store, None, mb)   # 宿主不提供视觉模型：数字实体的生成在 Album Engine 项目中
    auth = Auth(data / 'auth.sqlite3')
    return Services(wanted_review_all=os.getenv('OBI_WANTED_MATCH') == 'ask',
                    wanted_allow_edits=os.getenv('OBI_WANTED_EDITS') != 'off',
                    store=store, shops=ShopBrandService(store), plugins=plugins, catalog_art=ArtClient(),
                    agent_clients=ClientRegistry(data),
                    auth=auth, oauth=OAuthStore(auth),
                    cover_store=CoverStore(data, covers.read), covers=covers, releases=releases, twins=plugins.facade,
                    artists=ArtistService(store, mb, covers, write_lock=WRITE_LOCK),
                    rates=rates,
                    public_origin=public_origin)


def enroll_authenticator(data_dir):
    if not sys.stdin.isatty() or not sys.stdout.isatty():
        raise SystemExit('请在交互式服务器终端绑定 Google Authenticator')
    secret = secrets.token_bytes(20)
    key = base64.b32encode(secret).decode('ascii')
    print('在 Google Authenticator 中选择「输入设置密钥」，账户名填 Obi，类型选「基于时间」。')
    print(f'设置密钥：{key}')
    try:
        code = getpass.getpass('输入手机显示的 6 位动态码：').strip()
        Auth(Path(data_dir) / 'auth.sqlite3').enroll_totp(secret, code)
    except (EOFError, KeyboardInterrupt, ValueError) as error:
        raise SystemExit(str(error) or '已取消绑定') from None
    print('已绑定 Google Authenticator，旧会话已退出。')


def main():
    env = os.environ
    p = argparse.ArgumentParser()
    p.add_argument('--host', default=env.get('HOST', '127.0.0.1'))
    p.add_argument('--port', type=int, default=int(env.get('PORT', '8765')))
    p.add_argument('--data-dir', default=env.get('DATA_DIR', str(ROOT / 'data')))
    p.add_argument('--public-origin', default=env.get('PUBLIC_ORIGIN'))
    p.add_argument('--no-seed', action='store_true')
    p.add_argument('--setup-totp', action='store_true', help='绑定或重置 Google Authenticator')
    args = p.parse_args()
    os.umask(0o077)
    Path(args.data_dir).mkdir(parents=True, exist_ok=True)
    if args.setup_totp:
        return enroll_authenticator(args.data_dir)
    if args.public_origin:
        u = urlsplit(args.public_origin)
        if u.scheme != 'https' or not u.netloc or u.path or u.query or u.fragment:
            raise SystemExit('--public-origin 必须是 HTTPS 根地址')
    svc = build(args.data_dir, args.public_origin)
    mcp_activity.backfill(svc.oauth, svc.journal)
    needs_setup = not svc.auth.configured()
    if needs_setup and not args.public_origin:
        svc.auth = None
    if not args.no_seed:
        seed_starter(svc.store)  # 空库才写示例专辑
    svc.backups = Backups(svc.store.path, svc.journal.system); svc.backups.start()
    svc.artists.start_prewarm()  # 后台预取存量未绑定艺人（账本写入后的增量由路由触发）
    svc.twins.start()
    from financial_rates import run_settlement
    stop_rates = threading.Event()
    threading.Thread(target=run_settlement, args=(svc.store, WRITE_LOCK, stop_rates), daemon=True).start()
    server = Server((args.host, args.port), make_handler(svc))
    if needs_setup and args.public_origin:
        svc.auth_setup = AuthSetup(svc.auth, args.public_origin)
        print(f'首次绑定：请在浏览器打开 {svc.auth_setup.path} 中的安装链接。', flush=True)
    print(f'Obi 已启动：http://{args.host}:{args.port}（版本 {version()}）', flush=True)

    # 优雅停机：SIGTERM/SIGINT → 收完在途请求再退出（systemd / docker stop 不硬切）
    def stop(_signum, _frame):
        threading.Thread(target=server.shutdown, daemon=True).start()
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    try:
        svc.journal.system('服务启动')
        server.serve_forever()
    finally:
        stop_rates.set()
        server.server_close()
        svc.twins.stop()
        svc.releases.close()
        print('Obi 已停止', flush=True)


if __name__ == '__main__':
    main()
