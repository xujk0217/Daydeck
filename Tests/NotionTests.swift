import Foundation

/// Stands in for api.notion.com with a database whose names differ from any default. Nothing leaves this process.
final class FakeDatabase: URLProtocol {
    static var sent: [(path: String, body: [String: Any])] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    static func page(_ status: String?, _ day: String?) -> [String: Any] {
        ["id": "11111111-1111-1111-1111-111111111111", "url": "https://example.com/p", "properties": [
            "Title": ["title": [["plain_text": "Essay"]]], "Stage": ["select": status.map { ["name": $0] } as Any? ?? NSNull()],
            "Deadline": ["date": day.map { ["start": $0] } as Any? ?? NSNull()]]]
    }

    override func startLoading() {
        let url = request.url!
        var body: [String: Any] = [:]
        if let stream = request.httpBodyStream {
            stream.open()
            var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
            while case let count = stream.read(&buffer, maxLength: 4096), count > 0 { data.append(buffer, count: count) }
            body = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        }
        Self.sent.append((url.path, body))
        let reply: [String: Any]
        if url.path.contains("/databases/") {
            reply = ["title": [["plain_text": "School"]], "data_sources": [["id": "src-1", "name": "School"]]]
        } else if url.path.hasSuffix("/query") {
            reply = ["results": [Self.page("Writing", "2026-01-02"), Self.page("Someday", "2026-01-03"), Self.page(nil, "2026-01-04")], "next_cursor": NSNull()]
        } else if url.path.contains("/data_sources/") {
            reply = ["properties": [
                "Title": ["type": "title", "title": [:]], "Created": ["type": "date", "date": [:]], "Deadline": ["type": "date", "date": [:]],
                "Stage": ["type": "select", "select": ["options": [["id": "a", "name": "Todo"], ["id": "b", "name": "Writing"], ["id": "c", "name": "Complete"]]]]]]
        } else {
            reply = Self.page("Complete", "2026-01-02")
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: reply))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main struct NotionTests {
    static func main() async throws {
        let id = "0123456789abcdef0123456789ABCDEF", dashed = "01234567-89ab-cdef-0123-456789abcdef"
        for link in ["https://www.notion.so/team/My-Tasks-\(id)?v=ffffffffffffffffffffffffffffffff", "https://www.notion.so/\(id)", id, dashed, " \(id)?v=1 "] {
            precondition(NotionDatabase.identifier(in: link) == dashed, link)
        }
        for link in ["", "https://www.notion.so/", "https://www.notion.so/page?v=\(id)", "hello"] { precondition(NotionDatabase.identifier(in: link) == nil, link) }

        // A status property is mapped through its groups, whatever the options are called or ordered.
        let status = NotionDatabase.Property(name: "狀態", type: "status", options: ["封存", "做", "等", "好"], groups: [["等"], ["做"], ["好", "封存"]])
        let grouped = NotionDatabase(source: "s", link: "", title: "", properties: [.init(name: "名", type: "title"), .init(name: "日期", type: "date"), status])!
        precondition(grouped.pending == "等" && grouped.active == "做" && grouped.done == "好" && grouped.statusType == "status")
        precondition(NotionDatabase(source: "s", link: "", title: "", properties: [.init(name: "名", type: "title"), status]) == nil, "a date is required")
        precondition(NotionDatabase(source: "s", link: "", title: "", properties: [.init(name: "名", type: "title"), .init(name: "日", type: "date")]) == nil, "a status is required")

        URLProtocol.registerClass(FakeDatabase.self)
        let database = try await Notion.inspect("https://www.notion.so/\(id)", token: "t")
        precondition(database.title == "School" && database.source == "src-1" && database.nameProperty == "Title" && database.dateProperty == "Deadline")
        precondition(database.statusProperty == "Stage" && database.statusType == "select" && [database.pending, database.active, database.done] == ["Todo", "Writing", "Complete"])
        let copy = try JSONDecoder().decode(NotionDatabase.self, from: JSONEncoder().encode(database))
        precondition(copy == database)

        let tasks = try await Notion.fetch(database, token: "t")
        precondition(tasks.map(\.Name) == ["Essay", "Essay", "Essay"] && tasks.map(\.statusLabel) == ["進行中", "Someday", "未完成"] && tasks[0].due == "2026-01-02")
        let query = FakeDatabase.sent.last { $0.path.hasSuffix("/query") }!.body
        let text = String(decoding: try JSONSerialization.data(withJSONObject: query), as: UTF8.self)
        precondition(text.contains("Stage") && text.contains("Complete") && text.contains("Deadline") && text.contains("select"), text)

        let done = try await Notion.update(tasks[0], edit: .status(.completed), in: database, token: "t")
        precondition(done.Status == TaskStatus.completed.rawValue)
        let change = (FakeDatabase.sent.last!.body["properties"] as! [String: Any])["Stage"] as! [String: [String: String]]
        precondition(change == ["select": ["name": "Complete"]])
        _ = try await Notion.create(name: "New", date: Date(), in: database, token: "t")
        let made = FakeDatabase.sent.last!.body["properties"] as! [String: Any]
        precondition(Set(made.keys) == ["Title", "Stage", "Deadline"])
        print("PASS: links, property mapping, reading, editing and creating with custom names")
    }
}
