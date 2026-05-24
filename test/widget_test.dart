// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_test/flutter_test.dart';

import 'package:omr_app/main.dart';

void main() {
  testWidgets('OMR App smoke test - home screen renders', (WidgetTester tester) async {
    await tester.pumpWidget(const OmrApp());

    // Verify key UI elements from the new OMR home screen
    expect(find.text('Offline OMR Scanner'), findsOneWidget);
    expect(find.text('Scan with Camera'), findsOneWidget);
    expect(find.text('Try with Sample Sheet'), findsOneWidget);
  });
}
