import Vapor

struct GrantHealthConsentDTO: Content {
    let textVersion: String
    let accepted: Bool
}
