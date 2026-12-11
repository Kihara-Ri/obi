"""iOS 固定样本生成器共用的时间、来源与路由响应。"""
import json
from datetime import datetime, timezone
from email.message import Message

GENERATOR = 'tools/ios_contract_fixtures.py'
FIXED_TIME = datetime(2026, 12, 11, 12, tzinfo=timezone.utc)


class Response:
    def __init__(self, key=None, path=''):
        self.headers = Message()
        self.path = path
        if key:
            self.headers['Idempotency-Key'] = key

    def send(self, data, status=200, **options):
        self.status = status
        self.body = json.loads(data) if isinstance(data, bytes) else data
        self.options = options
