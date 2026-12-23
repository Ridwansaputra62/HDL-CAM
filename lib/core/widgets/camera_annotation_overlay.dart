import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hdl_cam/core/theme/app_theme.dart';

enum CameraAnnotationTool { symbol, textNote, stepNumber, pen }

enum CameraSymbolType {
  arrow,
  circleRing,
  rectangleBox,
  checkmark,
  cross,
}

class CameraDrawingStroke {
  final List<Offset> points;
  final Color color;
  final double strokeWidth;
  final bool isEraser;

  CameraDrawingStroke({
    required this.points,
    required this.color,
    required this.strokeWidth,
    this.isEraser = false,
  });
}

class CameraMarkerSymbol {
  final String id;
  final CameraSymbolType? symbolType;
  Offset position;
  double size;
  double rotation;
  Color color;
  Color? backgroundColor; // null or Colors.transparent = transparent background
  String? text;
  bool isNumberBadge;

  CameraMarkerSymbol({
    required this.id,
    this.symbolType,
    required this.position,
    this.size = 56.0,
    this.rotation = 0.0,
    required this.color,
    this.backgroundColor,
    this.text,
    this.isNumberBadge = false,
  });
}

/// Interactive live annotation layer placed directly inside the CameraScreen
/// viewfinder so users can add text, arrows, circles, boxes, check/cross,
/// step numbers, and freehand drawings before taking a photo.
class CameraAnnotationOverlay extends StatefulWidget {
  final bool isEditMode;
  final CameraAnnotationTool currentTool;
  final Color selectedColor;
  final Color? selectedBackgroundColor;
  final double strokeWidth;
  final bool isEraser;
  final VoidCallback? onChanged;

  const CameraAnnotationOverlay({
    super.key,
    required this.isEditMode,
    required this.currentTool,
    required this.selectedColor,
    this.selectedBackgroundColor,
    required this.strokeWidth,
    required this.isEraser,
    this.onChanged,
  });

  @override
  State<CameraAnnotationOverlay> createState() => CameraAnnotationOverlayState();
}

class CameraAnnotationOverlayState extends State<CameraAnnotationOverlay> {
  final GlobalKey _repaintKey = GlobalKey();
  final List<CameraDrawingStroke> _strokes = [];
  final List<CameraDrawingStroke> _strokeRedoStack = [];
  final List<CameraMarkerSymbol> _symbols = [];
  final List<CameraMarkerSymbol> _symbolRedoStack = [];

  String? _selectedSymbolId;
  int _nextStepNumber = 1;
  bool _isCapturingOverlay = false;

  bool get hasAnnotations => _strokes.isNotEmpty || _symbols.isNotEmpty;
  bool get canUndo => _strokes.isNotEmpty || _symbols.isNotEmpty;
  bool get canRedo => _strokeRedoStack.isNotEmpty || _symbolRedoStack.isNotEmpty;
  bool get hasSelection => _selectedSymbolId != null;

  CameraMarkerSymbol? get selectedSymbol {
    if (_selectedSymbolId == null) return null;
    try {
      return _symbols.firstWhere((s) => s.id == _selectedSymbolId);
    } catch (_) {
      return null;
    }
  }

  void _notifyChanged() => widget.onChanged?.call();

  Offset _defaultSpawnPosition() {
    final box = _repaintKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null) {
      return Offset(
        (box.size.width / 2 - 36).clamp(16.0, box.size.width - 72),
        (box.size.height / 2 - 36).clamp(16.0, box.size.height - 72),
      );
    }
    return const Offset(120, 160);
  }

  void addSymbol(CameraSymbolType type) {
    final offsetStep = (_symbols.length % 5) * 12.0;
    final base = _defaultSpawnPosition();
    setState(() {
      final sym = CameraMarkerSymbol(
        id: 'cam_sym_${DateTime.now().microsecondsSinceEpoch}',
        symbolType: type,
        position: Offset(base.dx + offsetStep, base.dy + offsetStep),
        size: type == CameraSymbolType.arrow ? 64.0 : 54.0,
        color: widget.selectedColor,
        backgroundColor: widget.selectedBackgroundColor,
      );
      _symbols.add(sym);
      _symbolRedoStack.clear();
      _selectedSymbolId = sym.id;
    });
    _notifyChanged();
  }

  void addStepNumber() {
    final offsetStep = (_symbols.length % 5) * 12.0;
    final base = _defaultSpawnPosition();
    setState(() {
      final sym = CameraMarkerSymbol(
        id: 'cam_num_${DateTime.now().microsecondsSinceEpoch}',
        position: Offset(base.dx + offsetStep, base.dy + offsetStep),
        size: 44.0,
        color: widget.selectedColor,
        backgroundColor: widget.selectedBackgroundColor,
        text: '$_nextStepNumber',
        isNumberBadge: true,
      );
      _nextStepNumber++;
      _symbols.add(sym);
      _symbolRedoStack.clear();
      _selectedSymbolId = sym.id;
    });
    _notifyChanged();
  }

  void addTextNote(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final base = _defaultSpawnPosition();
    setState(() {
      final sym = CameraMarkerSymbol(
        id: 'cam_txt_${DateTime.now().microsecondsSinceEpoch}',
        position: Offset(base.dx - 20, base.dy),
        size: 42.0,
        color: widget.selectedColor,
        backgroundColor: widget.selectedBackgroundColor,
        text: trimmed,
      );
      _symbols.add(sym);
      _symbolRedoStack.clear();
      _selectedSymbolId = sym.id;
    });
    _notifyChanged();
  }

  void applyColorToSelected(Color color) {
    final sym = selectedSymbol;
    if (sym == null) return;
    setState(() => sym.color = color);
    _notifyChanged();
  }

  void applyBackgroundColorToSelected(Color? bgColor) {
    final sym = selectedSymbol;
    if (sym == null) return;
    setState(() => sym.backgroundColor = bgColor);
    _notifyChanged();
  }

  void rotateSelected(double deltaRadians) {
    final sym = selectedSymbol;
    if (sym == null) return;
    setState(() => sym.rotation += deltaRadians);
    _notifyChanged();
  }

  void undo() {
    setState(() {
      if (_strokes.isNotEmpty) {
        _strokeRedoStack.add(_strokes.removeLast());
      } else if (_symbols.isNotEmpty) {
        final removed = _symbols.removeLast();
        _symbolRedoStack.add(removed);
        if (_selectedSymbolId == removed.id) _selectedSymbolId = null;
      }
    });
    _notifyChanged();
  }

  void redo() {
    setState(() {
      if (_strokeRedoStack.isNotEmpty) {
        _strokes.add(_strokeRedoStack.removeLast());
      } else if (_symbolRedoStack.isNotEmpty) {
        _symbols.add(_symbolRedoStack.removeLast());
      }
    });
    _notifyChanged();
  }

  void clearAll() {
    setState(() {
      _strokes.clear();
      _strokeRedoStack.clear();
      _symbols.clear();
      _symbolRedoStack.clear();
      _selectedSymbolId = null;
      _nextStepNumber = 1;
    });
    _notifyChanged();
  }

  void clearSelection() {
    if (_selectedSymbolId != null) {
      setState(() => _selectedSymbolId = null);
      _notifyChanged();
    }
  }

  /// Captures a clean transparent PNG of all live annotations (without any
  /// selection border or drag handles) matching the exact viewfinder frame.
  Future<Uint8List?> captureOverlayPng() async {
    if (!hasAnnotations) return null;

    final String? prevSelected = _selectedSymbolId;
    if (mounted) {
      setState(() {
        _isCapturingOverlay = true;
        _selectedSymbolId = null;
      });
    }

    try {
      await WidgetsBinding.instance.endOfFrame;
      await Future.delayed(const Duration(milliseconds: 16));
      final boundary =
          _repaintKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;
      final ui.Image image = await boundary.toImage(pixelRatio: 2.0);
      final ByteData? byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return byteData?.buffer.asUint8List();
    } catch (e) {
      debugPrint('CameraAnnotationOverlay capture error: $e');
      return null;
    } finally {
      if (mounted) {
        setState(() {
          _isCapturingOverlay = false;
          _selectedSymbolId = prevSelected;
        });
      }
    }
  }

  static const double _handlePadTop = 34.0;
  static const double _handlePadSide = 18.0;
  static const double _handlePadBottom = 18.0;

  void _onRotateHandlePan(
    CameraMarkerSymbol sym,
    DragUpdateDetails details,
    GlobalKey itemKey,
  ) {
    final itemBox = itemKey.currentContext?.findRenderObject() as RenderBox?;
    if (itemBox != null) {
      final centerGlobal = itemBox.localToGlobal(itemBox.size.center(Offset.zero));
      final rad = math.atan2(
        details.globalPosition.dy - centerGlobal.dy,
        details.globalPosition.dx - centerGlobal.dx,
      );
      setState(() => sym.rotation = rad + (math.pi / 2));
    } else {
      setState(() => sym.rotation += details.delta.dx * 0.04);
    }
  }

  void _onScaleHandlePan(
    CameraMarkerSymbol sym,
    DragUpdateDetails details,
    GlobalKey itemKey,
  ) {
    final itemBox = itemKey.currentContext?.findRenderObject() as RenderBox?;
    if (itemBox != null) {
      final centerGlobal = itemBox.localToGlobal(itemBox.size.center(Offset.zero));
      final dist = (details.globalPosition - centerGlobal).distance;
      setState(() => sym.size = (dist * 1.15).clamp(24.0, 220.0));
    } else {
      setState(() => sym.size = (sym.size + details.delta.dx).clamp(24.0, 220.0));
    }
  }

  final Map<String, GlobalKey> _itemKeys = {};

  GlobalKey _keyForSymbol(String id) =>
      _itemKeys.putIfAbsent(id, () => GlobalKey());

  @override
  Widget build(BuildContext context) {
    final bool interactive = widget.isEditMode && !_isCapturingOverlay;

    return IgnorePointer(
      ignoring: !interactive,
      child: RepaintBoundary(
        key: _repaintKey,
        child: Container(
          color: Colors.transparent,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Freehand drawing / tap-to-deselect layer
              GestureDetector(
                behavior: interactive ? HitTestBehavior.opaque : HitTestBehavior.deferToChild,
                onTap: interactive ? clearSelection : null,
                onPanDown: (interactive && widget.currentTool == CameraAnnotationTool.pen)
                    ? (details) {
                        setState(() {
                          _strokes.add(
                            CameraDrawingStroke(
                              points: [details.localPosition],
                              color: widget.isEraser ? Colors.transparent : widget.selectedColor,
                              strokeWidth: widget.strokeWidth,
                              isEraser: widget.isEraser,
                            ),
                          );
                          _strokeRedoStack.clear();
                        });
                        _notifyChanged();
                      }
                    : null,
                onPanUpdate: (interactive && widget.currentTool == CameraAnnotationTool.pen)
                    ? (details) {
                        setState(() {
                          if (_strokes.isNotEmpty) {
                            _strokes.last.points.add(details.localPosition);
                          }
                        });
                      }
                    : null,
                child: CustomPaint(
                  painter: _CameraFreehandPainter(strokes: _strokes),
                  size: Size.infinite,
                ),
              ),

              // Draggable symbols, step badges & text notes
              ..._symbols.map((sym) => _buildDraggableSymbol(sym, interactive)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDraggableSymbol(CameraMarkerSymbol sym, bool interactive) {
    final bool isSelected = interactive && _selectedSymbolId == sym.id;
    final GlobalKey itemKey = _keyForSymbol(sym.id);

    // Real layout padding guarantees rotate/scale/delete handles sit INSIDE the
    // Stack's hit-test bounds so Flutter always delivers pan/tap gestures to them.
    return Positioned(
      left: sym.position.dx - _handlePadSide,
      top: sym.position.dy - _handlePadTop,
      child: Transform.rotate(
        angle: sym.rotation,
        alignment: Alignment.center,
        child: SizedBox(
          key: itemKey,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Padded main draggable body
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  _handlePadSide,
                  _handlePadTop,
                  _handlePadSide,
                  _handlePadBottom,
                ),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: interactive
                      ? () {
                          setState(() => _selectedSymbolId = sym.id);
                          _notifyChanged();
                        }
                      : null,
                  onPanUpdate: interactive
                      ? (details) {
                          setState(() {
                            // Convert local rotated delta into screen-space delta
                            final cosA = math.cos(sym.rotation);
                            final sinA = math.sin(sym.rotation);
                            final dx = details.delta.dx * cosA - details.delta.dy * sinA;
                            final dy = details.delta.dx * sinA + details.delta.dy * cosA;
                            sym.position += Offset(dx, dy);
                            _selectedSymbolId = sym.id;
                          });
                        }
                      : null,
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: isSelected
                        ? BoxDecoration(
                            border: Border.all(color: AppTheme.primaryRed, width: 1.5),
                            borderRadius: BorderRadius.circular(10),
                            color: Colors.black.withOpacity(0.12),
                          )
                        : null,
                    child: _renderSymbolContent(sym),
                  ),
                ),
              ),

              // Delete Handle (Top Right) — inside real hit-test bounds
              if (isSelected)
                Positioned(
                  top: 18,
                  right: 2,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      setState(() {
                        _symbols.remove(sym);
                        _itemKeys.remove(sym.id);
                        _selectedSymbolId = null;
                      });
                      _notifyChanged();
                    },
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: Colors.red,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.5),
                        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 4)],
                      ),
                      child: const Icon(Icons.close, color: Colors.white, size: 14),
                    ),
                  ),
                ),

              // Rotate Handle (Top Center) — inside real hit-test bounds
              if (isSelected)
                Positioned(
                  top: 2,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (_) {
                        setState(() => _selectedSymbolId = sym.id);
                      },
                      onPanUpdate: (d) => _onRotateHandlePan(sym, d, itemKey),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: AppTheme.primaryRed,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.2),
                          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 4)],
                        ),
                        child: const Icon(Icons.rotate_right_rounded, color: Colors.white, size: 16),
                      ),
                    ),
                  ),
                ),

              // Scale Handle (Bottom Right) — inside real hit-test bounds
              if (isSelected)
                Positioned(
                  bottom: 2,
                  right: 2,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (_) {
                      setState(() => _selectedSymbolId = sym.id);
                    },
                    onPanUpdate: (d) => _onScaleHandlePan(sym, d, itemKey),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: AppTheme.primaryRed,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.2),
                        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 4)],
                      ),
                      child: const Icon(Icons.open_in_full_rounded, color: Colors.white, size: 14),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _renderSymbolContent(CameraMarkerSymbol sym) {
    final bool hasBg = sym.backgroundColor != null && sym.backgroundColor != Colors.transparent;
    final Color bgColor = hasBg ? sym.backgroundColor! : Colors.transparent;

    if (sym.text != null && !sym.isNumberBadge) {
      final Color textColor = hasBg
          ? (bgColor.computeLuminance() > 0.65 ? Colors.black : Colors.white)
          : sym.color;
      return Container(
        padding: EdgeInsets.symmetric(horizontal: hasBg ? 10 : 4, vertical: hasBg ? 6 : 2),
        decoration: hasBg
            ? BoxDecoration(
                color: bgColor.withOpacity(0.92),
                borderRadius: BorderRadius.circular(8),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.35),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              )
            : null,
        child: Text(
          sym.text!,
          style: GoogleFonts.outfit(
            color: textColor,
            fontSize: sym.size * 0.46,
            fontWeight: FontWeight.bold,
            shadows: hasBg
                ? null
                : const [
                    Shadow(color: Colors.black87, blurRadius: 6, offset: Offset(0, 1)),
                    Shadow(color: Colors.black54, blurRadius: 2, offset: Offset(0, 0)),
                  ],
          ),
        ),
      );
    }

    if (sym.isNumberBadge) {
      return Container(
        width: sym.size,
        height: sym.size,
        decoration: BoxDecoration(
          color: hasBg ? bgColor.withOpacity(0.92) : Colors.transparent,
          shape: BoxShape.circle,
          border: Border.all(color: sym.color, width: 3.0),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.35),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Center(
          child: Text(
            sym.text ?? '1',
            style: GoogleFonts.outfit(
              color: hasBg
                  ? (bgColor.computeLuminance() > 0.65 ? Colors.black : Colors.white)
                  : sym.color,
              fontSize: sym.size * 0.52,
              fontWeight: FontWeight.w900,
              shadows: hasBg
                  ? null
                  : const [Shadow(color: Colors.black87, blurRadius: 4)],
            ),
          ),
        ),
      );
    }

    Widget vector;
    switch (sym.symbolType) {
      case CameraSymbolType.arrow:
        vector = Icon(
          Icons.arrow_forward_rounded,
          color: sym.color,
          size: sym.size,
          shadows: hasBg ? null : const [Shadow(color: Colors.black54, blurRadius: 6)],
        );
        break;
      case CameraSymbolType.circleRing:
        vector = Container(
          width: sym.size,
          height: sym.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: sym.color, width: 4.0),
          ),
        );
        break;
      case CameraSymbolType.rectangleBox:
        vector = Container(
          width: sym.size,
          height: sym.size * 0.75,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: sym.color, width: 4.0),
          ),
        );
        break;
      case CameraSymbolType.checkmark:
        vector = Icon(
          Icons.check_circle_rounded,
          color: sym.color,
          size: sym.size,
          shadows: hasBg ? null : const [Shadow(color: Colors.black54, blurRadius: 6)],
        );
        break;
      case CameraSymbolType.cross:
        vector = Icon(
          Icons.cancel_rounded,
          color: sym.color,
          size: sym.size,
          shadows: hasBg ? null : const [Shadow(color: Colors.black54, blurRadius: 6)],
        );
        break;
      case null:
        return const SizedBox.shrink();
    }

    if (!hasBg) return vector;
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: bgColor.withOpacity(0.88),
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.35), blurRadius: 6, offset: const Offset(0, 2)),
        ],
      ),
      child: vector,
    );
  }
}

class _CameraFreehandPainter extends CustomPainter {
  final List<CameraDrawingStroke> strokes;

  _CameraFreehandPainter({required this.strokes});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.saveLayer(Offset.zero & size, Paint());
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;

      if (stroke.points.length == 1) {
        final dotPaint = Paint()
          ..color = stroke.color
          ..style = PaintingStyle.fill;
        if (stroke.isEraser) dotPaint.blendMode = BlendMode.clear;
        canvas.drawCircle(stroke.points.first, stroke.strokeWidth / 2, dotPaint);
        continue;
      }

      final paint = Paint()
        ..color = stroke.color
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = stroke.strokeWidth
        ..style = PaintingStyle.stroke;

      if (stroke.isEraser) paint.blendMode = BlendMode.clear;

      final path = Path();
      path.moveTo(stroke.points.first.dx, stroke.points.first.dy);
      for (int i = 1; i < stroke.points.length; i++) {
        final p0 = stroke.points[i - 1];
        final p1 = stroke.points[i];
        final mid = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
        path.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
      }
      canvas.drawPath(path, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CameraFreehandPainter oldDelegate) => true;
}
