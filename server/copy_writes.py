"""按副本保存上架文案：一次一份或一批。整批同一事务，任何一份有问题就都不保存（D-069）。"""
from contextlib import closing

from domain import ConflictError, NotFoundError, ValidationError, clean_record
from .listing_context import copy_basis, sales_copy
from .listing_photos import listing_record
from .mcp_ledger_reads import pick

FIELDS = {'id', 'revision', 'title', 'body'}
LIMIT = 20


def rows(a):
    """input 是单份的四个字段，或只给 items。"""
    if set(a) == {'items'}:
        found = a['items']
        if len({row['id'] for row in found}) != len(found):
            raise ValidationError('同一副本在一批里只能出现一次')
        return found
    if set(a) != FIELDS:
        raise ValidationError('请提供 id、revision、title、body，或只提供 items')
    return [a]


def each(items, work):
    """逐份处理。单份保留原错误，一批则列全有问题的副本，免得改一份试一次。"""
    done, failed = [], []
    for row in items:
        try:
            done.append(work(row))
        except ValidationError as error:   # ConflictError、NotFoundError 都是它的子类
            if len(items) == 1:
                raise
            failed.append((row['id'], error))
    if failed:
        conflict = any(isinstance(error, (ConflictError, NotFoundError)) for _, error in failed)
        raise (ConflictError if conflict else ValidationError)(
            '整批未保存。' + '；'.join(f'副本 {rid}：{error}' for rid, error in failed))
    return done


def require_packages(refs, principal, a):
    items, missing = rows(a), []
    for row in items:
        try:
            refs.package(principal, row, require=True)
        except ValidationError:
            if len(items) == 1:
                raise
            missing.append(row['id'])
    if missing:
        raise ValidationError('请先用 get_listing_package 读取这些副本当前版本的资料，再预览文案：' + '、'.join(missing))


def snapshot(store, data):
    """data 可以是工具输入，也可以是已准备好的写入内容。"""
    def stamp(row):
        try:
            record = listing_record(store, row['id'], expected_revision=row['revision'])
        except NotFoundError as error:
            raise ConflictError('副本已不存在，请重新核对') from error
        return record['id'], record['revision'], record['status'], copy_basis(record)
    return tuple(each(data.get('items', [data]), stamp))


def prepare(store, a):
    def one(row):
        old = listing_record(store, row['id'], expected_revision=row['revision'])
        # 落库会先经 clean_record 补齐旧记录缺的字段，指纹须按补齐后的资料算，否则刚保存就误标待复核
        copy = dict(title=row['title'], body=row['body'], basis=copy_basis(clean_record(old)))
        return dict(id=row['id'], revision=row['revision'], salesCopy=copy), old
    done = each(rows(a), one)
    items = [patch for patch, _ in done]
    # 新文案就在 input 里，预览只补 input 没有的：是哪张、会不会覆盖已有文案
    preview = dict(targets=[pick(old, 'artist title label') for _, old in done],
                   replaces=[sales_copy(old).get('salesCopy', {}).get('title') for _, old in done])
    return (dict(items=items) if 'items' in a else items[0]), preview


def receipt(store, data, result):
    done = []
    with closing(store.connect()) as db:
        for row in data.get('items', [data]):
            saved = store.get(db, 'records', row['id'])
            done.append(dict(id=row['id'], revision=saved['revision'],
                             verified=(saved['revision'] == row['revision'] + 1 and saved['id'] in result['ids']
                                       and saved.get('salesCopy') == row['salesCopy']),
                             needsReview=sales_copy(saved)['salesCopy']['needsReview']))
    if 'items' not in data:
        return pick(done[0], 'revision verified needsReview')
    return dict(items=done, total=len(done), verified=all(r['verified'] for r in done),
                needsReview=any(r['needsReview'] for r in done))
