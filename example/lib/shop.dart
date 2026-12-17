import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nabd_engage/nabd_engage.dart';

/// A small shop that uses most of the SDK: events, sign-in, purchases, in-app
/// messages, an inbox, a home banner and a flag set in the dashboard.
class Product {
  const Product(this.id, this.name, this.icon, this.price, this.category);

  final String id;
  final String name;
  final String icon;
  final int price;
  final String category;

  Map<String, Object> get properties => {
    'id': id,
    'name': name,
    'price': price,
    'category': category,
  };
}

const products = [
  Product('coffee', 'Coffee beans', '☕', 45, 'Grocery'),
  Product('dates', 'Dates box', '🌴', 60, 'Grocery'),
  Product('headphones', 'Headphones', '🎧', 220, 'Electronics'),
  Product('watch', 'Smart watch', '⌚', 540, 'Electronics'),
  Product('shirt', 'Cotton shirt', '👕', 85, 'Fashion'),
  Product('shoes', 'Running shoes', '👟', 310, 'Fashion'),
];

/// People to sign in as while showing the app.
const shoppers = [
  {'Identity': 'demo-sara', 'Name': 'Sara', 'Plan': 'gold', 'City': 'Jeddah'},
  {'Identity': 'demo-omar', 'Name': 'Omar', 'Plan': 'free', 'City': 'Riyadh'},
];

class DemoShopApp extends StatefulWidget {
  const DemoShopApp({super.key});

  @override
  State<DemoShopApp> createState() => _DemoShopAppState();
}

class _DemoShopAppState extends State<DemoShopApp> {
  final _navigator = GlobalKey<NavigatorState>();
  final _cart = <Product>[];
  late final StreamSubscription<NabdAction> _actions;

  @override
  void initState() {
    super.initState();
    // Buttons of in-app messages: the app decides what a link opens.
    _actions = Nabd.inAppActions.listen((action) => _open(action.url));
  }

  @override
  void dispose() {
    _actions.cancel();
    super.dispose();
  }

  /// `/cart` or `/product/<id>`.
  void _open(String? link) {
    if (link == '/cart') {
      _push(CartScreen(cart: _cart));
    }
    for (final product in products) {
      if (link == '/product/${product.id}') {
        _push(ProductScreen(product: product, cart: _cart));
      }
    }
  }

  void _push(Widget screen) => _navigator.currentState?.push(
    MaterialPageRoute<void>(builder: (_) => screen),
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Demo Shop',
      navigatorKey: _navigator,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF00695C)),
      // Shows in-app messages from the dashboard over every screen.
      builder: (context, child) => Nabd.inAppHost(child!),
      home: HomeScreen(cart: _cart, onLink: _open),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.cart, required this.onLink});

  final List<Product> cart;
  final void Function(String? link) onLink;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<NabdDisplayUnit> _banners = const [];
  bool _freeDelivery = false;
  int _unread = 0;
  String? _name;
  final _bannersSeen = <String>{};

  @override
  void initState() {
    super.initState();
    Nabd.recordScreenView('Home');
    _refresh();
  }

  /// Downloads what the dashboard published, so changes show without a restart.
  Future<void> _refresh() async {
    await Nabd.fetchVariables();
    await Nabd.fetchInApps();
    await _update();
  }

  Future<void> _update() async {
    final banners = await Nabd.getAllDisplayUnits();
    final freeDelivery = await Nabd.getFeatureFlag('free_delivery', false);
    final unread = await Nabd.getInboxMessageUnreadCount();
    final name = await Nabd.profileGetProperty('Name');
    for (final banner in banners) {
      if (_bannersSeen.add(banner.id)) {
        await Nabd.pushDisplayUnitViewedEvent(banner.id);
      }
    }
    if (!mounted) return;
    setState(() {
      _banners = banners;
      _freeDelivery = freeDelivery;
      _unread = unread;
      _name = name is String ? name : null;
    });
  }

  Future<void> _account() async {
    final choice = await showModalBottomSheet<Map<String, String>>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final shopper in shoppers)
              ListTile(
                leading: const Icon(Icons.person),
                title: Text('Sign in as ${shopper['Name']}'),
                subtitle: Text('${shopper['Plan']} · ${shopper['City']}'),
                onTap: () => Navigator.pop(context, shopper),
              ),
            if (_name != null)
              ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Sign out'),
                onTap: () => Navigator.pop(context, const <String, String>{}),
              ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    if (choice.isEmpty) {
      await Nabd.logout();
    } else {
      await Nabd.onUserLogin(choice);
    }
    await _update();
  }

  Future<void> _openInbox() async {
    await Nabd.showInbox(context);
    await _update();
  }

  Future<void> _visit(Widget screen) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => screen),
    );
    await _update();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Demo Shop'),
        actions: [
          IconButton(
            tooltip: 'Inbox',
            onPressed: _openInbox,
            icon: Badge(
              isLabelVisible: _unread > 0,
              label: Text('$_unread'),
              child: const Icon(Icons.mail_outline),
            ),
          ),
          IconButton(
            tooltip: 'Cart',
            onPressed: () => _visit(CartScreen(cart: widget.cart)),
            icon: Badge(
              isLabelVisible: widget.cart.isNotEmpty,
              label: Text('${widget.cart.length}'),
              child: const Icon(Icons.shopping_cart_outlined),
            ),
          ),
          IconButton(
            tooltip: 'Account',
            onPressed: _account,
            icon: Icon(
              _name == null ? Icons.person_outline : Icons.person,
              color: _name == null ? null : colors.primary,
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              _name == null ? 'Welcome, guest' : 'Welcome, $_name',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (_freeDelivery)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Chip(
                    avatar: Icon(Icons.local_shipping_outlined),
                    label: Text('Free delivery today'),
                  ),
                ),
              ),
            for (final banner in _banners)
              Card(
                color: colors.primaryContainer,
                margin: const EdgeInsets.only(top: 12),
                child: ListTile(
                  title: Text(banner.content.title ?? ''),
                  subtitle: Text(banner.content.body ?? ''),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Nabd.pushDisplayUnitClickedEvent(banner.id);
                    widget.onLink(banner.content.buttons.firstOrNull?.url);
                  },
                ),
              ),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              children: [
                for (final product in products)
                  Card(
                    child: InkWell(
                      onTap: () => _visit(
                        ProductScreen(product: product, cart: widget.cart),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            product.icon,
                            style: const TextStyle(fontSize: 48),
                          ),
                          Text(product.name),
                          Text('${product.price} SAR'),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ProductScreen extends StatefulWidget {
  const ProductScreen({super.key, required this.product, required this.cart});

  final Product product;
  final List<Product> cart;

  @override
  State<ProductScreen> createState() => _ProductScreenState();
}

class _ProductScreenState extends State<ProductScreen> {
  @override
  void initState() {
    super.initState();
    Nabd.recordScreenView('Product');
    Nabd.logEvent('Product Viewed', widget.product.properties);
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    return Scaffold(
      appBar: AppBar(title: Text(product.name)),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Text(product.icon, style: const TextStyle(fontSize: 96)),
            Text(
              '${product.price} SAR',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            FilledButton.icon(
              onPressed: () {
                Nabd.logEvent('Added to Cart', product.properties);
                widget.cart.add(product);
                Navigator.pop(context);
              },
              icon: const Icon(Icons.add_shopping_cart),
              label: const Text('Add to cart'),
            ),
          ],
        ),
      ),
    );
  }
}

class CartScreen extends StatefulWidget {
  const CartScreen({super.key, required this.cart});

  final List<Product> cart;

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  bool _paid = false;

  @override
  void initState() {
    super.initState();
    Nabd.recordScreenView('Cart');
  }

  int get _total => widget.cart.fold(0, (sum, p) => sum + p.price);

  void _pay() {
    // A "Charged" event: the order, and what was in it.
    Nabd.recordChargedEvent(
      {'Amount': _total, 'Currency': 'SAR'},
      [
        for (final p in widget.cart) {'name': p.name, 'price': p.price},
      ],
    );
    setState(() {
      widget.cart.clear();
      _paid = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cart')),
      body: widget.cart.isEmpty
          ? Center(
              child: Text(_paid ? 'Order placed. Thank you!' : 'Cart is empty'),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final p in widget.cart)
                  ListTile(
                    leading: Text(p.icon, style: const TextStyle(fontSize: 28)),
                    title: Text(p.name),
                    trailing: Text('${p.price} SAR'),
                  ),
                const SizedBox(height: 16),
                FilledButton(onPressed: _pay, child: Text('Pay $_total SAR')),
              ],
            ),
    );
  }
}
