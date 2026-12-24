// formula_expression.dart. Custom PID formulas: variables A..H, numbers, + - * / and parentheses
// (Swift: PIDDecoding/FormulaExpression.swift).

enum FormulaErrorKind {
  empty,
  unexpectedCharacter,
  unexpectedToken,
  unexpectedEnd,
  unbalancedParentheses,
  invalidNumber,
}

class FormulaError implements Exception {
  const FormulaError(this.kind, [this.text = '']);

  static const FormulaError empty = FormulaError(FormulaErrorKind.empty);
  static const FormulaError unexpectedEnd =
      FormulaError(FormulaErrorKind.unexpectedEnd);
  static const FormulaError unbalancedParentheses =
      FormulaError(FormulaErrorKind.unbalancedParentheses);

  final FormulaErrorKind kind;

  /// The offending character, token or number; empty for the kinds without one.
  final String text;

  @override
  bool operator ==(Object other) =>
      other is FormulaError && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);

  @override
  String toString() =>
      text.isEmpty ? 'FormulaError.${kind.name}' : 'FormulaError.${kind.name}($text)';
}

/// Equal by source text.
class FormulaExpression {
  FormulaExpression._(this.text, this._root);

  /// Grammar: expr = term {(+|-) term}; term = unary {(*|/) unary}; unary = [+|-] unary | primary;
  /// primary = number | A..H | "(" expr ")". Variables are case-insensitive.
  /// Throws [FormulaError].
  factory FormulaExpression({required String parsing}) {
    final tokens = _tokenize(parsing);
    if (tokens.isEmpty) throw FormulaError.empty;
    final parser = _Parser(tokens);
    final node = parser.parseExpression();
    final extra = parser.peek;
    if (extra != null) {
      if (extra.kind == _TokenKind.close) {
        throw FormulaError.unbalancedParentheses;
      }
      throw FormulaError(FormulaErrorKind.unexpectedToken, extra.describe());
    }
    return FormulaExpression._(parsing, node);
  }

  static FormulaExpression? tryParse(String text) {
    try {
      return FormulaExpression(parsing: text);
    } on FormulaError {
      return null;
    }
  }

  /// The source text as entered by the user.
  final String text;
  final _Node _root;

  /// Evaluates with A = bytes[0], B = bytes[1], ... Null on a missing byte, division by zero or a
  /// result that is not finite.
  double? evaluate(List<int> bytes) {
    final v = _root.eval(bytes);
    return v != null && v.isFinite ? v : null;
  }

  @override
  bool operator ==(Object other) =>
      other is FormulaExpression && other.text == text;

  @override
  int get hashCode => text.hashCode;

  @override
  String toString() => text;
}

abstract class _Node {
  const _Node();
  double? eval(List<int> bytes);
}

class _Number extends _Node {
  const _Number(this.value);
  final double value;

  @override
  double? eval(List<int> bytes) => value;
}

class _Variable extends _Node {
  const _Variable(this.index);
  final int index;

  @override
  double? eval(List<int> bytes) =>
      index < bytes.length ? bytes[index].toDouble() : null;
}

class _Negate extends _Node {
  const _Negate(this.inner);
  final _Node inner;

  @override
  double? eval(List<int> bytes) {
    final v = inner.eval(bytes);
    return v == null ? null : -v;
  }
}

enum _Op { add, sub, mul, div }

class _Binary extends _Node {
  const _Binary(this.op, this.left, this.right);
  final _Op op;
  final _Node left;
  final _Node right;

  @override
  double? eval(List<int> bytes) {
    final a = left.eval(bytes);
    final b = right.eval(bytes);
    if (a == null || b == null) return null;
    switch (op) {
      case _Op.add:
        return a + b;
      case _Op.sub:
        return a - b;
      case _Op.mul:
        return a * b;
      case _Op.div:
        return b == 0 ? null : a / b;
    }
  }
}

enum _TokenKind { number, variable, op, open, close }

class _Token {
  const _Token(this.kind, {this.number = 0, this.index = 0, this.op = ''});

  final _TokenKind kind;
  final double number;
  final int index;
  final String op;

  String describe() {
    switch (kind) {
      case _TokenKind.number:
        return number.toString();
      case _TokenKind.variable:
        return String.fromCharCode(65 + index);
      case _TokenKind.op:
        return op;
      case _TokenKind.open:
        return '(';
      case _TokenKind.close:
        return ')';
    }
  }
}

bool _isDigitOrDot(int c) => (c >= 0x30 && c <= 0x39) || c == 0x2E;

List<_Token> _tokenize(String text) {
  final tokens = <_Token>[];
  final units = text.codeUnits;
  var i = 0;
  while (i < units.length) {
    final c = units[i];
    final char = String.fromCharCode(c);
    if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
      i += 1;
    } else if (char == '+' || char == '-' || char == '*' || char == '/') {
      tokens.add(_Token(_TokenKind.op, op: char));
      i += 1;
    } else if (char == '(') {
      tokens.add(const _Token(_TokenKind.open));
      i += 1;
    } else if (char == ')') {
      tokens.add(const _Token(_TokenKind.close));
      i += 1;
    } else if (_isDigitOrDot(c)) {
      var j = i;
      var dots = 0;
      while (j < units.length && _isDigitOrDot(units[j])) {
        if (units[j] == 0x2E) dots += 1;
        j += 1;
      }
      final literal = text.substring(i, j);
      // Dart does not accept "1.", Swift does.
      final value = dots > 1 || literal == '.'
          ? null
          : double.tryParse(literal.endsWith('.') ? '${literal}0' : literal);
      if (value == null) {
        throw FormulaError(FormulaErrorKind.invalidNumber, literal);
      }
      tokens.add(_Token(_TokenKind.number, number: value));
      i = j;
    } else {
      // Upper-case an ASCII letter.
      final upper = c >= 0x61 && c <= 0x7A ? c - 0x20 : c;
      if (upper < 65 || upper > 72) {
        throw FormulaError(FormulaErrorKind.unexpectedCharacter, char);
      }
      tokens.add(_Token(_TokenKind.variable, index: upper - 65));
      i += 1;
    }
  }
  return tokens;
}

class _Parser {
  _Parser(this.tokens);

  static const int _maxDepth = 64;

  final List<_Token> tokens;
  int _pos = 0;
  int _depth = 0;

  _Token? get peek => _pos < tokens.length ? tokens[_pos] : null;

  /// The next token's operator when it is [a] or [b]; it is consumed.
  String? _takeOp(String a, String b) {
    final t = peek;
    if (t == null || t.kind != _TokenKind.op) return null;
    if (t.op != a && t.op != b) return null;
    _pos += 1;
    return t.op;
  }

  _Node parseExpression() {
    var left = _parseTerm();
    while (true) {
      final op = _takeOp('+', '-');
      if (op == null) return left;
      left = _Binary(op == '+' ? _Op.add : _Op.sub, left, _parseTerm());
    }
  }

  _Node _parseTerm() {
    var left = _parseUnary();
    while (true) {
      final op = _takeOp('*', '/');
      if (op == null) return left;
      left = _Binary(op == '*' ? _Op.mul : _Op.div, left, _parseUnary());
    }
  }

  _Node _parseUnary() {
    final op = _takeOp('+', '-');
    if (op == null) return _parsePrimary();
    _depth += 1;
    if (_depth > _maxDepth) {
      throw FormulaError(FormulaErrorKind.unexpectedToken, op);
    }
    final inner = _parseUnary();
    _depth -= 1;
    return op == '-' ? _Negate(inner) : inner;
  }

  _Node _parsePrimary() {
    final t = peek;
    if (t == null) throw FormulaError.unexpectedEnd;
    _pos += 1;
    switch (t.kind) {
      case _TokenKind.number:
        return _Number(t.number);
      case _TokenKind.variable:
        return _Variable(t.index);
      case _TokenKind.open:
        _depth += 1;
        if (_depth > _maxDepth) {
          throw const FormulaError(FormulaErrorKind.unexpectedToken, '(');
        }
        final inner = parseExpression();
        final close = peek;
        if (close == null || close.kind != _TokenKind.close) {
          throw FormulaError.unbalancedParentheses;
        }
        _pos += 1;
        _depth -= 1;
        return inner;
      case _TokenKind.close:
        throw const FormulaError(FormulaErrorKind.unexpectedToken, ')');
      case _TokenKind.op:
        throw FormulaError(FormulaErrorKind.unexpectedToken, t.op);
    }
  }
}
