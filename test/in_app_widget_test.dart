import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd_engage/nabd_engage.dart';
import 'package:nabd_engage/src/ui/in_app.dart';

void main() {
  NabdInAppMessage message(
    NabdLayout layout, {
    List<String> buttons = const ['Open'],
    required List<String> log,
  }) => NabdInAppMessage(
    id: 'a',
    name: 'A',
    content: NabdContent(
      title: 'Hello',
      body: 'Body text',
      layout: layout,
      buttons: [for (final b in buttons) NabdButton(label: b, url: 'u')],
    ),
    onClick: (b) => log.add('click ${b.label}'),
    onDismiss: () => log.add('dismiss'),
  );

  Future<ValueNotifier<NabdInAppMessage?>> show(
    WidgetTester tester,
    NabdInAppMessage? first,
  ) async {
    final notifier = ValueNotifier<NabdInAppMessage?>(first);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            NabdInApp(messages: notifier, child: child!),
        home: const Scaffold(body: Text('home')),
      ),
    );
    return notifier;
  }

  for (final layout in NabdLayout.values) {
    testWidgets('${layout.name}: button and close work', (tester) async {
      final log = <String>[];
      await show(tester, message(layout, log: log));

      expect(find.text('Hello'), findsOneWidget);
      await tester.tap(find.text('Open'));
      await tester.tap(find.byIcon(Icons.close));
      expect(log, ['click Open', 'dismiss']);
    });
  }

  testWidgets('nothing is drawn without a message, then it appears', (
    tester,
  ) async {
    final log = <String>[];
    final notifier = await show(tester, null);
    expect(find.text('Hello'), findsNothing);

    notifier.value = message(NabdLayout.modal, log: log);
    await tester.pump();
    expect(find.text('Hello'), findsOneWidget);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('tapping outside the dialog closes it, tapping it does not', (
    tester,
  ) async {
    final log = <String>[];
    await show(tester, message(NabdLayout.modal, log: log));

    await tester.tap(find.text('Body text'));
    expect(log, isEmpty);
    await tester.tapAt(const Offset(5, 5));
    expect(log, ['dismiss']);
  });
}
