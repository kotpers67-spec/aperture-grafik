import 'dart:math' as math;

/// Input variables (in major currency units, hours, and 0/1 booleans)
/// supplied to [FormulaEngine.evaluate].
class FormulaContext {
  const FormulaContext({
    this.daily = 0.0,
    this.hourly = 0.0,
    this.hours = 0.0,
    this.rev = 0.0,
    this.revPercent = 0.0,
    this.tips = 0.0,
    this.bonus = 0.0,
    this.penalty = 0.0,
    this.mult = 1.0,
    this.tax = 0.0,
    this.isHoliday = 0.0,
    this.isNight = 0.0,
    this.shifts = 0.0,
  });

  final double daily;
  final double hourly;
  final double hours;
  final double rev;
  final double revPercent;
  final double tips;
  final double bonus;
  final double penalty;
  final double mult;
  final double tax;
  final double isHoliday;
  final double isNight;
  final double shifts;

  double resolve(String name) {
    final raw = switch (name) {
      'daily' => daily,
      'hourly' => hourly,
      'hours' => hours,
      'rev' => rev,
      'revPercent' => revPercent,
      'tips' => tips,
      'bonus' => bonus,
      'penalty' => penalty,
      'mult' => mult,
      'tax' => tax,
      'isHoliday' => isHoliday,
      'isNight' => isNight,
      'shifts' => shifts,
      _ => 0.0,
    };
    return raw.isFinite ? raw : 0.0;
  }
}

class FormulaValidationResult {
  const FormulaValidationResult({
    required this.isValid,
    this.errorRu,
    this.errorEn,
    this.errorOffset,
    this.usedVariables = const {},
  });

  final bool isValid;
  final String? errorRu;
  final String? errorEn;
  final int? errorOffset;
  final Set<String> usedVariables;
}

class FormulaPreset {
  const FormulaPreset({
    required this.id,
    required this.nameRu,
    required this.nameEn,
    required this.descriptionRu,
    required this.descriptionEn,
    required this.formula,
  });

  final String id;
  final String nameRu;
  final String nameEn;
  final String descriptionRu;
  final String descriptionEn;
  final String formula;
}

/// Safe offline expression parser and AST evaluator for custom salary formulas.
/// No runtime code execution / eval is used; expression length and AST depth
/// are strictly bounded, and division by zero / NaN / Infinity resolve to 0.0.
class FormulaEngine {
  const FormulaEngine();

  static const int maxLength = 500;
  static const int maxAstDepth = 32;

  static const Set<String> knownVariables = {
    'daily',
    'hourly',
    'hours',
    'rev',
    'revPercent',
    'tips',
    'bonus',
    'penalty',
    'mult',
    'tax',
    'isHoliday',
    'isNight',
    'shifts',
  };

  static const Set<String> knownFunctions = {
    'if',
    'min',
    'max',
    'clamp',
    'round',
    'floor',
    'ceil',
    'abs',
  };

  static const List<FormulaPreset> presets = [
    FormulaPreset(
      id: 'tiered_kpi',
      nameRu: 'Пороговый % от выручки',
      nameEn: 'Tiered Revenue %',
      descriptionRu: 'Оклад + 3% до 20 тыс., 5% от 20 тыс., 8% от 35 тыс.',
      descriptionEn: 'Base + 3% under 20k, 5% from 20k, 8% from 35k',
      formula:
          'daily + if(rev >= 35000, rev * 0.08, if(rev >= 20000, rev * 0.05, rev * 0.03))',
    ),
    FormulaPreset(
      id: 'hourly_overtime',
      nameRu: 'Почасовая + переработка ×1.5',
      nameEn: 'Hourly + 1.5x Overtime',
      descriptionRu: 'Первые 8 ч по ставке, всё сверх — с коэффициентом 1.5',
      descriptionEn: 'First 8h at base hourly rate, overtime hours at 1.5x',
      formula: 'min(hours, 8) * hourly + max(hours - 8, 0) * hourly * 1.5',
    ),
    FormulaPreset(
      id: 'guaranteed_minimum',
      nameRu: 'Минимум за смену или %',
      nameEn: 'Shift Minimum Guarantee',
      descriptionRu: 'Что больше: дневная ставка или процент от выручки',
      descriptionEn: 'Greater of guaranteed daily rate or revenue percentage',
      formula: 'max(daily, rev * revPercent / 100) * mult',
    ),
    FormulaPreset(
      id: 'night_holiday_bonus',
      nameRu: 'Ночная и праздничная надбавка',
      nameEn: 'Night & Holiday Multiplier',
      descriptionRu: '×2 в праздник, ×1.2 в ночь, иначе коэффициент смены',
      descriptionEn: '2x on holidays, 1.2x on night shifts, else shift mult',
      formula: '(daily + hourly * hours) * if(isHoliday, 2, if(isNight, 1.2, mult))',
    ),
    FormulaPreset(
      id: 'net_after_tax',
      nameRu: 'Ставка + % за вычетом налога',
      nameEn: 'Base + Revenue Share Net',
      descriptionRu: 'Оклад и процент от кассы с учётом налоговой ставки',
      descriptionEn: 'Daily rate and revenue share minus configured tax rate',
      formula: '(daily + rev * revPercent / 100) * (1 - tax / 100)',
    ),
  ];

  FormulaValidationResult validate(String expr) {
    final compiled = _compile(expr);
    return compiled.validation;
  }

  double evaluate(String expr, FormulaContext ctx) {
    final compiled = _compile(expr);
    if (!compiled.validation.isValid || compiled.root == null) {
      return 0.0;
    }
    return _sanitize(compiled.root!.eval(ctx));
  }

  _CompileResult _compile(String expr) {
    if (expr.length > maxLength) {
      return const _CompileResult(
        validation: FormulaValidationResult(
          isValid: false,
          errorRu: 'Формула длиннее 500 символов',
          errorEn: 'Formula exceeds 500 characters',
          errorOffset: maxLength,
        ),
      );
    }
    if (expr.trim().isEmpty) {
      return const _CompileResult(
        validation: FormulaValidationResult(
          isValid: false,
          errorRu: 'Формула не может быть пустой',
          errorEn: 'Formula cannot be empty',
          errorOffset: 0,
        ),
      );
    }

    try {
      final tokens = _Tokenizer(expr).tokenize();
      final parser = _Parser(tokens);
      final root = parser.parse();
      if (root.depth > maxAstDepth) {
        return const _CompileResult(
          validation: FormulaValidationResult(
            isValid: false,
            errorRu: 'Слишком глубокая вложенность выражения (макс. 32)',
            errorEn: 'Expression nesting exceeds maximum AST depth of 32',
            errorOffset: 0,
          ),
        );
      }
      return _CompileResult(
        root: root,
        validation: FormulaValidationResult(
          isValid: true,
          usedVariables: Set<String>.unmodifiable(parser.usedVariables),
        ),
      );
    } on _FormulaSyntaxException catch (error) {
      return _CompileResult(
        validation: FormulaValidationResult(
          isValid: false,
          errorRu: error.messageRu,
          errorEn: error.messageEn,
          errorOffset: error.offset,
        ),
      );
    }
  }
}

class _CompileResult {
  const _CompileResult({required this.validation, this.root});

  final FormulaValidationResult validation;
  final _AstNode? root;
}

class _FormulaSyntaxException implements Exception {
  const _FormulaSyntaxException({
    required this.messageRu,
    required this.messageEn,
    required this.offset,
  });

  final String messageRu;
  final String messageEn;
  final int offset;
}

enum _TokenType {
  number,
  identifier,
  plus,
  minus,
  star,
  slash,
  percent,
  gt,
  gte,
  lt,
  lte,
  eq,
  neq,
  and,
  or,
  bang,
  lParen,
  rParen,
  comma,
  eof,
}

class _Token {
  const _Token(this.type, this.lexeme, this.offset, [this.numberValue]);

  final _TokenType type;
  final String lexeme;
  final int offset;
  final double? numberValue;
}

class _ParenFrame {
  _ParenFrame({this.funcName, this.startIndex = 0});

  final String? funcName;
  final int startIndex;
  bool? cachedHasSpacedComma;
  int? cachedTotalCommas;
}

class _Tokenizer {
  _Tokenizer(this.source);

  final String source;
  int _pos = 0;
  final List<_ParenFrame> _parenStack = <_ParenFrame>[];

  List<_Token> tokenize() {
    final tokens = <_Token>[];
    while (_pos < source.length) {
      final ch = source[_pos];
      if (ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r') {
        _pos++;
        continue;
      }

      final start = _pos;
      if (_isDigit(ch) ||
          ((ch == '.' || (ch == ',' && _shouldTreatCommaAsDecimal(start))) &&
              _pos + 1 < source.length &&
              _isDigit(source[_pos + 1]))) {
        tokens.add(_readNumber(start));
        continue;
      }
      if (_isIdentStart(ch)) {
        tokens.add(_readIdentifier(start));
        continue;
      }

      if (_matchPair('>=', _TokenType.gte, start, tokens) ||
          _matchPair('<=', _TokenType.lte, start, tokens) ||
          _matchPair('==', _TokenType.eq, start, tokens) ||
          _matchPair('!=', _TokenType.neq, start, tokens) ||
          _matchPair('&&', _TokenType.and, start, tokens) ||
          _matchPair('||', _TokenType.or, start, tokens)) {
        continue;
      }

      switch (ch) {
        case '+':
          tokens.add(_Token(_TokenType.plus, '+', start));
          _pos++;
        case '-':
          tokens.add(_Token(_TokenType.minus, '-', start));
          _pos++;
        case '*':
          tokens.add(_Token(_TokenType.star, '*', start));
          _pos++;
        case '/':
          tokens.add(_Token(_TokenType.slash, '/', start));
          _pos++;
        case '%':
          tokens.add(_Token(_TokenType.percent, '%', start));
          _pos++;
        case '>':
          tokens.add(_Token(_TokenType.gt, '>', start));
          _pos++;
        case '<':
          tokens.add(_Token(_TokenType.lt, '<', start));
          _pos++;
        case '!':
          tokens.add(_Token(_TokenType.bang, '!', start));
          _pos++;
        case '(':
          final prevFunc =
              tokens.isNotEmpty && tokens.last.type == _TokenType.identifier
              ? tokens.last.lexeme
              : null;
          _parenStack.add(_ParenFrame(funcName: prevFunc, startIndex: start));
          tokens.add(_Token(_TokenType.lParen, '(', start));
          _pos++;
        case ')':
          if (_parenStack.isNotEmpty) {
            _parenStack.removeLast();
          }
          tokens.add(_Token(_TokenType.rParen, ')', start));
          _pos++;
        case ',':
          tokens.add(_Token(_TokenType.comma, ',', start));
          _pos++;
        case '=':
          throw _FormulaSyntaxException(
            messageRu: 'Используйте "==" вместо "="',
            messageEn: 'Use "==" instead of "="',
            offset: start,
          );
        case '&':
          throw _FormulaSyntaxException(
            messageRu: 'Используйте "&&" вместо "&"',
            messageEn: 'Use "&&" instead of "&"',
            offset: start,
          );
        case '|':
          throw _FormulaSyntaxException(
            messageRu: 'Используйте "||" вместо "|"',
            messageEn: 'Use "||" instead of "|"',
            offset: start,
          );
        default:
          throw _FormulaSyntaxException(
            messageRu: 'Недопустимый символ "$ch"',
            messageEn: 'Unexpected character "$ch"',
            offset: start,
          );
      }
    }

    tokens.add(_Token(_TokenType.eof, '', source.length));
    return tokens;
  }

  bool _matchPair(
    String pair,
    _TokenType type,
    int start,
    List<_Token> tokens,
  ) {
    if (_pos + 1 < source.length && source.substring(_pos, _pos + 2) == pair) {
      tokens.add(_Token(type, pair, start));
      _pos += 2;
      return true;
    }
    return false;
  }

  bool _shouldTreatCommaAsDecimal(int commaPos) {
    if (commaPos + 1 >= source.length || !_isDigit(source[commaPos + 1])) {
      return false;
    }
    if (commaPos == 0 || (!_isDigit(source[commaPos - 1]) && _parenStack.isNotEmpty)) {
      // Allow leading ',5' only outside multi-arg calls when directly preceded by whitespace/op.
      if (commaPos > 0 && _isIdentPart(source[commaPos - 1])) {
        return false;
      }
    }
    _ParenFrame? activeFunc;
    for (var i = _parenStack.length - 1; i >= 0; i--) {
      if (_parenStack[i].funcName != null) {
        activeFunc = _parenStack[i];
        break;
      }
    }
    if (activeFunc == null) return true;
    final fn = activeFunc.funcName!;
    if (fn == 'round' || fn == 'floor' || fn == 'ceil' || fn == 'abs') {
      return true;
    }
    if (commaPos > 0 && !_isDigit(source[commaPos - 1])) {
      return false;
    }
    // Check sibling commas inside this function call to distinguish
    // `if(a, 0,05, 0,03)` from `max(10,20)`.
    if (activeFunc.cachedHasSpacedComma == null) {
      var depth = 0;
      var hasSpaced = false;
      var total = 0;
      for (var i = activeFunc.startIndex + 1; i < source.length; i++) {
        final c = source[i];
        if (c == '(') {
          depth++;
        } else if (c == ')') {
          if (depth == 0) break;
          depth--;
        } else if (c == ',' && depth == 0) {
          total++;
          final nextWhitespace =
              i + 1 < source.length && source[i + 1] == ' ';
          final prevWhitespace = i > 0 && source[i - 1] == ' ';
          final nextNonDigit =
              i + 1 < source.length && !_isDigit(source[i + 1]);
          final prevNonDigit = i > 0 && !_isDigit(source[i - 1]);
          if (nextWhitespace || prevWhitespace || nextNonDigit || prevNonDigit) {
            hasSpaced = true;
          }
        }
      }
      activeFunc.cachedHasSpacedComma = hasSpaced;
      activeFunc.cachedTotalCommas = total;
    }
    if (activeFunc.cachedHasSpacedComma!) {
      return true;
    }
    if ((fn == 'if' || fn == 'clamp') && (activeFunc.cachedTotalCommas ?? 0) > 2) {
      return true;
    }
    return false;
  }

  _Token _readNumber(int start) {
    var hasDot = false;
    final buffer = StringBuffer();
    while (_pos < source.length) {
      final ch = source[_pos];
      if (_isDigit(ch)) {
        buffer.write(ch);
        _pos++;
      } else if (ch == '.' ||
          (ch == ',' && _shouldTreatCommaAsDecimal(_pos))) {
        if (hasDot) {
          throw _FormulaSyntaxException(
            messageRu: 'Лишний десятичный разделитель в числе',
            messageEn: 'Unexpected decimal separator in number',
            offset: _pos,
          );
        }
        hasDot = true;
        buffer.write('.');
        _pos++;
      } else {
        break;
      }
    }
    final lexeme = buffer.toString();
    if (lexeme.endsWith('.')) {
      throw _FormulaSyntaxException(
        messageRu: 'Ожидалась цифра после разделителя в "$lexeme"',
        messageEn: 'Expected digit after decimal point in "$lexeme"',
        offset: _pos - 1,
      );
    }
    if (_pos < source.length && _isIdentStart(source[_pos])) {
      throw _FormulaSyntaxException(
        messageRu: 'Неожиданный символ "${source[_pos]}" после числа "$lexeme"',
        messageEn: 'Unexpected "${source[_pos]}" after number "$lexeme"',
        offset: _pos,
      );
    }
    final parsed = double.tryParse(lexeme);
    if (parsed == null || !parsed.isFinite) {
      throw _FormulaSyntaxException(
        messageRu: 'Некорректное число "$lexeme"',
        messageEn: 'Invalid number "$lexeme"',
        offset: start,
      );
    }
    return _Token(_TokenType.number, lexeme, start, parsed);
  }

  _Token _readIdentifier(int start) {
    while (_pos < source.length && _isIdentPart(source[_pos])) {
      _pos++;
    }
    final lexeme = source.substring(start, _pos);
    return _Token(_TokenType.identifier, lexeme, start);
  }

  static bool _isDigit(String ch) {
    final c = ch.codeUnitAt(0);
    return c >= 48 && c <= 57;
  }

  static bool _isIdentStart(String ch) {
    final c = ch.codeUnitAt(0);
    return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95;
  }

  static bool _isIdentPart(String ch) => _isIdentStart(ch) || _isDigit(ch);
}

class _Parser {
  _Parser(this.tokens);

  final List<_Token> tokens;
  final Set<String> usedVariables = <String>{};
  int _current = 0;
  int _recursionDepth = 0;

  _Token get _peek => tokens[_current];

  bool get _isAtEnd => _peek.type == _TokenType.eof;

  _Token _advance() {
    if (!_isAtEnd) _current++;
    return tokens[_current - 1];
  }

  bool _match(List<_TokenType> types) {
    for (final t in types) {
      if (_peek.type == t) {
        _advance();
        return true;
      }
    }
    return false;
  }

  _AstNode parse() {
    final expr = _parseOr();
    if (!_isAtEnd) {
      throw _FormulaSyntaxException(
        messageRu: 'Неожиданный фрагмент "${_peek.lexeme}"',
        messageEn: 'Unexpected token "${_peek.lexeme}"',
        offset: _peek.offset,
      );
    }
    return expr;
  }

  T _withRecursion<T>(T Function() action, int offset) {
    _recursionDepth++;
    if (_recursionDepth > FormulaEngine.maxAstDepth) {
      throw _FormulaSyntaxException(
        messageRu: 'Слишком глубокая вложенность выражения (макс. 32)',
        messageEn: 'Expression nesting exceeds maximum depth of 32',
        offset: offset,
      );
    }
    try {
      return action();
    } finally {
      _recursionDepth--;
    }
  }

  _AstNode _parseOr() {
    var left = _parseAnd();
    while (_match(const [_TokenType.or])) {
      final right = _parseAnd();
      left = _BinaryNode(_BinaryOp.or, left, right);
    }
    return left;
  }

  _AstNode _parseAnd() {
    var left = _parseEquality();
    while (_match(const [_TokenType.and])) {
      final right = _parseEquality();
      left = _BinaryNode(_BinaryOp.and, left, right);
    }
    return left;
  }

  _AstNode _parseEquality() {
    var left = _parseRelational();
    while (_match(const [_TokenType.eq, _TokenType.neq])) {
      final op = tokens[_current - 1].type == _TokenType.eq
          ? _BinaryOp.eq
          : _BinaryOp.neq;
      final right = _parseRelational();
      left = _BinaryNode(op, left, right);
    }
    return left;
  }

  _AstNode _parseRelational() {
    var left = _parseAdditive();
    while (_match(const [
      _TokenType.gt,
      _TokenType.gte,
      _TokenType.lt,
      _TokenType.lte,
    ])) {
      final op = switch (tokens[_current - 1].type) {
        _TokenType.gt => _BinaryOp.gt,
        _TokenType.gte => _BinaryOp.gte,
        _TokenType.lt => _BinaryOp.lt,
        _TokenType.lte => _BinaryOp.lte,
        _ => throw StateError('Unreachable'),
      };
      final right = _parseAdditive();
      left = _BinaryNode(op, left, right);
    }
    return left;
  }

  _AstNode _parseAdditive() {
    var left = _parseMultiplicative();
    while (_match(const [_TokenType.plus, _TokenType.minus])) {
      final op = tokens[_current - 1].type == _TokenType.plus
          ? _BinaryOp.add
          : _BinaryOp.sub;
      final right = _parseMultiplicative();
      left = _BinaryNode(op, left, right);
    }
    return left;
  }

  _AstNode _parseMultiplicative() {
    var left = _parseUnary();
    while (_match(const [_TokenType.star, _TokenType.slash, _TokenType.percent])) {
      final op = switch (tokens[_current - 1].type) {
        _TokenType.star => _BinaryOp.mul,
        _TokenType.slash => _BinaryOp.div,
        _TokenType.percent => _BinaryOp.mod,
        _ => throw StateError('Unreachable'),
      };
      final right = _parseUnary();
      left = _BinaryNode(op, left, right);
    }
    return left;
  }

  _AstNode _parseUnary() {
    if (_match(const [_TokenType.bang, _TokenType.minus, _TokenType.plus])) {
      final token = tokens[_current - 1];
      return _withRecursion(() {
        final operand = _parseUnary();
        return switch (token.type) {
          _TokenType.bang => _UnaryNode(_UnaryOp.not, operand),
          _TokenType.minus => _UnaryNode(_UnaryOp.negate, operand),
          _TokenType.plus => operand,
          _ => throw StateError('Unreachable'),
        };
      }, token.offset);
    }
    return _parsePrimary();
  }

  _AstNode _parsePrimary() {
    final token = _peek;
    if (token.type == _TokenType.number) {
      _advance();
      return _LiteralNode(token.numberValue!);
    }

    if (token.type == _TokenType.identifier) {
      _advance();
      final name = token.lexeme;
      if (_peek.type == _TokenType.lParen) {
        return _parseFunctionCall(name, token.offset);
      }
      if (FormulaEngine.knownFunctions.contains(name)) {
        throw _FormulaSyntaxException(
          messageRu: 'После функции "$name" ожидается "("',
          messageEn: 'Expected "(" after function "$name"',
          offset: token.offset + name.length,
        );
      }
      if (!FormulaEngine.knownVariables.contains(name)) {
        throw _FormulaSyntaxException(
          messageRu: 'Неизвестная переменная "$name"',
          messageEn: 'Unknown variable "$name"',
          offset: token.offset,
        );
      }
      usedVariables.add(name);
      return _VarNode(name);
    }

    if (token.type == _TokenType.lParen) {
      _advance();
      return _withRecursion(() {
        if (_peek.type == _TokenType.rParen) {
          throw _FormulaSyntaxException(
            messageRu: 'Пустые скобки "()"',
            messageEn: 'Empty parentheses "()"',
            offset: _peek.offset,
          );
        }
        final inner = _parseOr();
        if (_peek.type != _TokenType.rParen) {
          throw _FormulaSyntaxException(
            messageRu: 'Ожидалась закрывающая скобка ")"',
            messageEn: 'Expected closing parenthesis ")"',
            offset: _peek.offset,
          );
        }
        _advance();
        return inner;
      }, token.offset);
    }

    if (token.type == _TokenType.eof) {
      throw _FormulaSyntaxException(
        messageRu: 'Неожиданный конец формулы',
        messageEn: 'Unexpected end of formula',
        offset: token.offset,
      );
    }

    throw _FormulaSyntaxException(
      messageRu: 'Ожидалось число или переменная вместо "${token.lexeme}"',
      messageEn: 'Expected number or variable instead of "${token.lexeme}"',
      offset: token.offset,
    );
  }

  _AstNode _parseFunctionCall(String name, int nameOffset) {
    if (!FormulaEngine.knownFunctions.contains(name)) {
      throw _FormulaSyntaxException(
        messageRu: 'Неизвестная функция "$name"',
        messageEn: 'Unknown function "$name"',
        offset: nameOffset,
      );
    }
    _advance(); // consume '('
    return _withRecursion(() {
      final args = <_AstNode>[];
      if (_peek.type != _TokenType.rParen) {
        args.add(_parseOr());
        while (_match(const [_TokenType.comma])) {
          if (_peek.type == _TokenType.rParen || _peek.type == _TokenType.eof) {
            throw _FormulaSyntaxException(
              messageRu: 'Ожидался аргумент после ","',
              messageEn: 'Expected argument after ","',
              offset: _peek.offset,
            );
          }
          args.add(_parseOr());
        }
      }
      if (_peek.type != _TokenType.rParen) {
        throw _FormulaSyntaxException(
          messageRu: 'Ожидалась закрывающая скобка ")" для "$name"',
          messageEn: 'Expected closing ")" for "$name"',
          offset: _peek.offset,
        );
      }
      _advance();

      switch (name) {
        case 'if':
          if (args.length != 3) {
            throw _FormulaSyntaxException(
              messageRu: 'Функция if(условие, да, нет) требует 3 аргумента',
              messageEn: 'Function if(cond, a, b) requires 3 arguments',
              offset: nameOffset,
            );
          }
        case 'min':
        case 'max':
          if (args.length < 2) {
            throw _FormulaSyntaxException(
              messageRu: 'Функция $name(...) требует минимум 2 аргумента',
              messageEn: 'Function $name(...) requires at least 2 arguments',
              offset: nameOffset,
            );
          }
        case 'clamp':
          if (args.length != 3) {
            throw _FormulaSyntaxException(
              messageRu: 'Функция clamp(v, min, max) требует 3 аргумента',
              messageEn: 'Function clamp(v, lo, hi) requires 3 arguments',
              offset: nameOffset,
            );
          }
        case 'round':
        case 'floor':
        case 'ceil':
        case 'abs':
          if (args.length != 1) {
            throw _FormulaSyntaxException(
              messageRu: 'Функция $name(x) требует 1 аргумент',
              messageEn: 'Function $name(v) requires 1 argument',
              offset: nameOffset,
            );
          }
      }

      return _CallNode(name, args);
    }, nameOffset);
  }
}

sealed class _AstNode {
  const _AstNode();

  int get depth;

  double eval(FormulaContext ctx);
}

class _LiteralNode extends _AstNode {
  const _LiteralNode(this.value);

  final double value;

  @override
  int get depth => 1;

  @override
  double eval(FormulaContext ctx) => value;
}

class _VarNode extends _AstNode {
  const _VarNode(this.name);

  final String name;

  @override
  int get depth => 1;

  @override
  double eval(FormulaContext ctx) => ctx.resolve(name);
}

enum _UnaryOp { negate, not }

class _UnaryNode extends _AstNode {
  _UnaryNode(this.op, this.operand) : depth = 1 + operand.depth;

  final _UnaryOp op;
  final _AstNode operand;

  @override
  final int depth;

  @override
  double eval(FormulaContext ctx) {
    final val = _sanitize(operand.eval(ctx));
    return switch (op) {
      _UnaryOp.negate => _sanitize(-val),
      _UnaryOp.not => _isTruthy(val) ? 0.0 : 1.0,
    };
  }
}

enum _BinaryOp {
  add,
  sub,
  mul,
  div,
  mod,
  gt,
  gte,
  lt,
  lte,
  eq,
  neq,
  and,
  or,
}

class _BinaryNode extends _AstNode {
  _BinaryNode(this.op, this.left, this.right)
      : depth = math.max(left.depth, right.depth);

  final _BinaryOp op;
  final _AstNode left;
  final _AstNode right;

  @override
  final int depth;

  @override
  double eval(FormulaContext ctx) {
    if (op == _BinaryOp.and) {
      return _isTruthy(left.eval(ctx))
          ? (_isTruthy(right.eval(ctx)) ? 1.0 : 0.0)
          : 0.0;
    }
    if (op == _BinaryOp.or) {
      return _isTruthy(left.eval(ctx))
          ? 1.0
          : (_isTruthy(right.eval(ctx)) ? 1.0 : 0.0);
    }

    final a = _sanitize(left.eval(ctx));
    final b = _sanitize(right.eval(ctx));
    final eqTolerance = 1e-12 * math.max(1.0, math.max(a.abs(), b.abs()));
    return switch (op) {
      _BinaryOp.add => _sanitize(a + b),
      _BinaryOp.sub => _sanitize(a - b),
      _BinaryOp.mul => _sanitize(a * b),
      _BinaryOp.div => b == 0.0 ? 0.0 : _sanitize(a / b),
      _BinaryOp.mod => b == 0.0 ? 0.0 : _sanitize(a % b),
      _BinaryOp.gt => a > b ? 1.0 : 0.0,
      _BinaryOp.gte => a >= b ? 1.0 : 0.0,
      _BinaryOp.lt => a < b ? 1.0 : 0.0,
      _BinaryOp.lte => a <= b ? 1.0 : 0.0,
      _BinaryOp.eq => (a - b).abs() <= eqTolerance ? 1.0 : 0.0,
      _BinaryOp.neq => (a - b).abs() > eqTolerance ? 1.0 : 0.0,
      _BinaryOp.and || _BinaryOp.or => 0.0,
    };
  }
}

class _CallNode extends _AstNode {
  _CallNode(this.name, this.args)
      : depth = 1 +
            args.fold<int>(
              0,
              (maxChild, arg) => math.max(maxChild, arg.depth),
            );

  final String name;
  final List<_AstNode> args;

  @override
  final int depth;

  @override
  double eval(FormulaContext ctx) {
    switch (name) {
      case 'if':
        final cond = _sanitize(args[0].eval(ctx));
        return _isTruthy(cond)
            ? _sanitize(args[1].eval(ctx))
            : _sanitize(args[2].eval(ctx));
      case 'min':
        var best = _sanitize(args[0].eval(ctx));
        for (var i = 1; i < args.length; i++) {
          final v = _sanitize(args[i].eval(ctx));
          if (v < best) best = v;
        }
        return best;
      case 'max':
        var best = _sanitize(args[0].eval(ctx));
        for (var i = 1; i < args.length; i++) {
          final v = _sanitize(args[i].eval(ctx));
          if (v > best) best = v;
        }
        return best;
      case 'clamp':
        final v = _sanitize(args[0].eval(ctx));
        final a = _sanitize(args[1].eval(ctx));
        final b = _sanitize(args[2].eval(ctx));
        final lo = math.min(a, b);
        final hi = math.max(a, b);
        if (v < lo) return lo;
        if (v > hi) return hi;
        return v;
      case 'round':
        return _sanitize(_sanitize(args[0].eval(ctx)).roundToDouble());
      case 'floor':
        return _sanitize(_sanitize(args[0].eval(ctx)).floorToDouble());
      case 'ceil':
        return _sanitize(_sanitize(args[0].eval(ctx)).ceilToDouble());
      case 'abs':
        return _sanitize(_sanitize(args[0].eval(ctx)).abs());
      default:
        return 0.0;
    }
  }
}

double _sanitize(double value) => value.isFinite ? value : 0.0;

bool _isTruthy(double value) => value.isFinite && value != 0.0;
