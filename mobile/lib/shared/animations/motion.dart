import 'package:flutter/widgets.dart';

/// Respect de la réduction des animations demandée dans les réglages système.
extension AlloMotionContext on BuildContext {
  bool get reduceMotion => MediaQuery.disableAnimationsOf(this);

  /// Durée effective : nulle lorsque la réduction des animations est active.
  Duration motion(Duration duration) =>
      reduceMotion ? Duration.zero : duration;
}
