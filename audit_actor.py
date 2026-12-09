"""账本操作记录的调用方（「谁做的」）：外部 Agent 经 MCP 写入时，把调用方名称记进 audit 数据的 via 字段。

网页端的操作不设调用方，保持原样；只有 MCP 工具调用期间（acting_as 包住的范围内）才有值。
"""
from contextlib import contextmanager
from contextvars import ContextVar

_ACTOR = ContextVar('audit_actor', default=None)


@contextmanager
def acting_as(name):
    token = _ACTOR.set(name)
    try:
        yield
    finally:
        _ACTOR.reset(token)


def tag(data):
    """有调用方时，给 dict 形态的操作数据加上 via；其他形态原样返回。"""
    actor = _ACTOR.get()
    return {**data, 'via': actor} if actor and isinstance(data, dict) else data
