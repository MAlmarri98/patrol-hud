// CustomPID.swift (WP1). User-defined PIDs (e.g. Nissan-specific) entered in the app.
import Foundation

public struct CustomPID: Identifiable, Sendable, Codable, Equatable {
    public var id: UUID
    public var name: String
    public var unit: String
    /// Optional ATSH value, e.g. "7E1".
    public var header: String?
    /// Hex request, e.g. "2101" or "221234"; must pass RawCommandPolicy.
    public var command: String
    /// Index of byte A after the positive-response echo bytes.
    public var dataOffset: Int
    public var formula: FormulaExpression
    public var range: ClosedRange<Double>
    /// .slow or .verySlow only.
    public var pollClass: PollClass
    public var enabled: Bool

    public init(id: UUID = UUID(), name: String, unit: String, header: String? = nil, command: String,
                dataOffset: Int, formula: FormulaExpression, range: ClosedRange<Double>,
                pollClass: PollClass = .slow, enabled: Bool = true) {
        self.id = id
        self.name = name
        self.unit = unit
        self.header = header
        self.command = command
        self.dataOffset = dataOffset
        self.formula = formula
        self.range = range
        self.pollClass = pollClass
        self.enabled = enabled
    }
}
