// FormulaExpression.swift (WP1). Custom PID formulas: variables A..H, numbers, + - * / and parentheses.
import Foundation

/// Parse errors for `FormulaExpression`. (Added by WP0: referenced by PLAN 3.1 but not defined there.)
public enum FormulaError: Error, Sendable, Equatable {
    case empty
    case unexpectedCharacter(String)
    case unexpectedToken(String)
    case unexpectedEnd
    case unbalancedParentheses
    case invalidNumber(String)
}

/// Codable as its source text (decoding re-parses). Equatable by source text.
public struct FormulaExpression: Sendable, Codable, Equatable {
    /// The source text as entered by the user.
    public let text: String
    private let root: Node

    indirect enum Node: Sendable {
        case number(Double)
        case variable(Int)          // 0 = A ... 7 = H
        case negate(Node)
        case binary(Op, Node, Node)
    }

    enum Op: Sendable { case add, sub, mul, div }

    enum Token: Sendable, Equatable {
        case number(Double)
        case variable(Int)
        case op(Character)          // + - * /
        case open, close
    }

    /// Grammar: expr = term {(+|-) term}; term = unary {(*|/) unary}; unary = [+|-] unary | primary;
    /// primary = number | A..H | "(" expr ")". Variables are case-insensitive.
    public init(parsing text: String) throws(FormulaError) {
        let tokens = try Self.tokenize(text)
        if tokens.isEmpty { throw FormulaError.empty }
        var parser = Parser(tokens: tokens)
        let node = try parser.parseExpression()
        if let extra = parser.peek {
            if extra == .close { throw FormulaError.unbalancedParentheses }
            throw FormulaError.unexpectedToken(Self.describe(extra))
        }
        self.text = text
        self.root = node
    }

    /// Evaluates with A = bytes[0], B = bytes[1], ... nil on missing byte, divide by zero or non-finite result.
    public func evaluate(_ bytes: [UInt8]) -> Double? {
        guard let v = Self.eval(root, bytes), v.isFinite else { return nil }
        return v
    }

    private static func eval(_ node: Node, _ bytes: [UInt8]) -> Double? {
        switch node {
        case .number(let n):
            return n
        case .variable(let i):
            return i < bytes.count ? Double(bytes[i]) : nil
        case .negate(let inner):
            guard let v = eval(inner, bytes) else { return nil }
            return -v
        case .binary(let op, let l, let r):
            guard let a = eval(l, bytes), let b = eval(r, bytes) else { return nil }
            switch op {
            case .add: return a + b
            case .sub: return a - b
            case .mul: return a * b
            case .div: return b == 0 ? nil : a / b
            }
        }
    }

    private static func describe(_ t: Token) -> String {
        switch t {
        case .number(let n): return String(n)
        case .variable(let i): return String(UnicodeScalar(UInt8(65 + i)))
        case .op(let c): return String(c)
        case .open: return "("
        case .close: return ")"
        }
    }

    private static func tokenize(_ text: String) throws(FormulaError) -> [Token] {
        var tokens: [Token] = []
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == " " || c == "\t" || c == "\n" || c == "\r" {
                i += 1
            } else if c == "+" || c == "-" || c == "*" || c == "/" {
                tokens.append(.op(c))
                i += 1
            } else if c == "(" {
                tokens.append(.open)
                i += 1
            } else if c == ")" {
                tokens.append(.close)
                i += 1
            } else if c.isASCII, c.isNumber || c == "." {
                var j = i
                var dots = 0
                while j < chars.count, chars[j].isASCII, chars[j].isNumber || chars[j] == "." {
                    if chars[j] == "." { dots += 1 }
                    j += 1
                }
                let literal = String(chars[i..<j])
                guard dots <= 1, literal != ".", let n = Double(literal) else {
                    throw FormulaError.invalidNumber(literal)
                }
                tokens.append(.number(n))
                i = j
            } else if c.isASCII, c.isLetter {
                let upper = Character(c.uppercased())
                guard let ascii = upper.asciiValue, ascii >= 65, ascii <= 72 else {
                    throw FormulaError.unexpectedCharacter(String(c))
                }
                tokens.append(.variable(Int(ascii) - 65))
                i += 1
            } else {
                throw FormulaError.unexpectedCharacter(String(c))
            }
        }
        return tokens
    }

    private struct Parser {
        let tokens: [Token]
        var pos = 0
        var depth = 0

        init(tokens: [Token]) { self.tokens = tokens }

        var peek: Token? { pos < tokens.count ? tokens[pos] : nil }

        mutating func parseExpression() throws(FormulaError) -> Node {
            var left = try parseTerm()
            while let t = peek, case .op(let c) = t, c == "+" || c == "-" {
                pos += 1
                let right = try parseTerm()
                left = .binary(c == "+" ? .add : .sub, left, right)
            }
            return left
        }

        mutating func parseTerm() throws(FormulaError) -> Node {
            var left = try parseUnary()
            while let t = peek, case .op(let c) = t, c == "*" || c == "/" {
                pos += 1
                let right = try parseUnary()
                left = .binary(c == "*" ? .mul : .div, left, right)
            }
            return left
        }

        mutating func parseUnary() throws(FormulaError) -> Node {
            if let t = peek, case .op(let c) = t, c == "-" || c == "+" {
                pos += 1
                depth += 1
                defer { depth -= 1 }
                if depth > 64 { throw FormulaError.unexpectedToken(String(c)) }
                let inner = try parseUnary()
                return c == "-" ? .negate(inner) : inner
            }
            return try parsePrimary()
        }

        mutating func parsePrimary() throws(FormulaError) -> Node {
            guard let t = peek else { throw FormulaError.unexpectedEnd }
            pos += 1
            switch t {
            case .number(let n):
                return .number(n)
            case .variable(let i):
                return .variable(i)
            case .open:
                depth += 1
                defer { depth -= 1 }
                if depth > 64 { throw FormulaError.unexpectedToken("(") }
                let inner = try parseExpression()
                guard let close = peek, close == .close else { throw FormulaError.unbalancedParentheses }
                pos += 1
                return inner
            case .close:
                throw FormulaError.unexpectedToken(")")
            case .op(let c):
                throw FormulaError.unexpectedToken(String(c))
            }
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        do {
            try self.init(parsing: text)
        } catch {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Invalid formula \"\(text)\": \(error)")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }

    public static func == (lhs: FormulaExpression, rhs: FormulaExpression) -> Bool {
        lhs.text == rhs.text
    }
}
