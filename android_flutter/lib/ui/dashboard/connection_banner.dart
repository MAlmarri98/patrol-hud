import 'dart:math' as math;

import '../../core/interfaces.dart';
import '../components/hud_controls.dart';
import '../components/hud_list.dart';
import '../components/hud_spinner.dart';
import '../kit/hud_components.dart';
import '../kit/hud_fonts.dart';
import '../kit/hud_icons.dart';
import '../kit/hud_theme.dart';
import '../kit/material.dart';

/// Words, symbol and mood of a connection state.
class ConnectionDesc {
  const ConnectionDesc(
    this.text,
    this.symbol, {
    this.warn = false,
    this.good = false,
    this.busy = false,
  });

  final String text;
  final HUDIcons symbol;
  final bool warn;
  final bool good;
  final bool busy;

  Color tint(HUDPalette p) {
    if (warn) return p.warn;
    return good ? p.accent : p.textSecondary;
  }
}

/// Connection state as a small capsule, with the DEMO tag when the data is simulated.
class ConnectionBanner extends StatelessWidget {
  const ConnectionBanner({
    super.key,
    required this.state,
    required this.isDemo,
    this.showsSymbol = true,
    this.lastError,
  });

  final SessionState state;
  final bool isDemo;
  final bool showsSymbol;

  /// Last session error, shown under the state while there is no live data.
  final String? lastError;

  String? get _visibleError {
    final text = lastError?.trim();
    if (text == null || text.isEmpty) return null;
    return switch (state) {
      SessionIdle() ||
      SessionWaitingForECU() ||
      SessionReconnecting() ||
      SessionUnavailable() =>
        text,
      SessionConnecting() ||
      SessionInitializing() ||
      SessionNegotiating() ||
      SessionDiscovering() ||
      SessionPolling() =>
        null,
    };
  }

  static ConnectionDesc describe(SessionState state) => switch (state) {
        SessionIdle() =>
          const ConnectionDesc('Not connected', HUDIcons.boltSlash),
        SessionConnecting() => const ConnectionDesc(
            'Connecting to adapter', HUDIcons.antenna,
            busy: true),
        SessionInitializing(:final step) => ConnectionDesc(
            'Initialising $step', HUDIcons.gearshape,
            busy: true),
        SessionNegotiating() => const ConnectionDesc(
            'Detecting vehicle protocol', HUDIcons.search,
            busy: true),
        SessionDiscovering() => const ConnectionDesc(
            'Reading supported data', HUDIcons.listBullet,
            busy: true),
        SessionPolling() =>
          const ConnectionDesc('Live', HUDIcons.radioWaves, good: true),
        SessionWaitingForECU(:final retryIn) => ConnectionDesc(
            'No answer from vehicle, retry in ${_seconds(retryIn)} s',
            HUDIcons.warning,
            warn: true),
        SessionReconnecting(:final attempt, :final retryIn) => ConnectionDesc(
            'Reconnecting (try $attempt) in ${_seconds(retryIn)} s',
            HUDIcons.arrowsCirclepath,
            warn: true),
        SessionUnavailable(:final why) => switch (why) {
            TransportUnavailable.bluetoothOff => const ConnectionDesc(
                'Bluetooth is off', HUDIcons.boltCircle,
                warn: true),
            TransportUnavailable.unauthorized => const ConnectionDesc(
                'Bluetooth permission needed (Settings)', HUDIcons.lock,
                warn: true),
            TransportUnavailable.unsupported => const ConnectionDesc(
                'Bluetooth LE not available', HUDIcons.xmarkCircle,
                warn: true),
            TransportUnavailable.noAdapterSelected => const ConnectionDesc(
                'No adapter selected', HUDIcons.questionCircle,
                warn: true),
          },
      };

  static int _seconds(Duration d) => math.max(d.inSeconds, 0);

  @override
  Widget build(BuildContext context) {
    final desc = describe(state);
    final palette = HUDThemeScope.of(context);
    final tint = desc.tint(palette);
    final error = _visibleError;
    return hudTextCap(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Flexible(
            child: MergeSemantics(
              child: hudGlassControl(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 36),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        ConnectionMark(desc),
                        if (showsSymbol)
                          HUDIcon(desc.symbol, size: 13, color: tint),
                        Flexible(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                desc.text,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: HUDFonts.footnote.copyWith(
                                  color: tint,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: HUDFonts.tabular,
                                ),
                              ),
                              if (error != null)
                                Text(
                                  error,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: HUDFonts.caption
                                      .copyWith(color: palette.textSecondary),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (isDemo)
            Semantics(
              label: 'Demo mode, simulated data',
              excludeSemantics: true,
              child: const HUDTag('DEMO', kind: HUDTagKind.reference),
            ),
        ],
      ),
    );
  }
}

/// State by shape as well as colour: dot, diamond, ring or spinner.
class ConnectionMark extends StatelessWidget {
  const ConnectionMark(this.desc, {super.key});

  final ConnectionDesc desc;

  @override
  Widget build(BuildContext context) {
    final color = desc.tint(HUDThemeScope.of(context));
    final Widget mark;
    if (desc.busy) {
      mark = HUDSpinner(color: color);
    } else if (desc.good) {
      mark = Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
    } else if (desc.warn) {
      mark = Transform.rotate(
        angle: math.pi / 4,
        child: Container(width: 7, height: 7, color: color),
      );
    } else {
      mark = Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 1.5),
        ),
      );
    }
    return ExcludeSemantics(
      child: SizedBox(width: 14, height: 14, child: Center(child: mark)),
    );
  }
}
