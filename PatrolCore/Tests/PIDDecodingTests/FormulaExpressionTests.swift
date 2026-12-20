import Testing
import Foundation
@testable import PIDDecoding

@Suite("Custom PID formula parser")
struct FormulaExpressionTests {
    private func eval(_ text: String, _ bytes: [UInt8] = []) throws -> Double? {
        try FormulaExpression(parsing: text).evaluate(bytes)
    }

    @Test func variablesAndArithmetic() throws {
        #expect(try eval("A", [7]) == 7)
        #expect(try eval("A+B", [1, 2]) == 3)
        #expect(try eval("A-B", [5, 2]) == 3)
        #expect(try eval("A*B", [3, 4]) == 12)
        #expect(try eval("A/B", [9, 3]) == 3)
        #expect(try eval("(256*A+B)/4", [0x1A, 0xF8]) == 1726)
        #expect(try eval("A-40", [0x69]) == 65)
        #expect(try eval("A*100/255", [0xFF]) == 100)
    }

    @Test func precedence() throws {
        #expect(try eval("2+3*4") == 14)
        #expect(try eval("(2+3)*4") == 20)
        #expect(try eval("10-4-3") == 3)      // left associative
        #expect(try eval("100/10/5") == 2)
        #expect(try eval("2*3+4*5") == 26)
    }

    @Test func unary() throws {
        #expect(try eval("-A", [5]) == -5)
        #expect(try eval("--A", [5]) == 5)
        #expect(try eval("+A", [5]) == 5)
        #expect(try eval("3*-2") == -6)
        #expect(try eval("-(1+2)") == -3)
    }

    @Test func numbersAndSpaces() throws {
        #expect(try eval(" 0.5 * A ", [10]) == 5)
        #expect(try eval(".5+.5") == 1)
        #expect(try eval("1.25") == 1.25)
    }

    @Test func caseInsensitive() throws {
        #expect(try eval("a+b", [1, 2]) == 3)
        #expect(try eval("h", [0, 0, 0, 0, 0, 0, 0, 9]) == 9)
    }

    @Test func allVariables() throws {
        let bytes: [UInt8] = [1, 2, 3, 4, 5, 6, 7, 8]
        #expect(try eval("A+B+C+D+E+F+G+H", bytes) == 36)
    }

    @Test func missingByteIsNil() throws {
        #expect(try eval("A+B", [1]) == nil)
        #expect(try eval("C", [1, 2]) == nil)
        #expect(try eval("A", []) == nil)
    }

    @Test func divideByZeroIsNil() throws {
        #expect(try eval("A/B", [1, 0]) == nil)
        #expect(try eval("1/0") == nil)
        #expect(try eval("1/(A-A)", [4]) == nil)
    }

    @Test func parseErrors() {
        #expect(throws: FormulaError.self) { try FormulaExpression(parsing: "") }
        #expect(throws: FormulaError.self) { try FormulaExpression(parsing: "   ") }
        #expect(throws: FormulaError.self) { try FormulaExpression(parsing: "A+") }
        #expect(throws: FormulaError.self) { try FormulaExpression(parsing: "*A") }
        #expect(throws: FormulaError.self) { try FormulaExpression(parsing: "(A+B") }
        #expect(throws: FormulaError.self) { try FormulaExpression(parsing: "A+B)") }
        #expect(throws: FormulaError.self) { try FormulaExpression(parsing: "A B") }
        #expect(throws: FormulaError.self) { try FormulaExpression(parsing: "Z+1") }
        #expect(throws: FormulaError.self) { try FormulaExpression(parsing: "1..2") }
        #expect(throws: FormulaError.self) { try FormulaExpression(parsing: "A^2") }
        #expect(throws: FormulaError.self) { try FormulaExpression(parsing: "system(1)") }
    }

    @Test func specificErrors() {
        #expect(throws: FormulaError.empty) { try FormulaExpression(parsing: "") }
        #expect(throws: FormulaError.unexpectedEnd) { try FormulaExpression(parsing: "A+") }
        #expect(throws: FormulaError.unbalancedParentheses) { try FormulaExpression(parsing: "(A") }
        #expect(throws: FormulaError.unbalancedParentheses) { try FormulaExpression(parsing: "A)") }
    }

    @Test func deepNestingRejectedNotCrashing() {
        let text = String(repeating: "(", count: 500) + "1" + String(repeating: ")", count: 500)
        #expect(throws: FormulaError.self) { try FormulaExpression(parsing: text) }
    }

    @Test func codableRoundTrip() throws {
        let f = try FormulaExpression(parsing: "(256*A+B)/4")
        let data = try JSONEncoder().encode(f)
        let back = try JSONDecoder().decode(FormulaExpression.self, from: data)
        #expect(back == f)
        #expect(back.text == "(256*A+B)/4")
        #expect(back.evaluate([0x1A, 0xF8]) == 1726)
    }

    @Test func decodingInvalidFormulaFails() {
        let data = Data("\"A+\"".utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(FormulaExpression.self, from: data) }
    }

    @Test func customPIDRoundTrip() throws {
        let pid = CustomPID(name: "Test", unit: "C", header: "7E1", command: "2101", dataOffset: 2,
                            formula: try FormulaExpression(parsing: "A-40"), range: -40...215,
                            pollClass: .slow, enabled: true)
        let data = try JSONEncoder().encode(pid)
        let back = try JSONDecoder().decode(CustomPID.self, from: data)
        #expect(back == pid)
        #expect(back.formula.evaluate([0x69]) == 65)
    }
}
