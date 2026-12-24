// custom_pid.dart. Helpers for user-defined PIDs (Swift: PIDDecoding/CustomPID.swift).
// The data type is in interfaces.dart; its formula is kept as text.

import '../interfaces.dart';
import 'formula_expression.dart';

extension CustomPIDFormula on CustomPID {
  /// The parsed formula, or null when the text is not a valid formula.
  FormulaExpression? get parsedFormula => FormulaExpression.tryParse(formula);
}
