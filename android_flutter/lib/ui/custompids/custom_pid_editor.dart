// Editor for one custom PID, with a live test against the car.
import 'dart:async';
import 'dart:convert';

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../../core/pid/core_types.dart';
import '../../core/pid/formula_expression.dart';
import '../../core/vehicle/reading_formatter.dart';
import '../components/hud_controls.dart';
import '../components/hud_form.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../console/session_error_text.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';

/// Shown in a sheet. A null [original] makes a new PID.
class CustomPIDEditor extends StatefulWidget {
  const CustomPIDEditor({super.key, this.original, required this.onSave});

  final CustomPID? original;
  final ValueChanged<CustomPID> onSave;

  @override
  State<CustomPIDEditor> createState() => _CustomPIDEditorState();
}

class _CustomPIDEditorState extends State<CustomPIDEditor> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _unit = TextEditingController();
  final TextEditingController _header = TextEditingController();
  final TextEditingController _command = TextEditingController();
  final TextEditingController _formula = TextEditingController(text: 'A');
  final TextEditingController _min = TextEditingController(text: '0');
  final TextEditingController _max = TextEditingController(text: '100');
  int _dataOffset = 0;
  bool _slow = true;
  bool _enabled = true;
  String? _testResult;

  static final RegExp _space = RegExp(r'\s+');
  static final RegExp _hexBytes = RegExp(r'^(?:[0-9A-Fa-f]{2})+$');

  @override
  void initState() {
    super.initState();
    final CustomPID? pid = widget.original;
    if (pid == null) return;
    _name.text = pid.name;
    _unit.text = pid.unit;
    _header.text = pid.header ?? '';
    _command.text = pid.command;
    _formula.text = pid.formula;
    _min.text = _plain(pid.range.min);
    _max.text = _plain(pid.range.max);
    _dataOffset = pid.dataOffset;
    _slow = pid.pollClass == PollClass.slow;
    _enabled = pid.enabled;
  }

  @override
  void dispose() {
    for (final TextEditingController c in <TextEditingController>[
      _name,
      _unit,
      _header,
      _command,
      _formula,
      _min,
      _max,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _plain(double value) =>
      value.isFinite && value == value.truncateToDouble()
          ? value.toStringAsFixed(0)
          : '$value';

  String get _cleanCommand => _command.text.replaceAll(_space, '');

  NumRange? get _range {
    final double? low = _number(_min.text);
    final double? high = _number(_max.text);
    if (low == null || high == null || low >= high) return null;
    return NumRange(low, high);
  }

  static double? _number(String text) {
    final double? value = double.tryParse(text.trim().replaceAll(',', '.'));
    return value != null && value.isFinite ? value : null;
  }

  static String _describe(FormulaError error) => switch (error.kind) {
        FormulaErrorKind.empty => 'empty',
        FormulaErrorKind.unexpectedCharacter ||
        FormulaErrorKind.unexpectedToken =>
          "unexpected '${error.text}'",
        FormulaErrorKind.unexpectedEnd => 'incomplete',
        FormulaErrorKind.unbalancedParentheses => 'brackets do not match',
        FormulaErrorKind.invalidNumber => "invalid number '${error.text}'",
      };

  String? get _problem {
    if (_name.text.trim().isEmpty) return 'Enter a name.';
    if (!_hexBytes.hasMatch(_cleanCommand)) {
      return 'Command must be hex bytes, e.g. 2101.';
    }
    try {
      FormulaExpression(parsing: _formula.text);
    } on FormulaError catch (error) {
      return 'Formula: ${_describe(error)}';
    }
    if (_range == null) return 'Min must be lower than max.';
    return null;
  }

  void _save() {
    final NumRange? range = _range;
    if (_problem != null || range == null) return;
    final String header = _header.text.trim().toUpperCase();
    widget.onSave(
      CustomPID(
        id: widget.original?.id ?? newUuid(),
        name: _name.text.trim(),
        unit: _unit.text,
        header: header.isEmpty ? null : header,
        command: _cleanCommand.toUpperCase(),
        dataOffset: _dataOffset,
        formula: _formula.text,
        range: range,
        pollClass: _slow ? PollClass.slow : PollClass.verySlow,
        enabled: _enabled,
      ),
    );
    Navigator.of(context).pop();
  }

  Future<void> _test() async {
    final String command = _cleanCommand;
    final FormulaExpression? formula =
        FormulaExpression.tryParse(_formula.text);
    if (formula == null || !_hexBytes.hasMatch(command)) return;
    final int skip = command.length ~/ 2 + _dataOffset;
    final String unit = _unit.text;
    setState(() => _testResult = 'Sending...');
    String result;
    try {
      final String reply = await AppScope.read(context).sendRaw(command);
      final List<String> lines = <String>[
        for (final String line in const LineSplitter().convert(reply))
          if (line.isNotEmpty) line,
      ];
      final String hex = lines.isEmpty ? '' : lines.first;
      final List<int> data = <int>[
        for (final String part in hex.split(' '))
          if (int.tryParse(part, radix: 16) case final int byte
              when byte >= 0 && byte <= 0xFF)
            byte,
      ].skip(skip).toList();
      final double? value = formula.evaluate(data);
      result = value == null
          ? 'Reply: $hex\nCould not decode with this formula and offset.'
          : 'Reply: $hex\nValue: '
              '${ReadingFormatter.number(value, decimals: 2) ?? ReadingFormatter.placeholder}'
              ' $unit';
    } on Object catch (error) {
      result = sessionErrorText(error);
    }
    if (!mounted) return;
    setState(() => _testResult = result);
  }

  Widget _field(
    String placeholder,
    TextEditingController controller, {
    bool code = false,
    bool caps = false,
    bool number = false,
  }) {
    final HUDPalette p = HUDThemeScope.of(context);
    final TextStyle style = code ? HUDTheme.console : HUDFonts.bodyText;
    return hudRow(
      child: Semantics(
        label: placeholder,
        child: TextField(
          controller: controller,
          onChanged: (_) => setState(() {}),
          autocorrect: false,
          enableSuggestions: !(code || caps),
          keyboardType: number
              ? const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                )
              : TextInputType.text,
          textCapitalization:
              caps ? TextCapitalization.characters : TextCapitalization.none,
          cursorColor: p.accent,
          style: style.copyWith(color: p.textPrimary),
          decoration: InputDecoration.collapsed(
            hintText: placeholder,
            hintStyle: style.copyWith(color: p.stale),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final String? problem = _problem;
    final String? result = _testResult;

    return HUDNavPage(
      title: widget.original == null ? 'New custom PID' : 'Edit custom PID',
      leading: HUDBarButton(
        'Cancel',
        onPressed: () => Navigator.of(context).pop(),
      ),
      trailing: HUDBarButton(
        'Save',
        prominent: true,
        onPressed: problem == null ? _save : null,
      ),
      children: <Widget>[
        HUDListSection(
          header: const HUDListHeader('Definition'),
          children: <Widget>[
            _field('Name', _name),
            _field('Unit', _unit),
            _field('Header (optional, e.g. 7E1)', _header, caps: true),
            _field(
              'Request (hex, e.g. 2101)',
              _command,
              caps: true,
              code: true,
            ),
            HUDStepperRow(
              'Data offset: $_dataOffset',
              value: _dataOffset,
              min: 0,
              max: 32,
              onChanged: (int value) => setState(() => _dataOffset = value),
            ),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('Decoding'),
          footer: const HUDListFooter(
            'A to H are the data bytes after the offset. Supports + - * / and '
            'brackets.',
          ),
          children: <Widget>[
            _field('Formula, e.g. (256*A+B)/10', _formula, code: true),
            _field('Min', _min, number: true),
            _field('Max', _max, number: true),
            HUDToggleRow(
              'Poll slowly (every few seconds)',
              value: _slow,
              onChanged: (bool value) => setState(() => _slow = value),
            ),
            HUDToggleRow(
              'Enabled',
              value: _enabled,
              onChanged: (bool value) => setState(() => _enabled = value),
            ),
          ],
        ),
        HUDListSection(
          header: const HUDListHeader('Test'),
          children: <Widget>[
            hudRow(
              onTap: problem == null ? () => unawaited(_test()) : null,
              child: Text(
                'Send request and decode',
                style: HUDFonts.bodyText.copyWith(
                  color: problem == null ? p.accent : p.textSecondary,
                ),
              ),
            ),
            if (result != null)
              hudRow(
                child: Text(
                  result,
                  style: HUDTheme.console.copyWith(color: p.textPrimary),
                ),
              ),
          ],
        ),
        if (problem != null)
          HUDListSection(
            children: <Widget>[
              hudRow(
                child: HUDIconLabel(problem, HUDIcons.warning, color: p.warn),
              ),
            ],
          ),
        const HUDListSection(
          footer: HUDListFooter(
            'Nissan-specific values are not standard PIDs. Enter only values '
            'from a source you trust. Requests that can write to the car are '
            'blocked.',
          ),
          children: <Widget>[],
        ),
      ],
    );
  }
}
