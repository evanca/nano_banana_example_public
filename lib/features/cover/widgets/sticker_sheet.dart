import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../state/cover_controller.dart';
import '../../../theme/press_theme.dart';
import 'server_response.dart';

/// The act cut out of the cover, slapped on the sheet at a slight angle.
///
/// The PNG is transparent, so the graph-paper grid shows around the act.
class StickerSheet extends StatelessWidget {
  const StickerSheet({required this.controller, super.key});

  final CoverController controller;

  static const double _maxHeight = 340;

  @override
  Widget build(BuildContext context) {
    final body = switch (controller.stickerStatus) {
      StickerStatus.idle => null,
      StickerStatus.cutting => Text(
        'CUTTING THE STICKER…',
        style: Press.mono(size: 11, color: Press.blue, tracking: 0.22),
      ),
      StickerStatus.ready => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'STICKER · PRISMATIC FOIL',
            style: Press.mono(size: 11, color: Press.inkAt(0.55)),
          ),
          const SizedBox(height: 18),
          Center(
            child: Transform.rotate(
              angle: -4 * math.pi / 180,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: _maxHeight),
                child: Image.memory(controller.sticker!, fit: BoxFit.contain),
              ),
            ),
          ),
        ],
      ),
      StickerStatus.error => ServerResponse(
        body: controller.stickerError ?? '',
        at: null,
      ),
    };
    if (body == null) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.only(top: 40), child: body);
  }
}
