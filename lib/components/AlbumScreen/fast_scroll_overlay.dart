import 'package:flutter/material.dart';

/// A narrow touch strip along the trailing edge of a long list.
///
/// The stock scrollbar draws a thumb whose height grows with the visible
/// fraction of the list, and whose CENTRE travels from `thumbHeight/2` at the
/// top of the track to `trackHeight - thumbHeight/2` at the bottom. Earlier
/// builds mapped the finger's raw `dy` straight onto the scroll offset, which
/// ignored the thumb's own height and shortened travel — so the visible thumb
/// never actually sat under the finger. This version inverts the scrollbar's
/// own geometry: the finger position is treated as the thumb centre and
/// converted back into a scroll offset, so the thumb tracks the finger 1:1.
///
/// The strip stays tight horizontally: scrolling responds only while the
/// finger remains inside [hitWidth] at the very edge. Touching the very top or
/// bottom jumps to the first / last item (no dead snap zone needed — the
/// clamp at both ends handles it).
class FastScrollOverlay extends StatefulWidget {
  const FastScrollOverlay({super.key, required this.controller, this.hitWidth = 16.0});

  final ScrollController controller;

  /// Width of the transparent hit strip, flush with the trailing edge.
  final double hitWidth;

  @override
  State<FastScrollOverlay> createState() => _FastScrollOverlayState();
}

class _FastScrollOverlayState extends State<FastScrollOverlay> {
  /// dy of the finger minus the thumb centre at pointer-down. Preserved while
  /// dragging so grabbing the thumb mid-body doesn't make it jump.
  double? _grabOffset;

  /// Mirrors Flutter's ScrollbarPainter thumb height:
  ///   thumbSize = trackExtent * viewport / (viewport + maxExtent)
  double? _thumbHeight(ScrollPosition pos, double trackHeight) {
    final viewport = pos.viewportDimension;
    final extent = pos.maxScrollExtent;
    if (viewport <= 0 || extent <= 0 || trackHeight <= 0) return null;
    final raw = trackHeight * viewport / (viewport + extent);
    return raw.clamp(36.0, trackHeight);
  }

  /// Where the thumb centre currently sits, given the controller's offset.
  double _thumbCentreNow(double trackHeight) {
    final controller = widget.controller;
    if (!controller.hasClients) return trackHeight / 2;
    final pos = controller.position;
    final thumbH = _thumbHeight(pos, trackHeight) ?? 36.0;
    final maxExtent = pos.maxScrollExtent;
    if (maxExtent <= 0) return trackHeight / 2;
    final travel = trackHeight - thumbH;
    final fraction = (controller.offset / maxExtent).clamp(0.0, 1.0);
    return fraction * travel + thumbH / 2;
  }

  void _seekTo(double fingerDy, double trackHeight) {
    final controller = widget.controller;
    if (!controller.hasClients || trackHeight <= 0) return;
    final pos = controller.position;
    final maxExtent = pos.maxScrollExtent;
    final thumbH = _thumbHeight(pos, trackHeight);
    if (maxExtent <= 0 || thumbH == null) return;

    final travel = trackHeight - thumbH; // range the thumb CENTRE can move
    final desiredCentre = (fingerDy - (_grabOffset ?? 0.0)).clamp(0.0, trackHeight);
    final fraction = travel > 0 ? ((desiredCentre - thumbH / 2) / travel).clamp(0.0, 1.0) : 0.0;
    final target = fraction * maxExtent;
    if ((controller.offset - target).abs() > 0.5) {
      controller.jumpTo(target);
    }
  }

  void _handle(PointerEvent event, {required bool down, required double trackHeight}) {
    final dx = event.localPosition.dx;
    final dy = event.localPosition.dy;
    // Flutter keeps routing move events to the widget that received pointer
    // down even after the finger leaves its bounds, so without this check the
    // whole screen would scroll.
    if (dx < 0 || dx > widget.hitWidth) return;

    if (down) {
      final centre = _thumbCentreNow(trackHeight);
      final thumbH = widget.controller.hasClients
          ? (_thumbHeight(widget.controller.position, trackHeight) ?? 36.0)
          : 36.0;
      // If the finger landed on/near the thumb, preserve the grab point;
      // otherwise centre the thumb on the finger (tap-to-jump).
      _grabOffset = (dy - centre).abs() <= thumbH / 2 + 8 ? dy - centre : 0.0;
    }
    _seekTo(dy, trackHeight);
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: 0,
      top: 0,
      bottom: 0,
      width: widget.hitWidth,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final trackHeight = constraints.maxHeight;
          return Listener(
            // Opaque so the gesture belongs solely to the fast scroller and
            // does not also fire the scrollbar underneath / list taps.
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) => _handle(e, down: true, trackHeight: trackHeight),
            onPointerMove: (e) => _handle(e, down: false, trackHeight: trackHeight),
            onPointerUp: (_) => _grabOffset = null,
            onPointerCancel: (_) => _grabOffset = null,
            child: const SizedBox.expand(),
          );
        },
      ),
    );
  }
}
