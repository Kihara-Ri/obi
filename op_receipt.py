"""把当前写请求的凭据登记在业务事务内；回滚时占位回执一并撤销。"""
from contextlib import contextmanager
from contextvars import ContextVar
from dataclasses import dataclass, field
from datetime import datetime
from hashlib import sha256
from sqlite3 import Connection, SQLITE_OK, SQLITE_TRANSACTION
from uuid import uuid4

_OPERATION = ContextVar('op_receipt', default=None)
EXPIRY = "datetime('now', '-30 days')"


class ReceiptExists(Exception):
    """另一个执行者已经提交了这个 key，必须回滚当前事务。"""


class MultipleTransactions(RuntimeError):
    """同一请求尝试提交另一笔业务事务。"""


@dataclass
class Operation:
    key: str
    path: str
    body_hash: str
    marker: str = field(default_factory=lambda: uuid4().hex, init=False)
    connection: Connection | None = field(default=None, init=False)
    transaction_ended: bool = field(default=False, init=False)
    multiple_transactions: bool = field(default=False, init=False)
    occurred_at: datetime | None = None  # iPhone 离线期间真正操作的时刻（D-074）
    issued: int = field(default=0, init=False)

    def observe_transaction(self, action, name, *_):
        # 只观察 SQLite 事务控制，识别同一连接提交后又开启的事务。
        if action == SQLITE_TRANSACTION and name in ('COMMIT', 'ROLLBACK'):
            self.transaction_ended = True
        return SQLITE_OK


@contextmanager
def recording(operation):
    token = _OPERATION.set(operation)
    try:
        yield
    finally:
        _OPERATION.reset(token)


def next_id():
    """有操作标识时，新行编号由标识推导，iPhone 离线账本用同一算法得到同一编号（D-074）。"""
    operation = _OPERATION.get()
    if operation is None:
        return None
    text = f'{operation.key}:{operation.issued}'
    operation.issued += 1
    return sha256(text.encode()).hexdigest()[:32]


def occurred_at():
    operation = _OPERATION.get()
    return operation.occurred_at if operation else None


def record(db):
    operation = _OPERATION.get()
    if operation is None:
        return
    if not db.in_transaction:
        raise RuntimeError('操作回执必须写入业务事务')
    if operation.connection is db and not operation.transaction_ended:
        return
    if operation.connection is not None:
        operation.multiple_transactions = True
        raise MultipleTransactions()
    db.execute(f'DELETE FROM op_receipts WHERE at <= {EXPIRY}')
    # 临时标记确保只有创建占位行的执行者可以保存响应。
    inserted = db.execute('''
        INSERT INTO op_receipts(key, path, body_hash, at, status, response)
        VALUES (?, ?, ?, CURRENT_TIMESTAMP, 0, ?) ON CONFLICT(key) DO NOTHING
    ''', (operation.key, operation.path, operation.body_hash, operation.marker))
    if inserted.rowcount != 1:
        raise ReceiptExists()
    operation.connection = db
    db.set_authorizer(operation.observe_transaction)
