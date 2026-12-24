// Runs the Consult II probe and shows its log.
import 'dart:async';

import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../core/elm/consult_probe.dart';
import '../components/hud_controls.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import 'consult_probe_runner.dart';

class ConsultProbeView extends StatefulWidget {
  const ConsultProbeView({super.key});

  @override
  State<ConsultProbeView> createState() => _ConsultProbeViewState();
}

class _ConsultProbeViewState extends State<ConsultProbeView> {
  final ConsultProbeRunner _runner = ConsultProbeRunner();
  final ScrollController _scroll = ScrollController();
  int _shownCount = 0;

  @override
  void initState() {
    super.initState();
    _runner.addListener(_followLog);
  }

  @override
  void dispose() {
    // Cancels the run too.
    _runner.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _followLog() {
    final int count = _runner.entries.length;
    if (count == _shownCount) return;
    _shownCount = count;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _share() async {
    try {
      await AppScope.read(context).services.share.shareTextFile(
            fileName: 'consult-ii-probe.txt',
            text: _runner.report,
          );
    } on Object {
      // The share sheet did not open; Copy is still there.
    }
  }

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final Widget divider = Container(height: 0.5, color: p.hairline);
    return HUDNavPage(
      title: 'Consult II probe',
      body: ListenableBuilder(
        listenable: _runner,
        builder: (BuildContext context, Widget? _) => Column(
          children: <Widget>[
            hudPinnedBar(child: _header(p)),
            divider,
            Expanded(child: _log(p)),
            divider,
            hudPinnedBar(
              child: SafeArea(top: false, child: _footer()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(HUDPalette p) {
    final TextStyle small = HUDFonts.footnote.copyWith(color: p.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const HUDNote(
          'Read-only probe. Sends only start/diagnostic-session, '
          'identification and read requests. Stops the normal OBD session '
          'first.',
        ),
        const SizedBox(height: 8),
        if (_runner.isRunning) ...<Widget>[
          Text(
            _runner.progress,
            style: HUDTheme.console.copyWith(color: p.accent),
          ),
          Text('Elapsed ${_runner.elapsed.toStringAsFixed(0)} s', style: small),
          const SizedBox(height: 8),
        ] else if (_runner.outcome.isNotEmpty) ...<Widget>[
          Text(
            _runner.outcome,
            style: HUDFonts.footnote.copyWith(color: p.textPrimary),
          ),
          Text(
            'Total time ${_runner.elapsed.toStringAsFixed(1)} s',
            style: small,
          ),
          const SizedBox(height: 8),
        ],
        HUDAdaptiveStack(
          children: <Widget>[
            HUDPrimaryButton(
              onPressed: _runner.isRunning
                  ? null
                  : () => _runner.start(AppScope.read(context)),
              child: const Text('Run probe'),
            ),
            HUDSecondaryButton(
              onPressed: _runner.isRunning ? _runner.cancel : null,
              child: const HUDDestructiveLabel('Cancel', HUDIcons.stopFill),
            ),
          ],
        ),
      ],
    );
  }

  Widget _log(HUDPalette p) => SelectionArea(
        child: ListView.builder(
          controller: _scroll,
          padding: const EdgeInsets.symmetric(
            horizontal: HUDTheme.marginPortrait,
            vertical: HUDTheme.gap,
          ),
          itemCount: _runner.entries.length,
          itemBuilder: (BuildContext context, int index) {
            final ProbeLogEntry entry = _runner.entries[index];
            return Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                ProbeLogFormatter.line(entry),
                style: HUDTheme.console.copyWith(
                  color: entry.kind == ProbeLogKind.tx
                      ? p.accent
                      : p.textPrimary,
                ),
              ),
            );
          },
        ),
      );

  Widget _footer() {
    final bool disabled = _runner.entries.isEmpty || _runner.isRunning;
    return HUDAdaptiveStack(
      children: <Widget>[
        HUDPrimaryButton(
          onPressed: disabled ? null : () => unawaited(_share()),
          child: const HUDIconLabel('Share log', HUDIcons.share),
        ),
        HUDSecondaryButton(
          onPressed: disabled
              ? null
              : () => unawaited(
                    Clipboard.setData(ClipboardData(text: _runner.report)),
                  ),
          child: const HUDIconLabel('Copy', HUDIcons.copy),
        ),
      ],
    );
  }
}
