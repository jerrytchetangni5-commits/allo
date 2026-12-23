import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/haptics.dart';

/// Polices système et pas d'haptique : tests déterministes et hors réseau.
void configureAlloTests() {
  setUpAll(() {
    AlloText.useGoogleFonts = false;
    AlloHaptics.enabled = false;
  });
}

/// Simule un téléphone en portrait (390 × 844 points).
void usePhoneScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Fait avancer le temps par pas de 100 ms jusqu'à ce que [finder] trouve un widget.
Future<void> pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final steps = timeout.inMilliseconds ~/ 100;
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Introuvable après ${timeout.inSeconds} s : $finder');
}

/// Attend la fin d'un Future qui dépend de minuteurs simulés.
Future<T> settle<T>(WidgetTester tester, Future<T> future) async {
  var done = false;
  T? value;
  Object? failure;
  future.then((v) {
    done = true;
    value = v;
  }, onError: (Object e) {
    done = true;
    failure = e;
  });
  for (var i = 0; i < 300 && !done; i++) {
    await tester.binding.pump(const Duration(milliseconds: 50));
  }
  if (failure != null) throw failure!;
  return value as T;
}
