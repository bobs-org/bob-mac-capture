import Foundation

/// Snapshot for one request. A new version invalidates work even across close/reopen.
public struct SaseLspDocument: Equatable, Sendable {
    public let item: Int
    public let uri: String
    public let project: String?
    public let text: String
    public let version: Int
    fileprivate var requestedProject: String?

    init(
        item: Int, uri: String, project: String?, text: String, version: Int,
        requestedProject: String? = nil
    ) {
        self.item = item
        self.uri = uri
        self.project = project
        self.text = text
        self.version = version
        self.requestedProject = requestedProject
    }

    public static func uri(item: Int, project: String?) -> String {
        let allowed = CharacterSet(
            charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let label = project?.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        let query = label.isEmpty ? "" : "project=\(label)&"
        return "sase-block://capture/\(item)?\(query)bob_block=1"
    }

    var identifier: SaseLspObject { ["uri": uri] }
}

/// Owned by SaseLspSession. Only the peer that rejected a label remembers it as unbound.
struct SaseLspDocuments {
    private(set) var open: [Int: SaseLspDocument] = [:]
    private var unbound: Set<String> = []
    private var version = 0

    mutating func sync(
        _ peer: SaseLspConnection, item: Int, text: String, project: String?
    ) -> SaseLspDocument {
        let label = project.flatMap { $0.isEmpty || unbound.contains($0) ? nil : $0 }
        let sameURI = open[item].map { $0.project == label } ?? false
        if sameURI, var existing = open[item], existing.text.utf8.elementsEqual(text.utf8) {
            existing.requestedProject = project
            open[item] = existing
            return existing
        }
        if !sameURI { close(peer, item: item) }
        version += 1
        let document = SaseLspDocument(
            item: item, uri: SaseLspDocument.uri(item: item, project: label),
            project: label, text: text, version: version,
            requestedProject: project)
        open[item] = document
        var params = document.identifier
        params["version"] = document.version
        if !sameURI {
            params["languageId"] = "sase"
            params["text"] = text
            peer.notify("textDocument/didOpen", ["textDocument": params])
        } else {
            peer.notify(
                "textDocument/didChange",
                ["textDocument": params, "contentChanges": [["text": text]]])
        }
        return document
    }

    mutating func close(_ peer: SaseLspConnection?, item: Int) {
        if let previous = open.removeValue(forKey: item) {
            peer?.notify("textDocument/didClose", ["textDocument": previous.identifier])
        }
    }

    mutating func reject(_ label: String, on peer: SaseLspConnection) -> [SaseLspDocument] {
        unbound.insert(label)
        let affected = open.values.filter { $0.project == label }
        return affected.map { sync(peer, item: $0.item, text: $0.text, project: label) }
    }

    mutating func replay(on peer: SaseLspConnection) -> [SaseLspDocument] {
        let previous = open
        open.removeAll()
        unbound.removeAll()
        return previous.values.map {
            sync(peer, item: $0.item, text: $0.text, project: $0.requestedProject)
        }
    }
}
