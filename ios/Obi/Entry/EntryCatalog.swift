// 资料库在每次请求时读取当前账本连接。
import ObiEntry
import ObiSync

@MainActor
func entryCatalog(ledger: LedgerModel) -> CatalogService {
    CatalogService(clientProvider: { [weak ledger] in await ledger?.apiClient })
}
