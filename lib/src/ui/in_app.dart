import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../engage/campaign.dart';
import '../engage/engage.dart';

/// Shows in-app messages over your app. Wrap the app once:
///
/// ```dart
/// MaterialApp(builder: (context, child) => NabdInApp(child: child!))
/// ```
class NabdInApp extends StatelessWidget {
  const NabdInApp({super.key, required this.child, required this.messages});

  final Widget child;

  /// `Nabd.inAppMessage`.
  final ValueListenable<NabdInAppMessage?> messages;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        ValueListenableBuilder<NabdInAppMessage?>(
          valueListenable: messages,
          builder: (context, message, _) =>
              message == null ? const SizedBox.shrink() : _Message(message),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.message);

  final NabdInAppMessage message;

  @override
  Widget build(BuildContext context) {
    final content = message.content;
    final card = _Card(message: message);
    return Material(
      type: MaterialType.transparency,
      child: switch (content.layout) {
        NabdLayout.banner => SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: Padding(padding: const EdgeInsets.all(8), child: card),
          ),
        ),
        NabdLayout.fullscreen => ColoredBox(
          color: Theme.of(context).colorScheme.surface,
          child: SafeArea(child: card),
        ),
        NabdLayout.modal => GestureDetector(
          onTap: message.onDismiss,
          child: ColoredBox(
            color: Colors.black54,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                // Taps on the card itself must not close the message.
                child: GestureDetector(onTap: () {}, child: card),
              ),
            ),
          ),
        ),
      },
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.message});

  final NabdInAppMessage message;

  @override
  Widget build(BuildContext context) {
    final content = message.content;
    final theme = Theme.of(context);
    final fullscreen = content.layout == NabdLayout.fullscreen;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: fullscreen ? double.infinity : 420),
      child: Card(
        elevation: fullscreen ? 0 : 6,
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: fullscreen ? MainAxisSize.max : MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (content.imageUrl != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Image.network(
                        content.imageUrl!,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  if (content.title != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 32),
                      child: Text(
                        content.title!,
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                  if (content.body != null) ...[
                    const SizedBox(height: 8),
                    Text(content.body!),
                  ],
                  if (fullscreen) const Spacer(),
                  if (content.buttons.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final button in content.buttons)
                          FilledButton(
                            onPressed: () => message.onClick(button),
                            child: Text(button.label),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            PositionedDirectional(
              top: 0,
              end: 0,
              // No tooltip: this sits above the app's Navigator, so there is no
              // Overlay for a tooltip to use.
              child: Semantics(
                label: 'Close',
                button: true,
                child: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: message.onDismiss,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
