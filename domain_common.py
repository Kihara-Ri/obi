"""各业务共用的异常、日期和金额输入规则。"""
from datetime import date
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP

from vendor.album_data.errors import ValidationError as EngineValidationError, ConflictError as EngineConflictError


class ValidationError(EngineValidationError):
    pass


class ConflictError(ValidationError, EngineConflictError):
    """预期状态与当前不一致（其他端已修改）；路由层映射为 HTTP 409。"""


class NotFoundError(ValidationError):
    """要操作的记录不存在；HTTP 仍按 400 返回，MCP 报 not_found。"""


class ModuleDisabledError(ValidationError):
    """所需模块在设置里关着；HTTP 仍按 400 返回，MCP 报 module_off。"""


def number(value, name='金额', optional=False):
    if value in ('', None):
        if optional: return None
        raise ValidationError(f'请填写{name}')
    try: n = Decimal(str(value))
    except (InvalidOperation, ValueError): raise ValidationError(f'{name}必须是数字')
    if not n.is_finite() or n < 0 or n > Decimal('1000000000'):
        raise ValidationError(f'{name}必须在 0 到 10 亿之间')
    return n


def money(value):
    return str(Decimal(value).quantize(Decimal('.01'), rounding=ROUND_HALF_UP))


def day(value, name='日期', optional=False):
    if not value and optional: return ''
    try: return date.fromisoformat(str(value)).isoformat()
    except (ValueError, TypeError): raise ValidationError(f'{name}格式应为 YYYY-MM-DD')
