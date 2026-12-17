// The demo shop against a stand-in backend: no Firebase, no network.
// ignore_for_file: implementation_imports
import 'package:example/shop.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd_engage/nabd_engage.dart';
import 'package:nabd_engage/src/backend/nabd_backend.dart';
import 'package:nabd_engage/src/core/record.dart';
import 'package:nabd_engage/src/engage/content_source.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class Recorder implements NabdBackend {
  final records = <NabdRecord>[];

  Iterable<String> get events => [for (final r in records) ?r.name];

  @override
  void send(NabdRecord record) => records.add(record);

  @override
  void setOffline(bool offline) {}
}

class Published implements NabdContentSource {
  @override
  Future<List<Map<String, Object?>>> fetchCampaigns() async => [
    {
      'id': 'banner',
      'name': 'Offer',
      'type': 'display',
      'content': {
        'title': 'Weekend offer',
        'buttons': [
          {'label': 'Shop', 'url': '/product/coffee'},
        ],
      },
    },
    {
      'id': 'mail',
      'name': 'Welcome',
      'type': 'inbox',
      'content': {'title': 'Welcome to Demo Shop'},
    },
  ];

  @override
  Future<Map<String, Object?>?> fetchConfig() async => {
    'values': {'free_delivery': true},
  };
}

void main() {
  testWidgets('shopping is recorded, and published content shows', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final recorder = Recorder();
    Nabd.connectorForTesting =
        ({required accountId, required token, required region}) async =>
            NabdConnection(backend: recorder, content: Published());
    // Not awaited: startup finishes while the test pumps.
    Nabd.init(accountId: 'ACC', token: 't');

    await tester.pumpWidget(const DemoShopApp());
    // Tests have no phone to ask about, so wait out both 5-second limits.
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Free delivery today'), findsOneWidget);
    expect(find.text('Weekend offer'), findsOneWidget);
    expect(find.widgetWithText(Badge, '1'), findsOneWidget); // Unread mail.

    // The banner's link opens the product.
    await tester.tap(find.text('Weekend offer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to cart'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign in as Sara'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome, Sara'), findsOneWidget);

    await tester.tap(find.byTooltip('Cart'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay 45 SAR'));
    await tester.pumpAndSettle();
    expect(find.text('Order placed. Thank you!'), findsOneWidget);

    expect(
      recorder.events,
      containsAllInOrder([
        'App Launched',
        'Notification Viewed',
        'Notification Clicked',
        'Product Viewed',
        'Added to Cart',
        'Charged',
      ]),
    );
    expect(recorder.records.last.identity, 'demo-sara');
  });
}
