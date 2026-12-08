// Une page de résultats de l'API : `page` commence à 1, `total` compte tous les éléments.
struct Page<Item> {
    let items: [Item]
    let page: Int
    let per: Int
    let total: Int

    var hasMore: Bool { page * per < total }
}

extension Page: Sendable where Item: Sendable {}
extension Page: Equatable where Item: Equatable {}
