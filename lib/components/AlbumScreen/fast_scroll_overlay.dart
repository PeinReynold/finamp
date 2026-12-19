import 'package:flutter/material.dart';

/// A transparent, wide touch strip along the trailing edge of a long list.
///
/// Flutter's default touch scrollbar has a very thin thumb, which is hard to
/// grab on album/playlist track listings. This overlay keeps the stock
/// scrollbar for the visual thumb, but intercepts pointer events in a wider
/// strip so that:
///   * dragging along the edge scrolls the list, and
///   * a direct tap jumps straight to the matching list position.
///
/// The pointer's vertical position is mapped linearly to the scroll extent,
/// just like a desktop scrollbar.
class FastScrollOverlay extends StatelessWidget {
  const FastScrollOverlay({super.key, required this.controller, this.hitWidth = 18.0});

  final ScrollController controller;

  /// Width of the transparent hit strip. Kept narrow enough not to cover the
  /// per-track favourite buttons that sit just to the left of the edge.
  final double hitWidth;

  void _seekTo(double dy, double trackHeight) {
    if (!controller.hasClients || trackHeight <= 0) return;
    final maxExtent = controller.position.maxScrollExtent;
    if (maxExtent <= 0) return;

    final ratio = (dy / trackHeight).clamp(0.0, 1.0);
    final target = ratio * maxExtent;
    if ((controller.offset - target).abs() > 0.5) {
      controller.jumpTo(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: 0,
      top: 0,
      bottom: 0,
      width: hitWidth,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final trackHeight = constraints.maxHeight;
          return Listener(
            // Opaque so the gesture belongs solely to the fast scroller and
            // does not also fire the scrollbar underneath / list taps.
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) => _seekTo(event.localPosition.dy, trackHeight),
            onPointerMove: (event) => _seekTo(event.localPosition.dy, trackHeight),
            child: const SizedBox.expand(),
          );
        },
      ),
    );
  }
}
