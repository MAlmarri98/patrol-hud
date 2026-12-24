import 'dart:math' as math;

import '../../../core/vehicle/landscape_fit.dart';

/// Sizes of one card on the sideways page (DESIGN 16.8).
class WidgetCardFit {
  WidgetCardFit(LandscapeFit fit)
      : height = fit.pageTwoCardHeight,
        valueSize = fit.pageTwoValueSize,
        arc = math.max(
            LandscapeFit.arc(
                width: fit.pageTwoCardWidth, height: fit.pageTwoCardHeight),
            0);

  final double height;
  final double valueSize;

  /// Side of the square round-gauge arc; 0.92 of it plus the padding is the card height.
  final double arc;
}
