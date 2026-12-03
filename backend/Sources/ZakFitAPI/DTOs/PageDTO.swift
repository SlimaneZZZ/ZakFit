import Foundation
import Vapor

/// Page au format de Vapor : `{ "items": [...], "metadata": { "page", "per", "total" } }`
struct PageDTO<Item: Content>: Content {
    let items: [Item]
    let metadata: PageMetadataDTO
}

struct PageMetadataDTO: Content {
    let page: Int
    let per: Int
    let total: Int
}
