"""预览校验及提交后回读。"""
from contextlib import closing
import re

from domain import ValidationError, day
from .listing_context import sales_copy
from .operation_refs import fields
from .mcp_ledger_reads import pick


def validate(value, schema, path='input'):
    kind = schema['type']
    if type(value) != {'string':str, 'integer':int, 'object':dict, 'array':list, 'boolean':bool}[kind]:
        raise ValidationError(f'{path} 类型不正确')
    if 'enum' in schema and value not in schema['enum']:
        raise ValidationError(f'{path} 选项无效')
    if kind == 'object':
        props = schema.get('properties', {})
        extra = schema.get('additionalProperties')
        if extra is True:   # 结构由下游契约校验（如 3D 配件）
            return
        if not extra or not value:
            fields(value, schema.get('required', []), props)
        for k, v in value.items():
            validate(v, props.get(k, extra), path+'.'+k)
    elif kind == 'string':
        if not value and schema.get('minLength') == 0:
            return
        if not value.strip() or len(value)>schema.get('maxLength', 500) or not re.fullmatch(schema.get('pattern',r'[\s\S]+'),value):
            raise ValidationError(f'{path} 内容无效')
        if schema.get('format') == 'date':
            day(value)
    elif kind == 'integer' and value < 0:
        raise ValidationError(f'{path} 不能为负数')
    elif kind == 'array':
        low, high = schema.get('minItems', 1), schema.get('maxItems', 50)
        if not low <= len(value) <= high:
            raise ValidationError(f'一次处理 {low}–{high} 项')
        for v in value:
            validate(v, schema['items'], path+'[]')
        if schema['items']['type'] == 'string' and len(value) != len(set(value)):
            raise ValidationError('编号重复')


def receipt(store, name, data, result):
    receipt = dict(committed=True, **pick(result, 'id ids revision ok'))
    if name in ('save_listing_copy', 'update_edition'):
        try:
            with closing(store.connect()) as db:
                saved = store.get(db, 'records', data['id'])
        except Exception:
            # The transaction is already committed. Preserve its receipt and never ask for another write.
            return dict(receipt, verified=False)
        verified = saved['revision'] == data['revision'] + 1 and saved['id'] in result['ids']
        if name == 'save_listing_copy':
            verified = verified and saved.get('salesCopy') == data['salesCopy']
            receipt['needsReview'] = sales_copy(saved)['salesCopy']['needsReview']
        receipt.update(revision=saved['revision'], verified=verified)
    return receipt
