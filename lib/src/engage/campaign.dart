/// What the dashboard publishes: messages for in-app, the inbox and display
/// units. Parsed carefully, since it comes from a database.
library;

enum NabdCampaignType { inapp, inbox, display }

enum NabdLayout { modal, banner, fullscreen }

const _maxText = 2000;
const _maxButtons = 3;
const _maxData = 20;

class NabdButton {
  const NabdButton({required this.label, this.url});

  final String label;

  /// Handed to the app when tapped. Null means the button just closes.
  final String? url;
}

/// What to show.
class NabdContent {
  const NabdContent({
    this.title,
    this.body,
    this.imageUrl,
    this.layout = NabdLayout.modal,
    this.buttons = const [],
    this.data = const {},
  });

  final String? title;
  final String? body;
  final String? imageUrl;
  final NabdLayout layout;
  final List<NabdButton> buttons;

  /// Extra key/value pairs for the app, mostly for display units.
  final Map<String, String> data;
}

class NabdCampaign {
  const NabdCampaign({
    required this.id,
    required this.name,
    required this.type,
    required this.content,
    this.triggerEvent,
    this.rule,
    this.startAt,
    this.endAt,
    this.maxViews = 1,
    this.priority = 0,
    this.createdAt,
  });

  final String id;
  final String name;
  final NabdCampaignType type;
  final NabdContent content;

  /// Event that shows an in-app message. Null: when the app is opened.
  final String? triggerEvent;

  /// Who it is for. See `ruleMatches`.
  final Object? rule;
  final DateTime? startAt;
  final DateTime? endAt;

  /// Times one device may see an in-app message. 0 means no limit.
  final int maxViews;
  final int priority;
  final DateTime? createdAt;

  bool isActive(DateTime now) =>
      (startAt == null || !now.isBefore(startAt!)) &&
      (endAt == null || now.isBefore(endAt!));

  /// Null when the map is not a usable campaign.
  static NabdCampaign? parse(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id'], 128);
    final name = _text(raw['name'], 200);
    final type = switch (raw['type']) {
      'inapp' => NabdCampaignType.inapp,
      'inbox' => NabdCampaignType.inbox,
      'display' => NabdCampaignType.display,
      _ => null,
    };
    if (id == null || name == null || type == null) return null;

    final content = raw['content'];
    final trigger = raw['trigger'];
    final maxViews = raw['maxViews'];
    final priority = raw['priority'];
    return NabdCampaign(
      id: id,
      name: name,
      type: type,
      content: _content(content is Map ? content : const {}),
      triggerEvent: trigger is Map ? _text(trigger['event'], 120) : null,
      rule: raw['where'],
      startAt: _time(raw['startAt']),
      endAt: _time(raw['endAt']),
      maxViews: maxViews is int && maxViews >= 0 ? maxViews : 1,
      priority: priority is int ? priority : 0,
      createdAt: _time(raw['createdAt']),
    );
  }

  static NabdContent _content(Map content) {
    final buttons = content['buttons'];
    final data = content['data'];
    return NabdContent(
      title: _text(content['title'], 200),
      body: _text(content['body'], _maxText),
      imageUrl: _url(content['imageUrl']),
      layout: switch (content['layout']) {
        'banner' => NabdLayout.banner,
        'fullscreen' => NabdLayout.fullscreen,
        _ => NabdLayout.modal,
      },
      buttons: [
        if (buttons is List)
          for (final b in buttons.take(_maxButtons)) ?_button(b),
      ],
      data: {
        if (data is Map)
          for (final MapEntry(:key, :value) in data.entries.take(_maxData))
            if (key is String && value is String && value.length <= _maxText)
              key: value,
      },
    );
  }

  static NabdButton? _button(Object? raw) {
    if (raw is! Map) return null;
    final label = _text(raw['label'], 60);
    return label == null
        ? null
        : NabdButton(label: label, url: _text(raw['url'], 2000));
  }

  /// Only web links: nothing that could run as a script.
  static String? _url(Object? value) {
    final text = _text(value, 2000);
    if (text == null) return null;
    final uri = Uri.tryParse(text);
    return uri != null && (uri.scheme == 'https' || uri.scheme == 'http')
        ? text
        : null;
  }

  static String? _text(Object? value, int max) =>
      value is String && value.isNotEmpty && value.length <= max ? value : null;

  /// Milliseconds since the epoch, which is how the source hands over times.
  static DateTime? _time(Object? value) =>
      value is int ? DateTime.fromMillisecondsSinceEpoch(value) : null;
}
