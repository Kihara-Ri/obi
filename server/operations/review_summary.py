"""在本人确认时显示计划的实际内容。与持久化操作摘要分开。"""
LABELS = dict(title='标题', body='正文', artist='艺人', id='编号', revision='版本', items='明细', ids='副本',
              action='操作', method='方式', status='状态', date='日期', edition='版次', currency='币种',
              price='买入价', gross='成交额', cost='运费', packing='打包费', postage='寄出运费', fees='费用',
              deposit='定金', channel='渠道', name='客户', refund='退款', prices='逐张金额', catalogNumber='唱片编号',
              barcode='条码', releaseInfo='发行资料', editionEvidence='依据', changes='修改', label='标签',
              condition='品相', country='地区', obi='侧标', targets='涉及记录', values='提交内容', quote='汇率',
              add='加入', location='购买渠道', actual='实际支出', coupon='优惠', askPrice='对外售价', listingChannel='平台', url='链接',
              before='修改前', noteAlbum='专辑笔记', storage='存放位置', photos='照片', keep='保留', upload='新照片',
              vinyl='黑胶规格', due='约定日期', requirement='版本要求', customer='客户', liked='喜欢', recordIds='副本', modules='模块',
              startPage='首页', artistMbid='艺人编号', releaseGroupMbid='作品编号', components='配件', role='盘面', calibration='校准', note='备注', after='修改后',  remove='移出', releaseDate='发行日', manufacturedIn='制造地', packaging='包装', format='介质')
ACTIONS = dict(create='打包', update='修改', arrive='签收', sell='售出', receive='到账', refund='退款', cancel='取消', undo_arrive='撤销签收',
               undo_refund='撤销退款', return_postage='补填寄回运费')


def lines(value, depth=0, clearing=False):
    """clearing：「修改后」里的空值表示清空，必须让审批人看到。"""
    entries = value.items() if isinstance(value, dict) else enumerate(value, 1)
    for key, item in entries:
        if key in ('candidate', 'coverCandidate', 'coverToken', 'cover'):
            yield '  ' * depth + '采用所选资料或封面'
            continue
        name = '  ' * depth + str(LABELS.get(key, key))
        if isinstance(item, (dict, list)):
            if item:
                yield name
                yield from lines(item, depth+1, clearing or key == 'after')
            elif clearing:
                yield name + '  清空'
        elif item == '' and clearing:
            yield name + '  清空'
        elif item is not None and item != '':
            text = ('是' if item else '否') if type(item) is bool else ACTIONS.get(item, item) if key == 'action' else item
            yield name + '  ' + str(text).replace('\n', '\n' + '  ' * (depth+1))


def describe(kind, review):
    preview, values = review['preview'], review['values']
    if kind == 'save_listing_copy':
        return '\n\n'.join('\n'.join([' · '.join(filter(None, (t.get('artist'), t.get('title'), t.get('label')))),
                                      row['id'], '', row['title'], '', row['body']])
                           for t, row in zip(preview['targets'], values.get('items', [values])))
    if kind == 'update_edition':
        preview = dict(targets=preview['targets'], id=values['id'], changes=preview['after'], evidence=preview['evidence'],
                       coverChanged=preview['coverChanged'])
    return '\n'.join(lines(preview))
