import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/widgets/app_logo.dart';

void main() {
  testWidgets('the logo gives way to the title', (tester) async {
    for (final (width, shown) in [(400.0, true), (150.0, false)]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: width,
              child: const DefaultTextStyle(
                // Each letter is as wide as the size in the test font.
                style: TextStyle(fontSize: 20),
                child: LogoTitle('Reports'),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Reports'), findsOneWidget);
      expect(find.byType(AppLogo), shown ? findsOneWidget : findsNothing);
      expect(tester.getSize(find.text('Reports')).width, 140);
    }
  });
}
