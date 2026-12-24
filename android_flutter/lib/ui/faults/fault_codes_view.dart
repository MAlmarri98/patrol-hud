// Stored and pending fault codes, with the guarded clear.
import 'dart:async';

import '../../app/app_scope.dart';
import '../../core/interfaces.dart';
import '../../core/vehicle/app_settings.dart';
import '../components/hud_controls.dart';
import '../components/hud_form.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../components/hud_spinner.dart';
import '../console/session_error_text.dart';
import '../kit/hud_components.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import 'hud_segmented.dart';

class FaultCodesView extends StatefulWidget {
  const FaultCodesView({super.key});

  @override
  State<FaultCodesView> createState() => _FaultCodesViewState();
}

class _FaultCodesViewState extends State<FaultCodesView> {
  DTCKind _tab = DTCKind.stored;
  List<DTC> _codes = const <DTC>[];
  bool _hasRead = false;
  bool _reading = false;
  String? _error;
  String? _clearResult;

  Future<void> _read() async {
    final AppController controller = AppScope.read(context);
    if (_reading || controller.settings.usesConsultSession) return;
    setState(() {
      _reading = true;
      _error = null;
    });
    try {
      final List<DTC> found = await controller.readDTCs();
      if (!mounted) return;
      setState(() {
        _codes = found;
        _hasRead = true;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is SessionError &&
                error.kind == SessionErrorKind.notReady
            ? 'Not connected. Connect an adapter or start Demo, then try again.'
            : sessionErrorText(error);
      });
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _clear() async {
    try {
      await AppScope.read(context).clearDTCs(confirmed: true);
      if (!mounted) return;
      setState(() => _clearResult = 'Codes cleared.');
      await _read();
    } on ClearDTCError catch (error) {
      if (!mounted) return;
      setState(() {
        _clearResult = switch (error.kind) {
          ClearDTCErrorKind.engineRunning =>
            'Engine is running. Codes were not cleared.',
          ClearDTCErrorKind.engineStateUnknown =>
            'Engine state unknown. Codes were not cleared.',
          ClearDTCErrorKind.notConfirmed =>
            'Not confirmed. Codes were not cleared.',
          ClearDTCErrorKind.failed =>
            'Clearing failed: ${error.message ?? 'no answer'}',
        };
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(
          () => _clearResult = 'Clearing failed: ${sessionErrorText(error)}');
    }
  }

  void _askToClear() {
    setState(() => _clearResult = null);
    unawaited(hudSheet(
      context,
      _ClearSheet(onClear: () {
        if (mounted) unawaited(_clear());
      }),
      heightFactor: 0.55,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final AppController controller = AppScope.of(context);
    final bool consult = controller.settings.usesConsultSession;
    final EngineStatus engine = controller.snapshot.engine;
    final List<DTC> shown =
        _codes.where((DTC c) => c.kind == _tab).toList();
    final String? error = _error;

    final Widget page = HUDNavPage(
      title: 'Fault codes',
      large: true,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(bottom: HUDTheme.sectionGap),
          child: HUDSegmented<DTCKind>(
            value: _tab,
            options: const <(DTCKind, String)>[
              (DTCKind.stored, 'Stored'),
              (DTCKind.pending, 'Pending'),
            ],
            onChanged: (DTCKind tab) => setState(() => _tab = tab),
          ),
        ),
        if (consult)
          HUDListSection(
            children: <Widget>[
              hudRow(
                child: Row(
                  children: <Widget>[
                    HUDIcon(HUDIcons.info, size: 20, color: p.textSecondary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Not available in Consult II mode yet',
                        style: HUDFonts.bodyText
                            .copyWith(color: p.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        if (error != null)
          HUDListSection(
            children: <Widget>[
              hudRow(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    HUDIcon(HUDIcons.warningFill, size: 20, color: p.warn),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Could not read codes',
                            style: HUDFonts.headline
                                .copyWith(color: p.textPrimary),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            error,
                            style: HUDFonts.footnote
                                .copyWith(color: p.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          )
        else if (_hasRead)
          Padding(
            padding: const EdgeInsets.only(bottom: HUDTheme.sectionGap),
            child: _summary(p, shown.length),
          )
        else if (!consult)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, HUDTheme.sectionGap),
            child: Text(
              'Tap Read codes to ask the ECU. Connect or start Demo first.',
              style: HUDFonts.bodyText.copyWith(color: p.textSecondary),
            ),
          ),
        if (shown.isNotEmpty)
          HUDListSection(
            children: <Widget>[
              for (final DTC code in shown) _codeRow(p, code),
            ],
          ),
        HUDListSection(
          footer: _footer(p, engine),
          children: <Widget>[
            _actionRow(
              title: 'Read codes',
              icon: _reading
                  ? HUDSpinner(size: 20, color: p.textSecondary)
                  : HUDIcon(HUDIcons.arrowClockwise, size: 20, color: p.accent),
              color: p.accent,
              onTap: _reading || consult ? null : () => unawaited(_read()),
            ),
            _actionRow(
              title: 'Clear codes',
              icon: HUDIcon(HUDIcons.trash, size: 20, color: p.crit),
              color: p.textPrimary,
              onTap: engine != EngineStatus.off || _reading || consult
                  ? null
                  : _askToClear,
            ),
          ],
        ),
      ],
    );
    if (consult) return page;
    return RefreshIndicator(
      color: p.accent,
      backgroundColor: p.surfaceHi,
      onRefresh: _read,
      // A short list must still scroll, or it cannot be pulled down.
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(
          physics: const AlwaysScrollableScrollPhysics(),
        ),
        child: page,
      ),
    );
  }

  Widget _summary(HUDPalette p, int count) {
    final bool stored = _tab == DTCKind.stored;
    final int other = _codes.length - count;
    final String title = count == 0
        ? (stored ? 'No codes stored' : 'No pending codes')
        : count == 1
            ? '1 fault'
            : '$count faults';
    final String detail = other > 0
        ? (stored ? 'Pending codes: $other' : 'Stored codes: $other')
        : count == 0
            ? 'No faults'
            : stored
                ? 'Stored in the ECU'
                : 'Not confirmed yet';
    return MergeSemantics(
      child: hudCard(
        child: Row(
          children: <Widget>[
            HUDIcon(
              count == 0 ? HUDIcons.checkmarkCircle : HUDIcons.warningFill,
              size: 28,
              color: count == 0 ? p.accent : p.warn,
            ),
            const SizedBox(width: HUDTheme.gap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: HUDFonts.text(20, FontWeight.w600)
                        .copyWith(color: p.textPrimary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style:
                        HUDFonts.subheadline.copyWith(color: p.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _codeRow(HUDPalette p, DTC code) => MergeSemantics(
        child: hudRow(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        code.code,
                        style: HUDFonts.code(20, FontWeight.w600)
                            .copyWith(color: p.textPrimary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Description not available',
                        style:
                            HUDFonts.footnote.copyWith(color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                HUDTag(
                  code.kind == DTCKind.stored ? 'Stored' : 'Pending',
                  kind: code.kind == DTCKind.stored
                      ? HUDTagKind.warn
                      : HUDTagKind.neutral,
                ),
              ],
            ),
          ),
        ),
      );

  Widget _actionRow({
    required String title,
    required Widget icon,
    required Color color,
    required VoidCallback? onTap,
  }) =>
      Semantics(
        button: true,
        enabled: onTap != null,
        child: Opacity(
          opacity: onTap == null ? 0.45 : 1,
          child: hudRow(
            onTap: onTap,
            child: Row(
              children: <Widget>[
                SizedBox(width: 28, child: Center(child: icon)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: HUDFonts.bodyText.copyWith(color: color),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget? _footer(HUDPalette p, EngineStatus engine) {
    final String? result = _clearResult;
    final List<Widget> lines = <Widget>[
      if (engine == EngineStatus.running)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            HUDIcon(HUDIcons.warningFill, size: 15, color: p.warn),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Turn the engine off (ignition on) to clear codes.',
                style: HUDFonts.footnote.copyWith(color: p.textPrimary),
              ),
            ),
          ],
        )
      else if (engine != EngineStatus.off)
        const HUDListFooter('Engine state unknown. Clearing is available once '
            'the app sees the engine off with the ignition on.'),
      if (result != null) HUDListFooter(result),
    ];
    if (lines.isEmpty) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: lines,
    );
  }
}

class _ClearSheet extends StatefulWidget {
  const _ClearSheet({required this.onClear});

  final VoidCallback onClear;

  @override
  State<_ClearSheet> createState() => _ClearSheetState();
}

class _ClearSheetState extends State<_ClearSheet> {
  bool _engineOffConfirmed = false;

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final bool canClear = _engineOffConfirmed &&
        AppScope.of(context).snapshot.engine == EngineStatus.off;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: <Widget>[
          Text(
            'Clear fault codes?',
            style: HUDFonts.text(22, FontWeight.w700)
                .copyWith(color: p.textPrimary),
          ),
          Text(
            'This erases stored codes and freeze-frame data. '
            'Readiness monitors reset. This cannot be undone.',
            style: HUDFonts.bodyText.copyWith(color: p.textSecondary),
          ),
          HUDToggleRow(
            'Engine is off',
            value: _engineOffConfirmed,
            onChanged: (bool value) =>
                setState(() => _engineOffConfirmed = value),
          ),
          Semantics(
            button: true,
            enabled: canClear,
            child: Material(
              color: canClear ? p.critFill : p.surfaceHi,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: canClear
                    ? () {
                        Navigator.of(context).pop();
                        widget.onClear();
                      }
                    : null,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 50),
                  child: Center(
                    heightFactor: 1,
                    child: Text(
                      'Clear codes',
                      style: HUDFonts.headline.copyWith(
                        color:
                            canClear ? const Color(0xFFFFFFFF) : p.stale,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Center(
            child: HUDButton(
              kind: HUDButtonKind.plain,
              onPressed: () => Navigator.of(context).pop(),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 88, minHeight: 44),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    'Cancel',
                    style: HUDFonts.bodyText.copyWith(color: p.accent),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
