// Read-only live table of the Nissan Consult II values.
import 'dart:async';

import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../core/elm/consult_ii_live.dart';
import '../../core/interfaces.dart';
import '../../core/vehicle/reading_formatter.dart';
import '../components/hud_controls.dart';
import '../components/hud_format.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../kit/hud_components.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import 'consult_ii_live_runner.dart';

const double _idWidth = 52;
const double _rawWidth = 64;
const double _decimalWidth = 52;
const double _rowInset = 8;

bool _isStacked(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(100) > 115;

class ConsultIILiveView extends StatefulWidget {
  const ConsultIILiveView({super.key});

  @override
  State<ConsultIILiveView> createState() => _ConsultIILiveViewState();
}

class _ConsultIILiveViewState extends State<ConsultIILiveView> {
  final ConsultIILiveRunner _runner = ConsultIILiveRunner();

  @override
  void dispose() {
    // Stops the run too.
    _runner.dispose();
    super.dispose();
  }

  Future<void> _share() async {
    try {
      await AppScope.read(context).services.share.shareTextFile(
            fileName: 'consult-ii-live.txt',
            text: _runner.table,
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
      title: 'Consult II live',
      body: ListenableBuilder(
        listenable: _runner,
        builder: (BuildContext context, Widget? _) => Column(
          children: <Widget>[
            hudPinnedBar(child: _header(p)),
            divider,
            if (!_isStacked(context)) _columnTitles(p),
            Expanded(child: _table()),
            divider,
            hudPinnedBar(
              child: SafeArea(top: false, child: _footer()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(HUDPalette p) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          HUDNote(
            'Each value shows its level: confirmed, verify on drive or '
            'unconfirmed',
            symbol: HUDIcons.warningFill,
            tint: p.warn,
          ),
          const SizedBox(height: 8),
          const HUDNote(
            'Read-only. Stops the main session first. Any value here with a '
            'number can go on the dashboard (Gauges).',
          ),
          const SizedBox(height: 8),
          Text(
            _runner.stateText,
            style: HUDTheme.console.copyWith(color: p.textPrimary),
          ),
          const SizedBox(height: 8),
          HUDAdaptiveStack(
            children: <Widget>[
              HUDPrimaryButton(
                onPressed: _runner.isRunning
                    ? null
                    : () => _runner.start(AppScope.read(context)),
                child: const Text('Start'),
              ),
              HUDSecondaryButton(
                onPressed: _runner.isRunning ? _runner.stop : null,
                child: const HUDDestructiveLabel('Stop', HUDIcons.stopFill),
              ),
            ],
          ),
        ],
      );

  Widget _columnTitles(HUDPalette p) => Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: HUDTheme.gap + _rowInset,
          vertical: 4,
        ),
        child: DefaultTextStyle.merge(
          style: HUDTheme.console.copyWith(color: p.textSecondary),
          child: const Row(
            children: <Widget>[
              SizedBox(width: _idWidth, child: Text('ID')),
              SizedBox(width: 8),
              SizedBox(width: _rawWidth, child: Text('Raw')),
              SizedBox(width: 8),
              SizedBox(width: _decimalWidth, child: Text('Dec')),
              SizedBox(width: 8),
              Expanded(child: Text('Candidate')),
            ],
          ),
        ),
      );

  Widget _table() {
    // A null row is a section title.
    final List<(ConsultIILiveSection, ConsultIIRow?)> items =
        <(ConsultIILiveSection, ConsultIIRow?)>[];
    for (final ConsultIILiveSection section in ConsultIILiveSection.values) {
      final List<ConsultIIRow> rows = <ConsultIIRow>[
        for (final ConsultIIRow row in _runner.rows)
          if (ConsultIICandidates.candidate(row.id).section == section) row,
      ];
      if (rows.isEmpty) continue;
      items.add((section, null));
      for (final ConsultIIRow row in rows) {
        items.add((section, row));
      }
    }
    return SelectionArea(
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(
          HUDTheme.gap,
          0,
          HUDTheme.gap,
          HUDTheme.gap,
        ),
        itemCount: items.length,
        itemBuilder: (BuildContext context, int index) {
          final (ConsultIILiveSection section, ConsultIIRow? row) =
              items[index];
          if (row == null) {
            return Padding(
              key: ValueKey<String>(section.name),
              padding: const EdgeInsets.only(top: HUDTheme.gap, bottom: 6),
              child: HUDSectionHeader(section.title),
            );
          }
          return Padding(
            key: ValueKey<int>(row.id),
            padding: const EdgeInsets.only(bottom: 6),
            child: _LiveRow(row: row, runner: _runner),
          );
        },
      ),
    );
  }

  Widget _footer() {
    final bool isEmpty = _runner.table.isEmpty;
    return HUDAdaptiveStack(
      children: <Widget>[
        HUDPrimaryButton(
          onPressed: isEmpty ? null : () => unawaited(_share()),
          child: const HUDIconLabel('Share', HUDIcons.share),
        ),
        HUDSecondaryButton(
          onPressed: isEmpty
              ? null
              : () => unawaited(
                    Clipboard.setData(ClipboardData(text: _runner.table)),
                  ),
          child: const HUDIconLabel('Copy', HUDIcons.copy),
        ),
      ],
    );
  }
}

/// Reports itself to the runner while on screen, so only visible ids are read.
class _LiveRow extends StatefulWidget {
  const _LiveRow({required this.row, required this.runner});

  final ConsultIIRow row;
  final ConsultIILiveRunner runner;

  @override
  State<_LiveRow> createState() => _LiveRowState();
}

class _LiveRowState extends State<_LiveRow> {
  @override
  void initState() {
    super.initState();
    widget.runner.rowAppeared(widget.row.id);
  }

  @override
  void dispose() {
    widget.runner.rowDisappeared(widget.row.id);
    super.dispose();
  }

  static String _candidateText(ConsultIIRow row) {
    switch (row.kind) {
      case ConsultIIKind.bitFlags:
        final String binary = row.rawBinary;
        return binary.isEmpty ? ReadingFormatter.placeholder : 'bin $binary';
      case ConsultIIKind.staticInfo:
        return 'read once per session';
      case ConsultIIKind.unknown:
        return 'raw only';
      case ConsultIIKind.value:
        final double? value = row.candidateValue;
        final String shown = value == null
            ? ReadingFormatter.placeholder
            : '${value.toStringAsFixed(2)} ${row.unit}';
        return '$shown (${row.confidence.text})';
    }
  }

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final ConsultIIRow row = widget.row;
    final DateTime? updated = row.lastUpdate;
    final String raw =
        row.rawHex.isEmpty ? ReadingFormatter.placeholder : row.rawHex;
    final String decimal =
        row.rawDecimal?.toString() ?? ReadingFormatter.placeholder;
    final Widget id = Text(
      row.idHex,
      style: const TextStyle(fontWeight: FontWeight.w600),
    );
    final Widget candidate = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[Text(row.label), Text(_candidateText(row))],
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(_rowInset),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(HUDTheme.innerRadius),
      ),
      child: DefaultTextStyle.merge(
        style: HUDTheme.console.copyWith(color: p.textPrimary),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (_isStacked(context)) ...<Widget>[
              id,
              Text('$raw  $decimal'),
              candidate,
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(width: _idWidth, child: id),
                  const SizedBox(width: 8),
                  SizedBox(width: _rawWidth, child: Text(raw)),
                  const SizedBox(width: 8),
                  SizedBox(width: _decimalWidth, child: Text(decimal)),
                  const SizedBox(width: 8),
                  Expanded(child: candidate),
                ],
              ),
            const SizedBox(height: 2),
            Text(
              'n=${row.sampleCount}  '
              '${updated == null ? ReadingFormatter.placeholder : hudTime(updated)}  '
              '${row.status}',
              style: TextStyle(color: p.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
