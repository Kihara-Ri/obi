"""MCP 工具的结构化错误：isError 结果的 structuredContent 是 {code, message, retryable, hint, …}。

Agent 按 code 判断下一步，不用读中文句子；retryable 表示原样或按 hint 调整后重试有意义。
HTTP 接口不受影响，仍按原状态码返回一句话。
"""
from domain import ConflictError, ModuleDisabledError, NotFoundError, ValidationError

HINTS = {
    'catalog_unavailable': (True, '优先改用实物条码或唱片编号，或稍后重查。不要猜测版本。'),
    'invalid_argument': (False, '按工具的 inputSchema 修正参数后再调用'),
    'invalid_cursor': (False, '去掉 cursor 从第一页重新读取'),
    'not_found': (False, '核对 id，或先用查找类工具定位'),
    'module_off': (False, '请用户在 Obi「设置」里启用对应模块，Agent 无法自行开启'),
    'insufficient_scope': (False, '请用户在 Obi 为这个连接加上所需权限'),
    'conflict': (True, '重新读取当前状态，核对后再提交'),
    'stale_revision': (True, '用 current 里的 revision 核对后重试'),
    'needs_choice': (False, '把返回的选项交给用户选（能显示卡片的客户端调用 choose_wanted_target），按用户的选择重新调用'),
    'internal': (True, '稍后原样重试'),
}
STATUS_CODES = {400: 'invalid_argument', 403: 'insufficient_scope', 404: 'not_found', 409: 'conflict'}


class ToolError(Exception):
    """带结构化内容的工具错误：Agent 能直接读到 code 和下一步要用的数据。"""

    def __init__(self, data):
        super().__init__(data.get('message'))
        self.data = data


def error(code, message, **extra):
    retryable, hint = HINTS[code]
    return {'code': code, 'message': message, 'retryable': retryable, 'hint': hint, **extra}


def from_exception(exc):
    message = str(exc) or '参数无效'
    if type(exc).__name__ == 'CursorError':
        return error('invalid_cursor', message)
    if isinstance(exc, ModuleDisabledError):
        return error('module_off', message)
    if isinstance(exc, NotFoundError):
        return error('not_found', message)
    if isinstance(exc, ConflictError):
        return error('conflict', message)
    if isinstance(exc, ValidationError) and message.startswith(('发行资料库暂时不可用', '发行资料库（MusicBrainz）正忙',
            'Discogs 暂时不可用', 'Discogs 限流', '无法连接 Discogs')):
        return error('catalog_unavailable', message)
    if isinstance(exc, (ValidationError, ValueError, TypeError, KeyError)):
        return error('invalid_argument', message)
    return error('internal', 'Obi 处理失败，请稍后重试')


def from_status(status, message):
    code = STATUS_CODES.get(status, 'internal')
    return error(code, message or f'请求失败（{status}）')
