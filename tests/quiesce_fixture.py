"""测试收尾：等后台线程写完再删临时目录，否则删到一半又冒出新文件（CI 上偶发失败）。"""


def quiesce(svc):
    for service, pool in ((svc.cover_store, 'pool'), (svc.shops, 'executor')):
        if service is not None:
            getattr(service, pool).shutdown(cancel_futures=True)
