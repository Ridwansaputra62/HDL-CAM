import 'package:flutter/widgets.dart';

/// iPad shows the share sheet as a popover, which needs an anchor rectangle.
/// Without one, share_plus refuses to share on iPad.
Rect? shareOriginOf(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}
