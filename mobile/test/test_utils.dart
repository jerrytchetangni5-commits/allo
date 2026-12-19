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
