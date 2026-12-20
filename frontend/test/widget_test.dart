import 'package:flutter_test/flutter_test.dart';

import 'package:allo/app.dart';

void main() {
  testWidgets('AlloApp renders', (WidgetTester tester) async {
    await tester.pumpWidget(const AlloApp());

    expect(find.byType(AlloApp), findsOneWidget);
  });
}
