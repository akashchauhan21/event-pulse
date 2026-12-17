import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:event_pulse/main.dart';

void main() {
  testWidgets('EventPulse app loads Today screen', (WidgetTester tester) async {
    await tester.pumpWidget(const EventPulseApp());

    expect(find.text('Today'), findsWidgets);
    expect(find.byIcon(Icons.add_rounded), findsOneWidget);
  });
}
