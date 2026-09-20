import Foundation

/// 数値欄に入れた "1920/3 + 10" のような式を評価する。数値、+ - * /、括弧、単項マイナスだけを扱う。
public enum ArithmeticExpression {
    public static func evaluate(_ text: String) -> Double? {
        var parser = Parser(text)
        guard let value = parser.parseExpression(), parser.isAtEnd, value.isFinite else { return nil }
        return value
    }

    private struct Parser {
        private let chars: [Character]
        private var index = 0

        init(_ text: String) {
            chars = Array(text.replacingOccurrences(of: ",", with: "").filter { !$0.isWhitespace })
        }

        var isAtEnd: Bool { index >= chars.count }

        private var current: Character? { isAtEnd ? nil : chars[index] }

        mutating func parseExpression() -> Double? {
            guard var value = parseTerm() else { return nil }
            while let op = current, op == "+" || op == "-" {
                index += 1
                guard let rhs = parseTerm() else { return nil }
                value = op == "+" ? value + rhs : value - rhs
            }
            return value
        }

        private mutating func parseTerm() -> Double? {
            guard var value = parseFactor() else { return nil }
            while let op = current, op == "*" || op == "/" || op == "×" || op == "÷" {
                index += 1
                guard let rhs = parseFactor() else { return nil }
                value = (op == "*" || op == "×") ? value * rhs : value / rhs
            }
            return value
        }

        private mutating func parseFactor() -> Double? {
            guard let c = current else { return nil }
            if c == "-" {
                index += 1
                return parseFactor().map { -$0 }
            }
            if c == "+" {
                index += 1
                return parseFactor()
            }
            if c == "(" {
                index += 1
                guard let value = parseExpression(), current == ")" else { return nil }
                index += 1
                return value
            }
            var text = ""
            while let d = current, d.isNumber || d == "." {
                text.append(d)
                index += 1
            }
            return text.isEmpty ? nil : Double(text)
        }
    }
}
