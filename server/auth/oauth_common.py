"""授权协议与存储共用的异常和摘要函数。"""
import hashlib


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


class OAuthError(ValueError):
    def __init__(self, code, description='', status=400):
        super().__init__(description)
        self.code, self.status = code, status
