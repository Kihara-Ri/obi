"""账本写入串行化与恢复。"""
import threading


WRITE_LOCK = threading.Lock()


def invoke(fn, needs_lock, *args):
    """外层串行化短写入。含网络请求的操作自行在提交阶段持锁。"""
    if needs_lock:
        with WRITE_LOCK:
            return fn(*args)
    return fn(*args)


def recover(svc):
    """A failed committed restore must finish before another request can use its files."""
    with WRITE_LOCK:
        svc.store.finish_archive_restore()
