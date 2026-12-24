import 'material.dart';

/// Every symbol the app uses. A null glyph is drawn by [_DrawnIconPainter].
enum HUDIcons {
  gearshape(IconData(0xf43c, fontFamily: _family, fontPackage: _package)),
  waveform(IconData(0xf89a, fontFamily: _family, fontPackage: _package)),
  warning(IconData(0xf660, fontFamily: _family, fontPackage: _package)),
  warningFill(IconData(0xf661, fontFamily: _family, fontPackage: _package)),
  criticalFill(IconData(0xf65b, fontFamily: _family, fontPackage: _package)),
  gauge(IconData(0xf686, fontFamily: _family, fontPackage: _package)),
  sliders(IconData(0xf7dc, fontFamily: _family, fontPackage: _package)),
  share(IconData(0xf4ca, fontFamily: _family, fontPackage: _package)),
  copy(IconData(0xf634, fontFamily: _family, fontPackage: _package)),
  trash(IconData(0xf4c4, fontFamily: _family, fontPackage: _package)),
  stopFill(IconData(0xf82b, fontFamily: _family, fontPackage: _package)),
  playFill(IconData(0xf488, fontFamily: _family, fontPackage: _package)),
  dragHandle(IconData(0xf6e1, fontFamily: _family, fontPackage: _package)),
  radioWaves(IconData(0xf63c, fontFamily: _family, fontPackage: _package)),
  antenna(IconData(0xf4dc, fontFamily: _family, fontPackage: _package)),
  arrowCounterclockwise(IconData(0xf21c, fontFamily: _family, fontPackage: _package)),
  arrowClockwise(IconData(0xf49a, fontFamily: _family, fontPackage: _package)),
  grid(IconData(0xf804, fontFamily: _family, fontPackage: _package)),
  rotateRight(IconData(0xf7c7, fontFamily: _family, fontPackage: _package)),
  info(IconData(0xf44c, fontFamily: _family, fontPackage: _package)),
  ellipsisCircle(IconData(0xf647, fontFamily: _family, fontPackage: _package)),
  checkmark(IconData(0xf3fd, fontFamily: _family, fontPackage: _package)),
  checkmarkCircle(IconData(0xf3fe, fontFamily: _family, fontPackage: _package)),
  checkmarkCircleFill(IconData(0xf3ff, fontFamily: _family, fontPackage: _package)),
  xmark(IconData(0xf404, fontFamily: _family, fontPackage: _package)),
  xmarkCircle(IconData(0xf405, fontFamily: _family, fontPackage: _package)),
  xmarkOctagonFill(IconData(0xf8a3, fontFamily: _family, fontPackage: _package)),
  stopwatch(IconData(0xf82c, fontFamily: _family, fontPackage: _package)),
  slashCircle(IconData(0xf7da, fontFamily: _family, fontPackage: _package)),
  questionCircle(IconData(0xf78f, fontFamily: _family, fontPackage: _package)),
  plusRectangle(IconData(0xf77c, fontFamily: _family, fontPackage: _package)),
  plusCircle(IconData(0xf48a, fontFamily: _family, fontPackage: _package)),
  minusCircleFill(IconData(0xf710, fontFamily: _family, fontPackage: _package)),
  search(IconData(0xf4a5, fontFamily: _family, fontPackage: _package)),
  lock(IconData(0xf4c8, fontFamily: _family, fontPackage: _package)),
  lockFill(IconData(0xf4c9, fontFamily: _family, fontPackage: _package)),
  locationSlashFill(IconData(0xf6f7, fontFamily: _family, fontPackage: _package)),
  listBullet(IconData(0xf6e8, fontFamily: _family, fontPackage: _package)),
  listRectangle(IconData(0xf6e9, fontFamily: _family, fontPackage: _package)),
  phone(IconData(0xf8cf, fontFamily: _family, fontPackage: _package)),
  phoneLandscape(IconData(0xf8ce, fontFamily: _family, fontPackage: _package)),
  function(IconData(0xf684, fontFamily: _family, fontPackage: _package)),
  clock(IconData(0xf4be, fontFamily: _family, fontPackage: _package)),
  clockFill(IconData(0xf403, fontFamily: _family, fontPackage: _package)),
  boltSlash(IconData(0xf59d, fontFamily: _family, fontPackage: _package)),
  boltCircle(IconData(0xf59a, fontFamily: _family, fontPackage: _package)),
  arrowsCirclepath(IconData(0xf4e3, fontFamily: _family, fontPackage: _package)),
  arrowsLeftRight(IconData(0xf50b, fontFamily: _family, fontPackage: _package)),
  arrowsUpDown(IconData(0xf52a, fontFamily: _family, fontPackage: _package)),
  chartBar(IconData(0xf5c5, fontFamily: _family, fontPackage: _package)),
  thermometer(IconData(0xf864, fontFamily: _family, fontPackage: _package)),
  pauseCircle(IconData(0xf736, fontFamily: _family, fontPackage: _package)),
  chevronLeft(IconData(0xf3d2, fontFamily: _family, fontPackage: _package)),
  chevronDown(IconData(0xf5d5, fontFamily: _family, fontPackage: _package)),
  chevronBack(IconData(0xf3cf, fontFamily: _family, fontPackage: _package)),
  chevronForward(IconData(0xf3d1, fontFamily: _family, fontPackage: _package)),
  roadLanes(null),
  mountain(null),
  mountainFill(null),
  fuelPumpFill(null),
  engine(null),
  pedal(null),
  battery(null),
  chartLine(null),
  level(null),
  fuelPump(null),
  wind(null),
  oilCan(null),
  barometer(null),
  speedometer(null);

  const HUDIcons(this.glyph);

  final IconData? glyph;

  static const String _family = 'CupertinoIcons';
  static const String _package = 'cupertino_icons';
}

/// One symbol. Size and colour default to the surrounding [IconTheme].
class HUDIcon extends StatelessWidget {
  const HUDIcon(this.symbol, {super.key, this.size, this.color});

  final HUDIcons symbol;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final side = size ?? theme.size ?? 20;
    final tint = color ?? theme.color ?? const Color(0xFFFFFFFF);
    final glyph = symbol.glyph;
    if (glyph != null) {
      return ExcludeSemantics(child: Icon(glyph, size: side, color: tint));
    }
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: side,
        child: CustomPaint(painter: _DrawnIconPainter(symbol, tint)),
      ),
    );
  }
}

/// Line icons on a 24 x 24 grid for the symbols the icon font lacks.
class _DrawnIconPainter extends CustomPainter {
  const _DrawnIconPainter(this.symbol, this.color);

  final HUDIcons symbol;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color;

    void poly(List<double> xy, {bool close = false, Paint? paint}) {
      final path = Path()..moveTo(xy[0], xy[1]);
      for (var i = 2; i + 1 < xy.length; i += 2) {
        path.lineTo(xy[i], xy[i + 1]);
      }
      if (close) path.close();
      canvas.drawPath(path, paint ?? line);
    }

    void box(double l, double t, double r, double b, double radius,
        [Paint? paint]) {
      canvas.drawRRect(
          RRect.fromLTRBR(l, t, r, b, Radius.circular(radius)), paint ?? line);
    }

    if (symbol == HUDIcons.roadLanes) {
      poly([7, 3.5, 3, 20.5]);
      poly([17, 3.5, 21, 20.5]);
      poly([12, 4, 12, 7]);
      poly([12, 10.5, 12, 13.5]);
      poly([12, 17, 12, 20]);
    } else if (symbol == HUDIcons.mountain ||
        symbol == HUDIcons.mountainFill) {
      const ridge = <double>[
        2, 19, 8.5, 7, 12, 13, 15, 9, 22, 19, //
      ];
      if (symbol == HUDIcons.mountainFill) {
        poly(ridge, close: true, paint: fill);
      }
      poly(ridge, close: true);
    } else if (symbol == HUDIcons.fuelPumpFill) {
      final pump = Path()
        ..fillType = PathFillType.evenOdd
        ..addRRect(
            RRect.fromLTRBR(4, 3, 14, 21, const Radius.circular(1.8)))
        ..addRRect(
            RRect.fromLTRBR(6, 5.5, 12, 10, const Radius.circular(0.8)));
      canvas.drawPath(pump, fill);
      poly([3, 21, 15, 21]);
      poly([14, 12.5, 16.5, 13, 16.5, 17.5, 18.2, 18.5, 20, 17.5, 20, 8, 17, 5]);
    } else if (symbol == HUDIcons.engine) {
      poly([
        6, 8, 10, 8, 10, 6, 16, 6, 16, 8, 18, 10, 18, 12, 21, 12, 21, 18, 18,
        18, 18, 19, 10, 19, 7, 16, 6, 16, //
      ], close: true);
      poly([10, 3.8, 16, 3.8]);
      poly([13, 3.8, 13, 6]);
      poly([3, 9, 3, 15]);
      poly([3, 12, 6, 12]);
    } else if (symbol == HUDIcons.pedal) {
      box(8, 3, 16, 17, 2.5);
      poly([11, 6.5, 11, 13.5]);
      poly([13.4, 6.5, 13.4, 13.5]);
      poly([4, 21, 20, 21]);
      poly([12, 17, 12, 21]);
    } else if (symbol == HUDIcons.battery) {
      box(2.5, 7, 21.5, 19, 2);
      poly([5.5, 4.5, 8.5, 4.5]);
      poly([15.5, 4.5, 18.5, 4.5]);
      poly([5.5, 13, 9, 13]);
      poly([15, 13, 18.5, 13]);
      poly([16.75, 11.2, 16.75, 14.8]);
    } else if (symbol == HUDIcons.chartLine) {
      poly([3.5, 3.5, 3.5, 20.5, 20.5, 20.5]);
      poly([6.5, 16, 10.5, 10.5, 14, 13.5, 19.5, 6.5]);
    } else if (symbol == HUDIcons.level) {
      box(2, 8, 22, 16, 4);
      canvas.drawCircle(const Offset(12, 12), 2.2, fill);
      poly([8, 8, 8, 16]);
      poly([16, 8, 16, 16]);
    } else if (symbol == HUDIcons.fuelPump) {
      box(4, 3, 14, 21, 1.8);
      box(6.5, 5.8, 11.5, 10, 0.8);
      poly([3, 21, 15, 21]);
      poly([14, 12.5, 16.5, 13, 16.5, 17.5, 18.2, 18.5, 20, 17.5, 20, 8, 17, 5]);
    } else if (symbol == HUDIcons.wind) {
      void gust(double y, double end, double radius, bool up) {
        final path = Path()
          ..moveTo(3, y)
          ..lineTo(end, y)
          ..arcToPoint(
            Offset(end - radius, y + (up ? -radius : radius)),
            radius: Radius.circular(radius),
            largeArc: true,
            clockwise: !up,
          );
        canvas.drawPath(path, line);
      }

      gust(9, 13, 2.8, true);
      gust(12.5, 18.5, 2.8, true);
      gust(16, 14, 2.6, false);
    } else if (symbol == HUDIcons.oilCan) {
      poly([5, 11, 15, 11, 21.5, 7, 15.5, 18, 5, 18], close: true);
      poly([10, 11, 10, 8]);
      poly([7.5, 8, 12.5, 8]);
      poly([5, 12.5, 2.2, 11, 2.2, 14.5, 5, 16]);
    } else if (symbol == HUDIcons.barometer ||
        symbol == HUDIcons.speedometer) {
      canvas.drawCircle(const Offset(12, 12), 9.2, line);
      canvas.drawCircle(const Offset(12, 12), 1.5, fill);
      if (symbol == HUDIcons.barometer) {
        poly([12, 12, 12, 6]);
        poly([6, 12, 7, 12]);
        poly([17, 12, 18, 12]);
      } else {
        poly([12, 12, 16.2, 8.2]);
        poly([6, 13.5, 7, 13.3]);
        poly([7.6, 7.6, 8.3, 8.3]);
        poly([12, 5.4, 12, 6.4]);
        poly([18, 13.5, 17, 13.3]);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DrawnIconPainter old) =>
      old.symbol != symbol || old.color != color;
}

