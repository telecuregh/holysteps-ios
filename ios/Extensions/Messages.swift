import IdentityLookup

final class MessageFilter: ILMessageFilterExtension, ILMessageFilterQueryHandling {
    func handle(_ queryRequest: ILMessageFilterQueryRequest, context: ILMessageFilterExtensionContext, completion: @escaping (ILMessageFilterQueryResponse) -> Void) {
        let reply = ILMessageFilterQueryResponse()
        reply.action = .none
        if let text = queryRequest.messageBody, !text.isEmpty, Inspection(text).shouldFilter { reply.action = .junk }
        completion(reply)
    }
}
