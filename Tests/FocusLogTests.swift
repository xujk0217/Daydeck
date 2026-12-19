import Foundation

/// Stands in for api.notion.com. Nothing leaves this process.
final class FakeNotion: URLProtocol {
    static var blocks: [String: [[String: Any]]] = [:]
    static var writes = 0
    static var status = 200
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    static func stored(_ raw: [String: Any]) -> [String: Any] {
        var block = raw; let id = UUID().uuidString.lowercased(); block["id"] = id
        let type = raw["type"] as! String; var content = raw[type] as! [String: Any]
        content["rich_text"] = (content["rich_text"] as! [[String: Any]]).map { ["plain_text": ($0["text"] as! [String: Any])["content"]!] }
        blocks[id] = (content.removeValue(forKey: "children") as? [[String: Any]] ?? []).map(stored)
        block[type] = content
        return block
    }
    override func startLoading() {
        let url = request.url!; precondition(url.host == "api.notion.com")
        let id = url.pathComponents[3]; var reply: [String: Any] = [:]
        if Self.status == 200 {
            if request.httpMethod == "GET" {
                precondition(request.httpBody == nil && request.httpBodyStream == nil)
                // Two blocks per page, to exercise the cursor.
                let all = Self.blocks[id] ?? []
                let start = Int(URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "start_cursor" }?.value ?? "0")!
                reply = ["results": Array(all.dropFirst(start).prefix(2)), "next_cursor": start + 2 < all.count ? String(start + 2) as Any : NSNull()]
            } else {
                precondition(request.httpMethod == "PATCH")
                let stream = request.httpBodyStream!; stream.open(); var data = Data(); var buffer = [UInt8](repeating: 0, count: 4096)
                while case let n = stream.read(&buffer, maxLength: 4096), n > 0 { data.append(buffer, count: n) }
                let body = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
                Self.blocks[id, default: []] += (body["children"] as! [[String: Any]]).map(Self.stored)
                Self.writes += 1
                reply = ["results": []]
            }
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: Self.status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: reply))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main struct Verify {
    static func main() async throws {
        URLProtocol.registerClass(FakeNotion.self)
        let page = UUID().uuidString.lowercased()
        func para(_ s: String) -> [String: Any] { ["type": "paragraph", "paragraph": ["rich_text": [["type": "text", "text": ["content": s]]]]] }
        FakeNotion.blocks[page] = ["我的筆記 1", "專注紀錄", "我的筆記 3"].map { FakeNotion.stored(para($0)) }
        let before = FakeNotion.blocks[page]!.map { $0["id"] as! String }
        let logs = [25, 12].enumerated().map { FocusLog(id: UUID(), pageID: page, end: Date(timeIntervalSince1970: 1_797_600_000 + Double($0.offset) * 3600), minutes: $0.element) }
        for log in logs { try await Notion.appendFocus(log.line, to: page, token: "test") }
        let after = FakeNotion.blocks[page]!
        precondition(after.count == 4 && Array(after.map { $0["id"] as! String }.prefix(3)) == before, "existing content must stay")
        precondition(after[3]["type"] as? String == "toggle")
        let lines = FakeNotion.blocks[after[3]["id"] as! String]!
        precondition(lines.count == 2 && FakeNotion.writes == 2)
        try await Notion.appendFocus(logs[0].line, to: page, token: "test")
        precondition(FakeNotion.writes == 2, "a retry must not duplicate")
        FakeNotion.status = 403
        do { try await Notion.appendFocus("x", to: page, token: "test"); preconditionFailure() } catch { print("403 →", error.localizedDescription) }
        print("PASS: appended, existing content kept, pagination, retry not duplicated.", logs[0].line)
    }
}
