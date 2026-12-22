import Foundation

/// The target's recipe *before* Bob applies a proposed edit. Block diagnostics
/// locate a line in the note, unlike capture diagnostics over the draft.
public struct CaptureSaseBlockRecord: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable {
        case absent
        case present
        case invalid
        case unknown

        public init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer().decode(String.self)
            self = State(rawValue: value) ?? .unknown
        }
    }

    public struct Diagnostic: Codable, Equatable, Sendable {
        public let code: String
        public let line: Int?
        public let message: String
    }

    public let state: State
    /// The recipe under the opener. Empty for a block that only names a
    /// machine.
    public let text: String?
    /// The machine the block's opener names (grammar 54); nil runs on the
    /// default one. Bob owns the name, so the Mac shows it as sent.
    public let machine: String?
    public let line: Int?
    public let revision: String?
    public let diagnostics: [Diagnostic]

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        state = try values.decodeIfPresent(State.self, forKey: .state) ?? .unknown
        text = try values.decodeIfPresent(String.self, forKey: .text)
        machine = (try? values.decodeIfPresent(String.self, forKey: .machine)) ?? nil
        line = try values.decodeIfPresent(Int.self, forKey: .line)
        revision = try values.decodeIfPresent(String.self, forKey: .revision)
        diagnostics = try values.decodeIfPresent([Diagnostic].self, forKey: .diagnostics) ?? []
    }
}
