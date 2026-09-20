import Testing
@testable import KasaneCore

@Suite struct ArithmeticExpressionTests {
    @Test func evaluatesBasicArithmetic() {
        #expect(ArithmeticExpression.evaluate("1920/3") == 640)
        #expect(ArithmeticExpression.evaluate("(1 + 2) * 3") == 9)
        #expect(ArithmeticExpression.evaluate("-4+10") == 6)
        #expect(ArithmeticExpression.evaluate("12.5") == 12.5)
        #expect(ArithmeticExpression.evaluate("1,080/2") == 540)
    }

    @Test func rejectsGarbage() {
        #expect(ArithmeticExpression.evaluate("abc") == nil)
        #expect(ArithmeticExpression.evaluate("1/0") == nil)
        #expect(ArithmeticExpression.evaluate("(1+2") == nil)
        #expect(ArithmeticExpression.evaluate("") == nil)
    }
}
