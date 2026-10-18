import Foundation

/// ISF の `PASSES` の `WIDTH` / `HEIGHT` に書く式 (`$WIDTH / 2.0`、`floor($WIDTH * $scale)` など) を計算する。
///
/// 四則演算、べき乗 (`^`)、括弧、比較 (`<` `>` `<=` `>=` `==` `!=`、真なら 1)、`$名前` の変数と、
/// よく使う関数 (floor, ceil, round, abs, min, max, pow, sqrt, clamp) だけを扱う。
/// 数値欄の `ArithmeticExpression` はカンマを桁区切りとして消すので、関数の引数を書けるこちらとは分けている。
public enum ISFExpression {
    /// 計算できなければ nil。
    public static func evaluate(_ text: String, variables: [String: Double]) -> Double? {
        var parser = Parser(characters: Array(text), variables: variables)
        guard let value = parser.comparison() else { return nil }
        parser.skipSpaces()
        return parser.index == parser.characters.count ? value : nil
    }

    private struct Parser {
        let characters: [Character]
        let variables: [String: Double]
        var index = 0

        mutating func skipSpaces() {
            while index < characters.count, characters[index].isWhitespace { index += 1 }
        }

        mutating func consume(_ token: String) -> Bool {
            skipSpaces()
            let token = Array(token)
            guard index + token.count <= characters.count, Array(characters[index..<index + token.count]) == token else { return false }
            index += token.count
            return true
        }

        mutating func comparison() -> Double? {
            guard var value = sum() else { return nil }
            while true {
                let operators: [(String, (Double, Double) -> Bool)] = [
                    ("<=", (<=)), (">=", (>=)), ("==", (==)), ("!=", (!=)), ("<", (<)), (">", (>)),
                ]
                guard let (_, compare) = operators.first(where: { consume($0.0) }) else { return value }
                guard let rhs = sum() else { return nil }
                value = compare(value, rhs) ? 1 : 0
            }
        }

        mutating func sum() -> Double? {
            guard var value = product() else { return nil }
            while true {
                if consume("+") {
                    guard let rhs = product() else { return nil }
                    value += rhs
                } else if consume("-") {
                    guard let rhs = product() else { return nil }
                    value -= rhs
                } else {
                    return value
                }
            }
        }

        mutating func product() -> Double? {
            guard var value = power() else { return nil }
            while true {
                if consume("*") {
                    guard let rhs = power() else { return nil }
                    value *= rhs
                } else if consume("/") {
                    guard let rhs = power() else { return nil }
                    value /= rhs
                } else if consume("%") {
                    guard let rhs = power() else { return nil }
                    value = value.truncatingRemainder(dividingBy: rhs)
                } else {
                    return value
                }
            }
        }

        mutating func power() -> Double? {
            guard let base = unary() else { return nil }
            guard consume("^") else { return base }
            guard let exponent = power() else { return nil }
            return pow(base, exponent)
        }

        mutating func unary() -> Double? {
            if consume("-") { return unary().map { -$0 } }
            if consume("+") { return unary() }
            return primary()
        }

        mutating func primary() -> Double? {
            skipSpaces()
            guard index < characters.count else { return nil }
            if consume("(") {
                guard let value = comparison(), consume(")") else { return nil }
                return value
            }
            if consume("$") {
                return variables[identifier()]
            }
            let character = characters[index]
            if character.isNumber || character == "." {
                return number()
            }
            let name = identifier()
            guard !name.isEmpty, consume("(") else { return nil }
            var arguments: [Double] = []
            if !consume(")") {
                repeat {
                    guard let argument = comparison() else { return nil }
                    arguments.append(argument)
                } while consume(",")
                guard consume(")") else { return nil }
            }
            return call(name.lowercased(), arguments)
        }

        mutating func identifier() -> String {
            let start = index
            while index < characters.count, characters[index].isLetter || characters[index].isNumber || characters[index] == "_" {
                index += 1
            }
            return String(characters[start..<index])
        }

        mutating func number() -> Double? {
            let start = index
            while index < characters.count, characters[index].isNumber || characters[index] == "." { index += 1 }
            // 1e3, 2.5E-2
            if index < characters.count, characters[index] == "e" || characters[index] == "E" {
                var end = index + 1
                if end < characters.count, characters[end] == "-" || characters[end] == "+" { end += 1 }
                if end < characters.count, characters[end].isNumber {
                    index = end
                    while index < characters.count, characters[index].isNumber { index += 1 }
                }
            }
            return Double(String(characters[start..<index]))
        }

        func call(_ name: String, _ a: [Double]) -> Double? {
            switch (name, a.count) {
            case ("floor", 1): return a[0].rounded(.down)
            case ("ceil", 1): return a[0].rounded(.up)
            case ("round", 1): return a[0].rounded()
            case ("abs", 1): return abs(a[0])
            case ("sqrt", 1): return a[0].squareRoot()
            case ("min", 2...): return a.min()
            case ("max", 2...): return a.max()
            case ("pow", 2): return pow(a[0], a[1])
            case ("clamp", 3): return min(max(a[0], a[1]), a[2])
            default: return nil
            }
        }
    }
}
