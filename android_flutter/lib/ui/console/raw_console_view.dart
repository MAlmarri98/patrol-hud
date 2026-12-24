// Read-only raw ELM327 console; policy rejections are shown inline.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../core/elm/raw_command_policy.dart';
import '../../core/interfaces.dart';
import '../components/hud_controls.dart';
import '../components/hud_list.dart';
import '../components/hud_page.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';
import '../trips/trip_format.dart';
import 'session_error_text.dart';

enum _LineKind { tx, rx, error }

class _Line {
  const _Line(this.kind, this.text);

  final _LineKind kind;
  final String text;

  String get shown => switch (kind) {
        _LineKind.tx => '> $text',
        _LineKind.rx => text,
        _LineKind.error => '! $text',
      };
}

class RawConsoleView extends StatefulWidget {
  const RawConsoleView({super.key});

  @override
  State<RawConsoleView> createState() => _RawConsoleViewState();
}

class _RawConsoleViewState extends State<RawConsoleView> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _focus = FocusNode();
  final ScrollController _scroll = ScrollController();
  final List<_Line> _lines = <_Line>[];
  AppController? _controller;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final AppController controller = AppScope.read(context);
    _controller = controller;
    // After the frame: the change notifies the widgets being built now.
    scheduleMicrotask(() {
      if (mounted) controller.setConsoleMode(true);
    });
  }

  @override
  void dispose() {
    final AppController? controller = _controller;
    if (controller != null) {
      scheduleMicrotask(() => controller.setConsoleMode(false));
    }
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String get _transcript => _lines.map((_Line l) => l.shown).join('\n');

  void _add(List<_Line> lines) {
    setState(() => _lines.addAll(lines));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _send() async {
    final String command = _input.text.trim();
    if (command.isEmpty || _busy) return;
    _input.clear();
    _busy = true;
    _add(<_Line>[_Line(_LineKind.tx, command)]);
    try {
      // The session checks this too; here it also holds while disconnected.
      RawCommandPolicy.validate(command);
      final String reply = await AppScope.read(context).sendRaw(command);
      if (!mounted) return;
      final List<_Line> parts = <_Line>[
        for (final String part in const LineSplitter().convert(reply))
          if (part.isNotEmpty) _Line(_LineKind.rx, part),
      ];
      _add(reply.isEmpty
          ? const <_Line>[_Line(_LineKind.rx, '(empty)')]
          : parts);
    } on Object catch (error) {
      if (!mounted) return;
      _add(<_Line>[_Line(_LineKind.error, sessionErrorText(error))]);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    try {
      await AppScope.read(context)
          .services
          .share
          .shareTextFile(fileName: 'raw-console.txt', text: _transcript);
    } on Object catch (error) {
      if (!mounted) return;
      _add(<_Line>[_Line(_LineKind.error, errorText(error))]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    final Widget divider = Container(height: 0.5, color: p.hairline);
    final bool canShare = _lines.isNotEmpty;
    return HUDNavPage(
      title: 'Raw console',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          HUDBarButton('Clear', onPressed: () => setState(_lines.clear)),
          _BarIcon(
            symbol: HUDIcons.copy,
            label: 'Copy transcript',
            onTap: canShare
                ? () => unawaited(
                    Clipboard.setData(ClipboardData(text: _transcript)))
                : null,
          ),
          _BarIcon(
            symbol: HUDIcons.share,
            label: 'Share transcript',
            onTap: canShare ? () => unawaited(_share()) : null,
          ),
        ],
      ),
      body: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: <Widget>[
            hudPinnedBar(
              child: const HUDNote('Read-only. Write services, coding and '
                  'clearing are blocked here.'),
            ),
            divider,
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.symmetric(
                  horizontal: HUDTheme.marginPortrait,
                  vertical: HUDTheme.gap,
                ),
                itemCount: _lines.length,
                itemBuilder: (BuildContext context, int index) {
                  final _Line line = _lines[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Material(
                      type: MaterialType.transparency,
                      child: SelectableText(
                        line.shown,
                        style: HUDTheme.console.copyWith(
                          color: switch (line.kind) {
                            _LineKind.tx => p.accent,
                            _LineKind.rx => p.textPrimary,
                            _LineKind.error => p.warn,
                          },
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            divider,
            hudPinnedBar(
              child: SafeArea(
                top: false,
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _input,
                  builder: (BuildContext context, TextEditingValue value,
                          Widget? field) =>
                      Row(
                    children: <Widget>[
                      Expanded(child: field ?? const SizedBox.shrink()),
                      const SizedBox(width: HUDTheme.gap),
                      HUDPrimaryButton(
                        fillsWidth: false,
                        onPressed: _busy || value.text.trim().isEmpty
                            ? null
                            : () => unawaited(_send()),
                        child: const Text('Send'),
                      ),
                    ],
                  ),
                  child: _field(p),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(HUDPalette p) => Material(
        color: p.surfaceHi,
        borderRadius: BorderRadius.circular(HUDTheme.innerRadius),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: HUDTheme.gap),
            child: Center(
              heightFactor: 1,
              child: TextField(
                controller: _input,
                focusNode: _focus,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => unawaited(_send()),
                // Keeps the keyboard up for the next command.
                onEditingComplete: () {},
                cursorColor: p.accent,
                style: HUDTheme.console.copyWith(color: p.textPrimary),
                decoration: InputDecoration.collapsed(
                  hintText: 'Command, e.g. 0100',
                  hintStyle: HUDTheme.console.copyWith(color: p.stale),
                ),
              ),
            ),
          ),
        ),
      );
}

class _BarIcon extends StatelessWidget {
  const _BarIcon({
    required this.symbol,
    required this.label,
    required this.onTap,
  });

  final HUDIcons symbol;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final HUDPalette p = HUDThemeScope.of(context);
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 36,
          height: 44,
          child: Center(
            child: HUDIcon(
              symbol,
              size: 20,
              color: onTap == null ? p.textSecondary : p.accent,
            ),
          ),
        ),
      ),
    );
  }
}
