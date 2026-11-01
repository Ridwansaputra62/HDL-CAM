import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:gal/gal.dart';
import 'package:path/path.dart' as p;
import 'package:hdl_cam/core/models/watermarked_photo.dart';
import 'package:hdl_cam/core/services/watermark_service.dart';
import 'package:hdl_cam/core/theme/app_theme.dart';

enum PhotoToolType { pen, symbol, stepNumber, textNote }

enum SymbolType {
  arrow,
  circleRing,
  rectangleBox,
  checkmark,
  cross,
}

class DrawingStroke {
  final List<Offset> points;
  final Color color;
  final double strokeWidth;
  final bool isEraser;

  DrawingStroke({
    required this.points,
    required this.color,
    required this.strokeWidth,
    this.isEraser = false,
  });
}

class MarkerSymbol {
  final String id;
  final SymbolType? symbolType;
  Offset position;
  double size;
  double rotation; // Radians
  Color color;
  String? text;
  bool isNumberBadge;

  MarkerSymbol({
    required this.id,
    this.symbolType,
    required this.position,
    this.size = 56.0,
    this.rotation = 0.0,
    required this.color,
    this.text,
    this.isNumberBadge = false,
  });
}

class PhotoEditScreen extends StatefulWidget {
  final WatermarkedPhoto photo;

  const PhotoEditScreen({super.key, required this.photo});

  @override
  State<PhotoEditScreen> createState() => _PhotoEditScreenState();
}

class _PhotoEditScreenState extends State<PhotoEditScreen> {
  final GlobalKey _canvasRepaintKey = GlobalKey();

  // Drawing State
  PhotoToolType _currentTool = PhotoToolType.symbol;
  Color _selectedColor = const Color(0xFFC8102E); // HDL Red
  double _strokeWidth = 6.0;
  bool _isEraser = false;

  final List<DrawingStroke> _strokes = [];
  final List<DrawingStroke> _strokeRedoStack = [];

  // Symbols State
  final List<MarkerSymbol> _symbols = [];
  final List<MarkerSymbol> _symbolRedoStack = [];
  String? _selectedSymbolId;
  int _nextStepNumber = 1;

  // Saving State
  bool _isSaving = false;

  final List<Color> _paletteColors = const [
    Color(0xFFC8102E), // HDL Red
    Color(0xFFE2C474), // HDL Gold
    Color(0xFFFFD700), // Vibrant Yellow
    Color(0xFF4CAF50), // Green
    Color(0xFF2196F3), // Blue
    Colors.white,      // White
    Color(0xFF1E2022), // Black
  ];

  // --- UNDO / REDO / RESET ACTIONS ---
  void _undo() {
    setState(() {
      if (_strokes.isNotEmpty) {
        final last = _strokes.removeLast();
        _strokeRedoStack.add(last);
      } else if (_symbols.isNotEmpty) {
        final lastSym = _symbols.removeLast();
        _symbolRedoStack.add(lastSym);
        if (_selectedSymbolId == lastSym.id) _selectedSymbolId = null;
      }
    });
  }

  void _redo() {
    setState(() {
      if (_strokeRedoStack.isNotEmpty) {
        final item = _strokeRedoStack.removeLast();
        _strokes.add(item);
      } else if (_symbolRedoStack.isNotEmpty) {
        final sym = _symbolRedoStack.removeLast();
        _symbols.add(sym);
      }
    });
  }

  void _clearAll() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Hapus Semua Coretan & Simbol?',
          style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: Text(
          'Semua gambar dan simbol yang telah ditambahkan akan dibersihkan.',
          style: GoogleFonts.inter(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Batal', style: GoogleFonts.inter(color: Colors.white60)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryRed,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                _strokes.clear();
                _strokeRedoStack.clear();
                _symbols.clear();
                _symbolRedoStack.clear();
                _selectedSymbolId = null;
                _nextStepNumber = 1;
              });
            },
            child: const Text('Bersihkan', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  // --- SYMBOL ADDITION ---
  void _addSymbol(SymbolType type) {
    setState(() {
      final newSym = MarkerSymbol(
        id: 'sym_${DateTime.now().millisecondsSinceEpoch}',
        symbolType: type,
        position: const Offset(140, 200),
        size: type == SymbolType.arrow ? 68.0 : 56.0,
        rotation: 0.0,
        color: _selectedColor,
      );
      _symbols.add(newSym);
      _selectedSymbolId = newSym.id;
      _symbolRedoStack.clear();
    });
  }

  void _addStepNumber() {
    setState(() {
      final newSym = MarkerSymbol(
        id: 'step_${DateTime.now().millisecondsSinceEpoch}',
        isNumberBadge: true,
        text: '$_nextStepNumber',
        position: const Offset(140, 200),
        size: 52.0,
        rotation: 0.0,
        color: _selectedColor,
      );
      _symbols.add(newSym);
      _selectedSymbolId = newSym.id;
      _nextStepNumber++;
      _symbolRedoStack.clear();
    });
  }

  void _showAddTextDialog() {
    final textController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(Icons.text_fields_rounded, color: AppTheme.hdlGold, size: 22),
            const SizedBox(width: 8),
            Text(
              'edit.text_dialog_title'.tr(),
              style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ],
        ),
        content: TextField(
          controller: textController,
          autofocus: true,
          style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            hintText: 'edit.text_dialog_hint'.tr(),
            hintStyle: GoogleFonts.inter(color: Colors.white38, fontSize: 13),
            filled: true,
            fillColor: const Color(0xFF282830),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('common.cancel'.tr(), style: GoogleFonts.inter(color: Colors.white60)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _selectedColor,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () {
              final txt = textController.text.trim();
              if (txt.isNotEmpty) {
                setState(() {
                  final newSym = MarkerSymbol(
                    id: 'text_${DateTime.now().millisecondsSinceEpoch}',
                    position: const Offset(120, 180),
                    size: 32.0,
                    rotation: 0.0,
                    color: _selectedColor,
                    text: txt,
                  );
                  _symbols.add(newSym);
                  _selectedSymbolId = newSym.id;
                  _symbolRedoStack.clear();
                });
              }
              Navigator.pop(ctx);
            },
            child: Text('common.save'.tr(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  // --- SAVE FINAL EDITED PHOTO ---
  Future<void> _saveEditedPhoto() async {
    if (_isSaving) return;

    // 1. Deselect any active symbol and set _isSaving = true
    // This guarantees bounding boxes, close X icons, rotate, and scale handles are NOT rendered
    setState(() {
      _isSaving = true;
      _selectedSymbolId = null;
    });

    // 2. Wait for the frame to rebuild without any active selection handles
    await WidgetsBinding.instance.endOfFrame;
    await Future.delayed(const Duration(milliseconds: 80));

    try {
      // 3. Capture RepaintBoundary at high resolution (pixelRatio: 3.0)
      final boundary = _canvasRepaintKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw Exception('Canvas boundary not found');

      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) throw Exception('Failed to encode image');

      final Uint8List pngBytes = byteData.buffer.asUint8List();

      // 4. Save directly to dedicated HdlCamera directory
      final Directory dir = await WatermarkService.getHdlCameraDirectory();
      final now = DateTime.now();
      final String filename = 'HDL_EDIT_${DateFormat('yyyyMMdd_HHmmss').format(now)}_${now.millisecond}.jpg';
      final String finalPath = p.join(dir.path, filename);

      final File finalFile = File(finalPath);
      await finalFile.writeAsBytes(pngBytes);

      // 5. Register to device public photo gallery via Gal
      try {
        final hasAccess = await Gal.hasAccess();
        if (!hasAccess) await Gal.requestAccess();
        await Gal.putImage(finalFile.path, album: 'HDL-CAM');
      } catch (galErr) {
        debugPrint('Gal save notification: $galErr');
      }

      if (mounted) {
        setState(() => _isSaving = false);
        AppTheme.showCustomAlert(
          context,
          message: 'edit.photo_saved_success'.tr(),
          icon: Icons.check_circle_rounded,
        );
        Navigator.pop(context, finalFile);
      }
    } catch (e) {
      debugPrint('Error saving edited photo: $e');
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppTheme.primaryRed,
            content: Text('Gagal menyimpan foto: $e', style: GoogleFonts.outfit(color: Colors.white)),
          ),
        );
      }
    }
  }

  // --- SYMBOL BASE SIZE ESTIMATOR ---
  Size _getSymbolBaseSize(MarkerSymbol sym) {
    if (sym.text != null && !sym.isNumberBadge) {
      final double textLen = sym.text!.length.toDouble().clamp(3.0, 30.0);
      final double fontSize = sym.size * 0.45;
      final double approxW = (textLen * fontSize * 0.6) + 24.0;
      final double approxH = fontSize * 1.5 + 16.0;
      return Size(approxW, approxH);
    }
    if (sym.symbolType == SymbolType.rectangleBox) {
      return Size(sym.size, sym.size * 0.75);
    }
    return Size(sym.size, sym.size);
  }

  // --- DIRECT ROTATION & SCALE GESTURE HANDLERS ---
  void _onRotateHandlePan(MarkerSymbol sym, DragUpdateDetails details, Size baseSize) {
    final canvasBox = _canvasRepaintKey.currentContext?.findRenderObject() as RenderBox?;
    if (canvasBox != null) {
      final touch = canvasBox.globalToLocal(details.globalPosition);
      final center = sym.position + Offset(baseSize.width / 2, baseSize.height / 2);
      final rad = math.atan2(touch.dy - center.dy, touch.dx - center.dx);
      setState(() {
        // Handle is physically at the top (-pi/2), so adding pi/2 aligns rotation perfectly with touch angle
        sym.rotation = rad + (math.pi / 2);
      });
    } else {
      setState(() {
        sym.rotation += details.delta.dx * 0.04;
      });
    }
  }

  void _onScaleHandlePan(MarkerSymbol sym, DragUpdateDetails details, Size baseSize) {
    final canvasBox = _canvasRepaintKey.currentContext?.findRenderObject() as RenderBox?;
    if (canvasBox != null) {
      final touch = canvasBox.globalToLocal(details.globalPosition);
      final center = sym.position + Offset(baseSize.width / 2, baseSize.height / 2);
      final dist = (touch - center).distance;
      setState(() {
        // Distance from center smoothly drives the size
        sym.size = (dist * 1.3).clamp(24.0, 240.0);
      });
    } else {
      setState(() {
        sym.size = (sym.size + details.delta.dx).clamp(24.0, 240.0);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool canUndo = _strokes.isNotEmpty || _symbols.isNotEmpty;
    final bool canRedo = _strokeRedoStack.isNotEmpty || _symbolRedoStack.isNotEmpty;

    return Scaffold(
      backgroundColor: const Color(0xFF0F0F12),
      // --- TOP APPBAR ---
      appBar: AppBar(
        backgroundColor: const Color(0xFF141418),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
          onPressed: () => Navigator.pop(context),
          tooltip: 'edit.cancel'.tr(),
        ),
        title: Text(
          'edit.photo_title'.tr(),
          style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 15, letterSpacing: 0.5),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.undo_rounded, color: canUndo ? Colors.white : Colors.white24, size: 21),
            onPressed: canUndo ? _undo : null,
            tooltip: 'edit.undo'.tr(),
          ),
          IconButton(
            icon: Icon(Icons.redo_rounded, color: canRedo ? Colors.white : Colors.white24, size: 21),
            onPressed: canRedo ? _redo : null,
            tooltip: 'edit.redo'.tr(),
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep_rounded, color: Colors.white60, size: 21),
            onPressed: _clearAll,
            tooltip: 'edit.clear_all'.tr(),
          ),
          const SizedBox(width: 4),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.hdlGold,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: _isSaving
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2),
                    )
                  : const Icon(Icons.check_rounded, size: 18),
              label: Text(
                _isSaving ? 'edit.saving'.tr() : 'edit.save'.tr(),
                style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              onPressed: _isSaving ? null : _saveEditedPhoto,
            ),
          ),
        ],
      ),

      // --- CANVAS AREA ---
      body: Column(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () {
                if (_selectedSymbolId != null) {
                  setState(() => _selectedSymbolId = null);
                }
              },
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: RepaintBoundary(
                    key: _canvasRepaintKey,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          // Base Photo
                          Image.file(
                            File(widget.photo.path),
                            fit: BoxFit.contain,
                          ),

                          // Freehand Drawing Layer: Handles every touch, tap, and drag seamlessly
                          Positioned.fill(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onPanDown: _currentTool == PhotoToolType.pen
                                  ? (details) {
                                      setState(() {
                                        _strokes.add(
                                          DrawingStroke(
                                            points: [details.localPosition],
                                            color: _isEraser ? Colors.transparent : _selectedColor,
                                            strokeWidth: _strokeWidth,
                                            isEraser: _isEraser,
                                          ),
                                        );
                                        _strokeRedoStack.clear();
                                      });
                                    }
                                  : null,
                              onPanUpdate: _currentTool == PhotoToolType.pen
                                  ? (details) {
                                      setState(() {
                                        if (_strokes.isNotEmpty) {
                                          _strokes.last.points.add(details.localPosition);
                                        }
                                      });
                                    }
                                  : null,
                              child: CustomPaint(
                                painter: _FreehandCanvasPainter(strokes: _strokes),
                                size: Size.infinite,
                              ),
                            ),
                          ),

                          // Interactive Symbols Layer
                          ..._symbols.map((sym) => _buildDraggableSymbol(sym)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // --- BOTTOM CONTROLS & PALETTE ---
          _buildBottomControlPanel(),
        ],
      ),
    );
  }

  // --- DRAGGABLE & ROTATABLE SYMBOL WIDGET ---
  Widget _buildDraggableSymbol(MarkerSymbol sym) {
    // When saving, handles & borders are completely hidden
    final bool isSelected = _selectedSymbolId == sym.id && !_isSaving;
    final Size baseSize = _getSymbolBaseSize(sym);

    return Positioned(
      left: sym.position.dx,
      top: sym.position.dy,
      child: GestureDetector(
        onTap: () {
          setState(() {
            _selectedSymbolId = sym.id;
          });
        },
        onPanUpdate: (details) {
          setState(() {
            sym.position += details.delta;
          });
        },
        child: Transform.rotate(
          angle: sym.rotation,
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              border: isSelected
                  ? Border.all(color: AppTheme.hdlGold, width: 1.5)
                  : null,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // Rendered Content
                _renderSymbolContent(sym),

                // 1. Delete Badge on Top Right (Active for all symbols & texts)
                if (isSelected)
                  Positioned(
                    top: -14,
                    right: -14,
                    child: GestureDetector(
                      onTap: () {
                        setState(() {
                          _symbols.removeWhere((s) => s.id == sym.id);
                          _selectedSymbolId = null;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: Colors.redAccent,
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: Colors.black45, blurRadius: 4)],
                        ),
                        child: const Icon(Icons.close, color: Colors.white, size: 14),
                      ),
                    ),
                  ),

                // 2. Rotate Handle on Top Center (Active for all symbols & texts)
                if (isSelected)
                  Positioned(
                    top: -36,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GestureDetector(
                            onPanUpdate: (details) => _onRotateHandlePan(sym, details, baseSize),
                            child: Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: AppTheme.hdlGold,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.black87, width: 1),
                                boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 4)],
                              ),
                              child: const Icon(Icons.rotate_right_rounded, color: Colors.black, size: 16),
                            ),
                          ),
                          Container(
                            width: 1.5,
                            height: 10,
                            color: AppTheme.hdlGold,
                          ),
                        ],
                      ),
                    ),
                  ),

                // 3. Scale Handle on Bottom Right (Active for all symbols & texts)
                if (isSelected)
                  Positioned(
                    bottom: -14,
                    right: -14,
                    child: GestureDetector(
                      onPanUpdate: (details) => _onScaleHandlePan(sym, details, baseSize),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: AppTheme.hdlGold,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.black87, width: 1),
                          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 4)],
                        ),
                        child: const Icon(Icons.open_in_full_rounded, color: Colors.black, size: 13),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _renderSymbolContent(MarkerSymbol sym) {
    // 1. Text Callout Box
    if (sym.text != null && !sym.isNumberBadge) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: sym.color.withOpacity(0.92),
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.4), blurRadius: 6, offset: const Offset(0, 2)),
          ],
        ),
        child: Text(
          sym.text!,
          style: GoogleFonts.outfit(
            color: Colors.white,
            fontSize: sym.size * 0.45,
            fontWeight: FontWeight.bold,
          ),
        ),
      );
    }

    // 2. Step Number Badge (e.g. "1", "2")
    if (sym.isNumberBadge) {
      return Container(
        width: sym.size,
        height: sym.size,
        decoration: BoxDecoration(
          color: sym.color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2.5),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.4), blurRadius: 6, offset: const Offset(0, 2)),
          ],
        ),
        child: Center(
          child: Text(
            sym.text ?? '1',
            style: GoogleFonts.outfit(
              color: Colors.white,
              fontSize: sym.size * 0.55,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      );
    }

    // 3. Vector Symbol Types (Single Rotatable Arrow, Focus Rings, Check, Cross)
    switch (sym.symbolType) {
      case SymbolType.arrow:
        return Icon(Icons.arrow_forward_rounded, color: sym.color, size: sym.size);
      case SymbolType.circleRing:
        return Container(
          width: sym.size,
          height: sym.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: sym.color, width: 4.0),
          ),
        );
      case SymbolType.rectangleBox:
        return Container(
          width: sym.size,
          height: sym.size * 0.75,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: sym.color, width: 4.0),
          ),
        );
      case SymbolType.checkmark:
        return Icon(Icons.check_circle_rounded, color: sym.color, size: sym.size);
      case SymbolType.cross:
        return Icon(Icons.cancel_rounded, color: sym.color, size: sym.size);
      case null:
        return const SizedBox();
    }
  }

  // --- BOTTOM CONTROL PANEL ---
  Widget _buildBottomControlPanel() {
    // Find currently selected symbol if any
    MarkerSymbol? selectedSym;
    if (_selectedSymbolId != null) {
      for (final s in _symbols) {
        if (s.id == _selectedSymbolId) {
          selectedSym = s;
          break;
        }
      }
    }

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF141418),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        boxShadow: [
          BoxShadow(color: Colors.black45, blurRadius: 10, offset: Offset(0, -3)),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Color Palette Selector Row
            Padding(
              padding: const EdgeInsets.only(top: 12, left: 16, right: 16, bottom: 8),
              child: Row(
                children: [
                  Text(
                    'edit.color'.tr(),
                    style: GoogleFonts.outfit(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: _paletteColors.map((color) {
                          final bool isSelected = _selectedColor.value == color.value && !_isEraser;
                          return GestureDetector(
                            onTap: () {
                              setState(() {
                                _selectedColor = color;
                                _isEraser = false;
                                if (_selectedSymbolId != null) {
                                  for (final s in _symbols) {
                                    if (s.id == _selectedSymbolId) {
                                      s.color = color;
                                      break;
                                    }
                                  }
                                }
                              });
                            },
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isSelected ? Colors.white : Colors.white24,
                                  width: isSelected ? 3 : 1,
                                ),
                                boxShadow: isSelected
                                    ? [BoxShadow(color: color.withOpacity(0.6), blurRadius: 8)]
                                    : null,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                  if (_currentTool == PhotoToolType.pen)
                    IconButton(
                      icon: Icon(
                        Icons.auto_fix_high_rounded,
                        color: _isEraser ? AppTheme.hdlGold : Colors.white60,
                        size: 20,
                      ),
                      tooltip: 'edit.eraser'.tr(),
                      onPressed: () {
                        setState(() => _isEraser = !_isEraser);
                      },
                    ),
                ],
              ),
            ),

            // Secondary Options (Sub-palette by active tool & selected symbol adjustments)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: _buildToolSubOptions(selectedSym),
            ),

            const Divider(color: Colors.white12, height: 16),

            // Primary Tools Tab Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildToolTabButton(
                    type: PhotoToolType.symbol,
                    icon: Icons.add_circle_outline_rounded,
                    label: 'edit.tool_symbol'.tr(),
                  ),
                  _buildToolTabButton(
                    type: PhotoToolType.stepNumber,
                    icon: Icons.pin_rounded,
                    label: 'edit.tool_number'.tr(),
                  ),
                  _buildToolTabButton(
                    type: PhotoToolType.pen,
                    icon: Icons.brush_rounded,
                    label: 'edit.tool_draw'.tr(),
                  ),
                  _buildToolTabButton(
                    type: PhotoToolType.textNote,
                    icon: Icons.title_rounded,
                    label: 'edit.tool_text'.tr(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolSubOptions(MarkerSymbol? selectedSym) {
    // If a symbol is selected, show quick rotation & size controls in the panel too!
    if (selectedSym != null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF1E1E26),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.hdlGold.withOpacity(0.4)),
        ),
        child: Row(
          children: [
            // Quick Rotate -45°
            IconButton(
              icon: const Icon(Icons.rotate_left_rounded, color: AppTheme.hdlGold, size: 20),
              tooltip: 'edit.rotate_left'.tr(),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              onPressed: () {
                setState(() {
                  selectedSym.rotation -= (math.pi / 4);
                });
              },
            ),
            const SizedBox(width: 8),

            // Quick Rotate +45°
            IconButton(
              icon: const Icon(Icons.rotate_right_rounded, color: AppTheme.hdlGold, size: 20),
              tooltip: 'edit.rotate_right'.tr(),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              onPressed: () {
                setState(() {
                  selectedSym.rotation += (math.pi / 4);
                });
              },
            ),
            const SizedBox(width: 12),

            // Size Control
            const Icon(Icons.photo_size_select_small_rounded, color: Colors.white54, size: 16),
            const SizedBox(width: 6),
            Expanded(
              child: Slider(
                value: selectedSym.size.clamp(24.0, 240.0),
                min: 24.0,
                max: 240.0,
                activeColor: AppTheme.hdlGold,
                inactiveColor: Colors.white24,
                onChanged: (val) {
                  setState(() {
                    selectedSym.size = val;
                  });
                },
              ),
            ),

            // Delete Selected Symbol
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 20),
              tooltip: 'edit.delete_symbol'.tr(),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              onPressed: () {
                setState(() {
                  _symbols.removeWhere((s) => s.id == selectedSym.id);
                  _selectedSymbolId = null;
                });
              },
            ),
          ],
        ),
      );
    }

    switch (_currentTool) {
      case PhotoToolType.symbol:
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              // Single Rotatable & Resizable Arrow
              _buildSymbolOptionButton(SymbolType.arrow, Icons.arrow_forward_rounded, 'edit.symbol_arrow'.tr()),
              _buildSymbolOptionButton(SymbolType.circleRing, Icons.radio_button_unchecked_rounded, 'edit.symbol_circle'.tr()),
              _buildSymbolOptionButton(SymbolType.rectangleBox, Icons.crop_square_rounded, 'edit.symbol_rect'.tr()),
              _buildSymbolOptionButton(SymbolType.checkmark, Icons.check_circle_rounded, 'edit.symbol_check'.tr()),
              _buildSymbolOptionButton(SymbolType.cross, Icons.cancel_rounded, 'edit.symbol_cross'.tr()),
            ],
          ),
        );

      case PhotoToolType.stepNumber:
        return Row(
          children: [
            Expanded(
              child: Text(
                'edit.next_number'.tr(namedArgs: {'n': '$_nextStepNumber'}),
                style: GoogleFonts.inter(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: _selectedColor,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              ),
              icon: const Icon(Icons.add, size: 16, color: Colors.white),
              label: Text('edit.add_number_btn'.tr(), style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.bold)),
              onPressed: _addStepNumber,
            ),
          ],
        );

      case PhotoToolType.pen:
        return Row(
          children: [
            Text(
              'edit.stroke_size'.tr(),
              style: GoogleFonts.inter(color: Colors.white60, fontSize: 11),
            ),
            const SizedBox(width: 8),
            _buildStrokeSizeChip('edit.stroke_fine'.tr(), 3.0),
            _buildStrokeSizeChip('edit.stroke_medium'.tr(), 6.0),
            _buildStrokeSizeChip('edit.stroke_thick'.tr(), 12.0),
          ],
        );

      case PhotoToolType.textNote:
        return Center(
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: _selectedColor,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            ),
            icon: const Icon(Icons.add_comment_rounded, size: 16, color: Colors.white),
            label: Text('edit.add_text_btn'.tr(), style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.bold)),
            onPressed: _showAddTextDialog,
          ),
        );
    }
  }

  Widget _buildStrokeSizeChip(String label, double size) {
    final bool isSelected = _strokeWidth == size;
    return GestureDetector(
      onTap: () => setState(() => _strokeWidth = size),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.hdlGold : Colors.white12,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            color: isSelected ? Colors.black : Colors.white70,
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _buildSymbolOptionButton(SymbolType type, IconData icon, String label) {
    return GestureDetector(
      onTap: () => _addSymbol(type),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xFF222228),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white12),
        ),
        child: Row(
          children: [
            Icon(icon, color: _selectedColor, size: 18),
            const SizedBox(width: 6),
            Text(label, style: GoogleFonts.inter(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget _buildToolTabButton({
    required PhotoToolType type,
    required IconData icon,
    required String label,
  }) {
    final bool isSelected = _currentTool == type;
    return InkWell(
      onTap: () {
        setState(() {
          _currentTool = type;
        });
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.hdlGold.withOpacity(0.16) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: isSelected ? Border.all(color: AppTheme.hdlGold, width: 1.2) : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: isSelected ? AppTheme.hdlGold : Colors.white60, size: 20),
            const SizedBox(height: 3),
            Text(
              label,
              style: GoogleFonts.outfit(
                color: isSelected ? AppTheme.hdlGold : Colors.white60,
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Custom Painter for Smooth Freehand Strokes & Immediate Touch Dots
class _FreehandCanvasPainter extends CustomPainter {
  final List<DrawingStroke> strokes;

  _FreehandCanvasPainter({required this.strokes});

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;

      // Single tap or touch draws an immediate solid dot
      if (stroke.points.length == 1) {
        final dotPaint = Paint()
          ..color = stroke.color
          ..style = PaintingStyle.fill;
        if (stroke.isEraser) {
          dotPaint.blendMode = BlendMode.clear;
        }
        canvas.drawCircle(stroke.points.first, stroke.strokeWidth / 2, dotPaint);
        continue;
      }

      // Continuous gesture draws smooth bezier path
      final paint = Paint()
        ..color = stroke.color
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = stroke.strokeWidth
        ..style = PaintingStyle.stroke;

      if (stroke.isEraser) {
        paint.blendMode = BlendMode.clear;
      }

      final path = Path();
      path.moveTo(stroke.points.first.dx, stroke.points.first.dy);

      for (int i = 1; i < stroke.points.length; i++) {
        final p0 = stroke.points[i - 1];
        final p1 = stroke.points[i];
        final midPoint = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
        path.quadraticBezierTo(p0.dx, p0.dy, midPoint.dx, midPoint.dy);
      }

      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _FreehandCanvasPainter oldDelegate) => true;
}
