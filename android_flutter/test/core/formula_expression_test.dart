import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/interfaces.dart';
import 'package:app/core/pid/custom_pid.dart';
import 'package:app/core/pid/formula_expression.dart';

void main() {
  group('FormulaExpressionTests', () {
    double? eval(String text, [List<int> bytes = const <int>[]]) =>
      FormulaExpression(parsing: text).evaluate(bytes);

    test('variablesAndArithmetic', () {
      expect(eval('A', [7]), 7);
      expect(eval('A+B', [1, 2]), 3);
      expect(eval('A-B', [5, 2]), 3);
      expect(eval('A*B', [3, 4]), 12);
      expect(eval('A/B', [9, 3]), 3);
      expect(eval('(256*A+B)/4', [0x1A, 0xF8]), 1726);
      expect(eval('A-40', [0x69]), 65);
      expect(eval('A*100/255', [0xFF]), 100);
    });

    test('precedence', () {
      expect(eval('2+3*4'), 14);
      expect(eval('(2+3)*4'), 20);
      expect(eval('10-4-3'), 3);      // left associative
      expect(eval('100/10/5'), 2);
      expect(eval('2*3+4*5'), 26);
    });

    test('unary', () {
      expect(eval('-A', [5]), -5);
      expect(eval('--A', [5]), 5);
      expect(eval('+A', [5]), 5);
      expect(eval('3*-2'), -6);
      expect(eval('-(1+2)'), -3);
    });

    test('numbersAndSpaces', () {
      expect(eval(' 0.5 * A ', [10]), 5);
      expect(eval('.5+.5'), 1);
      expect(eval('1.25'), 1.25);
    });

    test('caseInsensitive', () {
      expect(eval('a+b', [1, 2]), 3);
      expect(eval('h', [0, 0, 0, 0, 0, 0, 0, 9]), 9);
    });

    test('allVariables', () {
      final bytes = [1, 2, 3, 4, 5, 6, 7, 8];
      expect(eval('A+B+C+D+E+F+G+H', bytes), 36);
    });

    test('missingByteIsNil', () {
      expect(eval('A+B', [1]), isNull);
      expect(eval('C', [1, 2]), isNull);
      expect(eval('A', []), isNull);
    });

    test('divideByZeroIsNil', () {
      expect(eval('A/B', [1, 0]), isNull);
      expect(eval('1/0'), isNull);
      expect(eval('1/(A-A)', [4]), isNull);
    });

    test('parseErrors', () {
      expect(() => FormulaExpression(parsing: ''), throwsA(isA<FormulaError>()));
      expect(() => FormulaExpression(parsing: '   '), throwsA(isA<FormulaError>()));
      expect(() => FormulaExpression(parsing: 'A+'), throwsA(isA<FormulaError>()));
      expect(() => FormulaExpression(parsing: '*A'), throwsA(isA<FormulaError>()));
      expect(() => FormulaExpression(parsing: '(A+B'), throwsA(isA<FormulaError>()));
      expect(() => FormulaExpression(parsing: 'A+B)'), throwsA(isA<FormulaError>()));
      expect(() => FormulaExpression(parsing: 'A B'), throwsA(isA<FormulaError>()));
      expect(() => FormulaExpression(parsing: 'Z+1'), throwsA(isA<FormulaError>()));
      expect(() => FormulaExpression(parsing: '1..2'), throwsA(isA<FormulaError>()));
      expect(() => FormulaExpression(parsing: 'A^2'), throwsA(isA<FormulaError>()));
      expect(() => FormulaExpression(parsing: 'system(1)'), throwsA(isA<FormulaError>()));
    });

    test('specificErrors', () {
      expect(() => FormulaExpression(parsing: ''), throwsA(FormulaError.empty));
      expect(() => FormulaExpression(parsing: 'A+'), throwsA(FormulaError.unexpectedEnd));
      expect(() => FormulaExpression(parsing: '(A'), throwsA(FormulaError.unbalancedParentheses));
      expect(() => FormulaExpression(parsing: 'A)'), throwsA(FormulaError.unbalancedParentheses));
    });

    test('deepNestingRejectedNotCrashing', () {
      final text = '${'(' * 500}1${')' * 500}';
      expect(() => FormulaExpression(parsing: text), throwsA(isA<FormulaError>()));
    });

    // The app stores a formula as its text, so the round trip is text -> formula.
    test('codableRoundTrip', () {
      final f = FormulaExpression(parsing: '(256*A+B)/4');
      final data = jsonEncode(f.text);
      final back = FormulaExpression(parsing: jsonDecode(data) as String);
      expect(back, f);
      expect(back.text, '(256*A+B)/4');
      expect(back.evaluate([0x1A, 0xF8]), 1726);
    });

    test('decodingInvalidFormulaFails', () {
      expect(FormulaExpression.tryParse(jsonDecode('"A+"') as String), isNull);
    });

    // The JSON form of a CustomPID belongs to app_settings.dart (part B). Checked here: equality by
    // value and the parsed formula.
    test('customPIDRoundTrip', () {
      CustomPID make() => const CustomPID(
        id: '3F2504E0-4F89-41D3-9A0C-0305E82C3301',
        name: 'Test',
        unit: 'C',
        header: '7E1',
        command: '2101',
        dataOffset: 2,
        formula: 'A-40',
        range: NumRange(-40, 215),
        pollClass: PollClass.slow,
        enabled: true,
      );
      expect(make(), make());
      expect(make().parsedFormula?.evaluate([0x69]), 65);
    });
  });
}
