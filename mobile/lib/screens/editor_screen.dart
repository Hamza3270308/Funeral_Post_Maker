import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:image_cropper/image_cropper.dart';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_arc_text/flutter_arc_text.dart';
import 'dart:math';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import '../models/template.dart';
import '../models/memorial_element.dart';
import '../data/memorial_elements_library.dart';
import '../services/api_service.dart';
import '../services/local_designs_service.dart';
import '../theme/theme.dart';
import 'export_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/auth_service.dart';
import '../services/user_settings_service.dart';
import '../services/ad_service.dart';
import '../widgets/template_card_preview.dart';
import '../widgets/shape_frame_clippers.dart';
import 'package:cached_network_image/cached_network_image.dart';
enum SelectedElementType {
  none,
  photo,
  header,
  name,
  dates,
  tribute,
  overlay,
  templateImage,
  shape,
}

enum ActiveTrayType {
  none,
  templates,
  verses,
  flowers,
  shapes,     // Added Shapes suite (Line, Square, Circle, Triangle, Diamond, Arch, Heart)
  text,       // Item 7: Scrollable Canva Typography suite
  frame,      // Item 8: Custom shape frame mask
  photo,      // Compact Photo Tray (~13% height)
  background, // Item 10: Dedicated Background Tray
  overlay,    // Added overlay tray
  fonts,
  colors,
  theme,      // Item 5 & 9: Snug Theme tray with Custom Color picker
}

class TextLayerStyle {
  String font;
  Color color;
  double size;
  bool bold;
  bool italic;
  bool underline;
  bool uppercase;
  double letterSpacing;
  double lineHeight;
  bool shadow;
  TextAlign align;

  TextLayerStyle({
    required this.font,
    required this.color,
    required this.size,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.uppercase = false,
    this.letterSpacing = 0.0,
    this.lineHeight = 1.2,
    this.shadow = false,
    this.align = TextAlign.center,
  });
}

class EditorScreen extends StatefulWidget {
  final Template template;

  const EditorScreen({super.key, required this.template});

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> with WidgetsBindingObserver {
  final GlobalKey _repaintKey = GlobalKey();
  late Template _template;

  late String _startingLine;
  late String _deceasedName;
  late String _lifespanDates;
  late String _messageContent;
  String? _localPhotoPath;
  String? _localBackgroundPath;    // Item 10: Uploaded Custom Background
  String? _customFrameImagePath;   // Item 8: Uploaded Custom Frame
  bool _isExporting = false;
  bool _isLayersPanelOpen = false;

  // Item 11: Design Title with Rename capability
  String _designTitle = 'Editing Studio';

  // Selected element state
  SelectedElementType _selectedType = SelectedElementType.none;
  String? _selectedOverlayId;

  // Active Tray State
  ActiveTrayType _activeTray = ActiveTrayType.none;

  // Center Snap Alignment Guides
  bool _snapEnabled = true;
  bool _showCenterGuideX = false;
  bool _showCenterGuideY = false;

  // UNDO/REDO STATE
  final List<EditorStateSnapshot> _history = [];
  int _historyIndex = -1;
  bool _isStartedFromScratch = false;
  String _initialStateSignature = '';

  String _buildStateSignature() {
    return json.encode({
      'title': _designTitle,
      'template': _template.toJson(),
      'overlays': _overlayItems
          .map((i) => {
                'id': i.id,
                'graphicId': i.graphic.id,
                'x': i.position.dx.toStringAsFixed(2),
                'y': i.position.dy.toStringAsFixed(2),
                'scale': i.scale.toStringAsFixed(3),
                'aspectRatio': i.aspectRatio.toStringAsFixed(3),
                'rotation': i.rotation.toStringAsFixed(2),
                'opacity': i.opacity.toStringAsFixed(2),
                'zIndex': i.zIndex,
                'hidden': i.hidden,
                'locked': i.locked,
                'groupId': i.groupId ?? '',
              })
          .toList(),
      'frameShapeIndex': _frameShapeIndex,
      'customFrameImagePath': _customFrameImagePath,
      'localBackgroundPath': _localBackgroundPath,
      'localPhotoPath': _localPhotoPath,
    });
  }

  bool get _hasAtLeastOneElementForScratch {
    final hasText = _template.textLayers.any((l) => !l.hidden && l.content.trim().isNotEmpty);
    final hasImages = _template.imageLayers.any((l) => !l.hidden) ||
        _localPhotoPath != null ||
        _customFrameImagePath != null;
    final hasShapes = _template.shapeLayers.any((l) => !l.hidden);
    final hasOverlays = _overlayItems.any((i) => !i.hidden);
    final hasCustomBg = _localBackgroundPath != null ||
        _template.background.type != 'color' ||
        _template.background.value.trim().toUpperCase() != '#FFFFFF';
    return hasText || hasImages || hasShapes || hasOverlays || hasCustomBg;
  }

  bool get _hasUnsavedChanges {
    final currentSig = _buildStateSignature();
    if (currentSig == _initialStateSignature) return false;
    if (_isStartedFromScratch) {
      return _hasAtLeastOneElementForScratch;
    }
    return true;
  }

  DateTime? _lastCanvasRefreshAt;

  Future<void> _forceCanvasRefreshAfterAdOrResume({bool force = false}) async {
    if (!mounted) return;
    final now = DateTime.now();
    if (!force &&
        _lastCanvasRefreshAt != null &&
        now.difference(_lastCanvasRefreshAt!).inMilliseconds < 300) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _repaintKey.currentContext?.findRenderObject()?.markNeedsPaint();
      });
      return;
    }
    _lastCanvasRefreshAt = now;

    // Warm local images in memory WITHOUT evicting so there is never an empty decode gap
    try {
      if (_localPhotoPath != null && File(_localPhotoPath!).existsSync()) {
        await precacheImage(FileImage(File(_localPhotoPath!)), context);
      }
      if (_customFrameImagePath != null && File(_customFrameImagePath!).existsSync()) {
        await precacheImage(FileImage(File(_customFrameImagePath!)), context);
      }
      if (_localBackgroundPath != null && File(_localBackgroundPath!).existsSync()) {
        await precacheImage(FileImage(File(_localBackgroundPath!)), context);
      }
    } catch (_) {}

    if (!mounted) return;

    // Ensure a frame layer exists whenever a photo/custom frame exists (preserve user lock/hidden state)
    if (_localPhotoPath != null || _customFrameImagePath != null) {
      _ensurePhotoFrameLayer(unlockIfExisting: false);
    }

    setState(() {});

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _repaintKey.currentContext?.findRenderObject()?.markNeedsPaint();
    });

    // Second pass after Android's native AdActivity window transition fully settles
    if (force) {
      Future.delayed(const Duration(milliseconds: 250), () {
        if (!mounted) return;
        setState(() {});
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _repaintKey.currentContext?.findRenderObject()?.markNeedsPaint();
        });
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _forceCanvasRefreshAfterAdOrResume(force: false);
    }
  }

  void _registerElementAction() {
    if (!mounted) return;
    AdService.instance.registerAction(
      context,
      onAdDismissed: () => _forceCanvasRefreshAfterAdOrResume(force: true),
    );
  }

  void _saveState({bool triggerAdAction = false}) {
    // If we're not at the end of the history (i.e. we undid something and are now making a new change),
    // we must discard all future redo states.
    if (_historyIndex < _history.length - 1) {
      _history.removeRange(_historyIndex + 1, _history.length);
    }
    
    _history.add(EditorStateSnapshot(
      templateJson: _template.toJson(),
      overlayItems: _overlayItems.map((item) => item.clone()).toList(),
      frameShapeIndex: _frameShapeIndex,
      customFrameImagePath: _customFrameImagePath,
      localBackgroundPath: _localBackgroundPath,
      localPhotoPath: _localPhotoPath,
    ));
    _historyIndex++;

    // Track user action for 10-15 element interstitial ads
    if (triggerAdAction) {
      _registerElementAction();
    }
  }

  void _undo() {
    if (_historyIndex > 0) {
      setState(() {
        _historyIndex--;
        _restoreState(_history[_historyIndex]);
      });
    }
  }

  void _redo() {
    if (_historyIndex < _history.length - 1) {
      setState(() {
        _historyIndex++;
        _restoreState(_history[_historyIndex]);
      });
    }
  }

  void _restoreState(EditorStateSnapshot snapshot) {
    // We update the template fields manually to trigger a re-render without breaking references if needed,
    // or just re-assign the template objects by parsing the json.
    final restoredTemplate = Template.fromJson(snapshot.templateJson);
    _template.background = restoredTemplate.background;
    _template.textLayers.clear();
    _template.textLayers.addAll(restoredTemplate.textLayers);
    _template.imageLayers.clear();
    _template.imageLayers.addAll(restoredTemplate.imageLayers);
    _template.shapeLayers.clear();
    _template.shapeLayers.addAll(restoredTemplate.shapeLayers);

    _overlayItems.clear();
    _overlayItems.addAll(snapshot.overlayItems.map((item) => item.clone()));
    _frameShapeIndex = snapshot.frameShapeIndex;
    _customFrameImagePath = snapshot.customFrameImagePath;
    _localBackgroundPath = snapshot.localBackgroundPath;
    _localPhotoPath = snapshot.localPhotoPath;

    // Sync local text strings
    final layers = _template.textLayers;
    _startingLine = layers.isNotEmpty ? layers[0].content : '';
    _deceasedName = layers.length > 1 ? layers[1].content : '';
    _lifespanDates = layers.length > 2 ? layers[2].content : '';
    _messageContent = layers.length > 3 ? layers[3].content : '';
    
    // Update text controller if something is selected
    if (_selectedType == SelectedElementType.header) _textEditingController.text = _startingLine;
    if (_selectedType == SelectedElementType.name) _textEditingController.text = _deceasedName;
    if (_selectedType == SelectedElementType.dates) _textEditingController.text = _lifespanDates;
    if (_selectedType == SelectedElementType.tribute) _textEditingController.text = _messageContent;

    // We may need to re-derive text styles based on the restored template
    _rebuildTextStyles();
    
    // Unselect if the selected item no longer exists
    if (_selectedType == SelectedElementType.overlay && !_overlayItems.any((i) => i.id == _selectedOverlayId)) {
      _deselectAll();
    }
  }

  void _rebuildTextStyles() {
    // FIX #6 logic duplicated for restore
    final layers = _template.textLayers;
    TextLayerStyle styleFromLayer(TextLayer l) {
      Color col = Colors.white;
      try {
        final hex = l.color.replaceFirst('#', '');
        col = Color(int.parse('FF$hex', radix: 16));
      } catch (_) {}
      final displaySize = (l.fontSize * 1080).clamp(12.0, 64.0);
      return TextLayerStyle(
        font: l.fontFamily.isNotEmpty ? l.fontFamily : 'Inter',
        color: col,
        size: displaySize,
        bold: l.fontWeight == 'bold',
        italic: l.fontStyle == 'italic',
        underline: l.textDecoration == 'underline',
        uppercase: l.textTransform == 'uppercase',
        letterSpacing: l.letterSpacing,
        lineHeight: l.lineHeight,
        shadow: l.hasShadow,
        align: l.alignment == 'center'
            ? TextAlign.center
            : (l.alignment == 'right' ? TextAlign.right : TextAlign.left),
      );
    }

    _textStyles = {
      SelectedElementType.header: layers.isNotEmpty
          ? styleFromLayer(layers[0])
          : TextLayerStyle(font: 'Cinzel', color: const Color(0xFF1B2430), size: 18.0, bold: true),
      SelectedElementType.name: layers.length > 1
          ? styleFromLayer(layers[1])
          : TextLayerStyle(font: 'Great Vibes', color: const Color(0xFF1B2430), size: 38.0, bold: true),
      SelectedElementType.dates: layers.length > 2
          ? styleFromLayer(layers[2])
          : TextLayerStyle(font: 'Cinzel', color: const Color(0xFF3B4856), size: 16.0),
      SelectedElementType.tribute: layers.length > 3
          ? styleFromLayer(layers[3])
          : TextLayerStyle(font: 'Inter', color: const Color(0xFF2C353F), size: 14.0, lineHeight: 1.4),
    };
  }

  // Controller for live Text Editing
  final TextEditingController _textEditingController = TextEditingController();

  // Added Flowers & Graphics on canvas
  final List<CanvasOverlayItem> _overlayItems = [];

  // Frame shape for photo:
  // 0 = Circle, 1 = Oval, 2 = Rounded Square, 3 = Arch, 4 = Soft Hex, 5 = Custom Uploaded Frame
  int _frameShapeIndex = 0;
  double _customBorderRadius = 32.0;

  // Vibrant Lime Green / Neon Chartreuse Accent from user screenshot
  static const Color _limeAccent = Color(0xFFBAFF00);
  static const Color _darkBlack = Color(0xFF0F172A);

  // All 35 Web Dashboard Google Fonts
  String _fontSearchQuery = '';
  String _selectedFontCategory = 'All';

  static const Set<String> _serifFonts = {
    'Playfair Display', 'Georgia', 'Cinzel', 'Lora', 'Cormorant Garamond',
    'EB Garamond', 'Merriweather', 'Bodoni Moda', 'Cinzel Decorative',
    'Cormorant Infant', 'Crimson Text', 'Marcellus', 'Cardo', 'Italiana', 'Prata',
  };

  static const Set<String> _scriptFonts = {
    'Great Vibes', 'Alex Brush', 'Pinyon Script', 'Parisienne', 'Playball',
    'Dancing Script', 'Allura', 'Sacramento', 'WindSong', 'Reenie Beanie',
    'Satisfy', 'Petit Formal Script', 'Rouge Script',
  };

  List<String> get _filteredFonts {
    final q = _fontSearchQuery.trim().toLowerCase();
    return allWebGoogleFonts.where((font) {
      if (_selectedFontCategory == 'Serif' && !_serifFonts.contains(font)) return false;
      if (_selectedFontCategory == 'Script' && !_scriptFonts.contains(font)) return false;
      if (_selectedFontCategory == 'Sans' && (_serifFonts.contains(font) || _scriptFonts.contains(font))) {
        return false;
      }
      if (q.isNotEmpty && !font.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
  }

  static const List<String> allWebGoogleFonts = [
    'Inter',
    'Playfair Display',
    'Roboto',
    'Georgia',
    'Cinzel',
    'Lora',
    'Cormorant Garamond',
    'EB Garamond',
    'Merriweather',
    'Great Vibes',
    'Alex Brush',
    'Pinyon Script',
    'Parisienne',
    'Playball',
    'Dancing Script',
    'Montserrat',
    'Lato',
    'Open Sans',
    'Raleway',
    'Bodoni Moda',
    'Cinzel Decorative',
    'Cormorant Infant',
    'Crimson Text',
    'Marcellus',
    'Montserrat Alternates',
    'Cardo',
    'Italiana',
    'Prata',
    'Allura',
    'Sacramento',
    'WindSong',
    'Reenie Beanie',
    'Satisfy',
    'Petit Formal Script',
    'Rouge Script',
  ];

  static final Map<String, TextStyle> _fontStyleCache = {};

  TextStyle _getCachedFontStyle(String fontName) {
    if (_fontStyleCache.containsKey(fontName)) {
      return _fontStyleCache[fontName]!;
    }
    try {
      final style = GoogleFonts.getFont(_getFontFamily(fontName));
      _fontStyleCache[fontName] = style;
      return style;
    } catch (_) {
      final fallback = TextStyle(fontFamily: _getFontFamily(fontName));
      _fontStyleCache[fontName] = fallback;
      return fallback;
    }
  }

  late Map<SelectedElementType, TextLayerStyle> _textStyles;
  TextLayer? _activeTextLayer;
  int _textSubTab = 0; // 0 = Font, 1 = Color, 2 = Size & Align, 3 = Spacing
  int _photoResizeMode = 0; // 0 = Equal Size (Uniform), 1 = Width & Height (Free)

  String _frameStyleFromIndex(int index) {
    switch (index) {
      case 0:
        return 'circle';
      case 1:
        return 'oval';
      case 2:
        return 'square';
      case 3:
        return 'arch';
      case 4:
        return 'diamond';
      case 5:
        return 'custom';
      case 6:
        return 'triangle';
      case 7:
        return 'heart';
      case 8:
        return 'hexagon';
      default:
        return 'square';
    }
  }

  String _clipperShapeFromFrameIndex(int index) {
    switch (index) {
      case 0:
        return 'circle';
      case 1:
        return 'oval';
      case 2:
        return 'rounded-rectangle';
      case 3:
        return 'arch';
      case 4:
        return 'diamond';
      case 6:
        return 'triangle';
      case 7:
        return 'heart';
      case 8:
        return 'hexagon';
      default:
        return 'rounded-rectangle';
    }
  }

  void _restoreFrameShapeFromLayer(ImageLayer? frameLayer) {
    if (frameLayer == null) {
      _frameShapeIndex = 2;
      return;
    }
    final style = frameLayer.frameStyle.trim().toLowerCase();
    if (style == 'circle') {
      _frameShapeIndex = 0;
    } else if (style == 'oval') {
      _frameShapeIndex = 1;
    } else if (style == 'square') {
      _frameShapeIndex = 2;
    } else if (style == 'arch') {
      _frameShapeIndex = 3;
    } else if (style == 'diamond') {
      _frameShapeIndex = 4;
    } else if (style == 'triangle') {
      _frameShapeIndex = 6;
    } else if (style == 'heart') {
      _frameShapeIndex = 7;
    } else if (style == 'hexagon') {
      _frameShapeIndex = 8;
    } else if (style.startsWith('custom')) {
      _frameShapeIndex = 5;
    } else {
      switch (frameLayer.maskShape) {
        case 'circle':
          _frameShapeIndex = 0;
          break;
        case 'rounded_rect':
          _frameShapeIndex = 2;
          break;
        default:
          _frameShapeIndex = 2;
          break;
      }
    }
  }

  bool _isFloralOverlayLayer(ImageLayer layer) {
    if (layer.type != 'sticker') return false;
    final url = layer.url.trim();
    if (url.isEmpty) return false;
    if (url.contains('/flowers/')) return true;
    final cleanFileName = url.split('/').last.split('?').first;
    return MemorialElementsLibrary.graphics.any((g) => g.imageFile == cleanFileName);
  }

  String _resolveOverlayStickerUrl(String? rawFile) {
    if (rawFile == null || rawFile.trim().isEmpty) return '';
    final clean = rawFile.trim();
    if (clean.startsWith('http') ||
        clean.startsWith('data:') ||
        clean.startsWith('/uploads/') ||
        clean.startsWith('/flowers/') ||
        clean.startsWith('assets/')) {
      return clean;
    }
    if (clean.startsWith('uploads/') || clean.startsWith('flowers/')) {
      return '/$clean';
    }
    return '/flowers/$clean';
  }

  void _restoreStickersFromTemplate() {
    _overlayItems.clear();
    final stickerLayers = _template.imageLayers.where(_isFloralOverlayLayer).toList();
    for (var layer in stickerLayers) {
      if (layer.url.isNotEmpty) {
        final cleanFileName = layer.url.split('/').last.split('?').first;
        final graphic = MemorialElementsLibrary.graphics.firstWhere(
          (g) => g.imageFile == cleanFileName,
          orElse: () => MemorialGraphic(
            id: 'sticker_${layer.id}',
            category: 'Floral Designs',
            name: 'Sticker',
            imageFile: cleanFileName,
          ),
        );
        final pixelW = layer.width * _template.width;
        final pixelH = layer.height * _template.height;
        final aspectRatio = (pixelW > 0 && pixelH > 0) ? (pixelH / pixelW) : 1.0;
        _overlayItems.add(CanvasOverlayItem(
          id: layer.id,
          graphic: graphic,
          position: Offset(layer.x * _template.width, layer.y * _template.height),
          scale: layer.width / 0.9,
          aspectRatio: aspectRatio,
          rotation: layer.rotation,
          opacity: layer.opacity,
          color: graphic.defaultColor,
          zIndex: layer.zIndex,
          flipHorizontal: layer.flipHorizontal,
          flipVertical: layer.flipVertical,
          hidden: layer.hidden,
          locked: layer.locked,
          groupId: layer.groupId,
        ));
      }
    }
  }

  void _unlockAllTemplateLayers({bool clearGroups = false}) {
    for (final l in _template.textLayers) {
      l.locked = false;
      if (clearGroups) l.groupId = null;
    }
    for (final l in _template.imageLayers) {
      l.locked = false;
      if (clearGroups) l.groupId = null;
    }
    for (final l in _template.shapeLayers) {
      l.locked = false;
      if (clearGroups) l.groupId = null;
    }
    for (final l in _overlayItems) {
      l.locked = false;
      if (clearGroups) l.groupId = null;
    }
  }

  ImageLayer _ensurePhotoFrameLayer({bool unlockIfExisting = true}) {
    final idx = _template.imageLayers.indexWhere((l) => l.type == 'frame');
    if (idx != -1) {
      if (unlockIfExisting) {
        _template.imageLayers[idx].locked = false;
      }
      return _template.imageLayers[idx];
    }
    final newFrame = ImageLayer(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      url: '',
      type: 'frame',
      maskShape: _frameShapeIndex == 0 ? 'circle' : 'rounded_rect',
      frameStyle: _frameStyleFromIndex(_frameShapeIndex),
      x: 0.2,
      y: 0.2,
      width: 0.6,
      height: 0.45,
      rotation: 0.0,
      opacity: 1.0,
      borderWidth: 0.0,
      borderColor: '#000000',
      flipHorizontal: false,
      flipVertical: false,
      locked: false,
      zIndex: _getNextTopZIndex(),
    );
    _template.imageLayers.add(newFrame);
    return newFrame;
  }

  void _resizePhotoFrameUniform(double newWidth, {bool saveState = false}) {
    setState(() {
      final frame = _ensurePhotoFrameLayer(unlockIfExisting: false);
      if (frame.locked) return;
      _selectedType = SelectedElementType.photo;
      _selectedOverlayId = frame.id;
      final w = _template.width.toDouble();
      final h = _template.height.toDouble();
      final centerPx = _getLayerVisualCenterPx(
        xPx: frame.x * w,
        yPx: frame.y * h,
        widthPx: frame.width * w,
        heightPx: frame.height * h,
        rotationDeg: frame.rotation,
      );
      final clampedW = newWidth.clamp(0.15, 0.95);
      final ratio = (frame.width > 0.01) ? (frame.height / frame.width) : 0.75;
      final clampedH = (clampedW * ratio).clamp(0.12, 0.95);
      frame.width = clampedW;
      frame.height = clampedH;
      final newTopLeft = _topLeftPxFromVisualCenter(
        centerPx: centerPx,
        widthPx: clampedW * w,
        heightPx: clampedH * h,
        rotationDeg: frame.rotation,
      );
      frame.x = newTopLeft.dx / w;
      frame.y = newTopLeft.dy / h;
    });
    if (saveState) _saveState();
  }

  void _resizePhotoFrameWidth(double newWidth, {bool saveState = false}) {
    setState(() {
      final frame = _ensurePhotoFrameLayer(unlockIfExisting: false);
      if (frame.locked) return;
      _selectedType = SelectedElementType.photo;
      _selectedOverlayId = frame.id;
      final w = _template.width.toDouble();
      final h = _template.height.toDouble();
      final centerPx = _getLayerVisualCenterPx(
        xPx: frame.x * w,
        yPx: frame.y * h,
        widthPx: frame.width * w,
        heightPx: frame.height * h,
        rotationDeg: frame.rotation,
      );
      final clampedW = newWidth.clamp(0.15, 0.95);
      frame.width = clampedW;
      final newTopLeft = _topLeftPxFromVisualCenter(
        centerPx: centerPx,
        widthPx: clampedW * w,
        heightPx: frame.height * h,
        rotationDeg: frame.rotation,
      );
      frame.x = newTopLeft.dx / w;
      frame.y = newTopLeft.dy / h;
    });
    if (saveState) _saveState();
  }

  void _resizePhotoFrameHeight(double newHeight, {bool saveState = false}) {
    setState(() {
      final frame = _ensurePhotoFrameLayer(unlockIfExisting: false);
      if (frame.locked) return;
      _selectedType = SelectedElementType.photo;
      _selectedOverlayId = frame.id;
      final w = _template.width.toDouble();
      final h = _template.height.toDouble();
      final centerPx = _getLayerVisualCenterPx(
        xPx: frame.x * w,
        yPx: frame.y * h,
        widthPx: frame.width * w,
        heightPx: frame.height * h,
        rotationDeg: frame.rotation,
      );
      final clampedH = newHeight.clamp(0.12, 0.95);
      frame.height = clampedH;
      final newTopLeft = _topLeftPxFromVisualCenter(
        centerPx: centerPx,
        widthPx: frame.width * w,
        heightPx: clampedH * h,
        rotationDeg: frame.rotation,
      );
      frame.x = newTopLeft.dx / w;
      frame.y = newTopLeft.dy / h;
    });
    if (saveState) _saveState();
  }

  void _movePhotoFrameX(double newX, {bool saveState = false}) {
    setState(() {
      final frame = _ensurePhotoFrameLayer();
      _selectedType = SelectedElementType.photo;
      _selectedOverlayId = frame.id;
      frame.x = newX.clamp(-0.25, 1.0 - frame.width + 0.25);
    });
    if (saveState) _saveState();
  }

  void _movePhotoFrameY(double newY, {bool saveState = false}) {
    setState(() {
      final frame = _ensurePhotoFrameLayer();
      _selectedType = SelectedElementType.photo;
      _selectedOverlayId = frame.id;
      frame.y = newY.clamp(-0.25, 1.0 - frame.height + 0.25);
    });
    if (saveState) _saveState();
  }

  int _getNextTopZIndex() {
    int maxZ = 10;
    for (final l in _template.textLayers) {
      if (l.zIndex > maxZ) maxZ = l.zIndex;
    }
    for (final l in _template.imageLayers) {
      if (l.zIndex > maxZ) maxZ = l.zIndex;
    }
    for (final l in _template.shapeLayers) {
      if (l.zIndex > maxZ) maxZ = l.zIndex;
    }
    for (final l in _overlayItems) {
      if (l.zIndex > maxZ) maxZ = l.zIndex;
    }
    return maxZ + 1;
  }
  
  // Gesture scale & center-pivot rotation state variables
  double _baseScale = 1.0;
  double _baseWidth = 0.5;
  double _baseHeight = 0.5;
  double _baseFontSize = 0.04;
  double _baseRotation = 0.0;
  Offset _pinchStartCenterPx = Offset.zero;
  Offset _accumulatedPinchPanPx = Offset.zero;
  Offset _rotateHandleCenterPx = Offset.zero;
  double _rotateHandleStartAngleRad = 0.0;
  double _rotateHandleBaseDeg = 0.0;

  double _getLayerRotationDeg(dynamic layer) {
    if (layer is CanvasOverlayItem) return layer.rotation;
    if (layer is ImageLayer) return layer.rotation;
    if (layer is ShapeLayer) return layer.rotation;
    if (layer is TextLayer) return layer.rotation;
    return 0.0;
  }

  Offset _localToCanvasDelta(Offset localDelta, double rotationDeg) {
    if (rotationDeg == 0.0) return localDelta;
    final rad = rotationDeg * (pi / 180.0);
    final cosR = cos(rad);
    final sinR = sin(rad);
    return Offset(
      localDelta.dx * cosR - localDelta.dy * sinR,
      localDelta.dx * sinR + localDelta.dy * cosR,
    );
  }

  Offset _getLayerVisualCenterPx({
    required double xPx,
    required double yPx,
    required double widthPx,
    required double heightPx,
    required double rotationDeg,
  }) {
    final rad = rotationDeg * (pi / 180.0);
    final cosR = cos(rad);
    final sinR = sin(rad);
    return Offset(
      xPx + (widthPx / 2.0) * cosR - (heightPx / 2.0) * sinR,
      yPx + (widthPx / 2.0) * sinR + (heightPx / 2.0) * cosR,
    );
  }

  Offset _topLeftPxFromVisualCenter({
    required Offset centerPx,
    required double widthPx,
    required double heightPx,
    required double rotationDeg,
  }) {
    final rad = rotationDeg * (pi / 180.0);
    final cosR = cos(rad);
    final sinR = sin(rad);
    return Offset(
      centerPx.dx - (widthPx / 2.0) * cosR + (heightPx / 2.0) * sinR,
      centerPx.dy - (widthPx / 2.0) * sinR - (heightPx / 2.0) * cosR,
    );
  }

  dynamic _getCurrentlySelectedLayerObject() {
    if (_selectedType == SelectedElementType.overlay && _selectedOverlayId != null) {
      final idx = _overlayItems.indexWhere((i) => i.id == _selectedOverlayId);
      return idx != -1 ? _overlayItems[idx] : null;
    }
    if (_selectedType == SelectedElementType.photo) {
      final idx = _template.imageLayers.indexWhere((l) => l.type == 'frame');
      return idx != -1 ? _template.imageLayers[idx] : null;
    }
    if (_selectedType == SelectedElementType.templateImage && _selectedOverlayId != null) {
      final idx = _template.imageLayers.indexWhere((l) => l.id == _selectedOverlayId);
      return idx != -1 ? _template.imageLayers[idx] : null;
    }
    if (_selectedType == SelectedElementType.shape && _selectedOverlayId != null) {
      final idx = _template.shapeLayers.indexWhere((l) => l.id == _selectedOverlayId);
      return idx != -1 ? _template.shapeLayers[idx] : null;
    }
    if (_activeTextLayer != null) {
      return _activeTextLayer;
    }
    return null;
  }

  String? _getActiveGroupId() {
    final obj = _getCurrentlySelectedLayerObject();
    if (obj == null) return null;
    if (obj is CanvasOverlayItem && obj.groupId != null && obj.groupId!.isNotEmpty) return obj.groupId;
    if (obj is ImageLayer && obj.groupId != null && obj.groupId!.isNotEmpty) return obj.groupId;
    if (obj is ShapeLayer && obj.groupId != null && obj.groupId!.isNotEmpty) return obj.groupId;
    if (obj is TextLayer && obj.groupId != null && obj.groupId!.isNotEmpty) return obj.groupId;
    return null;
  }

  List<dynamic> _getGroupMembers(String groupId) {
    if (groupId.isEmpty) return const [];
    final members = <dynamic>[];
    for (final l in _template.textLayers) {
      if (l.groupId == groupId && !l.hidden) members.add(l);
    }
    for (final l in _template.imageLayers) {
      if (l.groupId == groupId && !l.hidden) members.add(l);
    }
    for (final l in _template.shapeLayers) {
      if (l.groupId == groupId && !l.hidden) members.add(l);
    }
    for (final l in _overlayItems) {
      if (l.groupId == groupId && !l.hidden) members.add(l);
    }
    return members;
  }

  bool _isGroupLocked(String groupId) {
    final members = _getGroupMembers(groupId);
    if (members.isEmpty) return false;
    return members.every((m) {
      if (m is CanvasOverlayItem) return m.locked;
      if (m is ImageLayer) return m.locked;
      if (m is ShapeLayer) return m.locked;
      if (m is TextLayer) return m.locked;
      return false;
    });
  }

  void _toggleGroupLock(String groupId) {
    final members = _getGroupMembers(groupId);
    if (members.isEmpty) return;
    final anyUnlocked = members.any((m) {
      if (m is CanvasOverlayItem) return !m.locked;
      if (m is ImageLayer) return !m.locked;
      if (m is ShapeLayer) return !m.locked;
      if (m is TextLayer) return !m.locked;
      return false;
    });
    setState(() {
      for (final m in members) {
        if (m is CanvasOverlayItem) m.locked = anyUnlocked;
        else if (m is ImageLayer) m.locked = anyUnlocked;
        else if (m is ShapeLayer) m.locked = anyUnlocked;
        else if (m is TextLayer) m.locked = anyUnlocked;
      }
      if (anyUnlocked) {
        _activeTray = ActiveTrayType.none;
        FocusScope.of(context).unfocus();
      }
    });
    _saveState();
  }

  void _deleteGroup(String groupId) {
    if (_isGroupLocked(groupId)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unlock group first before deleting'), duration: Duration(seconds: 1)),
      );
      return;
    }
    setState(() {
      _template.textLayers.removeWhere((l) => l.groupId == groupId);
      _template.imageLayers.removeWhere((l) => l.groupId == groupId);
      _template.shapeLayers.removeWhere((l) => l.groupId == groupId);
      _overlayItems.removeWhere((l) => l.groupId == groupId);
      _deselectAll();
    });
    _saveState();
    _registerElementAction();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Group deleted'), duration: Duration(seconds: 1)),
    );
  }

  void _ungroupCurrentGroup() {
    final groupId = _getActiveGroupId();
    if (groupId == null) return;
    setState(() {
      for (var l in _template.textLayers) {
        if (l.groupId == groupId) l.groupId = null;
      }
      for (var l in _template.imageLayers) {
        if (l.groupId == groupId) l.groupId = null;
      }
      for (var l in _template.shapeLayers) {
        if (l.groupId == groupId) l.groupId = null;
      }
      for (var l in _overlayItems) {
        if (l.groupId == groupId) l.groupId = null;
      }
    });
    _saveState();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Elements ungrouped'), duration: Duration(seconds: 2)),
    );
  }

  List<Offset> _getLayerCornerPointsPx(double x, double y, double width, double height, double rotDeg) {
    if (rotDeg == 0.0) {
      return [
        Offset(x, y),
        Offset(x + width, y),
        Offset(x + width, y + height),
        Offset(x, y + height),
      ];
    }
    final rad = rotDeg * (pi / 180.0);
    final cosR = cos(rad);
    final sinR = sin(rad);
    return [
      Offset(x, y),
      Offset(x + width * cosR, y + width * sinR),
      Offset(x + width * cosR - height * sinR, y + width * sinR + height * cosR),
      Offset(x - height * sinR, y + height * cosR),
    ];
  }

  Rect _getGroupAabbPx(List<dynamic> members) {
    final w = _template.width.toDouble();
    final h = _template.height.toDouble();
    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = -double.infinity;
    double maxY = -double.infinity;

    for (final m in members) {
      double rawX = 0;
      double rawY = 0;
      double rawW = 0;
      double rawH = 0;
      double rot = 0;

      if (m is CanvasOverlayItem) {
        rawX = m.position.dx;
        rawY = m.position.dy;
        rawW = m.graphic.isImageOverlay ? (w * 0.9 * m.scale) : (m.graphic.defaultSize * m.scale);
        rawH = m.graphic.isImageOverlay ? (rawW * m.aspectRatio) : rawW;
        rot = m.rotation;
      } else if (m is ImageLayer) {
        rawX = m.x * w;
        rawY = m.y * h;
        rawW = m.width * w;
        rawH = m.height * h;
        rot = m.rotation;
      } else if (m is ShapeLayer) {
        rawX = m.x * w;
        rawY = m.y * h;
        rawW = m.width * w;
        rawH = m.height * h;
        rot = m.rotation;
      } else if (m is TextLayer) {
        rawX = m.x * w;
        rawY = m.y * h;
        rawW = m.width * w;
        rawH = _estimateTextLayerHeightPx(m);
        rot = m.rotation;
      }

      final corners = _getLayerCornerPointsPx(rawX, rawY, rawW, rawH, rot);
      for (final pt in corners) {
        if (pt.dx < minX) minX = pt.dx;
        if (pt.dx > maxX) maxX = pt.dx;
        if (pt.dy < minY) minY = pt.dy;
        if (pt.dy > maxY) maxY = pt.dy;
      }
    }

    if (minX == double.infinity) {
      return Rect.fromLTWH(0, 0, w, h);
    }

    const pad = 12.0;
    return Rect.fromLTRB(
      (minX - pad).clamp(0.0, w),
      (minY - pad).clamp(0.0, h),
      (maxX + pad).clamp(0.0, w),
      (maxY + pad).clamp(0.0, h),
    );
  }

  void _resizeGroupFromCorner(String groupId, double sx, double sy, Offset canvasDelta) {
    if (_isGroupLocked(groupId)) return;
    final members = _getGroupMembers(groupId);
    if (members.length < 2) return;

    final w = _template.width.toDouble();
    final h = _template.height.toDouble();
    final oldBox = _getGroupAabbPx(members);
    final oldW = oldBox.width;
    final oldH = oldBox.height;
    if (oldW <= 10.0 || oldH <= 10.0) return;

    final center = oldBox.center;
    final newW = (oldW + 2.0 * sx * canvasDelta.dx).clamp(60.0, w * 1.5);
    final scaleFactor = newW / oldW;
    if (scaleFactor <= 0.05 || scaleFactor >= 10.0) return;

    setState(() {
      for (final m in members) {
        if (m is CanvasOverlayItem) {
          final oldItemW = m.graphic.isImageOverlay ? (w * 0.9 * m.scale) : (m.graphic.defaultSize * m.scale);
          final oldItemH = m.graphic.isImageOverlay ? (oldItemW * m.aspectRatio) : oldItemW;
          final itemCenter = _getLayerVisualCenterPx(
            xPx: m.position.dx,
            yPx: m.position.dy,
            widthPx: oldItemW,
            heightPx: oldItemH,
            rotationDeg: m.rotation,
          );
          final newItemCenter = center + (itemCenter - center) * scaleFactor;
          final newItemScale = (m.scale * scaleFactor).clamp(0.05, 5.0);
          m.scale = newItemScale;
          final newItemW = m.graphic.isImageOverlay ? (w * 0.9 * newItemScale) : (m.graphic.defaultSize * newItemScale);
          final newItemH = m.graphic.isImageOverlay ? (newItemW * m.aspectRatio) : newItemW;
          m.position = _topLeftPxFromVisualCenter(
            centerPx: newItemCenter,
            widthPx: newItemW,
            heightPx: newItemH,
            rotationDeg: m.rotation,
          );
        } else if (m is ImageLayer) {
          final oldItemW = m.width * w;
          final oldItemH = m.height * h;
          final itemCenter = _getLayerVisualCenterPx(
            xPx: m.x * w,
            yPx: m.y * h,
            widthPx: oldItemW,
            heightPx: oldItemH,
            rotationDeg: m.rotation,
          );
          final newItemCenter = center + (itemCenter - center) * scaleFactor;
          final newItemW = (oldItemW * scaleFactor).clamp(w * 0.05, w * 1.5);
          final newItemH = (oldItemH * scaleFactor).clamp(h * 0.05, h * 1.5);
          m.width = newItemW / w;
          m.height = newItemH / h;
          final tl = _topLeftPxFromVisualCenter(
            centerPx: newItemCenter,
            widthPx: newItemW,
            heightPx: newItemH,
            rotationDeg: m.rotation,
          );
          m.x = tl.dx / w;
          m.y = tl.dy / h;
        } else if (m is ShapeLayer) {
          final isLine = m.shape == 'line';
          final oldItemW = m.width * w;
          final oldItemH = m.height * h;
          final itemCenter = _getLayerVisualCenterPx(
            xPx: m.x * w,
            yPx: m.y * h,
            widthPx: oldItemW,
            heightPx: oldItemH,
            rotationDeg: m.rotation,
          );
          final newItemCenter = center + (itemCenter - center) * scaleFactor;
          final newItemW = (oldItemW * scaleFactor).clamp(w * 0.05, w * 1.5);
          final newItemH = isLine
              ? oldItemH.clamp(h * 0.002, h * 0.15)
              : (oldItemH * scaleFactor).clamp(h * 0.04, h * 1.5);
          m.width = newItemW / w;
          m.height = newItemH / h;
          final tl = _topLeftPxFromVisualCenter(
            centerPx: newItemCenter,
            widthPx: newItemW,
            heightPx: newItemH,
            rotationDeg: m.rotation,
          );
          m.x = tl.dx / w;
          m.y = tl.dy / h;
        } else if (m is TextLayer) {
          final oldItemW = m.width * w;
          final oldItemH = _estimateTextLayerHeightPx(m);
          final itemCenter = _getLayerVisualCenterPx(
            xPx: m.x * w,
            yPx: m.y * h,
            widthPx: oldItemW,
            heightPx: oldItemH,
            rotationDeg: m.rotation,
          );
          final newItemCenter = center + (itemCenter - center) * scaleFactor;
          final newItemW = (oldItemW * scaleFactor).clamp(w * 0.10, w * 1.5);
          final newFontSize = (m.fontSize * scaleFactor).clamp(0.010, 0.40);
          m.width = newItemW / w;
          m.fontSize = newFontSize;
          final newTextH = _estimateTextLayerHeightPx(m);
          final tl = _topLeftPxFromVisualCenter(
            centerPx: newItemCenter,
            widthPx: newItemW,
            heightPx: newTextH,
            rotationDeg: m.rotation,
          );
          m.x = tl.dx / w;
          m.y = tl.dy / h;
        }
      }
    });
  }

  void _rotateGroupAroundCenter(String groupId, Offset groupCenter, double deltaDeg) {
    if (_isGroupLocked(groupId)) return;
    final members = _getGroupMembers(groupId);
    if (members.length < 2) return;

    final w = _template.width.toDouble();
    final h = _template.height.toDouble();
    final rad = deltaDeg * (pi / 180.0);
    final cosR = cos(rad);
    final sinR = sin(rad);

    setState(() {
      for (final m in members) {
        if (m is CanvasOverlayItem) {
          final itemW = m.graphic.isImageOverlay ? (w * 0.9 * m.scale) : (m.graphic.defaultSize * m.scale);
          final itemH = m.graphic.isImageOverlay ? (itemW * m.aspectRatio) : itemW;
          final curCenter = _getLayerVisualCenterPx(
            xPx: m.position.dx,
            yPx: m.position.dy,
            widthPx: itemW,
            heightPx: itemH,
            rotationDeg: m.rotation,
          );
          final offsetFromC = curCenter - groupCenter;
          final rotatedOffset = Offset(
            offsetFromC.dx * cosR - offsetFromC.dy * sinR,
            offsetFromC.dx * sinR + offsetFromC.dy * cosR,
          );
          final newCenter = groupCenter + rotatedOffset;
          double newRot = (m.rotation + deltaDeg) % 360.0;
          if (newRot < 0) newRot += 360.0;
          m.rotation = newRot;
          m.position = _topLeftPxFromVisualCenter(
            centerPx: newCenter,
            widthPx: itemW,
            heightPx: itemH,
            rotationDeg: newRot,
          );
        } else if (m is ImageLayer) {
          final itemW = m.width * w;
          final itemH = m.height * h;
          final curCenter = _getLayerVisualCenterPx(
            xPx: m.x * w,
            yPx: m.y * h,
            widthPx: itemW,
            heightPx: itemH,
            rotationDeg: m.rotation,
          );
          final offsetFromC = curCenter - groupCenter;
          final rotatedOffset = Offset(
            offsetFromC.dx * cosR - offsetFromC.dy * sinR,
            offsetFromC.dx * sinR + offsetFromC.dy * cosR,
          );
          final newCenter = groupCenter + rotatedOffset;
          double newRot = (m.rotation + deltaDeg) % 360.0;
          if (newRot < 0) newRot += 360.0;
          m.rotation = newRot;
          final tl = _topLeftPxFromVisualCenter(
            centerPx: newCenter,
            widthPx: itemW,
            heightPx: itemH,
            rotationDeg: newRot,
          );
          m.x = tl.dx / w;
          m.y = tl.dy / h;
        } else if (m is ShapeLayer) {
          final itemW = m.width * w;
          final itemH = m.height * h;
          final curCenter = _getLayerVisualCenterPx(
            xPx: m.x * w,
            yPx: m.y * h,
            widthPx: itemW,
            heightPx: itemH,
            rotationDeg: m.rotation,
          );
          final offsetFromC = curCenter - groupCenter;
          final rotatedOffset = Offset(
            offsetFromC.dx * cosR - offsetFromC.dy * sinR,
            offsetFromC.dx * sinR + offsetFromC.dy * cosR,
          );
          final newCenter = groupCenter + rotatedOffset;
          double newRot = (m.rotation + deltaDeg) % 360.0;
          if (newRot < 0) newRot += 360.0;
          m.rotation = newRot;
          final tl = _topLeftPxFromVisualCenter(
            centerPx: newCenter,
            widthPx: itemW,
            heightPx: itemH,
            rotationDeg: newRot,
          );
          m.x = tl.dx / w;
          m.y = tl.dy / h;
        } else if (m is TextLayer) {
          final itemW = m.width * w;
          final itemH = _estimateTextLayerHeightPx(m);
          final curCenter = _getLayerVisualCenterPx(
            xPx: m.x * w,
            yPx: m.y * h,
            widthPx: itemW,
            heightPx: itemH,
            rotationDeg: m.rotation,
          );
          final offsetFromC = curCenter - groupCenter;
          final rotatedOffset = Offset(
            offsetFromC.dx * cosR - offsetFromC.dy * sinR,
            offsetFromC.dx * sinR + offsetFromC.dy * cosR,
          );
          final newCenter = groupCenter + rotatedOffset;
          double newRot = (m.rotation + deltaDeg) % 360.0;
          if (newRot < 0) newRot += 360.0;
          m.rotation = newRot;
          final tl = _topLeftPxFromVisualCenter(
            centerPx: newCenter,
            widthPx: itemW,
            heightPx: itemH,
            rotationDeg: newRot,
          );
          m.x = tl.dx / w;
          m.y = tl.dy / h;
        }
      }
    });
  }

  bool get _isSelectedElementLocked {
    final groupId = _getActiveGroupId();
    if (groupId != null && _getGroupMembers(groupId).length > 1) {
      return _isGroupLocked(groupId);
    }
    final obj = _getCurrentlySelectedLayerObject();
    if (obj is CanvasOverlayItem) return obj.locked;
    if (obj is ImageLayer) return obj.locked;
    if (obj is ShapeLayer) return obj.locked;
    if (obj is TextLayer) return obj.locked;
    return false;
  }

  void _toggleLayerLock(dynamic layerObj) {
    final groupId = _getActiveGroupId();
    if (groupId != null && _getGroupMembers(groupId).length > 1) {
      _toggleGroupLock(groupId);
      return;
    }
    if (layerObj == null) return;
    setState(() {
      bool nowLocked = false;
      if (layerObj is CanvasOverlayItem) {
        layerObj.locked = !layerObj.locked;
        nowLocked = layerObj.locked;
      } else if (layerObj is ImageLayer) {
        layerObj.locked = !layerObj.locked;
        nowLocked = layerObj.locked;
      } else if (layerObj is ShapeLayer) {
        layerObj.locked = !layerObj.locked;
        nowLocked = layerObj.locked;
      } else if (layerObj is TextLayer) {
        layerObj.locked = !layerObj.locked;
        nowLocked = layerObj.locked;
      }
      if (nowLocked) {
        _activeTray = ActiveTrayType.none;
        FocusScope.of(context).unfocus();
      }
    });
    _saveState();
  }

  void _rotateLayerAroundCenter(dynamic layerObj, double newRotationDeg, {bool saveState = false}) {
    if (layerObj == null) return;
    final w = _template.width;
    final h = _template.height;
    double normalizedAngle = newRotationDeg % 360.0;
    if (normalizedAngle < 0) normalizedAngle += 360.0;

    setState(() {
      if (layerObj is CanvasOverlayItem) {
        if (layerObj.locked) return;
        final elemW = layerObj.graphic.isImageOverlay
            ? (w * 0.9 * layerObj.scale)
            : (layerObj.graphic.defaultSize * layerObj.scale);
        final elemH = layerObj.graphic.isImageOverlay ? (elemW * layerObj.aspectRatio) : elemW;
        final centerPx = _getLayerVisualCenterPx(
          xPx: layerObj.position.dx,
          yPx: layerObj.position.dy,
          widthPx: elemW,
          heightPx: elemH,
          rotationDeg: layerObj.rotation,
        );
        layerObj.rotation = normalizedAngle;
        layerObj.position = _topLeftPxFromVisualCenter(
          centerPx: centerPx,
          widthPx: elemW,
          heightPx: elemH,
          rotationDeg: normalizedAngle,
        );
      } else if (layerObj is ImageLayer) {
        if (layerObj.locked) return;
        final elemW = layerObj.width * w;
        final elemH = layerObj.height * h;
        final centerPx = _getLayerVisualCenterPx(
          xPx: layerObj.x * w,
          yPx: layerObj.y * h,
          widthPx: elemW,
          heightPx: elemH,
          rotationDeg: layerObj.rotation,
        );
        layerObj.rotation = normalizedAngle;
        final newTopLeft = _topLeftPxFromVisualCenter(
          centerPx: centerPx,
          widthPx: elemW,
          heightPx: elemH,
          rotationDeg: normalizedAngle,
        );
        layerObj.x = newTopLeft.dx / w;
        layerObj.y = newTopLeft.dy / h;
      } else if (layerObj is ShapeLayer) {
        if (layerObj.locked) return;
        final elemW = layerObj.width * w;
        final elemH = layerObj.height * h;
        final centerPx = _getLayerVisualCenterPx(
          xPx: layerObj.x * w,
          yPx: layerObj.y * h,
          widthPx: elemW,
          heightPx: elemH,
          rotationDeg: layerObj.rotation,
        );
        layerObj.rotation = normalizedAngle;
        final newTopLeft = _topLeftPxFromVisualCenter(
          centerPx: centerPx,
          widthPx: elemW,
          heightPx: elemH,
          rotationDeg: normalizedAngle,
        );
        layerObj.x = newTopLeft.dx / w;
        layerObj.y = newTopLeft.dy / h;
      } else if (layerObj is TextLayer) {
        if (layerObj.locked) return;
        final elemW = layerObj.width * w;
        final elemH = _estimateTextLayerHeightPx(layerObj);
        final centerPx = _getLayerVisualCenterPx(
          xPx: layerObj.x * w,
          yPx: layerObj.y * h,
          widthPx: elemW,
          heightPx: elemH,
          rotationDeg: layerObj.rotation,
        );
        layerObj.rotation = normalizedAngle;
        final newTopLeft = _topLeftPxFromVisualCenter(
          centerPx: centerPx,
          widthPx: elemW,
          heightPx: elemH,
          rotationDeg: normalizedAngle,
        );
        layerObj.x = newTopLeft.dx / w;
        layerObj.y = newTopLeft.dy / h;
      }
    });
    if (saveState) _saveState();
  }

  double _estimateTextLayerHeightPx(TextLayer layer) {
    final w = _template.width.toDouble();
    final maxW = (layer.width * w).clamp(40.0, w * 2.0);
    final displayContent =
        layer.textTransform == 'uppercase' ? layer.content.toUpperCase() : layer.content;
    if (displayContent.trim().isEmpty) {
      return (layer.fontSize * w * layer.lineHeight).clamp(40.0, 400.0);
    }
    final mappedFont = _getFontFamily(layer.fontFamily);
    TextStyle style;
    try {
      style = GoogleFonts.getFont(
        mappedFont,
        fontSize: layer.fontSize * w,
        fontWeight: layer.fontWeight == 'bold' ? FontWeight.w700 : FontWeight.w400,
        fontStyle: layer.fontStyle == 'italic' ? FontStyle.italic : FontStyle.normal,
        letterSpacing: layer.letterSpacing * w,
        height: layer.lineHeight,
      );
    } catch (_) {
      style = TextStyle(
        fontFamily: mappedFont,
        fontSize: layer.fontSize * w,
        fontWeight: layer.fontWeight == 'bold' ? FontWeight.w700 : FontWeight.w400,
        fontStyle: layer.fontStyle == 'italic' ? FontStyle.italic : FontStyle.normal,
        letterSpacing: layer.letterSpacing * w,
        height: layer.lineHeight,
      );
    }
    final tp = TextPainter(
      text: TextSpan(text: displayContent, style: style),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxW);
    return max(tp.height, 36.0);
  }

  void _resizeBoxLayerFromCorner({
    required dynamic layer,
    required double sx,
    required double sy,
    required Offset canvasDelta,
    double minWFrac = 0.06,
    double minHFrac = 0.04,
  }) {
    if (layer == null || layer.locked) return;
    final w = _template.width.toDouble();
    final h = _template.height.toDouble();
    final rotDeg = _getLayerRotationDeg(layer);
    final localDelta = _localToCanvasDelta(canvasDelta, -rotDeg);
    final oldWPx = (layer.width as double) * w;
    final oldHPx = (layer.height as double) * h;
    final centerPx = _getLayerVisualCenterPx(
      xPx: (layer.x as double) * w,
      yPx: (layer.y as double) * h,
      widthPx: oldWPx,
      heightPx: oldHPx,
      rotationDeg: rotDeg,
    );
    final isLine = layer is ShapeLayer && layer.shape == 'line';
    final effectiveMinH = isLine ? 0.002 : minHFrac;
    final newWPx = (oldWPx + 2.0 * sx * localDelta.dx).clamp(minWFrac * w, w * 1.6);
    final newHPx = isLine
        ? (oldHPx + 0.5 * sy * localDelta.dy).clamp(effectiveMinH * h, h * 0.15)
        : (oldHPx + 2.0 * sy * localDelta.dy).clamp(effectiveMinH * h, h * 1.6);
    final newTopLeft = _topLeftPxFromVisualCenter(
      centerPx: centerPx,
      widthPx: newWPx,
      heightPx: newHPx,
      rotationDeg: rotDeg,
    );
    setState(() {
      layer.width = newWPx / w;
      layer.height = newHPx / h;
      layer.x = newTopLeft.dx / w;
      layer.y = newTopLeft.dy / h;
    });
  }

  void _resizeOverlayFromCorner({
    required CanvasOverlayItem item,
    required double sx,
    required double sy,
    required Offset canvasDelta,
  }) {
    if (item.locked) return;
    final w = _template.width.toDouble();
    final localDelta = _localToCanvasDelta(canvasDelta, -item.rotation);
    final oldWPx = item.graphic.isImageOverlay
        ? (w * 0.9 * item.scale)
        : (item.graphic.defaultSize * item.scale);
    final oldHPx = item.graphic.isImageOverlay ? (oldWPx * item.aspectRatio) : oldWPx;
    final centerPx = _getLayerVisualCenterPx(
      xPx: item.position.dx,
      yPx: item.position.dy,
      widthPx: oldWPx,
      heightPx: oldHPx,
      rotationDeg: item.rotation,
    );
    final halfW = oldWPx * 0.5;
    final halfH = oldHPx * 0.5;
    final denom = halfW * halfW + halfH * halfH;
    final scaleFactor = denom > 1.0
        ? (1.0 + (localDelta.dx * sx * halfW + localDelta.dy * sy * halfH) / denom)
        : 1.0;
    final newScale = (item.scale * scaleFactor).clamp(0.08, 5.0);
    final newWPx = item.graphic.isImageOverlay
        ? (w * 0.9 * newScale)
        : (item.graphic.defaultSize * newScale);
    final newHPx = item.graphic.isImageOverlay ? (newWPx * item.aspectRatio) : newWPx;
    final newTopLeft = _topLeftPxFromVisualCenter(
      centerPx: centerPx,
      widthPx: newWPx,
      heightPx: newHPx,
      rotationDeg: item.rotation,
    );
    setState(() {
      item.scale = newScale;
      item.position = newTopLeft;
    });
  }

  void _resizeTextLayerFromCorner({
    required TextLayer layer,
    required SelectedElementType elementType,
    required double sx,
    required double sy,
    required Offset canvasDelta,
  }) {
    if (layer.locked) return;
    final w = _template.width.toDouble();
    final h = _template.height.toDouble();
    final localDelta = _localToCanvasDelta(canvasDelta, -layer.rotation);
    final oldWPx = layer.width * w;
    final oldHPx = _estimateTextLayerHeightPx(layer);
    final centerPx = _getLayerVisualCenterPx(
      xPx: layer.x * w,
      yPx: layer.y * h,
      widthPx: oldWPx,
      heightPx: oldHPx,
      rotationDeg: layer.rotation,
    );
    final newWPx = (oldWPx + 2.0 * sx * localDelta.dx).clamp(w * 0.14, w * 1.35);
    final ratio = oldWPx > 1.0 ? (newWPx / oldWPx) : 1.0;
    final newFontSize = (layer.fontSize * ratio).clamp(0.012, 0.35);
    setState(() {
      layer.width = newWPx / w;
      layer.fontSize = newFontSize;
      if (_textStyles.containsKey(elementType)) {
        _textStyles[elementType]!.size = newFontSize * 1080.0;
      }
      final newHPx = _estimateTextLayerHeightPx(layer);
      final newTopLeft = _topLeftPxFromVisualCenter(
        centerPx: centerPx,
        widthPx: newWPx,
        heightPx: newHPx,
        rotationDeg: layer.rotation,
      );
      layer.x = newTopLeft.dx / w;
      layer.y = newTopLeft.dy / h;
    });
  }

  // Current theme palette background tint (off-white cream default)
  Color _canvasBgTint = const Color(0xFFFAF9F6);

  @override
  void initState() {
    super.initState();
    _template = Template.fromJson(widget.template.toJson());
    WidgetsBinding.instance.addObserver(this);
    _isStartedFromScratch = _template.id == 'new' || _template.id.isEmpty;
    if (_template.title.isNotEmpty) {
      _designTitle = _template.title;
    }
    final layers = _template.textLayers;
    _startingLine = layers.isNotEmpty ? layers[0].content : 'IN LOVING MEMORY';
    _deceasedName = layers.length > 1 ? layers[1].content : 'Olivia Wilson';
    _lifespanDates = layers.length > 2 ? layers[2].content : 'July 14, 1968 - August 09, 2030';
    _messageContent = layers.length > 3
        ? layers[3].content
        : 'May your soul find eternal peace, and may your light continue to shine in our hearts forever.';

    // FIX #6: Build _textStyles from actual DB layer values, not hardcoded defaults
    TextLayerStyle _styleFromLayer(TextLayer l) {
      Color col = Colors.white;
      try {
        final hex = l.color.replaceFirst('#', '');
        col = Color(int.parse('FF$hex', radix: 16));
      } catch (_) {}
      // l.fontSize is a normalized fraction (e.g. 0.074 = 7.4% of canvas width).
      // Convert to a display point size clamped to the slider range (12–64pt).
      // We use a reference canvas width of 1080px for consistency.
      final displaySize = (l.fontSize * 1080).clamp(12.0, 64.0);
      return TextLayerStyle(
        font: l.fontFamily.isNotEmpty ? l.fontFamily : 'Inter',
        color: col,
        size: displaySize,
        bold: l.fontWeight == 'bold',
        italic: l.fontStyle == 'italic',
        underline: l.textDecoration == 'underline',
        uppercase: l.textTransform == 'uppercase',
        letterSpacing: l.letterSpacing,
        lineHeight: l.lineHeight,
        shadow: l.hasShadow,
        align: l.alignment == 'center'
            ? TextAlign.center
            : (l.alignment == 'right' ? TextAlign.right : TextAlign.left),
      );
    }

    _textStyles = {
      SelectedElementType.header: layers.isNotEmpty
          ? _styleFromLayer(layers[0])
          : TextLayerStyle(font: 'Cinzel', color: const Color(0xFF1B2430), size: 18.0, bold: true),
      SelectedElementType.name: layers.length > 1
          ? _styleFromLayer(layers[1])
          : TextLayerStyle(font: 'Great Vibes', color: const Color(0xFF1B2430), size: 38.0, bold: true),
      SelectedElementType.dates: layers.length > 2
          ? _styleFromLayer(layers[2])
          : TextLayerStyle(font: 'Cinzel', color: const Color(0xFF3B4856), size: 16.0),
      SelectedElementType.tribute: layers.length > 3
          ? _styleFromLayer(layers[3])
          : TextLayerStyle(font: 'Inter', color: const Color(0xFF2C353F), size: 14.0, lineHeight: 1.4),
    };

    // FIX #14: Pre-load all Google Fonts used in this template to avoid flicker
    final usedFonts = layers.map((l) => l.fontFamily).toSet();
    for (final fontName in usedFonts) {
      try {
        GoogleFonts.getFont(fontName); // triggers async font load
      } catch (_) {} // not a Google Font — fine
    }

    // Public admin templates start fresh & unlocked; user's Saved Designs preserve saved locks & groups!
    final isSavedUserDesign = ApiService.isUserSavedTemplate(_template);
    if (!isSavedUserDesign) {
      _unlockAllTemplateLayers(clearGroups: true);
    }
    final frameLayer = _template.imageLayers
        .where((l) => l.type == 'frame')
        .cast<ImageLayer?>()
        .firstWhere((_) => true, orElse: () => null);
    _restoreFrameShapeFromLayer(frameLayer);

    // Reopening a locally saved design: restore on-device photo/background/
    // custom-frame paths stored in the layers (never server URLs).
    bool isLocalFilePath(String value) =>
        value.startsWith('/') &&
        !value.startsWith('/uploads/') &&
        !value.startsWith('/flowers/');
    if (isSavedUserDesign) {
      final frameUrl = frameLayer?.url ?? '';
      if (isLocalFilePath(frameUrl)) _localPhotoPath = frameUrl;
      if (_template.background.type == 'image' &&
          isLocalFilePath(_template.background.value)) {
        _localBackgroundPath = _template.background.value;
      }
      final style = frameLayer?.frameStyle ?? '';
      if (style.startsWith('custom:')) {
        final customPath = style.substring('custom:'.length);
        if (isLocalFilePath(customPath)) _customFrameImagePath = customPath;
      }
    }

    // Restore floral stickers from imageLayers back to _overlayItems
    _restoreStickersFromTemplate();
    if (!isSavedUserDesign) {
      _unlockAllTemplateLayers(clearGroups: true);
    }
    
    // Save initial state for undo system (do not count initial load as an ad action)
    _saveState(triggerAdAction: false);
    _initialStateSignature = _buildStateSignature();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _textEditingController.dispose();
    super.dispose();
  }

  void _cleanupEmptyActiveTextLayer() {
    if (_activeTextLayer != null && _activeTextLayer!.content.trim().isEmpty) {
      _template.textLayers.remove(_activeTextLayer);
      // If the latest undo snapshot had this empty text layer, update or pop it so back-navigation stays clean
      if (_history.isNotEmpty && _historyIndex >= 0) {
        _history[_historyIndex] = EditorStateSnapshot(
          templateJson: _template.toJson(),
          overlayItems: _overlayItems.map((item) => item.clone()).toList(),
          frameShapeIndex: _frameShapeIndex,
          customFrameImagePath: _customFrameImagePath,
          localBackgroundPath: _localBackgroundPath,
          localPhotoPath: _localPhotoPath,
        );
      }
    }
    _activeTextLayer = null;
  }

  void _deselectAll() {
    setState(() {
      _cleanupEmptyActiveTextLayer();
      _selectedType = SelectedElementType.none;
      _selectedOverlayId = null;
      _activeTray = ActiveTrayType.none;
    });
    FocusScope.of(context).unfocus();
  }

  void _deleteSelectedElement() {
    final activeGid = _getActiveGroupId();
    if (activeGid != null && _getGroupMembers(activeGid).length > 1) {
      _deleteGroup(activeGid);
      return;
    }
    if (_isSelectedElementLocked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unlock element first before deleting'), duration: Duration(seconds: 1)),
      );
      return;
    }
    setState(() {
      if (_selectedType == SelectedElementType.overlay && _selectedOverlayId != null) {
        _overlayItems.removeWhere((i) => i.id == _selectedOverlayId);
      } else if (_selectedType == SelectedElementType.templateImage && _selectedOverlayId != null) {
        _template.imageLayers.removeWhere((i) => i.id == _selectedOverlayId);
      } else if (_selectedType == SelectedElementType.shape && _selectedOverlayId != null) {
        _template.shapeLayers.removeWhere((i) => i.id == _selectedOverlayId);
      } else if (_selectedType == SelectedElementType.header || 
                 _selectedType == SelectedElementType.name ||
                 _selectedType == SelectedElementType.dates ||
                 _selectedType == SelectedElementType.tribute) {
        
        TextLayer? targetLayer = _activeTextLayer;
        if (targetLayer == null) {
          if (_selectedType == SelectedElementType.header && _template.textLayers.isNotEmpty) targetLayer = _template.textLayers[0];
          else if (_selectedType == SelectedElementType.name && _template.textLayers.length > 1) targetLayer = _template.textLayers[1];
          else if (_selectedType == SelectedElementType.dates && _template.textLayers.length > 2) targetLayer = _template.textLayers[2];
          else if (_selectedType == SelectedElementType.tribute && _template.textLayers.length > 3) targetLayer = _template.textLayers[3];
        }

        if (targetLayer != null) {
           _template.textLayers.remove(targetLayer);
        }

        if (_selectedType == SelectedElementType.header) _startingLine = '';
        if (_selectedType == SelectedElementType.name) _deceasedName = '';
        if (_selectedType == SelectedElementType.dates) _lifespanDates = '';
        if (_selectedType == SelectedElementType.tribute) _messageContent = '';
        
      } else if (_selectedType == SelectedElementType.photo) {
        _localPhotoPath = null;
        _customFrameImagePath = null;
        _template.imageLayers.removeWhere((l) => l.type == 'frame');
        _frameShapeIndex = 0;
      }
      _selectedType = SelectedElementType.none;
      _selectedOverlayId = null;
      _activeTextLayer = null;
      _activeTray = ActiveTrayType.none;
    });
    _saveState();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Element deleted'), duration: Duration(seconds: 1)),
    );
  }

  // Item 11: Rename Design Dialog
  void _showRenameDialog() {
    final c = TextEditingController(text: _designTitle);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Memorial Design', style: TextStyle(fontWeight: FontWeight.w800)),
        content: TextField(
          controller: c,
          decoration: const InputDecoration(
            labelText: 'Design Title',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              setState(() {
                if (c.text.trim().isNotEmpty) {
                  _designTitle = c.text.trim();
                }
              });
              Navigator.pop(ctx);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: _limeAccent,
              foregroundColor: Colors.black,
            ),
            child: const Text('Save', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  // Item 9: Pick Custom Background Tint Color
  // Item 9: Pick Custom Background Tint Color with RGB Sliders
  void _showCustomColorPicker() {
    int r = 255;
    int g = 255;
    int b = 255;
    
    if (_template.background.type == 'color') {
      try {
        final hex = _template.background.value;
        final col = _parseHexColor(hex);
        r = col.red;
        g = col.green;
        b = col.blue;
      } catch (_) {}
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final currentColor = Color.fromARGB(255, r, g, b);
          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Text('Choose Canvas Color', style: TextStyle(fontWeight: FontWeight.w800, color: _darkBlack)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ColorPicker(
                    pickerColor: currentColor,
                    onColorChanged: (color) {
                      setDialogState(() {
                        r = color.red;
                        g = color.green;
                        b = color.blue;
                      });
                    },
                    colorPickerWidth: 300.0,
                    pickerAreaHeightPercent: 0.7,
                    enableAlpha: false,
                    displayThumbColor: true,
                    showLabel: true,
                    paletteType: PaletteType.hsvWithHue,
                    pickerAreaBorderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(2.0),
                      topRight: Radius.circular(2.0),
                    ),
                  ),

                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.bold)),
              ),
              ElevatedButton(
                onPressed: () {
                  final hexColor = '#${r.toRadixString(16).padLeft(2, '0').toUpperCase()}${g.toRadixString(16).padLeft(2, '0').toUpperCase()}${b.toRadixString(16).padLeft(2, '0').toUpperCase()}';
                  _applyBackgroundColor(hexColor);
                  Navigator.pop(ctx);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: _limeAccent,
                  foregroundColor: Colors.black,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: const BorderSide(color: _darkBlack, width: 1.5),
                  ),
                ),
                child: const Text('Apply', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  void _applyBackgroundColor(String hexValue) {
    setState(() {
      _template.background.type = 'color';
      _template.background.value = hexValue;
      if (_template.background.opacity < 0.1) {
        _template.background.opacity = 1.0;
      }
      _localBackgroundPath = null;
      // If the template has a full-canvas background ShapeLayer covering the canvas, update its color too
      for (final shape in _template.shapeLayers) {
        if (shape.width >= 0.9 && shape.height >= 0.9 && shape.x <= 0.05 && shape.y <= 0.05) {
          shape.color = hexValue;
        }
      }
    });
    _saveState();
    _registerElementAction();
  }

  // Toggle tray off when clicking the same option again
  void _toggleTray(ActiveTrayType type) {
    setState(() {
      if (_activeTray == type) {
        if (type == ActiveTrayType.text) {
          _cleanupEmptyActiveTextLayer();
          _selectedType = SelectedElementType.none;
          _selectedOverlayId = null;
          FocusScope.of(context).unfocus();
        }
        _activeTray = ActiveTrayType.none;
      } else {
        // When switching away from Text to any other tab, clean up empty text box & deselect text
        if (type != ActiveTrayType.text) {
          _cleanupEmptyActiveTextLayer();
          if (_selectedType == SelectedElementType.header ||
              _selectedType == SelectedElementType.name ||
              _selectedType == SelectedElementType.dates ||
              _selectedType == SelectedElementType.tribute) {
            _selectedType = SelectedElementType.none;
          }
          FocusScope.of(context).unfocus();
        }
        _activeTray = type;
        if (type == ActiveTrayType.text) {
          // If we open the text tray from the dock and no text is currently selected, create a new text box
          _cleanupEmptyActiveTextLayer();
          _selectedType = SelectedElementType.none;
          _selectedOverlayId = null;
          _messageContent = '';
          _textEditingController.clear();
          _updateActiveTextProperty((l) {}, insertIfMissing: true);
        } else if (type == ActiveTrayType.photo || type == ActiveTrayType.frame) {
          final frame = _ensurePhotoFrameLayer();
          _selectedType = SelectedElementType.photo;
          _selectedOverlayId = frame.id;
        }
      }
    });
  }

  // Add a Flower or Graphic sticker to canvas
  void _addOverlayGraphic(MemorialGraphic g) {
    final w = _template.width;
    final h = _template.height;
    // Fix scaling math: default should be 1.0. 
    // And since it renders at `w * 0.9 * scale`, a default scale of ~0.44 gives ~40% canvas width.
    final defaultScale = g.isImageOverlay ? 0.45 : 1.0;
    
    final topZ = _getNextTopZIndex();
    final newItem = CanvasOverlayItem(
      id: 'item_${DateTime.now().millisecondsSinceEpoch}',
      graphic: g,
      position: g.isImageOverlay
          ? Offset(w * 0.05, h * 0.05)
          : const Offset(80, 80),
      scale: defaultScale,
      rotation: 0.0,
      color: g.defaultColor,
      zIndex: topZ,
    );
    
    setState(() {
      if (_selectedType == SelectedElementType.overlay && _selectedOverlayId != null) {
        // Replace the currently selected flower instead of piling them up
        final existingIndex = _overlayItems.indexWhere((i) => i.id == _selectedOverlayId);
        if (existingIndex != -1) {
          final oldItem = _overlayItems[existingIndex];
          newItem.position = oldItem.position;
          newItem.scale = oldItem.scale;
          newItem.aspectRatio = oldItem.aspectRatio;
          newItem.rotation = oldItem.rotation;
          newItem.zIndex = oldItem.zIndex > 0 ? oldItem.zIndex : topZ;
          _overlayItems[existingIndex] = newItem;
        } else {
          _overlayItems.add(newItem);
        }
      } else {
        _overlayItems.add(newItem);
      }
      
      _selectedType = SelectedElementType.overlay;
      _selectedOverlayId = newItem.id;
      // Change to the new overlay tray (Item 10 -> ActiveTrayType.overlay)
      // We will build this new tray to have the size slider
      _activeTray = ActiveTrayType.overlay;
    });
    _saveState();
    _registerElementAction();
  }

  CanvasOverlayItem? get _currentOverlay {
    if (_selectedOverlayId == null) return null;
    try {
      return _overlayItems.firstWhere((i) => i.id == _selectedOverlayId);
    } catch (_) {
      return null;
    }
  }

  // Pick photo from gallery (pre-resized & compressed on device to protect server memory/CPU)
  Future<void> _pickPhoto() async {
    final picker = ImagePicker();
    final image = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1080,
      maxHeight: 1920,
      imageQuality: 75,
    );
    if (image != null) {
      final persistedPath = await _persistLocalImage(image.path, 'photo');
      if (!mounted) return;
      setState(() {
        _localPhotoPath = persistedPath;
        final frame = _ensurePhotoFrameLayer();
        _selectedType = SelectedElementType.photo;
        _selectedOverlayId = frame.id;
      });
      _saveState();
      _registerElementAction();
    }
  }

  /// Copies a picked image into permanent app storage so a locally saved
  /// design still finds its photo/background after the OS clears the
  /// image-picker cache. Falls back to the original path on any failure.
  Future<String> _persistLocalImage(String sourcePath, String prefix) async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/user_images');
      if (!await dir.exists()) await dir.create(recursive: true);
      final ext = sourcePath.contains('.') ? sourcePath.split('.').last : 'jpg';
      final dest = '${dir.path}/${prefix}_${DateTime.now().millisecondsSinceEpoch}.$ext';
      await File(sourcePath).copy(dest);
      return dest;
    } catch (_) {
      return sourcePath;
    }
  }

  // Item 10: Pick Custom Background Photo from gallery (pre-resized & compressed on device)
  Future<void> _pickBackgroundPhoto() async {
    final picker = ImagePicker();
    final image = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1080,
      maxHeight: 1920,
      imageQuality: 75,
    );
    if (image != null) {
      final persistedPath = await _persistLocalImage(image.path, 'background');
      if (!mounted) return;
      setState(() {
        _localBackgroundPath = persistedPath;
      });
      _saveState();
      _registerElementAction();
    }
  }

  // Item 8: Pick Custom Shape Frame from gallery (preserves PNG alpha OR converts solid-bg shapes to alpha mask!)
  Future<void> _pickCustomFrameImage() async {
    final picker = ImagePicker();
    final image = await picker.pickImage(
      source: ImageSource.gallery,
    );
    if (image != null) {
      final rawMaskPath = await prepareCustomShapeMaskFile(image.path);
      final processedMaskPath = await _persistLocalImage(rawMaskPath, 'frame');
      if (!mounted) return;
      setState(() {
        _customFrameImagePath = processedMaskPath;
        _frameShapeIndex = 5; // Switch to custom shape mask
        final frame = _ensurePhotoFrameLayer();
        frame.maskShape = 'rounded_rect';
        frame.frameStyle = 'custom';
        _selectedType = SelectedElementType.photo;
        _selectedOverlayId = frame.id;
      });
      _saveState();
      _registerElementAction();
    }
  }

  /// Syncs frame shape, sticker overlays, and local background/photo/custom-frame
  /// file paths into both [_template] and [targetTemplate]. User designs are
  /// local-only: picked photos stay on the device and are never uploaded.
  Future<bool> _syncTemplateLayersLocalOnly(Template targetTemplate) async {
    // 1. Sync frame shape on existing frame layer (if any)
    for (final frame in targetTemplate.imageLayers.where((l) => l.type == 'frame')) {
      frame.maskShape = _frameShapeIndex == 0 ? 'circle' : 'rounded_rect';
      if (_frameShapeIndex != 5 || !frame.frameStyle.startsWith('custom:')) {
        frame.frameStyle = _frameStyleFromIndex(_frameShapeIndex);
      }
    }
    for (final frame in _template.imageLayers.where((l) => l.type == 'frame')) {
      frame.maskShape = _frameShapeIndex == 0 ? 'circle' : 'rounded_rect';
      if (_frameShapeIndex != 5 || !frame.frameStyle.startsWith('custom:')) {
        frame.frameStyle = _frameStyleFromIndex(_frameShapeIndex);
      }
    }

    // 2. Sync custom background if picked from local gallery
    if (_localBackgroundPath != null && _localBackgroundPath!.isNotEmpty) {
      final bgPath = _localBackgroundPath!;
      targetTemplate.background.type = 'image';
      targetTemplate.background.value = bgPath;
      _template.background.type = 'image';
      _template.background.value = bgPath;
    }

    // 3. Sync custom portrait photo if picked from local gallery
    if (_localPhotoPath != null && _localPhotoPath!.isNotEmpty) {
      final resolvedPhotoUrl = _localPhotoPath!;
      void applyPhotoUrl(Template t) {
        final frameIndex = t.imageLayers.indexWhere((l) => l.type == 'frame');
        if (frameIndex != -1) {
          t.imageLayers[frameIndex].url = resolvedPhotoUrl;
          t.imageLayers[frameIndex].maskShape = _frameShapeIndex == 0 ? 'circle' : 'rounded_rect';
          if (_frameShapeIndex != 5 || !t.imageLayers[frameIndex].frameStyle.startsWith('custom:')) {
            t.imageLayers[frameIndex].frameStyle = _frameStyleFromIndex(_frameShapeIndex);
          }
        } else {
          t.imageLayers.add(
            ImageLayer(
              id: 'frame_${DateTime.now().millisecondsSinceEpoch}',
              type: 'frame',
              url: resolvedPhotoUrl,
              maskShape: _frameShapeIndex == 0 ? 'circle' : 'rounded_rect',
              frameStyle: _frameStyleFromIndex(_frameShapeIndex),
              x: 0.27,
              y: 0.18,
              width: 0.46,
              height: 0.26,
              rotation: 0.0,
              opacity: 1.0,
              borderWidth: 0.0,
              borderColor: '#000000',
              zIndex: 5,
            ),
          );
        }
      }
      applyPhotoUrl(targetTemplate);
      applyPhotoUrl(_template);
    }

    // 4. Sync custom frame border image if picked from local gallery
    if (_frameShapeIndex == 5 && _customFrameImagePath != null && _customFrameImagePath!.isNotEmpty) {
      final frameUrl = _customFrameImagePath;
      if (frameUrl != null && frameUrl.isNotEmpty) {
        for (final frame in targetTemplate.imageLayers.where((l) => l.type == 'frame')) {
          frame.frameStyle = 'custom:$frameUrl';
        }
        for (final frame in _template.imageLayers.where((l) => l.type == 'frame')) {
          frame.frameStyle = 'custom:$frameUrl';
        }
      }
    }

    // 5. Sync floral sticker overlays while preserving any non-floral uploaded template image layers
    final w = targetTemplate.width.toDouble();
    final h = targetTemplate.height.toDouble();
    final List<ImageLayer> stickerLayers = _overlayItems.map<ImageLayer>((item) {
      final isImage = item.graphic.isImageOverlay;
      final layerW = isImage ? 0.9 * item.scale : (item.graphic.defaultSize * item.scale) / w;
      final layerH = isImage
          ? (0.9 * item.scale * item.aspectRatio * w) / h
          : (item.graphic.defaultSize * item.scale) / h;
      return ImageLayer(
        id: item.id,
        type: 'sticker',
        url: _resolveOverlayStickerUrl(item.graphic.imageFile),
        maskShape: 'none',
        x: item.position.dx / w,
        y: item.position.dy / h,
        width: layerW,
        height: layerH,
        rotation: item.rotation,
        opacity: item.opacity,
        borderWidth: 0.0,
        borderColor: '#000000',
        zIndex: item.zIndex,
        flipHorizontal: item.flipHorizontal,
        flipVertical: item.flipVertical,
        hidden: item.hidden,
        locked: item.locked,
        groupId: item.groupId,
      );
    }).toList();

    targetTemplate.imageLayers.removeWhere(_isFloralOverlayLayer);
    targetTemplate.imageLayers.addAll(stickerLayers);
    _template.imageLayers.removeWhere(_isFloralOverlayLayer);
    _template.imageLayers.addAll(stickerLayers.map((l) => ImageLayer.fromJson(l.toJson())));

    return true;
  }

  // Export & Share full canvas at 3x resolution
  Future<void> _exportAndShare() async {
    if (FirebaseAuth.instance.currentUser == null) {
      _showGuestLoginDialog();
      return;
    }

    _deselectAll();
    await Future.delayed(const Duration(milliseconds: 100));

    setState(() => _isExporting = true);
    try {
      final boundary = _repaintKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;

      final pixelRatio = UserSettingsService.instance.exportQuality == '2160p' ? 3.0 : 2.0;
      final ui.Image image = await boundary.toImage(pixelRatio: pixelRatio);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final buffer = byteData?.buffer.asUint8List();

      if (buffer != null) {
        final dir = await getTemporaryDirectory();
        final filePath = '${dir.path}/memorial_post_${DateTime.now().millisecondsSinceEpoch}.png';
        final file = File(filePath);
        await file.writeAsBytes(buffer);

        await _syncTemplateLayersLocalOnly(_template);

        if (mounted) {
          final savedResult = await Navigator.push<Map<String, dynamic>>(
            context,
            MaterialPageRoute(
              builder: (_) => ExportScreen(
                imagePath: filePath,
                template: _template,
                deceasedName: _deceasedName,
                lifespanDates: _lifespanDates,
                designTitle: _designTitle, // Item 11: Pass editable title
              ),
            ),
          );
          if (savedResult != null && mounted) {
            setState(() {
              if (savedResult['title'] is String && (savedResult['title'] as String).trim().isNotEmpty) {
                _designTitle = (savedResult['title'] as String).trim();
                _template.title = _designTitle;
              }
              if (savedResult['savedToProjects'] == true) {
                _initialStateSignature = _buildStateSignature();
              }
            });
          }
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  void _showGuestLoginDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.darkSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Sign In Required', style: TextStyle(color: Colors.white)),
        content: Text(
          'Guests can explore and edit, but downloading designs requires a Google account.',
          style: TextStyle(color: Colors.white.withOpacity(0.7)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel', style: TextStyle(color: Colors.white.withOpacity(0.6))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: AppTheme.textDark,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
            ),
            onPressed: () async {
              Navigator.pop(context);
              setState(() => _isExporting = true);
              final credential = await AuthService.instance.signInWithGoogle();
              setState(() => _isExporting = false);
              
              if (credential != null) {
                await UserSettingsService.instance.setGuest(false);
                final user = AuthService.instance.currentUser;
                if (user?.displayName != null && user!.displayName!.isNotEmpty) {
                  await UserSettingsService.instance.setName(user.displayName!);
                }
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Signed in! Exporting your design now...'),
                      backgroundColor: Colors.green,
                    ),
                  );
                  _exportAndShare();
                }
              } else {
                if (mounted) {
                  final errMsg = AuthService.instance.lastErrorMessage;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(errMsg != null ? 'Sign in error: $errMsg' : 'Sign in was cancelled or failed.'),
                      backgroundColor: Colors.red[800],
                    ),
                  );
                }
              }
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.g_mobiledata, size: 24),
                const SizedBox(width: 4),
                const Text('Sign In', style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Item 5: Content-Adaptive Dynamic Tray Heights (snug fit, no bottom empty space!)
  double _getTrayHeight(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    switch (_activeTray) {
      case ActiveTrayType.photo:
        return (_photoResizeMode == 1 || _photoResizeMode == 2) ? 168.0 : 136.0;
      case ActiveTrayType.background:
        return 140.0; // Includes Upload Photo + Background Color + Transparency slider
      case ActiveTrayType.frame:
        return _frameShapeIndex == 5 ? 160.0 : 114.0; // Adapt for custom upload button
      case ActiveTrayType.shapes:
        return 184.0; // Shapes picker + color swatches + thickness / Use as Frame
      case ActiveTrayType.templates:
        return 190.0; // Increased height to display portrait template previews cleanly
      case ActiveTrayType.colors:
      case ActiveTrayType.overlay:
        return 135.0; // Compact ~16% height!
      case ActiveTrayType.theme:
        return 175.0; // Item 5: Snug height for 16 swatches + Custom Color button
      case ActiveTrayType.text:
        return 192.0; // Compact tabbed Canva-style typography bar
      case ActiveTrayType.verses:
      case ActiveTrayType.flowers:
      case ActiveTrayType.fonts:
        return h * 0.28; // Standard scrollable list height
      case ActiveTrayType.none:
        return 0.0;
    }
  }

  Future<bool> _saveCurrentDesignToUserAccount(String newTitle) async {
    User? user = AuthService.instance.currentUser;
    if (user == null) {
      final credential = await AuthService.instance.signInWithGoogle();
      if (credential == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Please sign in with Google to save designs to your account.'),
              backgroundColor: Colors.red[800],
            ),
          );
        }
        return false;
      }
      await UserSettingsService.instance.setGuest(false);
      user = AuthService.instance.currentUser;
      if (user?.displayName != null && user!.displayName!.isNotEmpty) {
        await UserSettingsService.instance.setName(user.displayName!);
      }
    }

    if (user == null) return false;

    // Clone template so we can sync stickers & local assets cleanly on-device
    final templateCopy = Template.fromJson(_template.toJson());
    templateCopy.title = newTitle.trim().isNotEmpty ? newTitle.trim() : _designTitle;

    final assetsOk = await _syncTemplateLayersLocalOnly(templateCopy);
    if (!assetsOk) {
      return false;
    }

    final savedTemplate = await LocalDesignsService.instance.saveDesign(templateCopy);
    _template.id = savedTemplate.id;
    _template.title = savedTemplate.title;
    _template.thumbnailUrl = savedTemplate.thumbnailUrl;
    return true;
  }

  Future<bool> _handleBackNavigation() async {
    if (!_hasUnsavedChanges) {
      return true;
    }

    final initialSuggestedName = (_designTitle.trim().isEmpty ||
            _designTitle == 'New Design' ||
            _designTitle == 'Editing Studio')
        ? 'My Memorial Tribute'
        : _designTitle;

    final nameController = TextEditingController(text: initialSuggestedName);
    bool isSaving = false;
    String? errorText;

    final shouldPop = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: const Text(
                'Save Your Design?',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 19,
                  color: _darkBlack,
                  fontFamily: 'Inter',
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Enter a name to save this post as a separate template in your account, or discard your changes.',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: Color(0xFF64748B),
                      height: 1.4,
                      fontFamily: 'Inter',
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: nameController,
                    enabled: !isSaving,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'Template Name',
                      hintText: 'e.g. John Memorial Post',
                      errorText: errorText,
                      filled: true,
                      fillColor: const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: _darkBlack, width: 1.8),
                      ),
                    ),
                  ),
                ],
              ),
              actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.of(dialogCtx).pop(false),
                  child: const Text(
                    'Keep Editing',
                    style: TextStyle(color: Colors.grey, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.of(dialogCtx).pop(true),
                  child: const Text(
                    'Discard',
                    style: TextStyle(color: Color(0xFFEF4444), fontWeight: FontWeight.w700),
                  ),
                ),
                ElevatedButton(
                  onPressed: isSaving
                      ? null
                      : () async {
                          final enteredName = nameController.text.trim();
                          if (enteredName.isEmpty) {
                            setDialogState(() {
                              errorText = 'Please enter a name for your design';
                            });
                            return;
                          }
                          setDialogState(() {
                            isSaving = true;
                            errorText = null;
                          });
                          final saved = await _saveCurrentDesignToUserAccount(enteredName);
                          if (!ctx.mounted) return;
                          if (saved) {
                            setState(() {
                              _designTitle = enteredName;
                              _initialStateSignature = _buildStateSignature();
                            });
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('"$enteredName" saved to My Designs & Projects!'),
                                backgroundColor: Colors.green[800],
                              ),
                            );
                            Navigator.of(dialogCtx).pop(true);
                          } else {
                            setDialogState(() {
                              isSaving = false;
                              errorText = 'Failed to save. Please check connection & sign-in.';
                            });
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _limeAccent,
                    foregroundColor: Colors.black,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: _darkBlack, width: 1.5),
                    ),
                  ),
                  child: isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                        )
                      : const Text(
                          'Save',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                ),
              ],
            );
          },
        );
      },
    );

    return shouldPop ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: _handleBackNavigation,
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F4F6),
        resizeToAvoidBottomInset: false,
        body: SafeArea(
        bottom: false, // FIX #11: handle bottom inset manually on the dock
        child: Column(
          children: [
            _buildTopStudioHeader(),
            
            // ADVANCED SECONDARY TOOLBAR
            if ((_selectedType != SelectedElementType.none ||
                    _activeTray == ActiveTrayType.background ||
                    _activeTray == ActiveTrayType.theme) &&
                !_isLayersPanelOpen)
              _buildSecondaryToolbar(),
            
            // TOP CANVAS WORKSPACE
            Expanded(
              child: GestureDetector(
                onTap: _deselectAll,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeInOutCubicEmphasized,
                  // FIX #4: _canvasBgTint belongs on the workspace area, not the canvas itself
                  color: _canvasBgTint,
                  padding: EdgeInsets.symmetric(
                    horizontal: _activeTray != ActiveTrayType.none ? 8 : 10,
                    vertical: _activeTray != ActiveTrayType.none ? 6 : 14,
                  ),
                  alignment: Alignment.center,
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: SizedBox(
                      width: _template.width.toDouble(),
                      height: _template.height.toDouble(),
                      child: _buildFullCanvasWorkspace(),
                    ),
                  ),
                ),
              ),
            ),
            
            // DYNAMIC LAYERS PANEL OR STANDARD DOCK
            if (_isLayersPanelOpen)
              SizedBox(
                // Ensure exactly 45% of screen height
                height: MediaQuery.of(context).size.height * 0.45,
                child: _buildLayersPanel(),
              )
            else ...[
              // DYNAMIC CONTENT-ADAPTIVE TRAY OR STANDARD DOCK
              if (_activeTray != ActiveTrayType.none) _buildActiveTrayPanel(),
              Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).padding.bottom,
                ),
                child: _buildMainStudioDock(),
              ),
            ],
          ],
        ),
      ),
    ),
    );
  }

  // TOP STUDIO NAVBAR (Crisp Light Theme + Item 1 Delete + Item 11 Rename)
  Widget _buildTopStudioHeader() {
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, color: _darkBlack, size: 18),
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.all(8),
                  onPressed: () => Navigator.maybePop(context),
                ),
                const SizedBox(width: 4),
                // Item 11: Tappable Design Title with Pencil Rename Icon
                Flexible(
                  child: InkWell(
                    onTap: _showRenameDialog,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              _designTitle,
                              style: const TextStyle(
                                color: _darkBlack,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                fontFamily: 'Inter',
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.edit_outlined, color: _darkBlack, size: 16),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Quick Lock/Unlock & Delete buttons when an element is selected
              if (_selectedType != SelectedElementType.none) ...[
                IconButton(
                  icon: Icon(
                    _isSelectedElementLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                    color: _isSelectedElementLocked ? const Color(0xFFD97706) : const Color(0xFF1E293B),
                    size: 20,
                  ),
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                  tooltip: _isSelectedElementLocked ? 'Unlock Selected Element' : 'Lock Selected Element',
                  onPressed: () => _toggleLayerLock(_getCurrentlySelectedLayerObject()),
                ),
                if (!_isSelectedElementLocked)
                  IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFEF4444), size: 22),
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    tooltip: 'Delete Selected Element',
                    onPressed: _deleteSelectedElement,
                  ),
              ],
              IconButton(
                icon: Icon(Icons.undo_rounded, color: _historyIndex > 0 ? const Color(0xFF1E293B) : const Color(0xFFCBD5E1), size: 20),
                constraints: const BoxConstraints(),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                onPressed: _historyIndex > 0 ? _undo : null,
              ),
              IconButton(
                icon: Icon(Icons.redo_rounded, color: _historyIndex < _history.length - 1 ? const Color(0xFF1E293B) : const Color(0xFFCBD5E1), size: 20),
                constraints: const BoxConstraints(),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                onPressed: _historyIndex < _history.length - 1 ? _redo : null,
              ),
              const SizedBox(width: 4),
              ElevatedButton.icon(
                onPressed: _isExporting ? null : _exportAndShare,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _limeAccent, // Vibrant Lime Green Accent
                  foregroundColor: Colors.black, // Crisp Black Text
                  elevation: 0,
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: const BorderSide(color: _darkBlack, width: 1.5),
                  ),
                ),
                icon: _isExporting
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                      )
                    : const Icon(Icons.ios_share_rounded, size: 16),
                label: const Text(
                  'Share',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // FIX #4 + #12: Canvas is transparent — background comes from _buildTemplateBackground.
  // Double FittedBox removed — outer build() already sizes and scales via FittedBox+SizedBox.
  Widget _buildFullCanvasWorkspace() {
    final renderWidth = _template.width;
    final renderHeight = _template.height;

    return RepaintBoundary(
      key: _repaintKey,
      child: Container(
        // No explicit width/height: parent SizedBox(1080,1920) + outer FittedBox handles sizing
        decoration: BoxDecoration(
          color: Colors.transparent,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.18),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        clipBehavior: Clip.hardEdge,
        child: Stack(
          children: [
            Positioned.fill(child: _buildTemplateBackground()),
            ..._buildSortedLayers(),
            if (_showCenterGuideX && !_isExporting)
              Positioned(
                left: renderWidth / 2 - 1,
                top: 0,
                bottom: 0,
                width: 2,
                child: IgnorePointer(
                  child: Container(color: _limeAccent.withOpacity(0.9)),
                ),
              ),
            if (_showCenterGuideY && !_isExporting)
              Positioned(
                top: renderHeight / 2 - 1,
                left: 0,
                right: 0,
                height: 2,
                child: IgnorePointer(
                  child: Container(color: _limeAccent.withOpacity(0.9)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildSortedLayers() {
    final allLayers = <Map<String, dynamic>>[];
    for (var layer in _template.imageLayers.where((l) => !_isFloralOverlayLayer(l))) {
      if (!layer.hidden) {
        allLayers.add({
          'zIndex': layer.zIndex,
          'widget': _buildImageLayer(layer),
        });
      }
    }
    for (var layer in _template.shapeLayers) {
      if (!layer.hidden) {
        allLayers.add({
          'zIndex': layer.zIndex,
          'widget': _buildShapeLayer(layer),
        });
      }
    }
    for (var layer in _template.textLayers) {
      if (!layer.hidden) {
        allLayers.add({
          'zIndex': layer.zIndex,
          'widget': _buildSelectableText(layer: layer),
        });
      }
    }
    for (var layer in _overlayItems) {
      if (!layer.hidden) {
        allLayers.add({
          'zIndex': layer.zIndex,
          'widget': _buildSingleOverlayWidget(layer),
        });
      }
    }
    
    allLayers.sort((a, b) => (a['zIndex'] as int).compareTo(b['zIndex'] as int));
    final widgets = allLayers.map((e) => e['widget'] as Widget).toList();

    if (!_isExporting && _selectedType != SelectedElementType.none) {
      widgets.add(_buildActiveSelectionControlsOverlay());
    }

    return widgets;
  }

  // Item 10: Supports both template background and user-uploaded custom background photo
  Color _parseHexColor(String hexString) {
    try {
      final buffer = StringBuffer();
      if (hexString.length == 6 || hexString.length == 7) buffer.write('ff');
      buffer.write(hexString.replaceFirst('#', ''));
      return Color(int.parse(buffer.toString(), radix: 16));
    } catch (e) {
      return Colors.black;
    }
  }

  // ROUTE IMAGE LAYERS: portrait frames go to _buildSelectablePhoto, stickers are rendered directly
  Widget _buildImageLayer(ImageLayer layer) {
    if (layer.type == 'frame') {
      return _buildSelectablePhoto(layer: layer);
    }
    // Sticker: resolve URL and render a positioned image
    final w = _template.width;
    final h = _template.height;
    final resolvedUrl = ApiService.resolveImageUrl(layer.url);

    Widget imageWidget;
    if (resolvedUrl.startsWith('data:image/')) {
      // Data URI: decode from base64 after the comma
      try {
        final base64Str = resolvedUrl.split(',').last;
        final bytes = base64Decode(base64Str);
        imageWidget = Image.memory(
          bytes,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          color: layer.mixBlendMode == 'multiply' ? Colors.black.withOpacity(0.0) : null,
          colorBlendMode: layer.mixBlendMode == 'multiply' ? BlendMode.multiply : null,
        );
      } catch (_) {
        imageWidget = const SizedBox.shrink();
      }
    } else if (resolvedUrl.startsWith('assets/')) {
      imageWidget = Image.asset(
        resolvedUrl,
        fit: BoxFit.fill,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    } else if (resolvedUrl.contains('/flowers/')) {
      final flowerFileName = resolvedUrl.split('/flowers/').last.split('?').first;
      imageWidget = Image.asset(
        'assets/flowers/$flowerFileName',
        fit: BoxFit.fill,
        errorBuilder: (_, __, ___) => CachedNetworkImage(
          imageUrl: resolvedUrl,
          fit: BoxFit.fill,
          placeholder: (_, __) => const Center(
            child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
          ),
          errorWidget: (_, __, ___) => const SizedBox.shrink(),
        ),
      );
    } else if (resolvedUrl.startsWith('http')) {
      imageWidget = CachedNetworkImage(
        imageUrl: resolvedUrl,
        fit: BoxFit.fill, // Match web dashboard's objectFit: 'fill' to preserve layout
        placeholder: (_, __) => const Center(
          child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
        ),
        errorWidget: (_, __, ___) => const SizedBox.shrink(),
      );
    } else {
      imageWidget = const SizedBox.shrink();
    }

    imageWidget = Opacity(
      opacity: layer.opacity,
      child: Transform.scale(
        scaleX: layer.flipHorizontal ? -1.0 : 1.0,
        scaleY: layer.flipVertical ? -1.0 : 1.0,
        child: imageWidget,
      ),
    );

    final isSelectedAny =
        _selectedType == SelectedElementType.templateImage && _selectedOverlayId == layer.id && !_isExporting;
    final isGrouped = layer.groupId != null && _getGroupMembers(layer.groupId!).length > 1;
    final borderColor = layer.locked ? const Color(0xFFF59E0B) : _limeAccent;

    Widget interactiveChild = GestureDetector(
      onTap: () {
        setState(() {
          _cleanupEmptyActiveTextLayer();
          if (_selectedType == SelectedElementType.templateImage && _selectedOverlayId == layer.id) {
            _selectedType = SelectedElementType.none;
            _selectedOverlayId = null;
            _activeTray = ActiveTrayType.none;
          } else {
            _selectedType = SelectedElementType.templateImage;
            _selectedOverlayId = layer.id;
            if (layer.locked) _activeTray = ActiveTrayType.none;
          }
        });
      },
      onScaleStart: (details) {
        if (_selectedType != SelectedElementType.templateImage || _selectedOverlayId != layer.id) {
          setState(() {
            _cleanupEmptyActiveTextLayer();
            _selectedType = SelectedElementType.templateImage;
            _selectedOverlayId = layer.id;
            if (layer.locked) _activeTray = ActiveTrayType.none;
          });
        }
        _handleScaleStart(layer, details);
      },
      onScaleUpdate: (details) {
        _handleScaleUpdate(layer, details, w, h);
      },
      onScaleEnd: (details) {
        _handleScaleEnd(layer, details);
      },
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          imageWidget,
          if (isSelectedAny && !isGrouped)
            IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: borderColor, width: 3.0),
                  borderRadius: BorderRadius.circular(8),
                  color: borderColor.withOpacity(0.10),
                ),
              ),
            ),
        ],
      ),
    );

    if (layer.rotation != 0) {
      interactiveChild = Transform(
        alignment: Alignment.topLeft,
        transform: Matrix4.rotationZ(layer.rotation * (pi / 180.0)),
        child: interactiveChild,
      );
    }

    return Positioned(
      left: layer.x * w,
      top: layer.y * h,
      width: layer.width * w,
      height: layer.height * h,
      child: interactiveChild,
    );
  }

  Widget _buildShapeLayer(ShapeLayer layer) {
    final w = _template.width;
    final h = _template.height;
    final widthPx = layer.width * w;
    final heightPx = layer.height * h;

    final colorStr = layer.color.trim();
    Gradient? gradient;
    Color? solidColor;

    if (colorStr.startsWith('linear-gradient')) {
      final match = RegExp(r'linear-gradient\((\d+)deg,\s*(#[0-9a-fA-F]{6}),\s*(#[0-9a-fA-F]{6}|transparent)\)')
          .firstMatch(colorStr);
      final angle = match != null ? double.tryParse(match.group(1)!) ?? 135 : 135;
      final c1 = match != null ? _parseHexColor(match.group(2)!) : Colors.grey;
      final c2Str = match?.group(3) ?? 'transparent';
      final c2 = c2Str == 'transparent' ? Colors.transparent : _parseHexColor(c2Str);
      final rad = angle * (pi / 180);
      gradient = LinearGradient(
        begin: Alignment(sin(rad), -cos(rad)),
        end: Alignment(-sin(rad), cos(rad)),
        colors: [c1, c2],
      );
    } else {
      solidColor = _parseHexColor(colorStr);
    }

    final isSelectedAny =
        _selectedType == SelectedElementType.shape && _selectedOverlayId == layer.id && !_isExporting;
    final isGrouped = layer.groupId != null && _getGroupMembers(layer.groupId!).length > 1;
    final selBorderColor = layer.locked ? const Color(0xFFF59E0B) : _limeAccent;
    final strokeW = layer.borderWidth > 0 ? layer.borderWidth * widthPx : 0.0;
    final strokeCol = layer.borderWidth > 0 ? _parseHexColor(layer.borderColor) : Colors.transparent;
    final shapeRadius = layer.shape == 'rounded-rectangle' ? 24.0 : 0.0;

    final hitPadY = heightPx < 64.0 ? (64.0 - heightPx) / 2.0 : 0.0;
    final rad = layer.rotation * (pi / 180.0);

    Widget shapeVisual = Opacity(
      opacity: layer.opacity.clamp(0.0, 1.0),
      child: SizedBox(
        width: widthPx,
        height: heightPx,
        child: CustomPaint(
          painter: MemorialShapePainter(
            shape: layer.shape,
            fillColor: solidColor,
            gradient: gradient,
            borderColor: strokeCol,
            borderWidth: strokeW,
            borderRadius: shapeRadius,
          ),
        ),
      ),
    );

    Widget interactiveChild = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        setState(() {
          _cleanupEmptyActiveTextLayer();
          if (_selectedType == SelectedElementType.shape && _selectedOverlayId == layer.id) {
            _selectedType = SelectedElementType.none;
            _selectedOverlayId = null;
            if (_activeTray == ActiveTrayType.shapes) _activeTray = ActiveTrayType.none;
          } else {
            _selectedType = SelectedElementType.shape;
            _selectedOverlayId = layer.id;
            _activeTray = layer.locked ? ActiveTrayType.none : ActiveTrayType.shapes;
          }
        });
      },
      onScaleStart: (details) {
        if (_selectedType != SelectedElementType.shape || _selectedOverlayId != layer.id) {
          setState(() {
            _cleanupEmptyActiveTextLayer();
            _selectedType = SelectedElementType.shape;
            _selectedOverlayId = layer.id;
            if (layer.locked) _activeTray = ActiveTrayType.none;
          });
        }
        _handleScaleStart(layer, details);
      },
      onScaleUpdate: (details) {
        _handleScaleUpdate(layer, details, w, h);
      },
      onScaleEnd: (details) {
        _handleScaleEnd(layer, details);
      },
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          shapeVisual,
          if (isSelectedAny && !isGrouped)
            IgnorePointer(
              child: Container(
                width: widthPx,
                height: max(heightPx, 20.0),
                decoration: BoxDecoration(
                  border: Border.all(color: selBorderColor, width: 3.0),
                  borderRadius: BorderRadius.circular(8),
                  color: selBorderColor.withOpacity(0.10),
                ),
              ),
            ),
        ],
      ),
    );

    if (layer.rotation != 0) {
      interactiveChild = Transform(
        alignment: Alignment.topLeft,
        transform: Matrix4.rotationZ(rad),
        child: interactiveChild,
      );
    }

    return Positioned(
      left: layer.x * w + hitPadY * sin(rad),
      top: layer.y * h - hitPadY * cos(rad),
      width: widthPx,
      height: heightPx + 2.0 * hitPadY,
      child: interactiveChild,
    );
  }


  Widget _buildTemplateBackground() {
    final bgOpacity = _template.background.opacity.clamp(0.0, 1.0);
    Widget bgChild = const SizedBox.shrink();

    if (_localBackgroundPath != null) {
      bgChild = Image.file(
        File(_localBackgroundPath!),
        key: ValueKey('local_bg_$_localBackgroundPath'),
        gaplessPlayback: true,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    } else {
      final bg = _template.background;
      if (bg.type == 'color' && bg.value.isNotEmpty) {
        bgChild = Container(color: _parseHexColor(bg.value));
      } else {
        final bgValue = ApiService.resolveImageUrl(bg.value);
        if (bgValue.isNotEmpty) {
          if (bgValue.startsWith('data:image/')) {
            try {
              final bytes = base64Decode(bgValue.split(',').last);
              bgChild = Image.memory(
                bytes,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              );
            } catch (_) {}
          } else if (bgValue.startsWith('assets/')) {
            bgChild = Image.asset(
              bgValue,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            );
          } else if (bgValue.startsWith('http')) {
            bgChild = CachedNetworkImage(
              imageUrl: bgValue,
              fit: BoxFit.cover,
              placeholder: (_, __) => Container(color: const Color(0xFFF1F5F9)),
              errorWidget: (_, __, ___) => const SizedBox.shrink(),
            );
          }
        }
      }
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        Container(color: Colors.white),
        bgOpacity < 0.999
            ? Opacity(
                opacity: bgOpacity,
                child: bgChild,
              )
            : bgChild,
      ],
    );
  }

  // Helper to map standard web fonts to Google Fonts available in Flutter
  String _getFontFamily(String originalFont) {
    final lower = originalFont.toLowerCase();
    if (lower.contains('georgia')) return 'Lora';
    if (lower.contains('times new roman') || lower.contains('times')) return 'Merriweather';
    if (lower.contains('arial') || lower.contains('helvetica')) return 'Inter';
    if (lower.contains('courier')) return 'Space Mono';
    if (lower.contains('brush script') || lower.contains('cursive')) return 'Dancing Script';
    return originalFont; // Try the original string if no mapping found
  }

  // SELECTABLE TEXT WIDGET WITH LIME GREEN / AMBER LOCKED BOUNDING BOX
  Widget _buildSelectableText({required TextLayer layer}) {
    final isSelectedAny = _activeTextLayer?.id == layer.id && !_isExporting;
    final isGrouped = layer.groupId != null && _getGroupMembers(layer.groupId!).length > 1;
    final selBorderColor = layer.locked ? const Color(0xFFF59E0B) : _limeAccent;
    final w = _template.width;
    final h = _template.height;

    final displayContent = layer.textTransform == 'uppercase' ? layer.content.toUpperCase() : layer.content;
    final align = layer.alignment == 'center' ? TextAlign.center : (layer.alignment == 'right' ? TextAlign.right : TextAlign.left);
    
    final mappedFont = _getFontFamily(layer.fontFamily);

    TextStyle getBaseStyle() {
      try {
        final style = GoogleFonts.getFont(
          mappedFont,
          fontSize: layer.fontSize * w,
          fontWeight: layer.fontWeight == 'bold' ? FontWeight.w700 : FontWeight.w400,
          fontStyle: layer.fontStyle == 'italic' ? FontStyle.italic : FontStyle.normal,
          decoration: layer.textDecoration == 'underline' ? TextDecoration.underline : TextDecoration.none,
          decorationColor: _parseHexColor(layer.color),
          color: _parseHexColor(layer.color),
          letterSpacing: layer.letterSpacing * w,
          height: layer.lineHeight,
          shadows: layer.hasShadow
              ? [Shadow(
                  color: _parseHexColor(layer.shadowColor),
                  blurRadius: layer.shadowBlur * w,
                  offset: Offset(layer.shadowOffsetX * w, layer.shadowOffsetY * h),
                )]
              : null,
        );
        return style;
      } catch (_) {
        // Not a Google Font — fall back to system font with the requested family name
        return TextStyle(
          fontFamily: mappedFont,
          fontSize: layer.fontSize * w,
          fontWeight: layer.fontWeight == 'bold' ? FontWeight.w700 : FontWeight.w400,
          fontStyle: layer.fontStyle == 'italic' ? FontStyle.italic : FontStyle.normal,
          decoration: layer.textDecoration == 'underline' ? TextDecoration.underline : TextDecoration.none,
          decorationColor: _parseHexColor(layer.color),
          color: _parseHexColor(layer.color),
          letterSpacing: layer.letterSpacing * w,
          height: layer.lineHeight,
          shadows: layer.hasShadow
              ? [Shadow(
                  color: _parseHexColor(layer.shadowColor),
                  blurRadius: layer.shadowBlur * w,
                  offset: Offset(layer.shadowOffsetX * w, layer.shadowOffsetY * h),
                )]
              : null,
        );
      }
    }

    // Build content widget — support curved text, outline, plain
    Widget buildTextContent({bool forOutline = false}) {
      final style = forOutline
          ? getBaseStyle().copyWith(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = layer.outlineWidth * w * 2
                ..color = _parseHexColor(layer.outlineColor),
              color: null,
            )
          : getBaseStyle();

      if (layer.curveIntensity != 0.0) {
        double radius = 15000 / (layer.curveIntensity.abs() < 1 ? 1 : layer.curveIntensity.abs());
        return ArcText(
          radius: radius,
          text: displayContent,
          textStyle: style,
          startAngle: -3.14159 / 2,
          startAngleAlignment: StartAngleAlignment.center,
          placement: layer.curveIntensity > 0 ? Placement.outside : Placement.inside,
          direction: layer.curveIntensity > 0 ? Direction.clockwise : Direction.counterClockwise,
        );
      }
      return Text(displayContent, style: style, textAlign: align, softWrap: true);
    }

    // Stack outline stroke behind fill text if outline is set
    Widget contentWidget;
    if (layer.outlineWidth > 0) {
      contentWidget = Stack(children: [buildTextContent(forOutline: true), buildTextContent()]);
    } else {
      contentWidget = buildTextContent();
    }

    // Wrap with background color if set
    Widget innerChild = contentWidget;
    if (layer.textBackgroundColor.isNotEmpty) {
      try {
        final bgColor = _parseHexColor(layer.textBackgroundColor);
        innerChild = Container(
          color: bgColor.withOpacity(0.85),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: contentWidget,
        );
      } catch (_) {}
    }

    // Wrap with Opacity, Flip Transformations, and full-width constraint so alignment never shifts when selected
    innerChild = SizedBox(
      width: double.infinity,
      child: Opacity(
        opacity: layer.opacity,
        child: Transform.scale(
          scaleX: layer.flipHorizontal ? -1.0 : 1.0,
          scaleY: layer.flipVertical ? -1.0 : 1.0,
          child: innerChild,
        ),
      ),
    );

    // elementType mapping by layer index position
    final layerIndex = _template.textLayers.indexOf(layer);
    final elementType = layerIndex == 0
        ? SelectedElementType.header
        : layerIndex == 1
            ? SelectedElementType.name
            : layerIndex == 2
                ? SelectedElementType.dates
                : SelectedElementType.tribute;

    Widget interactiveChild = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        setState(() {
          if (_activeTextLayer?.id == layer.id) {
            _cleanupEmptyActiveTextLayer();
            _selectedType = SelectedElementType.none;
            _activeTextLayer = null;
            _activeTray = ActiveTrayType.none;
          } else {
            _cleanupEmptyActiveTextLayer();
            _activeTextLayer = layer;
            _selectedType = elementType;
            _selectedOverlayId = null;
            if (layer.locked) {
              _activeTray = ActiveTrayType.none;
              FocusScope.of(context).unfocus();
            } else {
              _openIntegratedTextTrayFor(elementType);
            }
          }
        });
      },
      onScaleStart: (details) {
        if (_activeTextLayer?.id != layer.id) {
          setState(() {
            _cleanupEmptyActiveTextLayer();
            _activeTextLayer = layer;
            _selectedType = elementType;
            _selectedOverlayId = null;
            if (layer.locked) {
              _activeTray = ActiveTrayType.none;
            }
          });
        }
        _handleScaleStart(layer, details);
      },
      onScaleUpdate: (details) {
        _handleScaleUpdate(layer, details, w, h);
      },
      onScaleEnd: (details) {
        _handleScaleEnd(layer, details);
      },
      child: (isSelectedAny && !isGrouped)
          ? Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: -12,
                  top: -6,
                  right: -12,
                  bottom: -6,
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: selBorderColor, width: 2.8),
                        borderRadius: BorderRadius.circular(6),
                        color: selBorderColor.withOpacity(0.14),
                      ),
                    ),
                  ),
                ),
                innerChild,
              ],
            )
          : innerChild,
    );

    if (layer.rotation != 0) {
      interactiveChild = Transform(
        alignment: Alignment.topLeft,
        transform: Matrix4.rotationZ(layer.rotation * (pi / 180.0)),
        child: interactiveChild,
      );
    }

    return Positioned(
      left: layer.x * w,
      top: layer.y * h,
      width: layer.width * w,
      // No fixed height — web uses overflow:visible; canvas Clip.hardEdge handles boundary
      child: interactiveChild,
    );
  }

  // PHOTO LAYER AT TEMPLATE Z-INDEX WITH DIRECT INTERACTION
  Widget _buildSelectablePhoto({required ImageLayer layer}) {
    final w = _template.width;
    final h = _template.height;
    final effectiveShapeIndex = _frameShapeIndex;

    Widget photoInner = _buildPhotoContent(layer);
    if (layer.flipHorizontal || layer.flipVertical) {
      photoInner = Transform.scale(
        scaleX: layer.flipHorizontal ? -1.0 : 1.0,
        scaleY: layer.flipVertical ? -1.0 : 1.0,
        child: photoInner,
      );
    }

    Widget maskedContent;
    if (effectiveShapeIndex == 5 && _customFrameImagePath != null) {
      maskedContent = SilhouetteMask(
        content: SizedBox.expand(child: photoInner),
        mask: Image.file(
          File(_customFrameImagePath!),
          key: ValueKey('custom_frame_$_customFrameImagePath'),
          gaplessPlayback: true,
          fit: BoxFit.fill,
          errorBuilder: (_, __, ___) => Container(color: Colors.black),
        ),
      );
    } else if (effectiveShapeIndex == 5 && layer.frameStyle.startsWith('custom:')) {
      final customUrl = ApiService.resolveImageUrl(
        layer.frameStyle.substring(layer.frameStyle.indexOf(':') + 1),
      );
      maskedContent = SilhouetteMask(
        content: SizedBox.expand(child: photoInner),
        mask: CachedNetworkImage(
          imageUrl: customUrl,
          fit: BoxFit.fill,
          placeholder: (_, __) => Container(color: Colors.black),
          errorWidget: (_, __, ___) => Container(color: Colors.black),
        ),
      );
    } else {
      final clipperShape = _clipperShapeFromFrameIndex(effectiveShapeIndex);
      maskedContent = ClipPath(
        clipper: MemorialShapeClipper(
          shape: clipperShape,
          borderRadius: effectiveShapeIndex == 2 ? 24.0 : _customBorderRadius,
        ),
        child: SizedBox.expand(child: photoInner),
      );
    }

    if (layer.opacity < 0.999) {
      maskedContent = Opacity(
        opacity: layer.opacity.clamp(0.0, 1.0),
        child: maskedContent,
      );
    }

    final isSelected = _selectedType == SelectedElementType.photo && !_isExporting;
    final isGrouped = layer.groupId != null && _getGroupMembers(layer.groupId!).length > 1;
    final borderColor = layer.locked ? const Color(0xFFF59E0B) : _limeAccent;
    final outlineShape = effectiveShapeIndex == 5
        ? 'rounded-rectangle'
        : _clipperShapeFromFrameIndex(effectiveShapeIndex);

    Widget interactiveChild = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        setState(() {
          _cleanupEmptyActiveTextLayer();
          if (_selectedType == SelectedElementType.photo) {
            _selectedType = SelectedElementType.none;
            _selectedOverlayId = null;
            _activeTray = ActiveTrayType.none;
          } else {
            _selectedType = SelectedElementType.photo;
            _selectedOverlayId = layer.id;
            _activeTray = layer.locked ? ActiveTrayType.none : ActiveTrayType.photo;
          }
        });
      },
      onScaleStart: (details) {
        if (_selectedType != SelectedElementType.photo || _selectedOverlayId != layer.id) {
          setState(() {
            _cleanupEmptyActiveTextLayer();
            _selectedType = SelectedElementType.photo;
            _selectedOverlayId = layer.id;
            if (layer.locked) _activeTray = ActiveTrayType.none;
          });
        }
        _handleScaleStart(layer, details);
      },
      onScaleUpdate: (details) {
        _handleScaleUpdate(layer, details, w, h);
      },
      onScaleEnd: (details) {
        _handleScaleEnd(layer, details);
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          maskedContent,
          if (isSelected && !isGrouped)
            IgnorePointer(
              child: CustomPaint(
                painter: MemorialShapePainter(
                  shape: outlineShape,
                  fillColor: borderColor.withOpacity(0.10),
                  borderColor: borderColor,
                  borderWidth: 3.5,
                  borderRadius: 24.0,
                ),
              ),
            ),
        ],
      ),
    );

    if (layer.rotation != 0) {
      interactiveChild = Transform(
        alignment: Alignment.topLeft,
        transform: Matrix4.rotationZ(layer.rotation * (pi / 180.0)),
        child: interactiveChild,
      );
    }

    return Positioned(
      key: ValueKey('photo_layer_${layer.id}'),
      left: layer.x * w,
      top: layer.y * h,
      width: layer.width * w,
      height: layer.height * h,
      child: interactiveChild,
    );
  }

  Widget _buildPhotoContent(ImageLayer layer) {
    if (_localPhotoPath != null) {
      return Image.file(
        File(_localPhotoPath!),
        key: ValueKey('local_photo_$_localPhotoPath'),
        gaplessPlayback: true,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _buildPortraitPlaceholder(),
      );
    }
    
    // Check if the template has a remote URL for the frame
    final resolvedUrl = ApiService.resolveImageUrl(layer.url);
    if (resolvedUrl.isNotEmpty) {
      if (resolvedUrl.startsWith('data:image/')) {
        try {
          final bytes = base64Decode(resolvedUrl.split(',').last);
          return Image.memory(
            bytes,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _buildPortraitPlaceholder(),
          );
        } catch (_) {
          return _buildPortraitPlaceholder();
        }
      }
      if (resolvedUrl.startsWith('assets/')) {
        return Image.asset(
          resolvedUrl,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _buildPortraitPlaceholder(),
        );
      }
      return CachedNetworkImage(
        imageUrl: resolvedUrl,
        fit: BoxFit.cover,
        placeholder: (_, __) => _buildPortraitPlaceholder(),
        errorWidget: (_, __, ___) => _buildPortraitPlaceholder(),
      );
    }
    
    return _buildPortraitPlaceholder();
  }

  // Item 4: Generous interior padding & centered text so it never clips any shape edge!
  Widget _buildPortraitPlaceholder() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2C353F), Color(0xFF1E242B)],
        ),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.person_rounded,
            size: 52,
            color: AppTheme.goldAccent.withOpacity(0.85),
          ),
          const SizedBox(height: 6),
          const Text(
            'Tap to\nUpload',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              height: 1.25,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  // DRAGGABLE FLORAL IMAGE OVERLAYS (or legacy icon overlays)
  Widget _buildSingleOverlayWidget(CanvasOverlayItem item) {
    final isSelectedAny = _selectedType == SelectedElementType.overlay &&
        _selectedOverlayId == item.id &&
        !_isExporting;
    final isGrouped = item.groupId != null && _getGroupMembers(item.groupId!).length > 1;
    final selBorderColor = item.locked ? const Color(0xFFF59E0B) : _limeAccent;
    final w = _template.width;
    final h = _template.height;

    Widget overlayChild;
    if (item.graphic.isImageOverlay) {
      final rawFile = item.graphic.imageFile ?? '';
      final cleanFileName = rawFile.split('/').last.split('?').first;
      final resolvedUrl = ApiService.resolveImageUrl(
        rawFile.startsWith('/') || rawFile.startsWith('http') ? rawFile : '/flowers/$rawFile',
      );
      final imgW = w * 0.9 * item.scale;
      final imgH = imgW * item.aspectRatio;
      final stickerFit = (item.aspectRatio - 1.0).abs() > 0.01 ? BoxFit.fill : BoxFit.contain;
      overlayChild = SizedBox(
        width: imgW,
        height: imgH,
        child: Opacity(
          opacity: item.opacity,
          child: Transform.scale(
            scaleX: item.flipHorizontal ? -1.0 : 1.0,
            scaleY: item.flipVertical ? -1.0 : 1.0,
            child: Image.asset(
              'assets/flowers/$cleanFileName',
              fit: stickerFit,
              errorBuilder: (_, __, ___) => CachedNetworkImage(
                imageUrl: resolvedUrl,
                fit: stickerFit,
                placeholder: (_, __) => const Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
                errorWidget: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );
    } else {
      // Legacy icon overlay
      overlayChild = Icon(
        item.graphic.iconData ?? Icons.star_rounded,
        size: item.graphic.defaultSize * item.scale,
        color: item.color,
      );
    }

    Widget interactiveChild = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        setState(() {
          _cleanupEmptyActiveTextLayer();
          if (_selectedType == SelectedElementType.overlay && _selectedOverlayId == item.id) {
            _selectedType = SelectedElementType.none;
            _selectedOverlayId = null;
            _activeTray = ActiveTrayType.none;
          } else {
            _selectedType = SelectedElementType.overlay;
            _selectedOverlayId = item.id;
            if (item.locked) {
              _activeTray = ActiveTrayType.none;
            } else if (!item.graphic.isImageOverlay) {
              _activeTray = ActiveTrayType.colors;
            } else {
              _activeTray = ActiveTrayType.overlay;
            }
          }
        });
      },
      onScaleStart: (details) {
        if (_selectedType != SelectedElementType.overlay || _selectedOverlayId != item.id) {
          setState(() {
            _cleanupEmptyActiveTextLayer();
            _selectedType = SelectedElementType.overlay;
            _selectedOverlayId = item.id;
            if (item.locked) _activeTray = ActiveTrayType.none;
          });
        }
        _handleScaleStart(item, details);
      },
      onScaleUpdate: (details) {
        _handleScaleUpdate(item, details, w, h);
      },
      onScaleEnd: (details) {
        _handleScaleEnd(item, details);
      },
      child: (isSelectedAny && !isGrouped)
          ? Stack(
              clipBehavior: Clip.none,
              children: [
                overlayChild,
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: selBorderColor, width: 3.0),
                        borderRadius: BorderRadius.circular(8),
                        color: selBorderColor.withOpacity(0.10),
                      ),
                    ),
                  ),
                ),
              ],
            )
          : overlayChild,
    );

    if (item.rotation != 0) {
      interactiveChild = Transform(
        alignment: Alignment.topLeft,
        transform: Matrix4.rotationZ(item.rotation * (pi / 180.0)),
        child: interactiveChild,
      );
    }

    return Positioned(
      left: item.position.dx,
      top: item.position.dy,
      child: interactiveChild,
    );
  }

  void _handleScaleStart(dynamic layer, ScaleStartDetails details) {
    final w = _template.width.toDouble();
    final h = _template.height.toDouble();
    _baseRotation = _getLayerRotationDeg(layer);
    _accumulatedPinchPanPx = Offset.zero;

    if (layer is CanvasOverlayItem) {
      _baseScale = layer.scale;
      final elemW = layer.graphic.isImageOverlay
          ? (w * 0.9 * layer.scale)
          : (layer.graphic.defaultSize * layer.scale);
      final elemH = layer.graphic.isImageOverlay ? (elemW * layer.aspectRatio) : elemW;
      _pinchStartCenterPx = _getLayerVisualCenterPx(
        xPx: layer.position.dx,
        yPx: layer.position.dy,
        widthPx: elemW,
        heightPx: elemH,
        rotationDeg: layer.rotation,
      );
    } else if (layer is TextLayer) {
      _baseWidth = layer.width;
      _baseFontSize = layer.fontSize;
      final elemW = layer.width * w;
      final elemH = _estimateTextLayerHeightPx(layer);
      _pinchStartCenterPx = _getLayerVisualCenterPx(
        xPx: layer.x * w,
        yPx: layer.y * h,
        widthPx: elemW,
        heightPx: elemH,
        rotationDeg: layer.rotation,
      );
    } else if (layer is ImageLayer) {
      _baseWidth = layer.width;
      _baseHeight = layer.height;
      _pinchStartCenterPx = _getLayerVisualCenterPx(
        xPx: layer.x * w,
        yPx: layer.y * h,
        widthPx: layer.width * w,
        heightPx: layer.height * h,
        rotationDeg: layer.rotation,
      );
    } else if (layer is ShapeLayer) {
      _baseWidth = layer.width;
      _baseHeight = layer.height;
      _pinchStartCenterPx = _getLayerVisualCenterPx(
        xPx: layer.x * w,
        yPx: layer.y * h,
        widthPx: layer.width * w,
        heightPx: layer.height * h,
        rotationDeg: layer.rotation,
      );
    }
  }

  void _handleScaleUpdate(dynamic layer, ScaleUpdateDetails details, double w, double h) {
    if (layer.locked) return;

    // Convert focalPointDelta from GestureDetector's rotated local space into 1080x1920 canvas pixels!
    // This fixes corner flowers with 90°/180°/270° rotation moving sideways when dragged up/down.
    final canvasDelta = _localToCanvasDelta(
      details.focalPointDelta,
      _getLayerRotationDeg(layer),
    );

    if (details.pointerCount >= 2) {
      _accumulatedPinchPanPx += canvasDelta;
      final targetCenterPx = _pinchStartCenterPx + _accumulatedPinchPanPx;
      double newRotDeg = (_baseRotation + details.rotation * (180.0 / pi)) % 360.0;
      if (newRotDeg < 0) newRotDeg += 360.0;

      setState(() {
        if (layer is CanvasOverlayItem) {
          final newScale = (_baseScale * details.scale).clamp(0.08, 5.0);
          final elemW = layer.graphic.isImageOverlay
              ? (w * 0.9 * newScale)
              : (layer.graphic.defaultSize * newScale);
          final elemH = layer.graphic.isImageOverlay ? (elemW * layer.aspectRatio) : elemW;
          layer.scale = newScale;
          layer.rotation = newRotDeg;
          layer.position = _topLeftPxFromVisualCenter(
            centerPx: targetCenterPx,
            widthPx: elemW,
            heightPx: elemH,
            rotationDeg: newRotDeg,
          );
        } else if (layer is TextLayer) {
          final newWFrac = (_baseWidth * details.scale).clamp(0.14, 1.35);
          final newFont = (_baseFontSize * details.scale).clamp(0.012, 0.35);
          layer.width = newWFrac;
          layer.fontSize = newFont;
          layer.rotation = newRotDeg;
          final elemH = _estimateTextLayerHeightPx(layer);
          final newTopLeft = _topLeftPxFromVisualCenter(
            centerPx: targetCenterPx,
            widthPx: newWFrac * w,
            heightPx: elemH,
            rotationDeg: newRotDeg,
          );
          layer.x = newTopLeft.dx / w;
          layer.y = newTopLeft.dy / h;
        } else if (layer is ImageLayer) {
          final newWFrac = (_baseWidth * details.scale).clamp(0.08, 1.5);
          final newHFrac = (_baseHeight * details.scale).clamp(0.06, 1.5);
          layer.width = newWFrac;
          layer.height = newHFrac;
          layer.rotation = newRotDeg;
          final newTopLeft = _topLeftPxFromVisualCenter(
            centerPx: targetCenterPx,
            widthPx: newWFrac * w,
            heightPx: newHFrac * h,
            rotationDeg: newRotDeg,
          );
          layer.x = newTopLeft.dx / w;
          layer.y = newTopLeft.dy / h;
        } else if (layer is ShapeLayer) {
          final isLine = layer.shape == 'line';
          final newWFrac = (_baseWidth * details.scale).clamp(0.06, 1.5);
          final newHFrac = isLine
              ? _baseHeight.clamp(0.002, 0.15)
              : (_baseHeight * details.scale).clamp(0.04, 1.5);
          layer.width = newWFrac;
          layer.height = newHFrac;
          layer.rotation = newRotDeg;
          final newTopLeft = _topLeftPxFromVisualCenter(
            centerPx: targetCenterPx,
            widthPx: newWFrac * w,
            heightPx: newHFrac * h,
            rotationDeg: newRotDeg,
          );
          layer.x = newTopLeft.dx / w;
          layer.y = newTopLeft.dy / h;
        }

        // If grouped, pan sibling group members along with pinch pan
        final groupId = layer.groupId;
        if (groupId != null && groupId.isNotEmpty && canvasDelta != Offset.zero) {
          final dx = canvasDelta.dx / w;
          final dy = canvasDelta.dy / h;
          for (var l in _template.imageLayers) {
            if (l.id != layer.id && l.groupId == groupId && !l.locked) {
              l.x += dx;
              l.y += dy;
            }
          }
          for (var l in _template.shapeLayers) {
            if (l.id != layer.id && l.groupId == groupId && !l.locked) {
              l.x += dx;
              l.y += dy;
            }
          }
          for (var l in _template.textLayers) {
            if (l.id != layer.id && l.groupId == groupId && !l.locked) {
              l.x += dx;
              l.y += dy;
            }
          }
          for (var l in _overlayItems) {
            if (l.id != layer.id && l.groupId == groupId && !l.locked) {
              l.position = Offset(l.position.dx + canvasDelta.dx, l.position.dy + canvasDelta.dy);
            }
          }
        }
      });
      return;
    }

    // Single-finger drag to pan in true canvas screen direction
    if (canvasDelta != Offset.zero) {
      final dx = canvasDelta.dx / w;
      final dy = canvasDelta.dy / h;
      final absDx = canvasDelta.dx;
      final absDy = canvasDelta.dy;

      setState(() {
        final groupId = layer.groupId;
        if (groupId != null && groupId.isNotEmpty) {
          for (var l in _template.imageLayers) {
            if (l.groupId == groupId && !l.locked) {
              l.x += dx;
              l.y += dy;
            }
          }
          for (var l in _template.shapeLayers) {
            if (l.groupId == groupId && !l.locked) {
              l.x += dx;
              l.y += dy;
            }
          }
          for (var l in _template.textLayers) {
            if (l.groupId == groupId && !l.locked) {
              l.x += dx;
              l.y += dy;
            }
          }
          for (var l in _overlayItems) {
            if (l.groupId == groupId && !l.locked) {
              l.position = Offset(l.position.dx + absDx, l.position.dy + absDy);
            }
          }
        } else {
          if (layer is CanvasOverlayItem) {
            layer.position = Offset(layer.position.dx + absDx, layer.position.dy + absDy);
          } else {
            layer.x += dx;
            layer.y += dy;
          }

          if (_snapEnabled) {
            Offset? centerPx;
            if (layer is CanvasOverlayItem) {
              final elemW = layer.graphic.isImageOverlay
                  ? (w * 0.9 * layer.scale)
                  : (layer.graphic.defaultSize * layer.scale);
              final elemH = layer.graphic.isImageOverlay ? (elemW * layer.aspectRatio) : elemW;
              centerPx = _getLayerVisualCenterPx(
                xPx: layer.position.dx,
                yPx: layer.position.dy,
                widthPx: elemW,
                heightPx: elemH,
                rotationDeg: layer.rotation,
              );
            } else if (layer is TextLayer) {
              centerPx = _getLayerVisualCenterPx(
                xPx: layer.x * w,
                yPx: layer.y * h,
                widthPx: layer.width * w,
                heightPx: _estimateTextLayerHeightPx(layer),
                rotationDeg: layer.rotation,
              );
            } else if (layer is ImageLayer || layer is ShapeLayer) {
              centerPx = _getLayerVisualCenterPx(
                xPx: layer.x * w,
                yPx: layer.y * h,
                widthPx: layer.width * w,
                heightPx: layer.height * h,
                rotationDeg: layer.rotation,
              );
            }

            if (centerPx != null) {
              final diffX = (w / 2) - centerPx.dx;
              final diffY = (h / 2) - centerPx.dy;
              _showCenterGuideX = diffX.abs() < 12.0;
              _showCenterGuideY = diffY.abs() < 12.0;
              final snapDx = diffX.abs() < 5.0 ? diffX : 0.0;
              final snapDy = diffY.abs() < 5.0 ? diffY : 0.0;
              if (snapDx != 0.0 || snapDy != 0.0) {
                if (layer is CanvasOverlayItem) {
                  layer.position = Offset(layer.position.dx + snapDx, layer.position.dy + snapDy);
                } else {
                  layer.x += snapDx / w;
                  layer.y += snapDy / h;
                }
              }
            }
          } else {
            _showCenterGuideX = false;
            _showCenterGuideY = false;
          }
        }
      });
    }
  }

  void _handleScaleEnd(dynamic layer, ScaleEndDetails details) {
    if (_showCenterGuideX || _showCenterGuideY) {
      setState(() {
        _showCenterGuideX = false;
        _showCenterGuideY = false;
      });
    }
    if (!layer.locked) {
      _saveState(triggerAdAction: false);
    }
  }

  // DYNAMIC HEIGHT INTEGRATED TRAY (White + Lime Green Theme)
  Widget _buildActiveTrayPanel() {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      height: _getTrayHeight(context),
      decoration: const BoxDecoration(
        color: Colors.white, // Crisp White Light Theme!
        border: Border(
          top: BorderSide(color: Color(0xFFE2E8F0), width: 1.5),
        ),
      ),
      child: _buildTrayContent(),
    );
  }

  Widget _buildTrayContent() {
    switch (_activeTray) {
      case ActiveTrayType.templates:
        return _buildTemplatesTray();
      case ActiveTrayType.verses:
        return _buildVersesTray();
      case ActiveTrayType.flowers:
        return _buildFlowersTray();
      case ActiveTrayType.shapes:
        return _buildShapesTray();
      case ActiveTrayType.text:
        return _buildTextTray();
      case ActiveTrayType.frame:
        return _buildFrameShapeTray();
      case ActiveTrayType.photo:
        return _buildPhotoTray();
      case ActiveTrayType.background:
        return _buildBackgroundTray(); // Item 10: Dedicated Background tool
      case ActiveTrayType.fonts:
        return _buildFontsTray();
      case ActiveTrayType.colors:
        return _buildColorsTray();
      case ActiveTrayType.theme:
        return _buildThemeTray();
      case ActiveTrayType.overlay:
        return _buildOverlayTray();
      case ActiveTrayType.none:
        return const SizedBox.shrink();
    }
  }

  Widget _buildOverlayTray() {
    final item = _currentOverlay;
    if (item == null) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      color: const Color(0xFFF8FAFC),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.photo_size_select_large_rounded, color: _darkBlack, size: 20),
              const SizedBox(width: 8),
              const Text('Sticker Size', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
              const Spacer(),
              Text('${(item.scale * 100).toInt()}%', style: const TextStyle(fontWeight: FontWeight.w800, color: _limeAccent, fontSize: 14)),
            ],
          ),
          const SizedBox(height: 8),
          SliderTheme(
            data: SliderThemeData(
              trackHeight: 6,
              activeTrackColor: _darkBlack,
              inactiveTrackColor: const Color(0xFFE2E8F0),
              thumbColor: _limeAccent,
              overlayColor: _limeAccent.withOpacity(0.2),
            ),
            child: Slider(
              min: 0.1,
              max: item.graphic.isImageOverlay ? 5.0 : 3.0,
              value: item.scale.clamp(0.1, item.graphic.isImageOverlay ? 5.0 : 3.0),
              onChanged: (val) {
                if (item.locked) return;
                final w = _template.width.toDouble();
                final oldWPx = item.graphic.isImageOverlay
                    ? (w * 0.9 * item.scale)
                    : (item.graphic.defaultSize * item.scale);
                final oldHPx = item.graphic.isImageOverlay ? (oldWPx * item.aspectRatio) : oldWPx;
                final centerPx = _getLayerVisualCenterPx(
                  xPx: item.position.dx,
                  yPx: item.position.dy,
                  widthPx: oldWPx,
                  heightPx: oldHPx,
                  rotationDeg: item.rotation,
                );
                final newWPx = item.graphic.isImageOverlay
                    ? (w * 0.9 * val)
                    : (item.graphic.defaultSize * val);
                final newHPx = item.graphic.isImageOverlay ? (newWPx * item.aspectRatio) : newWPx;
                setState(() {
                  item.scale = val;
                  item.position = _topLeftPxFromVisualCenter(
                    centerPx: centerPx,
                    widthPx: newWPx,
                    heightPx: newHPx,
                    rotationDeg: item.rotation,
                  );
                });
              },
              onChangeEnd: (_) => _saveState(),
            ),
          ),
        ],
      ),
    );
  }

  void _loadTemplate(Template newTemplate) {
    setState(() {
      _activeTray = ActiveTrayType.none;
      _deselectAll();

      final cloned = Template.fromJson(newTemplate.toJson());
      _template.id = cloned.id;
      _template.title = cloned.title;
      _designTitle = cloned.title.isNotEmpty ? cloned.title : 'Memorial Tribute';
      _template.width = cloned.width;
      _template.height = cloned.height;
      _template.status = cloned.status;
      _template.thumbnailUrl = cloned.thumbnailUrl;
      _template.background = cloned.background;

      _template.textLayers.clear();
      _template.textLayers.addAll(cloned.textLayers);
      _template.imageLayers.clear();
      _template.imageLayers.addAll(cloned.imageLayers);
      _template.shapeLayers.clear();
      _template.shapeLayers.addAll(cloned.shapeLayers);

      _localBackgroundPath = null;
      _localPhotoPath = null;
      _customFrameImagePath = null;

      // Sync local text strings
      final layers = _template.textLayers;
      _startingLine = layers.isNotEmpty ? layers[0].content : '';
      _deceasedName = layers.length > 1 ? layers[1].content : '';
      _lifespanDates = layers.length > 2 ? layers[2].content : '';
      _messageContent = layers.length > 3 ? layers[3].content : '';

      _rebuildTextStyles();

      // Pre-load Google Fonts
      final usedFonts = layers.map((l) => l.fontFamily).toSet();
      for (final fontName in usedFonts) {
        try {
          GoogleFonts.getFont(fontName);
        } catch (_) {}
      }

      // Initialize frame shape & stickers
      final isSavedUserDesign = ApiService.isUserSavedTemplate(_template);
      if (!isSavedUserDesign) {
        _unlockAllTemplateLayers(clearGroups: true);
      }
      final frameLayer = _template.imageLayers
          .where((l) => l.type == 'frame')
          .cast<ImageLayer?>()
          .firstWhere((_) => true, orElse: () => null);
      _restoreFrameShapeFromLayer(frameLayer);

      // Restore floral stickers
      _restoreStickersFromTemplate();
      if (!isSavedUserDesign) {
        _unlockAllTemplateLayers(clearGroups: true);
      }

      // Reset history for the new template
      _history.clear();
      _historyIndex = -1;
      _saveState();
    });
  }

  // 1. TEMPLATES TRAY (Crisp Light Theme + Lime Green Accent)
  Widget _buildTemplatesTray() {
    return FutureBuilder<List<Template>>(
      future: ApiService.fetchTemplates(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final templates = snapshot.data!;
        return ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          itemCount: templates.length,
          itemBuilder: (context, idx) {
            final t = templates[idx];
            final isSelected = _template.id == t.id && t.id.isNotEmpty;
            return GestureDetector(
              onTap: () {
                _loadTemplate(t);
              },
              child: Container(
                width: 112,
                margin: const EdgeInsets.only(right: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  border: Border.all(
                    color: isSelected ? _limeAccent : _darkBlack,
                    width: isSelected ? 2.5 : 1.5,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.06),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    TemplateCardPreview(template: t),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(6, 16, 6, 6),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withOpacity(0.75),
                            ],
                          ),
                        ),
                        child: Text(
                          t.title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 11,
                            shadows: [
                              Shadow(
                                color: Colors.black54,
                                blurRadius: 4,
                              ),
                            ],
                          ),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // 2. VERSES TRAY (Item 2: Tick button & card change into solid dark color when selected!)
  Widget _buildVersesTray() {
    const allVerses = MemorialElementsLibrary.verses;
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      itemCount: allVerses.length,
      itemBuilder: (context, idx) {
        final verse = allVerses[idx];
        final isSelected = _messageContent == verse.text;
        return Card(
          color: isSelected ? _limeAccent.withOpacity(0.2) : const Color(0xFFF8FAFC),
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: isSelected ? _darkBlack : const Color(0xFFE2E8F0),
              width: isSelected ? 2.0 : 1.0,
            ),
          ),
          child: ListTile(
            dense: true,
            title: Text(
              verse.title,
              style: const TextStyle(color: _darkBlack, fontWeight: FontWeight.w800, fontSize: 13),
            ),
            subtitle: Text(
              '"${verse.text}"',
              style: const TextStyle(color: Color(0xFF334155), fontSize: 11),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            // Item 2: Solid dark black tick inside a vibrant lime green circle badge when selected!
            trailing: IconButton(
              icon: isSelected
                  ? Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: _limeAccent,
                        shape: BoxShape.circle,
                        border: Border.all(color: _darkBlack, width: 1.5),
                      ),
                      child: const Icon(Icons.check_rounded, color: Colors.black, size: 16),
                    )
                  : const Icon(Icons.check_circle_outline_rounded, color: Color(0xFF94A3B8), size: 20),
              onPressed: () {
                setState(() {
                  _messageContent = verse.text;
                  // Fix #4: Always add as a NEW text layer instead of overwriting the currently selected one
                  _activeTextLayer = null;
                  _selectedType = SelectedElementType.none;
                });
                _updateActiveTextProperty((layer) => layer.content = verse.text, insertIfMissing: true);
                _registerElementAction();
                // Fix: ensure the text tray is completely closed so it doesn't confusingly switch trays
                setState(() {
                  _activeTray = ActiveTrayType.none;
                });
              },
            ),
            onTap: () {
              setState(() {
                _messageContent = verse.text;
                _activeTextLayer = null;
                _selectedType = SelectedElementType.none;
              });
              _updateActiveTextProperty((layer) => layer.content = verse.text, insertIfMissing: true);
              _registerElementAction();
              setState(() {
                _activeTray = ActiveTrayType.none;
              });
            },
          ),
        );
      },
    );
  }

  // 3. FLOWERS TRAY — Real floral images from the backend (matches web dashboard)
  Widget _buildFlowersTray() {
    const allGraphics = MemorialElementsLibrary.graphics;
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,       // 2 columns — same as web dashboard grid
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.3,   // Landscape card to show image comfortably
      ),
      itemCount: allGraphics.length,
      itemBuilder: (context, idx) {
        final g = allGraphics[idx];
        final imageUrl = '${ApiService.baseUrl}/flowers/${g.imageFile}';
        return InkWell(
          onTap: () => _addOverlayGraphic(g),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              border: Border.all(color: const Color(0xFFE2E8F0), width: 1.5),
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Checkerboard bg to show transparency of floral PNGs
                Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFFE8E8E8), Color(0xFFF5F5F5)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                ),
                // Floral image: Load from bundled local assets first (0ms), fallback to CachedNetworkImage
                Image.asset(
                  'assets/flowers/${g.imageFile}',
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => CachedNetworkImage(
                    imageUrl: imageUrl,
                    fit: BoxFit.contain,
                    placeholder: (_, __) => const Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                    errorWidget: (_, __, ___) => const Center(
                      child: Icon(Icons.local_florist_rounded, size: 36, color: Color(0xFF94A3B8)),
                    ),
                  ),
                ),
                // Label at the bottom
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.92),
                      border: const Border(top: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
                    ),
                    child: Text(
                      g.name,
                      style: const TextStyle(
                        color: Color(0xFF1E293B),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _updateSelectedTextContent(String val) {
    setState(() {
      if (_selectedType == SelectedElementType.header) _startingLine = val;
      if (_selectedType == SelectedElementType.name) _deceasedName = val;
      if (_selectedType == SelectedElementType.dates) _lifespanDates = val;
      if (_selectedType == SelectedElementType.tribute || _selectedType == SelectedElementType.none) {
        _messageContent = val;
      }
      if (_activeTextLayer != null) {
        _activeTextLayer!.content = val;
      }
    });
  }

  void _updateActiveTextProperty(void Function(TextLayer) update, {bool saveState = true, bool insertIfMissing = false}) {
    TextLayer? targetLayer = _activeTextLayer;
    if (targetLayer == null) {
      if (_selectedType == SelectedElementType.header && _template.textLayers.isNotEmpty) targetLayer = _template.textLayers[0];
      else if (_selectedType == SelectedElementType.name && _template.textLayers.length > 1) targetLayer = _template.textLayers[1];
      else if (_selectedType == SelectedElementType.dates && _template.textLayers.length > 2) targetLayer = _template.textLayers[2];
      else if (_selectedType == SelectedElementType.tribute && _template.textLayers.length > 3) targetLayer = _template.textLayers[3];
    }
    
    if (targetLayer != null) {
      setState(() {
        update(targetLayer!);
      });
      if (saveState) {
        _saveState();
      }
    } else {
      if (insertIfMissing) {
        // Automatically insert a new text layer at the top of the layer stack!
        setState(() {
          final topZ = _getNextTopZIndex();
          final newLayer = TextLayer(
            id: DateTime.now().millisecondsSinceEpoch.toString(),
            content: '',
            x: 0.1,
            y: 0.45,
            width: 0.8,
            height: 0.1,
            fontFamily: 'Inter',
            fontSize: 50 / _template.width,
            fontWeight: 'normal',
            fontStyle: 'normal',
            textDecoration: 'none',
            opacity: 1.0,
            color: '#000000',
            alignment: 'center',
            zIndex: topZ,
          );
          update(newLayer);
          _template.textLayers.add(newLayer);
          _activeTextLayer = newLayer;
          _selectedType = SelectedElementType.tribute;
          if (_textStyles.containsKey(_selectedType)) {
            _textStyles[_selectedType]!.size = 50.0;
          }
          _textEditingController.text = newLayer.content;
        });
        if (saveState) _saveState();
      } else if (saveState) {
        // Only show snackbar for distinct actions, never for continuous slider drags!
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please select a text element on the canvas first.', style: TextStyle(fontWeight: FontWeight.w600)),
            backgroundColor: Colors.black87,
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }

  void _showCustomTextColorPicker(TextLayerStyle style) {
    Color pickedColor = style.color;
    if (_activeTextLayer != null) {
      pickedColor = _parseHexColor(_activeTextLayer!.color);
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Text('Choose Text Color', style: TextStyle(fontWeight: FontWeight.w800, color: _darkBlack)),
            content: SingleChildScrollView(
              child: ColorPicker(
                pickerColor: pickedColor,
                onColorChanged: (color) {
                  setDialogState(() {
                    pickedColor = color;
                  });
                },
                colorPickerWidth: 300.0,
                pickerAreaHeightPercent: 0.7,
                enableAlpha: false,
                displayThumbColor: true,
                showLabel: true,
                paletteType: PaletteType.hsvWithHue,
                pickerAreaBorderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(2.0),
                  topRight: Radius.circular(2.0),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.bold)),
              ),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    style.color = pickedColor;
                  });
                  _updateActiveTextProperty((layer) {
                    layer.color = '#${pickedColor.value.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
                  });
                  Navigator.pop(ctx);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: _limeAccent,
                  foregroundColor: Colors.black,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: const BorderSide(color: _darkBlack, width: 1.5),
                  ),
                ),
                child: const Text('Apply', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  // Item 7: TABBED CANVA-STYLE TEXT TYPOGRAPHY SUITE
  Widget _buildTextTray() {
    final currentType = _selectedType != SelectedElementType.none &&
            _textStyles.containsKey(_selectedType)
        ? _selectedType
        : SelectedElementType.tribute;
    final style = _textStyles[currentType]!;

    // Sync style from _activeTextLayer if selected so indicators match the active layer
    final activeFont = _activeTextLayer != null && _activeTextLayer!.fontFamily.isNotEmpty
        ? _activeTextLayer!.fontFamily
        : style.font;
    final activeColor = _activeTextLayer != null
        ? _parseHexColor(_activeTextLayer!.color)
        : style.color;
    final activeSize = _activeTextLayer != null
        ? (_activeTextLayer!.fontSize * 1080).clamp(12.0, 400.0)
        : style.size.clamp(12.0, 400.0);
    final activeAlign = _activeTextLayer != null
        ? (_activeTextLayer!.alignment == 'center'
            ? TextAlign.center
            : (_activeTextLayer!.alignment == 'right' ? TextAlign.right : TextAlign.left))
        : style.align;
    final activeBold = _activeTextLayer != null ? _activeTextLayer!.fontWeight == 'bold' : style.bold;
    final activeItalic = _activeTextLayer != null ? _activeTextLayer!.fontStyle == 'italic' : style.italic;
    final activeUnderline = _activeTextLayer != null ? _activeTextLayer!.textDecoration == 'underline' : style.underline;
    final activeUppercase = _activeTextLayer != null ? _activeTextLayer!.textTransform == 'uppercase' : style.uppercase;

    final tabs = [
      {'label': 'Font', 'icon': Icons.font_download_outlined},
      {'label': 'Color', 'icon': Icons.palette_outlined},
      {'label': 'Size & Style', 'icon': Icons.format_size_rounded},
      {'label': 'Spacing', 'icon': Icons.format_line_spacing_rounded},
    ];

    final textColors = [
      const Color(0xFFFFFFFF),
      const Color(0xFF000000),
      const Color(0xFFD4AF37), // Gold
      const Color(0xFFF5E6C8), // Warm Cream
      const Color(0xFFBAFF00), // Lime Accent
      const Color(0xFF1B2430), // Charcoal
      const Color(0xFF3B4856), // Slate
      const Color(0xFF8B5A5A), // Rose Muted
      const Color(0xFF2C5E3B), // Forest Green
      const Color(0xFF1E3A8A), // Royal Navy
      const Color(0xFF7C2D12), // Warm Bronze
      const Color(0xFF94A3B8), // Silver Grey
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top Row: Compact Text Field + Quick "+ New Text" Button
          SizedBox(
            height: 38,
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _textEditingController,
                    style: const TextStyle(color: _darkBlack, fontSize: 13.5, fontWeight: FontWeight.w700),
                    maxLines: 1,
                    decoration: InputDecoration(
                      hintText: 'Type your text here...',
                      hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                      filled: true,
                      fillColor: const Color(0xFFF1F5F9),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: _darkBlack, width: 1.5),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: _darkBlack, width: 1.5),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: _darkBlack, width: 2.0),
                      ),
                      suffixIcon: _textEditingController.text.isNotEmpty
                          ? IconButton(
                              padding: EdgeInsets.zero,
                              icon: const Icon(Icons.clear_rounded, color: _darkBlack, size: 17),
                              onPressed: () {
                                _textEditingController.clear();
                                _updateSelectedTextContent('');
                              },
                            )
                          : null,
                    ),
                    onChanged: (val) {
                      _updateSelectedTextContent(val);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: () {
                    setState(() {
                      _activeTextLayer = null;
                      _selectedType = SelectedElementType.none;
                      _messageContent = '';
                      _textEditingController.clear();
                    });
                    _updateActiveTextProperty((l) {}, insertIfMissing: true);
                    _registerElementAction();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _limeAccent,
                    foregroundColor: Colors.black,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: const Size(0, 38),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: const BorderSide(color: _darkBlack, width: 1.5),
                    ),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('New', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Sub-Tab Selector Bar: Font | Color | Size & Style | Spacing
          SizedBox(
            height: 30,
            child: Row(
              children: List.generate(tabs.length, (idx) {
                final tab = tabs[idx];
                final isTabActive = _textSubTab == idx;
                return Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _textSubTab = idx),
                    child: Container(
                      margin: EdgeInsets.only(right: idx < tabs.length - 1 ? 6 : 0),
                      decoration: BoxDecoration(
                        color: isTabActive ? _darkBlack : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isTabActive ? _darkBlack : const Color(0xFFCBD5E1),
                          width: 1.2,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            tab['icon'] as IconData,
                            size: 13,
                            color: isTabActive ? _limeAccent : const Color(0xFF475569),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              tab['label'] as String,
                              style: TextStyle(
                                color: isTabActive ? Colors.white : const Color(0xFF334155),
                                fontSize: 11,
                                fontWeight: isTabActive ? FontWeight.w800 : FontWeight.w700,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 8),

          // Active Sub-Tab Content Area
          Expanded(
            child: IndexedStack(
              index: _textSubTab,
              children: [
                // TAB 0: Search + Category Tabs + Horizontal Live Font Cards
                Column(
                  children: [
                    SizedBox(
                      height: 28,
                      child: Row(
                        children: [
                          SizedBox(
                            width: 112,
                            child: TextField(
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _darkBlack),
                              decoration: InputDecoration(
                                hintText: 'Search font...',
                                hintStyle: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8)),
                                prefixIcon: const Icon(Icons.search_rounded, size: 14, color: Color(0xFF64748B)),
                                prefixIconConstraints: const BoxConstraints(minWidth: 26),
                                filled: true,
                                fillColor: const Color(0xFFF1F5F9),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: const BorderSide(color: _darkBlack, width: 1.4),
                                ),
                              ),
                              onChanged: (val) => setState(() => _fontSearchQuery = val),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              children: ['All', 'Serif', 'Script', 'Sans'].map((cat) {
                                final isCatActive = _selectedFontCategory == cat;
                                return GestureDetector(
                                  onTap: () => setState(() => _selectedFontCategory = cat),
                                  child: Container(
                                    margin: const EdgeInsets.only(right: 5),
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: isCatActive ? _darkBlack : const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: isCatActive ? _darkBlack : const Color(0xFFCBD5E1),
                                      ),
                                    ),
                                    child: Text(
                                      cat,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: isCatActive ? _limeAccent : const Color(0xFF334155),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final fonts = _filteredFonts;
                          if (fonts.isEmpty) {
                            return const Center(
                              child: Text('No matching fonts', style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                            );
                          }
                          return ListView.builder(
                            scrollDirection: Axis.horizontal,
                            itemCount: fonts.length,
                            itemBuilder: (context, idx) {
                              final font = fonts[idx];
                              final isSel = activeFont.toLowerCase() == font.toLowerCase();
                              final baseStyle = _getCachedFontStyle(font);
                              return GestureDetector(
                                onTap: () {
                                  setState(() {
                                    style.font = font;
                                  });
                                  _updateActiveTextProperty((layer) => layer.fontFamily = font);
                                },
                                child: Container(
                                  width: 104,
                                  margin: const EdgeInsets.only(right: 8),
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: isSel ? _limeAccent.withOpacity(0.28) : const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isSel ? _darkBlack : const Color(0xFFCBD5E1),
                                      width: isSel ? 2.0 : 1.2,
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Expanded(
                                        child: Center(
                                          child: Text(
                                            'Aa',
                                            style: baseStyle.copyWith(
                                              color: _darkBlack,
                                              fontSize: 20,
                                              fontWeight: FontWeight.w700,
                                            ),
                                            maxLines: 1,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        font,
                                        style: TextStyle(
                                          color: isSel ? _darkBlack : const Color(0xFF475569),
                                          fontSize: 9.5,
                                          fontWeight: isSel ? FontWeight.w900 : FontWeight.w600,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),

                // TAB 1: Horizontal Color Swatches + Custom Color Picker
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      // Custom Color Wheel Button
                      GestureDetector(
                        onTap: () => _showCustomTextColorPicker(style),
                        child: Container(
                          height: 46,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          margin: const EdgeInsets.only(right: 10),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xFFEF4444),
                                Color(0xFFF59E0B),
                                Color(0xFF10B981),
                                Color(0xFF3B82F6),
                                Color(0xFF8B5CF6),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: _darkBlack, width: 1.8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: const [
                              Icon(Icons.colorize_rounded, color: Colors.white, size: 17),
                              SizedBox(width: 4),
                              Text(
                                'Custom',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11.5,
                                  shadows: [Shadow(color: Colors.black54, blurRadius: 3)],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      ...textColors.map((c) {
                        final isColorSel = activeColor.value == c.value;
                        return GestureDetector(
                          onTap: () {
                            setState(() {
                              style.color = c;
                            });
                            _updateActiveTextProperty((layer) {
                              layer.color = '#${c.value.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
                            });
                          },
                          child: Container(
                            width: 42,
                            height: 42,
                            margin: const EdgeInsets.only(right: 8),
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isColorSel ? _limeAccent : _darkBlack,
                                width: isColorSel ? 3.0 : 1.5,
                              ),
                              boxShadow: isColorSel
                                  ? [
                                      BoxShadow(
                                        color: Colors.black.withOpacity(0.18),
                                        blurRadius: 4,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: isColorSel
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 18,
                                    color: c.computeLuminance() > 0.5 ? Colors.black : Colors.white,
                                  )
                                : null,
                          ),
                        );
                      }),
                    ],
                  ),
                ),

                // TAB 2: Size Slider + Alignment + B/I/U/AA Toggles
                Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    SizedBox(
                      height: 36,
                      child: Row(
                        children: [
                          const Text('Size:', style: TextStyle(color: _darkBlack, fontSize: 12, fontWeight: FontWeight.w800)),
                          const SizedBox(width: 6),
                          _buildLargeActionBtn(
                            icon: Icons.remove_rounded,
                            onTap: () => _changeTextSize(-2.0),
                          ),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 4,
                                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                              ),
                              child: Slider(
                                value: activeSize,
                                min: 12.0,
                                max: 400.0,
                                activeColor: _darkBlack,
                                thumbColor: _limeAccent,
                                inactiveColor: const Color(0xFFE2E8F0),
                                onChanged: (val) {
                                  setState(() => style.size = val);
                                  _updateActiveTextProperty((layer) {
                                    layer.fontSize = val / 1080;
                                  }, saveState: false);
                                },
                                onChangeEnd: (_) => _saveState(),
                              ),
                            ),
                          ),
                          _buildLargeActionBtn(
                            icon: Icons.add_rounded,
                            onTap: () => _changeTextSize(2.0),
                          ),
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 38,
                            child: Text(
                              '${activeSize.toInt()}pt',
                              style: const TextStyle(color: _darkBlack, fontSize: 11.5, fontWeight: FontWeight.w800),
                              textAlign: TextAlign.right,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 36,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildStyleToggle(
                                icon: Icons.format_align_left_rounded,
                                isActive: activeAlign == TextAlign.left,
                                onTap: () {
                                  setState(() => style.align = TextAlign.left);
                                  _updateActiveTextProperty((layer) => layer.alignment = 'left');
                                },
                              ),
                              _buildStyleToggle(
                                icon: Icons.format_align_center_rounded,
                                isActive: activeAlign == TextAlign.center,
                                onTap: () {
                                  setState(() => style.align = TextAlign.center);
                                  _updateActiveTextProperty((layer) => layer.alignment = 'center');
                                },
                              ),
                              _buildStyleToggle(
                                icon: Icons.format_align_right_rounded,
                                isActive: activeAlign == TextAlign.right,
                                onTap: () {
                                  setState(() => style.align = TextAlign.right);
                                  _updateActiveTextProperty((layer) => layer.alignment = 'right');
                                },
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildStyleToggle(
                                icon: Icons.format_bold_rounded,
                                isActive: activeBold,
                                onTap: () {
                                  final next = !activeBold;
                                  setState(() => style.bold = next);
                                  _updateActiveTextProperty((layer) => layer.fontWeight = next ? 'bold' : 'normal');
                                },
                              ),
                              _buildStyleToggle(
                                icon: Icons.format_italic_rounded,
                                isActive: activeItalic,
                                onTap: () {
                                  final next = !activeItalic;
                                  setState(() => style.italic = next);
                                  _updateActiveTextProperty((layer) => layer.fontStyle = next ? 'italic' : 'normal');
                                },
                              ),
                              _buildStyleToggle(
                                icon: Icons.format_underlined_rounded,
                                isActive: activeUnderline,
                                onTap: () {
                                  final next = !activeUnderline;
                                  setState(() => style.underline = next);
                                  _updateActiveTextProperty((layer) => layer.textDecoration = next ? 'underline' : 'none');
                                },
                              ),
                              _buildStyleToggle(
                                icon: Icons.keyboard_capslock_rounded,
                                isActive: activeUppercase,
                                onTap: () {
                                  final next = !activeUppercase;
                                  setState(() => style.uppercase = next);
                                  _updateActiveTextProperty((layer) => layer.textTransform = next ? 'uppercase' : 'none');
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                // TAB 3: Letter Spacing & Line Height Sliders
                Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    SizedBox(
                      height: 36,
                      child: Row(
                        children: [
                          const SizedBox(
                            width: 64,
                            child: Text('Spacing:', style: TextStyle(color: _darkBlack, fontSize: 12, fontWeight: FontWeight.w800)),
                          ),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 4,
                                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                              ),
                              child: Slider(
                                value: style.letterSpacing.clamp(0.0, 10.0),
                                min: 0.0,
                                max: 10.0,
                                activeColor: _darkBlack,
                                thumbColor: _limeAccent,
                                inactiveColor: const Color(0xFFE2E8F0),
                                onChanged: (val) {
                                  setState(() => style.letterSpacing = val);
                                  _updateActiveTextProperty((layer) => layer.letterSpacing = val / _template.width, saveState: false);
                                },
                                onChangeEnd: (_) => _saveState(),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 34,
                            child: Text(
                              style.letterSpacing.toStringAsFixed(1),
                              style: const TextStyle(color: _darkBlack, fontSize: 12, fontWeight: FontWeight.w800),
                              textAlign: TextAlign.right,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 36,
                      child: Row(
                        children: [
                          const SizedBox(
                            width: 64,
                            child: Text('Line H:', style: TextStyle(color: _darkBlack, fontSize: 12, fontWeight: FontWeight.w800)),
                          ),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 4,
                                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                              ),
                              child: Slider(
                                value: style.lineHeight.clamp(1.0, 2.5),
                                min: 1.0,
                                max: 2.5,
                                activeColor: _darkBlack,
                                thumbColor: _limeAccent,
                                inactiveColor: const Color(0xFFE2E8F0),
                                onChanged: (val) {
                                  setState(() => style.lineHeight = val);
                                  _updateActiveTextProperty((layer) => layer.lineHeight = val, saveState: false);
                                },
                                onChangeEnd: (_) => _saveState(),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 34,
                            child: Text(
                              style.lineHeight.toStringAsFixed(1),
                              style: const TextStyle(color: _darkBlack, fontSize: 12, fontWeight: FontWeight.w800),
                              textAlign: TextAlign.right,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLargeActionBtn({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          border: Border.all(color: _darkBlack, width: 1.5),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: _darkBlack, size: 18),
      ),
    );
  }

  // Item 6: Inactive = Dark Slate Border, Active = Lime Green Fill WITH Dark Slate Border
  Widget _buildStyleToggle({
    required IconData icon,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: isActive ? _limeAccent : const Color(0xFFF1F5F9),
            border: Border.all(
              color: _darkBlack,
              width: isActive ? 2.0 : 1.5,
            ),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            icon,
            color: isActive ? Colors.black : const Color(0xFF475569),
            size: 18,
          ),
        ),
      ),
    );
  }

  void _openIntegratedTextTrayFor(SelectedElementType type) {
    setState(() {
      _activeTray = ActiveTrayType.text;
      if (type == SelectedElementType.header) _textEditingController.text = _startingLine;
      if (type == SelectedElementType.name) _textEditingController.text = _deceasedName;
      if (type == SelectedElementType.dates) _textEditingController.text = _lifespanDates;
      if (type == SelectedElementType.tribute) _textEditingController.text = _messageContent;
      
      if (_activeTextLayer != null) {
        _textEditingController.text = _activeTextLayer!.content;
      }
    });
  }

  String _lastShapeColorHex = '#D4AF37';

  // Item 7 & 8: FRAME SHAPE TRAY (All geometric masks + true Custom silhouette mask upload!)
  Widget _buildFrameShapeTray() {
    final frames = [
      {'name': 'Circle', 'icon': Icons.circle_outlined, 'idx': 0},
      {'name': 'Oval', 'icon': Icons.crop_portrait_rounded, 'idx': 1},
      {'name': 'Square', 'icon': Icons.crop_square_rounded, 'idx': 2},
      {'name': 'Arch', 'icon': Icons.architecture_rounded, 'idx': 3},
      {'name': 'Diamond', 'icon': Icons.diamond_outlined, 'idx': 4},
      {'name': 'Triangle', 'icon': Icons.change_history_rounded, 'idx': 6},
      {'name': 'Heart', 'icon': Icons.favorite_border_rounded, 'idx': 7},
      {'name': 'Hexagon', 'icon': Icons.hexagon_outlined, 'idx': 8},
      {'name': 'Custom', 'icon': Icons.add_photo_alternate_rounded, 'idx': 5},
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 100,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            itemCount: frames.length,
            itemBuilder: (context, listIdx) {
              final frame = frames[listIdx];
              final shapeIdx = frame['idx'] as int;
              final isSel = _frameShapeIndex == shapeIdx;
              return GestureDetector(
                onTap: () {
                  if (shapeIdx == 5) {
                    _pickCustomFrameImage();
                  } else {
                    setState(() {
                      _frameShapeIndex = shapeIdx;
                      final frameLayer = _ensurePhotoFrameLayer();
                      frameLayer.maskShape = shapeIdx == 0 ? 'circle' : 'rounded_rect';
                      frameLayer.frameStyle = _frameStyleFromIndex(shapeIdx);
                      _selectedType = SelectedElementType.photo;
                      _selectedOverlayId = frameLayer.id;
                    });
                    _saveState();
                    _registerElementAction();
                  }
                },
                child: Container(
                  width: 80,
                  margin: const EdgeInsets.only(right: 10),
                  decoration: BoxDecoration(
                    color: isSel ? _limeAccent : const Color(0xFFF1F5F9),
                    border: Border.all(
                      color: _darkBlack,
                      width: isSel ? 2.0 : 1.5,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(frame['icon'] as IconData, color: isSel ? Colors.black : const Color(0xFF475569), size: 26),
                      const SizedBox(height: 4),
                      Text(
                        frame['name'] as String,
                        style: TextStyle(
                          color: isSel ? Colors.black : const Color(0xFF0F172A),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        if (_frameShapeIndex == 5)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _pickCustomFrameImage,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _limeAccent,
                      foregroundColor: Colors.black,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: const BorderSide(color: _darkBlack, width: 1.5),
                      ),
                    ),
                    icon: const Icon(Icons.upload_file_rounded, size: 18),
                    label: Text(
                      _customFrameImagePath != null
                          ? 'Custom Shape Active (Tap to change)'
                          : 'Upload Custom Shape from Gallery',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  void _addShapeLayer(String shapeType) {
    final w = _template.width.toDouble();
    final h = _template.height.toDouble();
    double shapeW = 0.36;
    double shapeH = 0.36 * (w / h);
    if (shapeType == 'line') {
      shapeW = 0.62;
      shapeH = 0.006;
    } else if (shapeType == 'oval' || shapeType == 'arch') {
      shapeW = 0.34;
      shapeH = 0.25;
    }

    final newShape = ShapeLayer(
      id: 'shape_${DateTime.now().millisecondsSinceEpoch}',
      shape: shapeType,
      x: 0.5 - shapeW / 2.0,
      y: 0.5 - shapeH / 2.0,
      width: shapeW,
      height: shapeH,
      color: _lastShapeColorHex,
      opacity: 1.0,
      rotation: 0.0,
      borderWidth: 0.0,
      borderColor: '#000000',
      zIndex: _getNextTopZIndex(),
      locked: false,
    );

    setState(() {
      _cleanupEmptyActiveTextLayer();
      _template.shapeLayers.add(newShape);
      _selectedType = SelectedElementType.shape;
      _selectedOverlayId = newShape.id;
      _activeTextLayer = null;
      _activeTray = ActiveTrayType.shapes;
    });
    _saveState();
    _registerElementAction();
  }

  void _convertSelectedShapeToPhotoFrame() {
    if (_selectedType != SelectedElementType.shape || _selectedOverlayId == null) return;
    final idx = _template.shapeLayers.indexWhere((s) => s.id == _selectedOverlayId);
    if (idx == -1) return;
    final shapeLayer = _template.shapeLayers[idx];
    if (shapeLayer.locked || shapeLayer.shape == 'line') return;

    int targetFrameIdx = 2;
    switch (shapeLayer.shape) {
      case 'circle':
        targetFrameIdx = 0;
        break;
      case 'oval':
        targetFrameIdx = 1;
        break;
      case 'square':
      case 'rounded-rectangle':
        targetFrameIdx = 2;
        break;
      case 'arch':
        targetFrameIdx = 3;
        break;
      case 'diamond':
        targetFrameIdx = 4;
        break;
      case 'triangle':
        targetFrameIdx = 6;
        break;
      case 'heart':
        targetFrameIdx = 7;
        break;
      case 'hexagon':
        targetFrameIdx = 8;
        break;
      default:
        targetFrameIdx = 2;
        break;
    }

    setState(() {
      final frameLayer = _ensurePhotoFrameLayer();
      frameLayer.x = shapeLayer.x;
      frameLayer.y = shapeLayer.y;
      frameLayer.width = shapeLayer.width.clamp(0.12, 0.95);
      frameLayer.height = shapeLayer.height.clamp(0.10, 0.95);
      frameLayer.rotation = shapeLayer.rotation;
      frameLayer.zIndex = shapeLayer.zIndex;
      frameLayer.maskShape = targetFrameIdx == 0 ? 'circle' : 'rounded_rect';
      frameLayer.frameStyle = _frameStyleFromIndex(targetFrameIdx);
      _frameShapeIndex = targetFrameIdx;
      _template.shapeLayers.removeAt(idx);
      _selectedType = SelectedElementType.photo;
      _selectedOverlayId = frameLayer.id;
      _activeTray = ActiveTrayType.photo;
    });
    _saveState();
  }

  void _showShapeColorPicker(ShapeLayer? activeShape) {
    Color initialCol = _parseHexColor(activeShape?.color ?? _lastShapeColorHex);
    double r = initialCol.red.toDouble();
    double g = initialCol.green.toDouble();
    double b = initialCol.blue.toDouble();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final currentColor = Color.fromARGB(255, r.round(), g.round(), b.round());
          final hexStr = '#${currentColor.value.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: const Text('Shape Color', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 44,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: currentColor,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _darkBlack, width: 1.5),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const SizedBox(width: 20, child: Text('R', style: TextStyle(fontWeight: FontWeight.bold))),
                    Expanded(
                      child: Slider(
                        value: r,
                        min: 0,
                        max: 255,
                        activeColor: Colors.red,
                        onChanged: (v) => setDialogState(() => r = v),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const SizedBox(width: 20, child: Text('G', style: TextStyle(fontWeight: FontWeight.bold))),
                    Expanded(
                      child: Slider(
                        value: g,
                        min: 0,
                        max: 255,
                        activeColor: Colors.green,
                        onChanged: (v) => setDialogState(() => g = v),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const SizedBox(width: 20, child: Text('B', style: TextStyle(fontWeight: FontWeight.bold))),
                    Expanded(
                      child: Slider(
                        value: b,
                        min: 0,
                        max: 255,
                        activeColor: Colors.blue,
                        onChanged: (v) => setDialogState(() => b = v),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.w700)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _limeAccent,
                  foregroundColor: Colors.black,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: const BorderSide(color: _darkBlack, width: 1.5),
                  ),
                ),
                onPressed: () {
                  setState(() {
                    _lastShapeColorHex = hexStr;
                    if (activeShape != null && !activeShape.locked) {
                      activeShape.color = hexStr;
                    }
                  });
                  _saveState();
                  Navigator.pop(ctx);
                },
                child: const Text('Apply', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showShapeGradientPicker(ShapeLayer? activeShape) {
    final colorPalette = [
      '#D4AF37',
      '#1E293B',
      '#000000',
      '#FFFFFF',
      '#7F1D1D',
      '#1E3A8A',
      '#064E3B',
      '#64748B',
      '#E2E8F0',
    ];

    String color1 = '#D4AF37';
    String color2 = '#1E293B';
    bool isTransparent = false;
    double angle = 135.0;

    final existing = activeShape?.color.trim() ?? '';
    if (existing.startsWith('linear-gradient')) {
      final match = RegExp(r'linear-gradient\((\d+)deg,\s*(#[0-9a-fA-F]{6}),\s*(#[0-9a-fA-F]{6}|transparent)\)')
          .firstMatch(existing);
      if (match != null) {
        angle = double.tryParse(match.group(1)!) ?? 135.0;
        color1 = match.group(2)!.toUpperCase();
        if (match.group(3) == 'transparent') {
          isTransparent = true;
        } else {
          color2 = match.group(3)!.toUpperCase();
        }
      }
    } else if (existing.startsWith('#') && existing.length == 7) {
      color1 = existing.toUpperCase();
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final c2Str = isTransparent ? 'transparent' : color2;
          final cssGradient = 'linear-gradient(${angle.round()}deg, $color1, $c2Str)';
          final rad = angle * (pi / 180.0);
          final previewGradient = LinearGradient(
            begin: Alignment(sin(rad), -cos(rad)),
            end: Alignment(-sin(rad), cos(rad)),
            colors: [
              _parseHexColor(color1),
              isTransparent ? Colors.transparent : _parseHexColor(color2),
            ],
          );

          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: const Text('Shape Gradient', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: previewGradient,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _darkBlack, width: 1.5),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('2-Color', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          selected: !isTransparent,
                          selectedColor: _limeAccent,
                          onSelected: (_) => setDialogState(() => isTransparent = false),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('Fade Out', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          selected: isTransparent,
                          selectedColor: _limeAccent,
                          onSelected: (_) => setDialogState(() => isTransparent = true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text('Start Color', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: colorPalette.map((hex) {
                      final sel = color1 == hex;
                      return GestureDetector(
                        onTap: () => setDialogState(() => color1 = hex),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: _parseHexColor(hex),
                            shape: BoxShape.circle,
                            border: Border.all(color: sel ? _limeAccent : _darkBlack, width: sel ? 3 : 1.2),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  if (!isTransparent) ...[
                    const SizedBox(height: 10),
                    const Text('End Color', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: colorPalette.map((hex) {
                        final sel = color2 == hex;
                        return GestureDetector(
                          onTap: () => setDialogState(() => color2 = hex),
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: _parseHexColor(hex),
                              shape: BoxShape.circle,
                              border: Border.all(color: sel ? _limeAccent : _darkBlack, width: sel ? 3 : 1.2),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Angle', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      Text('${angle.round()}°', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    ],
                  ),
                  Slider(
                    value: angle,
                    min: 0,
                    max: 360,
                    divisions: 24,
                    activeColor: _darkBlack,
                    onChanged: (v) => setDialogState(() => angle = v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.w700)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _limeAccent,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () {
                  setState(() {
                    _lastShapeColorHex = cssGradient;
                    if (activeShape != null && !activeShape.locked) {
                      activeShape.color = cssGradient;
                    }
                  });
                  _saveState();
                  Navigator.pop(ctx);
                },
                child: const Text('Apply', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildShapesTray() {
    ShapeLayer? activeShape;
    if (_selectedType == SelectedElementType.shape && _selectedOverlayId != null) {
      final idx = _template.shapeLayers.indexWhere((s) => s.id == _selectedOverlayId);
      if (idx != -1) activeShape = _template.shapeLayers[idx];
    }

    final shapeOptions = [
      {'label': 'Line', 'type': 'line', 'icon': Icons.horizontal_rule_rounded},
      {'label': 'Square', 'type': 'square', 'icon': Icons.crop_square_rounded},
      {'label': 'Rounded', 'type': 'rounded-rectangle', 'icon': Icons.check_box_outline_blank_rounded},
      {'label': 'Circle', 'type': 'circle', 'icon': Icons.circle_outlined},
      {'label': 'Oval', 'type': 'oval', 'icon': Icons.crop_portrait_rounded},
      {'label': 'Triangle', 'type': 'triangle', 'icon': Icons.change_history_rounded},
      {'label': 'Diamond', 'type': 'diamond', 'icon': Icons.diamond_outlined},
      {'label': 'Arch', 'type': 'arch', 'icon': Icons.architecture_rounded},
      {'label': 'Heart', 'type': 'heart', 'icon': Icons.favorite_border_rounded},
      {'label': 'Hexagon', 'type': 'hexagon', 'icon': Icons.hexagon_outlined},
    ];

    final swatches = [
      '#D4AF37',
      '#1E293B',
      '#000000',
      '#FFFFFF',
      '#7F1D1D',
      '#1E3A8A',
      '#064E3B',
      '#64748B',
      '#E2E8F0',
    ];

    final activeHex = (activeShape?.color ?? _lastShapeColorHex).toUpperCase();
    final isLineSelected = activeShape != null && activeShape.shape == 'line';
    final canConvertToFrame = activeShape != null && !activeShape.locked && activeShape.shape != 'line';

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Row 1: Tap any shape to add it to the canvas
          SizedBox(
            height: 70,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: shapeOptions.length,
              itemBuilder: (context, idx) {
                final opt = shapeOptions[idx];
                final sType = opt['type'] as String;
                final isCurrentType = activeShape?.shape == sType;
                return GestureDetector(
                  onTap: () => _addShapeLayer(sType),
                  child: Container(
                    width: 68,
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                      color: isCurrentType ? _limeAccent : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _darkBlack,
                        width: isCurrentType ? 2.0 : 1.5,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(opt['icon'] as IconData, size: 22, color: _darkBlack),
                        const SizedBox(height: 3),
                        Text(
                          opt['label'] as String,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: _darkBlack,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          // Row 2: Color Swatches + Custom Color + "Use as Frame"
          SizedBox(
            height: 38,
            child: Row(
              children: [
                Expanded(
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: swatches.length + 2,
                    itemBuilder: (context, idx) {
                      if (idx == 0) {
                        return GestureDetector(
                          onTap: () => _showShapeColorPicker(activeShape),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: _darkBlack, width: 1.5),
                            ),
                            alignment: Alignment.center,
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.colorize_rounded, size: 14, color: _darkBlack),
                                SizedBox(width: 3),
                                Text('RGB', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: _darkBlack)),
                              ],
                            ),
                          ),
                        );
                      }
                      if (idx == 1) {
                        final isGrad = activeHex.startsWith('LINEAR-GRADIENT');
                        return GestureDetector(
                          onTap: () => _showShapeGradientPicker(activeShape),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: isGrad ? _limeAccent : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: _darkBlack, width: isGrad ? 2.0 : 1.5),
                            ),
                            alignment: Alignment.center,
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.gradient_rounded, size: 14, color: _darkBlack),
                                SizedBox(width: 3),
                                Text('Grad', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: _darkBlack)),
                              ],
                            ),
                          ),
                        );
                      }
                      final hex = swatches[idx - 2];
                      final col = _parseHexColor(hex);
                      final isSel = activeHex == hex;
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _lastShapeColorHex = hex;
                            if (activeShape != null && !activeShape.locked) {
                              activeShape.color = hex;
                            }
                          });
                          _saveState();
                        },
                        child: Container(
                          width: 30,
                          height: 30,
                          margin: const EdgeInsets.only(right: 6, top: 4, bottom: 4),
                          decoration: BoxDecoration(
                            color: col,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isSel ? _limeAccent : _darkBlack,
                              width: isSel ? 2.8 : 1.4,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (canConvertToFrame) ...[
                  const SizedBox(width: 6),
                  ElevatedButton.icon(
                    onPressed: _convertSelectedShapeToPhotoFrame,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _limeAccent,
                      foregroundColor: Colors.black,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
                      minimumSize: const Size(0, 34),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                        side: const BorderSide(color: _darkBlack, width: 1.5),
                      ),
                    ),
                    icon: const Icon(Icons.crop_free_rounded, size: 14),
                    label: const Text(
                      'Use as Frame',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 4),
          // Row 3: Line Thickness or Border Width slider
          SizedBox(
            height: 36,
            child: activeShape != null
                ? Row(
                    children: [
                      Text(
                        isLineSelected ? 'Thickness:' : 'Outline:',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _darkBlack),
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 4,
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                          ),
                          child: isLineSelected
                              ? Slider(
                                  value: (activeShape.height * _template.height).clamp(3.0, 48.0),
                                  min: 3.0,
                                  max: 48.0,
                                  activeColor: _darkBlack,
                                  thumbColor: _limeAccent,
                                  inactiveColor: const Color(0xFFE2E8F0),
                                  onChanged: (pxVal) {
                                    if (activeShape!.locked) return;
                                    final w = _template.width.toDouble();
                                    final h = _template.height.toDouble();
                                    final centerPx = _getLayerVisualCenterPx(
                                      xPx: activeShape.x * w,
                                      yPx: activeShape.y * h,
                                      widthPx: activeShape.width * w,
                                      heightPx: activeShape.height * h,
                                      rotationDeg: activeShape.rotation,
                                    );
                                    final newTopLeft = _topLeftPxFromVisualCenter(
                                      centerPx: centerPx,
                                      widthPx: activeShape.width * w,
                                      heightPx: pxVal,
                                      rotationDeg: activeShape.rotation,
                                    );
                                    setState(() {
                                      activeShape!.height = pxVal / h;
                                      activeShape.x = newTopLeft.dx / w;
                                      activeShape.y = newTopLeft.dy / h;
                                    });
                                  },
                                  onChangeEnd: (_) => _saveState(),
                                )
                              : Slider(
                                  value: (activeShape.borderWidth * 100.0).clamp(0.0, 8.0),
                                  min: 0.0,
                                  max: 8.0,
                                  activeColor: _darkBlack,
                                  thumbColor: _limeAccent,
                                  inactiveColor: const Color(0xFFE2E8F0),
                                  onChanged: (val) {
                                    if (activeShape!.locked) return;
                                    setState(() {
                                      activeShape!.borderWidth = val / 100.0;
                                    });
                                  },
                                  onChangeEnd: (_) => _saveState(),
                                ),
                        ),
                      ),
                    ],
                  )
                : const Center(
                    child: Text(
                      'Tap any shape above to add it to your memorial design',
                      style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // 6. PHOTO TRAY (Portrait Photo Picker + Equal Size / Width & Height / Move Position Controls)
  Widget _buildPhotoTray() {
    final frameIndex = _template.imageLayers.indexWhere((l) => l.type == 'frame');
    final ImageLayer? frame = frameIndex != -1 ? _template.imageLayers[frameIndex] : null;
    final currentW = (frame?.width ?? 0.6).clamp(0.15, 0.95);
    final currentH = (frame?.height ?? 0.45).clamp(0.12, 0.95);
    final minX = -0.25;
    final maxX = (1.0 - currentW + 0.25).clamp(0.05, 1.1);
    final minY = -0.25;
    final maxY = (1.0 - currentH + 0.25).clamp(0.05, 1.1);
    final currentX = (frame?.x ?? 0.2).clamp(minX, maxX);
    final currentY = (frame?.y ?? 0.2).clamp(minY, maxY);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top Row: Select Portrait Photo + Resize/Move Mode Toggle (Equal | W & H | Move)
          SizedBox(
            height: 40,
            child: Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _pickPhoto,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _limeAccent,
                      foregroundColor: Colors.black,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: const BorderSide(color: _darkBlack, width: 1.5),
                      ),
                    ),
                    icon: const Icon(Icons.photo_library_rounded, size: 16),
                    label: const Text(
                      'Select Photo',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                // Mode Toggle Pill: Equal | W & H | Move
                Container(
                  height: 40,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _darkBlack, width: 1.5),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GestureDetector(
                        onTap: () => setState(() => _photoResizeMode = 0),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: _photoResizeMode == 0 ? _darkBlack : Colors.transparent,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.aspect_ratio_rounded,
                                size: 12,
                                color: _photoResizeMode == 0 ? _limeAccent : const Color(0xFF475569),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                'Equal',
                                style: TextStyle(
                                  color: _photoResizeMode == 0 ? Colors.white : const Color(0xFF334155),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      GestureDetector(
                        onTap: () => setState(() => _photoResizeMode = 1),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: _photoResizeMode == 1 ? _darkBlack : Colors.transparent,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.tune_rounded,
                                size: 12,
                                color: _photoResizeMode == 1 ? _limeAccent : const Color(0xFF475569),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                'W & H',
                                style: TextStyle(
                                  color: _photoResizeMode == 1 ? Colors.white : const Color(0xFF334155),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      GestureDetector(
                        onTap: () => setState(() => _photoResizeMode = 2),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: _photoResizeMode == 2 ? _darkBlack : Colors.transparent,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.open_with_rounded,
                                size: 12,
                                color: _photoResizeMode == 2 ? _limeAccent : const Color(0xFF475569),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                'Move',
                                style: TextStyle(
                                  color: _photoResizeMode == 2 ? Colors.white : const Color(0xFF334155),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Bottom Controls: Mode 0 = Equal Size | Mode 1 = Width & Height | Mode 2 = Move X & Y
          Expanded(
            child: _photoResizeMode == 0
                ? Center(
                    child: SizedBox(
                      height: 36,
                      child: Row(
                        children: [
                          const SizedBox(
                            width: 46,
                            child: Text('Size:', style: TextStyle(color: _darkBlack, fontSize: 12, fontWeight: FontWeight.w800)),
                          ),
                          _buildLargeActionBtn(
                            icon: Icons.remove_rounded,
                            onTap: () => _resizePhotoFrameUniform(currentW - 0.04, saveState: true),
                          ),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 4,
                                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                              ),
                              child: Slider(
                                value: currentW,
                                min: 0.15,
                                max: 0.95,
                                activeColor: _darkBlack,
                                thumbColor: _limeAccent,
                                inactiveColor: const Color(0xFFE2E8F0),
                                onChanged: (val) => _resizePhotoFrameUniform(val, saveState: false),
                                onChangeEnd: (_) => _saveState(),
                              ),
                            ),
                          ),
                          _buildLargeActionBtn(
                            icon: Icons.add_rounded,
                            onTap: () => _resizePhotoFrameUniform(currentW + 0.04, saveState: true),
                          ),
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 38,
                            child: Text(
                              '${(currentW * 100).toInt()}%',
                              style: const TextStyle(color: _darkBlack, fontSize: 11.5, fontWeight: FontWeight.w800),
                              textAlign: TextAlign.right,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : _photoResizeMode == 1
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          // Width Slider
                          SizedBox(
                            height: 36,
                            child: Row(
                              children: [
                                const SizedBox(
                                  width: 52,
                                  child: Text('Width:', style: TextStyle(color: _darkBlack, fontSize: 12, fontWeight: FontWeight.w800)),
                                ),
                                _buildLargeActionBtn(
                                  icon: Icons.remove_rounded,
                                  onTap: () => _resizePhotoFrameWidth(currentW - 0.03, saveState: true),
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 4,
                                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                                      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                                    ),
                                    child: Slider(
                                      value: currentW,
                                      min: 0.15,
                                      max: 0.95,
                                      activeColor: _darkBlack,
                                      thumbColor: _limeAccent,
                                      inactiveColor: const Color(0xFFE2E8F0),
                                      onChanged: (val) => _resizePhotoFrameWidth(val, saveState: false),
                                      onChangeEnd: (_) => _saveState(),
                                    ),
                                  ),
                                ),
                                _buildLargeActionBtn(
                                  icon: Icons.add_rounded,
                                  onTap: () => _resizePhotoFrameWidth(currentW + 0.03, saveState: true),
                                ),
                                const SizedBox(width: 6),
                                SizedBox(
                                  width: 38,
                                  child: Text(
                                    '${(currentW * 100).toInt()}%',
                                    style: const TextStyle(color: _darkBlack, fontSize: 11.5, fontWeight: FontWeight.w800),
                                    textAlign: TextAlign.right,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Height Slider
                          SizedBox(
                            height: 36,
                            child: Row(
                              children: [
                                const SizedBox(
                                  width: 52,
                                  child: Text('Height:', style: TextStyle(color: _darkBlack, fontSize: 12, fontWeight: FontWeight.w800)),
                                ),
                                _buildLargeActionBtn(
                                  icon: Icons.remove_rounded,
                                  onTap: () => _resizePhotoFrameHeight(currentH - 0.03, saveState: true),
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 4,
                                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                                      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                                    ),
                                    child: Slider(
                                      value: currentH,
                                      min: 0.12,
                                      max: 0.95,
                                      activeColor: _darkBlack,
                                      thumbColor: _limeAccent,
                                      inactiveColor: const Color(0xFFE2E8F0),
                                      onChanged: (val) => _resizePhotoFrameHeight(val, saveState: false),
                                      onChangeEnd: (_) => _saveState(),
                                    ),
                                  ),
                                ),
                                _buildLargeActionBtn(
                                  icon: Icons.add_rounded,
                                  onTap: () => _resizePhotoFrameHeight(currentH + 0.03, saveState: true),
                                ),
                                const SizedBox(width: 6),
                                SizedBox(
                                  width: 38,
                                  child: Text(
                                    '${(currentH * 100).toInt()}%',
                                    style: const TextStyle(color: _darkBlack, fontSize: 11.5, fontWeight: FontWeight.w800),
                                    textAlign: TextAlign.right,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          // Horizontal (Left/Right) Position Slider
                          SizedBox(
                            height: 36,
                            child: Row(
                              children: [
                                const SizedBox(
                                  width: 52,
                                  child: Text('Left/Rt:', style: TextStyle(color: _darkBlack, fontSize: 12, fontWeight: FontWeight.w800)),
                                ),
                                _buildLargeActionBtn(
                                  icon: Icons.keyboard_arrow_left_rounded,
                                  onTap: () => _movePhotoFrameX(currentX - 0.02, saveState: true),
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 4,
                                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                                      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                                    ),
                                    child: Slider(
                                      value: currentX,
                                      min: minX,
                                      max: maxX,
                                      activeColor: _darkBlack,
                                      thumbColor: _limeAccent,
                                      inactiveColor: const Color(0xFFE2E8F0),
                                      onChanged: (val) => _movePhotoFrameX(val, saveState: false),
                                      onChangeEnd: (_) => _saveState(),
                                    ),
                                  ),
                                ),
                                _buildLargeActionBtn(
                                  icon: Icons.keyboard_arrow_right_rounded,
                                  onTap: () => _movePhotoFrameX(currentX + 0.02, saveState: true),
                                ),
                                const SizedBox(width: 6),
                                SizedBox(
                                  width: 38,
                                  child: Text(
                                    '${(currentX * 100).toInt()}%',
                                    style: const TextStyle(color: _darkBlack, fontSize: 11.5, fontWeight: FontWeight.w800),
                                    textAlign: TextAlign.right,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Vertical (Up/Down) Position Slider
                          SizedBox(
                            height: 36,
                            child: Row(
                              children: [
                                const SizedBox(
                                  width: 52,
                                  child: Text('Up/Dn:', style: TextStyle(color: _darkBlack, fontSize: 12, fontWeight: FontWeight.w800)),
                                ),
                                _buildLargeActionBtn(
                                  icon: Icons.keyboard_arrow_up_rounded,
                                  onTap: () => _movePhotoFrameY(currentY - 0.02, saveState: true),
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 4,
                                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                                      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                                    ),
                                    child: Slider(
                                      value: currentY,
                                      min: minY,
                                      max: maxY,
                                      activeColor: _darkBlack,
                                      thumbColor: _limeAccent,
                                      inactiveColor: const Color(0xFFE2E8F0),
                                      onChanged: (val) => _movePhotoFrameY(val, saveState: false),
                                      onChangeEnd: (_) => _saveState(),
                                    ),
                                  ),
                                ),
                                _buildLargeActionBtn(
                                  icon: Icons.keyboard_arrow_down_rounded,
                                  onTap: () => _movePhotoFrameY(currentY + 0.02, saveState: true),
                                ),
                                const SizedBox(width: 6),
                                SizedBox(
                                  width: 38,
                                  child: Text(
                                    '${(currentY * 100).toInt()}%',
                                    style: const TextStyle(color: _darkBlack, fontSize: 11.5, fontWeight: FontWeight.w800),
                                    textAlign: TextAlign.right,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  // Item 10: DEDICATED BACKGROUND TRAY
  Widget _buildBackgroundTray() {
    final bgOpacity = _template.background.opacity.clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed: _pickBackgroundPhoto,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _limeAccent,
                      foregroundColor: Colors.black,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: _darkBlack, width: 1.5),
                      ),
                    ),
                    icon: const Icon(Icons.wallpaper_rounded, size: 19),
                    label: const Text(
                      'Upload Photo',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed: () => setState(() => _activeTray = ActiveTrayType.theme),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF1F5F9),
                      foregroundColor: _darkBlack,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: _darkBlack, width: 1.5),
                      ),
                    ),
                    icon: const Icon(Icons.color_lens_outlined, size: 19),
                    label: const Text(
                      'Background Color',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 36,
            child: Row(
              children: [
                const Icon(Icons.opacity_rounded, color: _darkBlack, size: 16),
                const SizedBox(width: 6),
                const Text(
                  'Transparency:',
                  style: TextStyle(color: _darkBlack, fontSize: 12, fontWeight: FontWeight.w800),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 4,
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                    ),
                    child: Slider(
                      value: bgOpacity,
                      min: 0.0,
                      max: 1.0,
                      activeColor: _darkBlack,
                      thumbColor: _limeAccent,
                      inactiveColor: const Color(0xFFE2E8F0),
                      onChanged: (val) {
                        setState(() {
                          _template.background.opacity = val;
                        });
                      },
                      onChangeEnd: (_) => _saveState(),
                    ),
                  ),
                ),
                SizedBox(
                  width: 38,
                  child: Text(
                    '${(bgOpacity * 100).toInt()}%',
                    style: const TextStyle(color: _darkBlack, fontSize: 11.5, fontWeight: FontWeight.w800),
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Item 3: FONTS TRAY (Includes "← Back to Text Settings" button!)
  Widget _buildFontsTray() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: const Color(0xFFF8FAFC),
          child: Row(
            children: [
              InkWell(
                onTap: () => setState(() => _activeTray = ActiveTrayType.text),
                child: Row(
                  children: [
                    const Icon(Icons.arrow_back_rounded, color: _darkBlack, size: 18),
                    const SizedBox(width: 6),
                    const Text(
                      'Back to Text Settings',
                      style: TextStyle(color: _darkBlack, fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            itemCount: allWebGoogleFonts.length,
            itemBuilder: (context, idx) {
              final font = allWebGoogleFonts[idx];
              final isSel = _isFontSelected(font);
              final baseStyle = _getCachedFontStyle(font);
              return ListTile(
                dense: true,
                title: Text(
                  font,
                  style: baseStyle.copyWith(
                    color: isSel ? _darkBlack : const Color(0xFF0F172A),
                    fontSize: 16,
                    fontWeight: isSel ? FontWeight.w900 : FontWeight.w600,
                  ),
                ),
                trailing: isSel
                    ? Container(
                        padding: const EdgeInsets.all(2),
                        decoration: const BoxDecoration(
                          color: _limeAccent,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.check_rounded, color: Colors.black, size: 16),
                      )
                    : null,
                onTap: () {
                  setState(() {
                    if (_selectedType == SelectedElementType.header) _textStyles[SelectedElementType.header]!.font = font;
                    if (_selectedType == SelectedElementType.name) _textStyles[SelectedElementType.name]!.font = font;
                    if (_selectedType == SelectedElementType.dates) _textStyles[SelectedElementType.dates]!.font = font;
                    if (_selectedType == SelectedElementType.tribute) _textStyles[SelectedElementType.tribute]!.font = font;
                  });
                  _updateActiveTextProperty((layer) => layer.fontFamily = font);
                },
              );
            },
          ),
        ),
      ],
    );
  }

  bool _isFontSelected(String font) {
    if (_textStyles.containsKey(_selectedType)) {
      return _textStyles[_selectedType]!.font == font;
    }
    return false;
  }

  // Item 3: COLORS TRAY (Includes "← Back to Text Settings" button!)
  Widget _buildColorsTray() {
    final colors = [
      const Color(0xFF1B2430),
      const Color(0xFF3B4856),
      const Color(0xFFBAFF00), // Lime green in palette too!
      const Color(0xFFD4AF37),
      const Color(0xFF8B5A5A),
      const Color(0xFF2C5E3B),
      const Color(0xFF4A5568),
      const Color(0xFFFFFFFF),
      const Color(0xFF000000),
    ];
    return Column(
      children: [
        if (_selectedType != SelectedElementType.overlay)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: const Color(0xFFF8FAFC),
            child: Row(
              children: [
                InkWell(
                  onTap: () => setState(() => _activeTray = ActiveTrayType.text),
                  child: Row(
                    children: [
                      const Icon(Icons.arrow_back_rounded, color: _darkBlack, size: 18),
                      const SizedBox(width: 6),
                      const Text(
                        'Back to Text Settings',
                        style: TextStyle(color: _darkBlack, fontWeight: FontWeight.w800, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: colors.map((c) {
                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        if (_textStyles.containsKey(_selectedType)) {
                          _textStyles[_selectedType]!.color = c;
                        }
                        if (_selectedType == SelectedElementType.overlay) {
                          final ov = _currentOverlay;
                          if (ov != null) ov.color = c;
                        }
                      });
                      _updateActiveTextProperty((layer) {
                        layer.color = '#${c.value.toRadixString(16).substring(2).toUpperCase()}';
                      });
                    },
                    child: Container(
                      width: 44,
                      height: 44,
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(color: _darkBlack, width: 2),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // Item 5 & 9: SNUG THEME TRAY WITH CUSTOM COLOR PICKER BAR (Zero bottom empty space!)
  Widget _buildThemeTray() {
    final palettes = [
      {'name': 'Pure White', 'color': Colors.white},
      {'name': 'Off-White', 'color': const Color(0xFFFAF9F6)},
      {'name': 'Soft Ivory', 'color': const Color(0xFFFFFDD0)},
      {'name': 'Marble', 'color': const Color(0xFFF9F6F0)},
      {'name': 'Soft Peach', 'color': const Color(0xFFFDF2ED)},
      {'name': 'Rose Quartz', 'color': const Color(0xFFF7EBF0)},
      {'name': 'Dove Grey', 'color': const Color(0xFFF1F5F9)},
      {'name': 'Slate Pearl', 'color': const Color(0xFFE2E8F0)},
      {'name': 'Sage Green', 'color': const Color(0xFFEDF4ED)},
      {'name': 'Dusty Blue', 'color': const Color(0xFFEBF3F8)},
      {'name': 'Navy Tint', 'color': const Color(0xFFE2E8F0)},
      {'name': 'Gold Tint', 'color': const Color(0xFFFBF8EE)},
    ];
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: const Color(0xFFF8FAFC),
            child: GestureDetector(
              onTap: () => setState(() => _activeTray = ActiveTrayType.background),
              child: Row(
                children: const [
                  Icon(Icons.arrow_back_ios_new_rounded, size: 14, color: Color(0xFF1E293B)),
                  SizedBox(width: 6),
                  Text('Back to Background', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF1E293B))),
                ],
              ),
            ),
          ),
          // Item 9: Interactive Custom Color Bar
        Padding(
          padding: const EdgeInsets.only(left: 16, right: 16, top: 10, bottom: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Canvas Color:', style: TextStyle(color: _darkBlack, fontSize: 13, fontWeight: FontWeight.w800)),
              ElevatedButton.icon(
                onPressed: _showCustomColorPicker,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _limeAccent,
                  foregroundColor: Colors.black,
                  elevation: 0,
                  minimumSize: const Size(0, 32),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: _darkBlack, width: 1.5),
                  ),
                ),
                icon: const Icon(Icons.colorize_rounded, size: 16),
                label: const Text('Custom Color +', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 120,
          child: GridView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              childAspectRatio: 2.3,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: palettes.length,
            itemBuilder: (context, idx) {
              final p = palettes[idx];
              final color = p['color'] as Color;
              final hexValue = '#${color.value.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
              final name = p['name'] as String;
              final isSel = _template.background.type == 'color' && 
                            _template.background.value.toUpperCase() == hexValue;
              return InkWell(
                onTap: () => _applyBackgroundColor(hexValue),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isSel ? _limeAccent : _darkBlack,
                      width: isSel ? 2.5 : 1.5,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    name,
                    style: TextStyle(
                      color: color.computeLuminance() > 0.5 ? Colors.black87 : Colors.white,
                      fontSize: 10,
                      fontWeight: isSel ? FontWeight.w900 : FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    ),
    );
  }

  // DEFAULT MAIN STUDIO DOCK (White + Lime Green Pill Indicator + Item 10 Background tool!)
  Widget _buildMainStudioDock() {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(color: Color(0xFFE2E8F0), width: 1),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            _buildDockItem(
              icon: Icons.dashboard_outlined,
              label: 'Templates',
              isActive: _activeTray == ActiveTrayType.templates,
              onTap: () => _toggleTray(ActiveTrayType.templates),
            ),
            _buildDockItem(
              icon: Icons.menu_book_rounded,
              label: 'Verses',
              isActive: _activeTray == ActiveTrayType.verses,
              onTap: () => _toggleTray(ActiveTrayType.verses),
            ),
            _buildDockItem(
              icon: Icons.local_florist_rounded,
              label: 'Flowers',
              isActive: _activeTray == ActiveTrayType.flowers,
              onTap: () => _toggleTray(ActiveTrayType.flowers),
            ),
            _buildDockItem(
              icon: Icons.category_rounded,
              label: 'Shapes',
              isActive: _activeTray == ActiveTrayType.shapes,
              onTap: () => _toggleTray(ActiveTrayType.shapes),
            ),
            _buildDockItem(
              icon: Icons.title_rounded,
              label: 'Text',
              isActive: _activeTray == ActiveTrayType.text,
              onTap: () => _toggleTray(ActiveTrayType.text),
            ),
            _buildDockItem(
              icon: Icons.crop_square_rounded,
              label: 'Frame',
              isActive: _activeTray == ActiveTrayType.frame,
              onTap: () => _toggleTray(ActiveTrayType.frame),
            ),
            _buildDockItem(
              icon: Icons.photo_library_outlined,
              label: 'Photo',
              isActive: _activeTray == ActiveTrayType.photo,
              onTap: () => _toggleTray(ActiveTrayType.photo),
            ),
            _buildDockItem(
              icon: Icons.wallpaper_rounded,
              label: 'Background',
              isActive: _activeTray == ActiveTrayType.background,
              onTap: () => _toggleTray(ActiveTrayType.background),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDockItem({
    required IconData icon,
    required String label,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: EdgeInsets.symmetric(horizontal: isActive ? 12 : 4, vertical: isActive ? 3 : 2),
              decoration: isActive
                  ? BoxDecoration(
                      color: _limeAccent,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _darkBlack, width: 1.5),
                    )
                  : null,
              child: Icon(
                icon,
                color: isActive ? Colors.black : const Color(0xFF475569),
                size: 21,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                color: isActive ? Colors.black : const Color(0xFF475569),
                fontSize: 10.5,
                fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                fontFamily: 'Inter',
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _changeTextSize(double delta) {
    final currentType = _selectedType != SelectedElementType.none &&
            _textStyles.containsKey(_selectedType)
        ? _selectedType
        : SelectedElementType.tribute;

    final style = _textStyles[currentType]!;
    final baseSize = _activeTextLayer != null
        ? (_activeTextLayer!.fontSize * 1080)
        : style.size;
    final newSize = (baseSize + delta).clamp(12.0, 400.0);
    
    setState(() {
      style.size = newSize;
    });
    
    _updateActiveTextProperty((layer) {
      layer.fontSize = newSize / 1080;
    }, saveState: true);
  }

  void _showPositionSheet() {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 116.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Position & Layer', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: _darkBlack)),
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: _darkBlack),
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text('Alignment', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF64748B))),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildActionChip(Icons.vertical_align_top, 'Top', () => _alignSelected('top')),
                _buildActionChip(Icons.vertical_align_center, 'Middle', () => _alignSelected('middle')),
                _buildActionChip(Icons.vertical_align_bottom, 'Bottom', () => _alignSelected('bottom')),
                _buildActionChip(Icons.align_horizontal_left, 'Left', () => _alignSelected('left')),
                _buildActionChip(Icons.align_horizontal_center, 'Center', () => _alignSelected('center')),
                _buildActionChip(Icons.align_horizontal_right, 'Right', () => _alignSelected('right')),
              ],
            ),
            const SizedBox(height: 16),
            const Text('Layer Order', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF64748B))),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: ElevatedButton(onPressed: () => _moveZIndex(1), child: const Text('Forward'))),
                const SizedBox(width: 8),
                Expanded(child: ElevatedButton(onPressed: () => _moveZIndex(-1), child: const Text('Backward'))),
                const SizedBox(width: 8),
                Expanded(child: ElevatedButton(onPressed: () => _moveZIndex(999), child: const Text('To Front'))),
                const SizedBox(width: 8),
                Expanded(child: ElevatedButton(onPressed: () => _moveZIndex(-999), child: const Text('To Back'))),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  void _showNudgeSheet() {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        margin: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 116.0),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Nudge', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            IconButton(icon: const Icon(Icons.arrow_upward), onPressed: () => _nudgeSelected(0, -1)),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => _nudgeSelected(-1, 0)),
                const SizedBox(width: 48),
                IconButton(icon: const Icon(Icons.arrow_forward), onPressed: () => _nudgeSelected(1, 0)),
              ],
            ),
            IconButton(icon: const Icon(Icons.arrow_downward), onPressed: () => _nudgeSelected(0, 1)),
          ],
        ),
      ),
    );
  }

  void _showOpacitySheet() {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          double currentOpacity = 1.0;
          String targetLabel = 'Transparency';

          if (_selectedType == SelectedElementType.overlay && _selectedOverlayId != null) {
            final idx = _overlayItems.indexWhere((i) => i.id == _selectedOverlayId);
            if (idx != -1) currentOpacity = _overlayItems[idx].opacity;
          } else if (_activeTextLayer != null) {
            currentOpacity = _activeTextLayer!.opacity;
          } else if (_selectedType == SelectedElementType.photo) {
            final idx = _template.imageLayers.indexWhere((l) => l.type == 'frame');
            if (idx != -1) currentOpacity = _template.imageLayers[idx].opacity;
          } else if (_selectedType == SelectedElementType.templateImage && _selectedOverlayId != null) {
            final idx = _template.imageLayers.indexWhere((l) => l.id == _selectedOverlayId);
            if (idx != -1) currentOpacity = _template.imageLayers[idx].opacity;
          } else if (_selectedType == SelectedElementType.shape && _selectedOverlayId != null) {
            final idx = _template.shapeLayers.indexWhere((l) => l.id == _selectedOverlayId);
            if (idx != -1) currentOpacity = _template.shapeLayers[idx].opacity;
          } else {
            currentOpacity = _template.background.opacity;
            targetLabel = 'Background Transparency';
          }

          return Padding(
            padding: const EdgeInsets.fromLTRB(24.0, 24.0, 24.0, 124.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(targetLabel, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    Text('${(currentOpacity * 100).toInt()}%', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ],
                ),
                Slider(
                  value: currentOpacity.clamp(0.0, 1.0),
                  min: 0.0,
                  max: 1.0,
                  activeColor: _darkBlack,
                  thumbColor: _limeAccent,
                  inactiveColor: const Color(0xFFE2E8F0),
                  onChanged: (val) {
                    setSheetState(() => currentOpacity = val);
                    setState(() {
                      if (_selectedType == SelectedElementType.overlay && _selectedOverlayId != null) {
                        final idx = _overlayItems.indexWhere((i) => i.id == _selectedOverlayId);
                        if (idx != -1) _overlayItems[idx].opacity = val;
                      } else if (_activeTextLayer != null) {
                        _activeTextLayer!.opacity = val;
                      } else if (_selectedType == SelectedElementType.photo) {
                        final idx = _template.imageLayers.indexWhere((l) => l.type == 'frame');
                        if (idx != -1) _template.imageLayers[idx].opacity = val;
                      } else if (_selectedType == SelectedElementType.templateImage && _selectedOverlayId != null) {
                        final idx = _template.imageLayers.indexWhere((l) => l.id == _selectedOverlayId);
                        if (idx != -1) _template.imageLayers[idx].opacity = val;
                      } else if (_selectedType == SelectedElementType.shape && _selectedOverlayId != null) {
                        final idx = _template.shapeLayers.indexWhere((l) => l.id == _selectedOverlayId);
                        if (idx != -1) _template.shapeLayers[idx].opacity = val;
                      } else {
                        _template.background.opacity = val;
                      }
                    });
                  },
                  onChangeEnd: (_) => _saveState(),
                ),
                const SizedBox(height: 16),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildActionChip(IconData icon, String label, VoidCallback onTap) {
    return ActionChip(
      avatar: Icon(icon, size: 16),
      label: Text(label),
      onPressed: onTap,
    );
  }

  void _alignSelected(String position) {
    setState(() {
      final w = _template.width.toDouble();
      final h = _template.height.toDouble();

      final groupId = _getActiveGroupId();
      if (groupId != null) {
        final members = _getGroupMembers(groupId);
        if (members.length > 1) {
          if (_isGroupLocked(groupId)) return;
          final box = _getGroupAabbPx(members);
          double targetX = box.left;
          double targetY = box.top;
          if (position == 'left') targetX = 0.0;
          if (position == 'right') targetX = w - box.width;
          if (position == 'center') targetX = (w - box.width) / 2.0;
          if (position == 'top') targetY = 0.0;
          if (position == 'middle') targetY = (h - box.height) / 2.0;
          if (position == 'bottom') targetY = h - box.height;

          final deltaX = targetX - box.left;
          final deltaY = targetY - box.top;

          for (final m in members) {
            if (m is CanvasOverlayItem) {
              m.position = Offset(m.position.dx + deltaX, m.position.dy + deltaY);
            } else if (m is ImageLayer) {
              m.x += deltaX / w;
              m.y += deltaY / h;
            } else if (m is ShapeLayer) {
              m.x += deltaX / w;
              m.y += deltaY / h;
            } else if (m is TextLayer) {
              m.x += deltaX / w;
              m.y += deltaY / h;
            }
          }
          return;
        }
      }

      void alignItem(dynamic item, double itemW, double itemH, bool isAbsolute) {
        if (isAbsolute) {
           if (position == 'left') item.position = Offset(0, item.position.dy);
           if (position == 'right') item.position = Offset(w - itemW, item.position.dy);
           if (position == 'center') item.position = Offset((w - itemW) / 2, item.position.dy);
           if (position == 'top') item.position = Offset(item.position.dx, 0);
           if (position == 'middle') item.position = Offset(item.position.dx, (h - itemH) / 2);
           if (position == 'bottom') item.position = Offset(item.position.dx, h - itemH);
        } else {
           if (position == 'left') item.x = 0.0;
           if (position == 'right') item.x = (1.0 - (itemW / w)).clamp(0.0, 1.0);
           if (position == 'center') item.x = (0.5 - ((itemW / w) / 2)).clamp(0.0, 1.0);
           if (position == 'top') item.y = 0.0;
           if (position == 'middle') item.y = (0.5 - ((itemH / h) / 2)).clamp(0.0, 1.0);
           if (position == 'bottom') item.y = (1.0 - (itemH / h)).clamp(0.0, 1.0);
        }
      }

      if (_selectedType == SelectedElementType.overlay && _selectedOverlayId != null) {
        final item = _overlayItems.firstWhere((i) => i.id == _selectedOverlayId);
        final itemW = w * 0.9 * item.scale;
        final itemH = itemW * item.aspectRatio;
        if (!item.locked) alignItem(item, itemW, itemH, true);
      } else if (_selectedType == SelectedElementType.photo) {
        final idx = _template.imageLayers.indexWhere((i) => i.type == 'frame');
        if (idx != -1) {
          final layer = _template.imageLayers[idx];
          if (!layer.locked) alignItem(layer, layer.width * w, layer.height * h, false);
        }
      } else if (_selectedType == SelectedElementType.templateImage && _selectedOverlayId != null) {
        final layer = _template.imageLayers.firstWhere((i) => i.id == _selectedOverlayId);
        if (!layer.locked) alignItem(layer, layer.width * w, layer.height * h, false);
      } else if (_selectedType == SelectedElementType.shape && _selectedOverlayId != null) {
        final idx = _template.shapeLayers.indexWhere((i) => i.id == _selectedOverlayId);
        if (idx != -1) {
          final layer = _template.shapeLayers[idx];
          if (!layer.locked) alignItem(layer, layer.width * w, layer.height * h, false);
        }
      } else if (_activeTextLayer != null) {
        if (!_activeTextLayer!.locked) alignItem(_activeTextLayer!, _activeTextLayer!.width * w, _activeTextLayer!.height * h, false);
      }
    });
    _saveState();
  }

  void _moveZIndex(int delta) {
    setState(() {
      final all = _getAllLayersMetadata();
      all.sort((a, b) => (a['zIndex'] as int).compareTo(b['zIndex'] as int));

      int selectedIdx = -1;
      for (int i = 0; i < all.length; i++) {
        if (_selectedType == SelectedElementType.overlay && _selectedOverlayId != null) {
          if (all[i]['id'] == _selectedOverlayId) selectedIdx = i;
        } else if (_selectedType == SelectedElementType.photo) {
          final obj = all[i]['obj'];
          if ((_selectedOverlayId != null && all[i]['id'] == _selectedOverlayId) ||
              (obj is ImageLayer && obj.type == 'frame')) {
            selectedIdx = i;
          }
        } else if (_selectedType == SelectedElementType.shape && _selectedOverlayId != null) {
          if (all[i]['id'] == _selectedOverlayId) selectedIdx = i;
        } else if (_selectedType == SelectedElementType.templateImage && _selectedOverlayId != null) {
          if (all[i]['id'] == _selectedOverlayId) selectedIdx = i;
        } else if (_activeTextLayer != null) {
          if (all[i]['id'] == _activeTextLayer!.id) selectedIdx = i;
        }
      }

      if (selectedIdx != -1) {
        int targetIdx = (selectedIdx + delta).clamp(0, all.length - 1);
        if (targetIdx != selectedIdx && all.isNotEmpty) {
          final item = all.removeAt(selectedIdx);
          all.insert(targetIdx, item);

          for (int i = 0; i < all.length; i++) {
            final obj = all[i]['obj'];
            final newZ = i + 1;
            if (obj is TextLayer) obj.zIndex = newZ;
            else if (obj is ImageLayer) obj.zIndex = newZ;
            else if (obj is ShapeLayer) obj.zIndex = newZ;
            else if (obj is CanvasOverlayItem) obj.zIndex = newZ;
          }
          _saveState();
        }
      }
    });
  }
  void _nudgeSelected(double dx, double dy) {
    setState(() {
      final double speed = 35.0; // Increased speed for noticeable movement
      final moveX = dx * speed;
      final moveY = dy * speed;

      if (_selectedType == SelectedElementType.overlay && _selectedOverlayId != null) {
        final item = _overlayItems.firstWhere((i) => i.id == _selectedOverlayId);
        if (!item.locked) item.position = Offset(item.position.dx + moveX, item.position.dy + moveY);
      } else if (_selectedType == SelectedElementType.photo) {
        final idx = _template.imageLayers.indexWhere((i) => i.type == 'frame');
        if (idx != -1 && !_template.imageLayers[idx].locked) {
          _template.imageLayers[idx].x += (moveX / _template.width);
          _template.imageLayers[idx].y += (moveY / _template.height);
        }
      } else if ((_selectedType == SelectedElementType.templateImage || _selectedType == SelectedElementType.shape) && _selectedOverlayId != null) {
        // Try image layers
        try {
          final layer = _template.imageLayers.firstWhere((i) => i.id == _selectedOverlayId);
          if (!layer.locked) {
            layer.x += (moveX / _template.width);
            layer.y += (moveY / _template.height);
          }
        } catch (e) {
          // If not in image layers, try shape layers
          try {
            final layer = _template.shapeLayers.firstWhere((i) => i.id == _selectedOverlayId);
            if (!layer.locked) {
              layer.x += (moveX / _template.width);
              layer.y += (moveY / _template.height);
            }
          } catch (e) {}
        }
      } else if (_activeTextLayer != null) {
        if (!_activeTextLayer!.locked) {
          _activeTextLayer!.x += (moveX / _template.width);
          _activeTextLayer!.y += (moveY / _template.height);
        }
      }
    });
    _saveState();
  }

  void _showFlipSheet() {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(24.0, 24.0, 24.0, 124.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Flip', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _buildActionChip(Icons.flip_rounded, 'Flip Horizontal', () {
                  setState(() {
                    if (_selectedType == SelectedElementType.overlay && _selectedOverlayId != null) {
                      final item = _overlayItems.firstWhere((i) => i.id == _selectedOverlayId);
                      item.flipHorizontal = !item.flipHorizontal;
                    } else if (_selectedType == SelectedElementType.photo) {
                      final idx = _template.imageLayers.indexWhere((i) => i.type == 'frame');
                      if (idx != -1) {
                        _template.imageLayers[idx].flipHorizontal =
                            !_template.imageLayers[idx].flipHorizontal;
                      }
                    } else if (_selectedType == SelectedElementType.templateImage && _selectedOverlayId != null) {
                      final idx = _template.imageLayers.indexWhere((i) => i.id == _selectedOverlayId);
                      if (idx != -1) {
                        _template.imageLayers[idx].flipHorizontal =
                            !_template.imageLayers[idx].flipHorizontal;
                      }
                    } else if (_activeTextLayer != null) {
                      _activeTextLayer!.flipHorizontal = !_activeTextLayer!.flipHorizontal;
                    }
                    _saveState();
                  });
                  Navigator.pop(context);
                }),
                _buildActionChip(Icons.flip_rounded, 'Flip Vertical', () {
                  // Actually should be a vertically flipped icon, but flip_rounded is standard
                  setState(() {
                    if (_selectedType == SelectedElementType.overlay && _selectedOverlayId != null) {
                      final item = _overlayItems.firstWhere((i) => i.id == _selectedOverlayId);
                      item.flipVertical = !item.flipVertical;
                    } else if (_selectedType == SelectedElementType.photo) {
                      final idx = _template.imageLayers.indexWhere((i) => i.type == 'frame');
                      if (idx != -1) {
                        _template.imageLayers[idx].flipVertical =
                            !_template.imageLayers[idx].flipVertical;
                      }
                    } else if (_selectedType == SelectedElementType.templateImage && _selectedOverlayId != null) {
                      final idx = _template.imageLayers.indexWhere((i) => i.id == _selectedOverlayId);
                      if (idx != -1) {
                        _template.imageLayers[idx].flipVertical =
                            !_template.imageLayers[idx].flipVertical;
                      }
                    } else if (_activeTextLayer != null) {
                      _activeTextLayer!.flipVertical = !_activeTextLayer!.flipVertical;
                    }
                    _saveState();
                  });
                  Navigator.pop(context);
                }),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Future<void> _cropSelectedImage() async {
    if (_selectedType != SelectedElementType.photo) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cropping is only supported for the main photo.')),
      );
      return;
    }

    String? imagePath = _localPhotoPath;

    if (imagePath == null) {
      // Download the template's default frame photo
      final layer = _template.imageLayers.firstWhere((i) => i.type == 'frame');
      final url = layer.url;
      if (url != null && url.isNotEmpty) {
        try {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Downloading photo for cropping...')),
          );
          final response = await http.get(Uri.parse(url));
          final documentDirectory = await getTemporaryDirectory();
          final file = File("${documentDirectory.path}/temp_photo_to_crop.png");
          await file.writeAsBytes(response.bodyBytes);
          imagePath = file.path;
        } catch (e) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error downloading image: $e')),
          );
          return;
        }
      }
    }

    if (imagePath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please upload a photo first to crop.')),
      );
      return;
    }

    try {
      final croppedFile = await ImageCropper().cropImage(
        sourcePath: imagePath,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: 'Crop Photo',
            toolbarColor: _darkBlack,
            toolbarWidgetColor: Colors.white,
            initAspectRatio: CropAspectRatioPreset.original,
            lockAspectRatio: false,
          ),
          IOSUiSettings(
            title: 'Crop Photo',
          ),
        ],
      );

      if (croppedFile != null) {
        setState(() {
          _localPhotoPath = croppedFile.path;
        });
        _saveState();
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cropping failed: $e')),
      );
    }
  }

  Widget _buildSecondaryToolbar() {
    return Container(
      height: 60,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1),
        ),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          _buildSecondaryToolbarButton(
            icon: Icons.layers_outlined,
            label: 'Layers',
            onTap: () {
              setState(() {
                _isLayersPanelOpen = true;
              });
            },
          ),
          _buildSecondaryToolbarButton(
            icon: Icons.compress_rounded,
            label: 'Position',
            onTap: _showPositionSheet,
          ),
          if (_selectedType != SelectedElementType.none)
            _buildSecondaryToolbarButton(
              icon: Icons.rotate_90_degrees_cw_rounded,
              label: 'Rotate',
              onTap: _showRotateSheet,
            ),
          if (_selectedType != SelectedElementType.none)
            _buildSecondaryToolbarButton(
              icon: _isSelectedElementLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
              label: _isSelectedElementLocked ? 'Unlock' : 'Lock',
              onTap: () => _toggleLayerLock(_getCurrentlySelectedLayerObject()),
            ),
          _buildSecondaryToolbarButton(
            icon: Icons.open_with_rounded,
            label: 'Nudge',
            onTap: _showNudgeSheet,
          ),
          _buildSecondaryToolbarButton(
            icon: Icons.opacity_rounded,
            label: 'Transparency',
            onTap: _showOpacitySheet,
          ),
          _buildSecondaryToolbarButton(
            icon: Icons.flip_rounded,
            label: 'Flip',
            onTap: _showFlipSheet,
          ),
          _buildSecondaryToolbarButton(
            icon: Icons.copy_rounded,
            label: 'Duplicate',
            onTap: _duplicateSelected,
          ),
          _buildSecondaryToolbarButton(
            icon: Icons.group_work_outlined,
            label: 'Group',
            onTap: _showGroupSheet,
          ),
          if (_getActiveGroupId() != null && _getGroupMembers(_getActiveGroupId()!).length > 1)
            _buildSecondaryToolbarButton(
              icon: Icons.link_off_rounded,
              label: 'Ungroup',
              onTap: _ungroupCurrentGroup,
            ),
          _buildSecondaryToolbarButton(
            icon: _snapEnabled ? Icons.grid_on_rounded : Icons.grid_off_rounded,
            label: _snapEnabled ? 'Snap: On' : 'Snap: Off',
            onTap: () => setState(() => _snapEnabled = !_snapEnabled),
          ),
        ],
      ),
    );
  }

  void _showRotateSheet() {
    final targetObj = _getCurrentlySelectedLayerObject();
    if (targetObj == null) return;
    if (_isSelectedElementLocked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unlock this element first to rotate it.')),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          final currentObj = _getCurrentlySelectedLayerObject();
          double deg = _getLayerRotationDeg(currentObj);
          // Map 0..360 to -180..+180 for intuitive slider centering
          double signedDeg = deg > 180.0 ? deg - 360.0 : deg;

          void applyAngle(double newSignedDeg, {bool commit = false}) {
            _rotateLayerAroundCenter(currentObj, newSignedDeg, saveState: commit);
            setSheetState(() {});
          }

          return Padding(
            padding: const EdgeInsets.fromLTRB(20.0, 20.0, 20.0, 116.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Rotate Element', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _darkBlack)),
                    Text('${signedDeg.round()}°', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _darkBlack)),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _buildActionChip(Icons.rotate_left_rounded, '-90°', () => applyAngle(signedDeg - 90.0, commit: true)),
                    _buildActionChip(Icons.rotate_left_rounded, '-45°', () => applyAngle(signedDeg - 45.0, commit: true)),
                    _buildActionChip(Icons.restart_alt_rounded, '0° Reset', () => applyAngle(0.0, commit: true)),
                    _buildActionChip(Icons.rotate_right_rounded, '+45°', () => applyAngle(signedDeg + 45.0, commit: true)),
                    _buildActionChip(Icons.rotate_right_rounded, '+90°', () => applyAngle(signedDeg + 90.0, commit: true)),
                  ],
                ),
                const SizedBox(height: 12),
                Slider(
                  value: signedDeg.clamp(-180.0, 180.0),
                  min: -180.0,
                  max: 180.0,
                  activeColor: _darkBlack,
                  thumbColor: _limeAccent,
                  inactiveColor: const Color(0xFFE2E8F0),
                  onChanged: (val) => applyAngle(val, commit: false),
                  onChangeEnd: (_) => _saveState(),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _duplicateSelected() {
    if (_isSelectedElementLocked) return;
    setState(() {
      if (_selectedType == SelectedElementType.overlay && _selectedOverlayId != null) {
        final item = _overlayItems.firstWhere((i) => i.id == _selectedOverlayId);
        final newItem = item.clone();
        newItem.id = 'item_${DateTime.now().millisecondsSinceEpoch}';
        newItem.position = Offset(item.position.dx + 24, item.position.dy + 24);
        newItem.zIndex = _getNextTopZIndex();
        _overlayItems.add(newItem);
        _selectedOverlayId = newItem.id;
      } else if (_selectedType == SelectedElementType.templateImage && _selectedOverlayId != null) {
        final layer = _template.imageLayers.firstWhere((i) => i.id == _selectedOverlayId);
        final newLayer = layer.copyWith(
          x: layer.x + 0.02,
          y: layer.y + 0.02,
          zIndex: _getNextTopZIndex(),
        );
        newLayer.id = 'img_${DateTime.now().millisecondsSinceEpoch}';
        _template.imageLayers.add(newLayer);
        _selectedOverlayId = newLayer.id;
      } else if (_selectedType == SelectedElementType.shape && _selectedOverlayId != null) {
        final layer = _template.shapeLayers.firstWhere((i) => i.id == _selectedOverlayId);
        final newLayer = layer.copyWith(
          x: layer.x + 0.02,
          y: layer.y + 0.02,
          zIndex: _getNextTopZIndex(),
        );
        newLayer.id = 'shape_${DateTime.now().millisecondsSinceEpoch}';
        _template.shapeLayers.add(newLayer);
        _selectedOverlayId = newLayer.id;
      } else if (_activeTextLayer != null) {
        final newTextLayer = _activeTextLayer!.copyWith(
          x: _activeTextLayer!.x + 0.02,
          y: _activeTextLayer!.y + 0.02,
          zIndex: _getNextTopZIndex(),
        );
        newTextLayer.id = 'txt_${DateTime.now().millisecondsSinceEpoch}';
        _template.textLayers.add(newTextLayer);
        _activeTextLayer = newTextLayer;
        _selectedType = SelectedElementType.tribute;
      }
    });
    _saveState();
    _registerElementAction();
  }

  void _showGroupSheet() {
    // Find currently active/selected layer id and its groupId
    String? selectedId;
    String? selectedGroupId;

    if (_selectedType == SelectedElementType.overlay && _selectedOverlayId != null) {
      selectedId = _selectedOverlayId;
      try {
        final item = _overlayItems.firstWhere((i) => i.id == selectedId);
        selectedGroupId = item.groupId;
      } catch (_) {}
    } else if (_selectedType == SelectedElementType.templateImage && _selectedOverlayId != null) {
      selectedId = _selectedOverlayId;
      try {
        final layer = _template.imageLayers.firstWhere((i) => i.id == selectedId);
        selectedGroupId = layer.groupId;
      } catch (_) {}
    } else if (_selectedType == SelectedElementType.shape && _selectedOverlayId != null) {
      selectedId = _selectedOverlayId;
      try {
        final layer = _template.shapeLayers.firstWhere((i) => i.id == selectedId);
        selectedGroupId = layer.groupId;
      } catch (_) {}
    } else if (_activeTextLayer != null) {
      selectedId = _activeTextLayer!.id;
      selectedGroupId = _activeTextLayer!.groupId;
    } else if (_selectedType == SelectedElementType.photo) {
      try {
        final layer = _template.imageLayers.firstWhere((i) => i.type == 'frame');
        selectedId = layer.id;
        selectedGroupId = layer.groupId;
      } catch (_) {}
    }

    final allLayers = _getAllLayersMetadata();
    
    // Set of selected layer IDs in the checklist
    final checkedIds = <String>{};
    
    // Pre-populate checkedIds
    if (selectedGroupId != null && selectedGroupId.isNotEmpty) {
      for (var l in allLayers) {
        final obj = l['obj'];
        String? gid;
        if (obj is TextLayer) gid = obj.groupId;
        else if (obj is ImageLayer) gid = obj.groupId;
        else if (obj is ShapeLayer) gid = obj.groupId;
        else if (obj is CanvasOverlayItem) gid = obj.groupId;
        
        if (gid == selectedGroupId) {
          checkedIds.add(l['id'] as String);
        }
      }
    } else if (selectedId != null) {
      checkedIds.add(selectedId);
    }

    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 116.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Group Layers', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: _darkBlack)),
                    if (selectedGroupId != null && selectedGroupId.isNotEmpty)
                      TextButton.icon(
                        icon: const Icon(Icons.link_off_rounded, color: Colors.redAccent, size: 18),
                        label: const Text('Ungroup All', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
                        onPressed: () {
                          setState(() {
                            for (var l in _template.textLayers) {
                              if (l.groupId == selectedGroupId) l.groupId = null;
                            }
                            for (var l in _template.imageLayers) {
                              if (l.groupId == selectedGroupId) l.groupId = null;
                            }
                            for (var l in _template.shapeLayers) {
                              if (l.groupId == selectedGroupId) l.groupId = null;
                            }
                            for (var l in _overlayItems) {
                              if (l.groupId == selectedGroupId) l.groupId = null;
                            }
                          });
                          _saveState();
                          Navigator.pop(context);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text('Select the items you want to group together. Moving any item in the group will move them all.', 
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.25),
                  child: ListView(
                    shrinkWrap: true,
                    children: allLayers.map((l) {
                      final id = l['id'] as String;
                      final isChecked = checkedIds.contains(id);
                      return CheckboxListTile(
                        value: isChecked,
                        activeColor: _limeAccent,
                        checkColor: Colors.black,
                        title: Text(l['title'] as String, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                        secondary: Icon(l['icon'] as IconData, color: isChecked ? _limeAccent : const Color(0xFF64748B)),
                        onChanged: (val) {
                          setSheetState(() {
                            if (val == true) {
                              checkedIds.add(id);
                            } else {
                              checkedIds.remove(id);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _limeAccent,
                          foregroundColor: Colors.black,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                            side: const BorderSide(color: _darkBlack, width: 1.5),
                          ),
                        ),
                        onPressed: checkedIds.length < 2 ? null : () {
                          final newGroupId = DateTime.now().millisecondsSinceEpoch.toString();
                          setState(() {
                            // Assign groupId to checked elements, clear for unchecked elements that were part of this group
                            for (var l in _template.textLayers) {
                              if (checkedIds.contains(l.id)) {
                                l.groupId = newGroupId;
                              } else if (l.groupId == selectedGroupId) {
                                l.groupId = null;
                              }
                            }
                            for (var l in _template.imageLayers) {
                              if (checkedIds.contains(l.id)) {
                                l.groupId = newGroupId;
                              } else if (l.groupId == selectedGroupId) {
                                l.groupId = null;
                              }
                            }
                            for (var l in _template.shapeLayers) {
                              if (checkedIds.contains(l.id)) {
                                l.groupId = newGroupId;
                              } else if (l.groupId == selectedGroupId) {
                                l.groupId = null;
                              }
                            }
                            for (var l in _overlayItems) {
                              if (checkedIds.contains(l.id)) {
                                l.groupId = newGroupId;
                              } else if (l.groupId == selectedGroupId) {
                                l.groupId = null;
                              }
                            }
                          });
                          _saveState();
                          Navigator.pop(context);
                        },
                        child: const Text('Group Selected', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSecondaryToolbarButton({required IconData icon, required String label, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: const Color(0xFF1E293B)),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF475569))),
          ],
        ),
      ),
    );
  }

  /// Top-level selection controls overlay (4 center-based corner resize handles +
  /// on-canvas rotate drag handle + upright floating Lock / Tap-to-Unlock pill).
  /// Rendered in 1080x1920 canvas coordinates so handles are never clipped by child Stack bounds
  /// and never blocked by higher-zIndex layers.
  Widget _buildActiveSelectionControlsOverlay() {
    final layerObj = _getCurrentlySelectedLayerObject();
    if (layerObj == null || _isExporting) return const SizedBox.shrink();

    final w = _template.width.toDouble();
    final h = _template.height.toDouble();

    final activeGid = _getActiveGroupId();
    final groupMembers = activeGid != null ? _getGroupMembers(activeGid) : const [];
    final bool isGroupActive = activeGid != null && groupMembers.length > 1;

    if (isGroupActive) {
      final isLocked = _isGroupLocked(activeGid!);
      final groupAabb = _getGroupAabbPx(groupMembers);
      final borderColor = isLocked ? const Color(0xFFF59E0B) : _limeAccent;

      final tl = Offset(groupAabb.left, groupAabb.top);
      final tr = Offset(groupAabb.right, groupAabb.top);
      final bl = Offset(groupAabb.left, groupAabb.bottom);
      final br = Offset(groupAabb.right, groupAabb.bottom);

      final bottomMid = Offset(groupAabb.center.dx, groupAabb.bottom);
      final rotateCenter = Offset(
        groupAabb.center.dx,
        (groupAabb.bottom + 88.0).clamp(52.0, h - 52.0),
      );

      final minY = groupAabb.top;
      final maxY = groupAabb.bottom;
      final midX = groupAabb.center.dx;

      double pillCenterY = minY - 64.0;
      if (pillCenterY < 48.0) {
        final candidateBelow = maxY + (isLocked ? 64.0 : 156.0);
        pillCenterY = candidateBelow <= h - 48.0
            ? candidateBelow
            : ((minY + maxY) * 0.5).clamp(48.0, h - 48.0);
      }
      final pillWidth = isLocked ? 450.0 : 320.0;
      final pillHeight = 72.0;
      final pillCenterX = midX.clamp(pillWidth * 0.5 + 12.0, w - pillWidth * 0.5 - 12.0);

      return Positioned.fill(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // Unified Group Bounding Box
            Positioned(
              left: groupAabb.left,
              top: groupAabb.top,
              width: groupAabb.width,
              height: groupAabb.height,
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: borderColor, width: 3.5),
                    borderRadius: BorderRadius.circular(8),
                    color: borderColor.withOpacity(0.08),
                  ),
                ),
              ),
            ),
            if (!isLocked) ...[
              // Stem line to rotate handle
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _RotationStemPainter(
                      start: bottomMid,
                      end: rotateCenter,
                      color: _limeAccent,
                    ),
                  ),
                ),
              ),
              // 4 Corner Handles for the group
              _buildCanvasCornerHandle(
                center: tl,
                onPanUpdate: (d) => _resizeGroupFromCorner(activeGid, -1.0, -1.0, d.delta),
              ),
              _buildCanvasCornerHandle(
                center: tr,
                onPanUpdate: (d) => _resizeGroupFromCorner(activeGid, 1.0, -1.0, d.delta),
              ),
              _buildCanvasCornerHandle(
                center: bl,
                onPanUpdate: (d) => _resizeGroupFromCorner(activeGid, -1.0, 1.0, d.delta),
              ),
              _buildCanvasCornerHandle(
                center: br,
                onPanUpdate: (d) => _resizeGroupFromCorner(activeGid, 1.0, 1.0, d.delta),
              ),
              // On-Canvas Group Rotate Handle
              Positioned(
                left: rotateCenter.dx - 52.0,
                top: rotateCenter.dy - 52.0,
                width: 104.0,
                height: 104.0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (details) {
                    final canvasBox = _repaintKey.currentContext?.findRenderObject() as RenderBox?;
                    if (canvasBox == null) return;
                    final p = canvasBox.globalToLocal(details.globalPosition);
                    _rotateHandleCenterPx = groupAabb.center;
                    _rotateHandleStartAngleRad = atan2(
                      p.dy - _rotateHandleCenterPx.dy,
                      p.dx - _rotateHandleCenterPx.dx,
                    );
                    _rotateHandleBaseDeg = 0.0;
                  },
                  onPanUpdate: (details) {
                    final canvasBox = _repaintKey.currentContext?.findRenderObject() as RenderBox?;
                    if (canvasBox == null) return;
                    final p = canvasBox.globalToLocal(details.globalPosition);
                    final curAngleRad = atan2(
                      p.dy - _rotateHandleCenterPx.dy,
                      p.dx - _rotateHandleCenterPx.dx,
                    );
                    final deltaDeg = (curAngleRad - _rotateHandleStartAngleRad) * (180.0 / pi);
                    _rotateHandleStartAngleRad = curAngleRad;
                    _rotateGroupAroundCenter(activeGid, _rotateHandleCenterPx, deltaDeg);
                  },
                  onPanEnd: (_) => _saveState(),
                  child: Center(
                    child: Container(
                      width: 68.0,
                      height: 68.0,
                      decoration: BoxDecoration(
                        color: _limeAccent,
                        shape: BoxShape.circle,
                        border: Border.all(color: _darkBlack, width: 3.5),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.24),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.rotate_right_rounded,
                        color: Colors.black,
                        size: 38.0,
                      ),
                    ),
                  ),
                ),
              ),
            ],
            // Upright On-Canvas Lock / Tap-to-Unlock Floating Pill for the group
            Positioned(
              left: pillCenterX - pillWidth * 0.5,
              top: pillCenterY - pillHeight * 0.5,
              width: pillWidth,
              height: pillHeight,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _toggleGroupLock(activeGid),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 12.0),
                    decoration: BoxDecoration(
                      color: isLocked ? const Color(0xFFFEF3C7) : const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(36.0),
                      border: Border.all(
                        color: isLocked ? const Color(0xFFD97706) : _limeAccent,
                        width: 3.0,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.26),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                          size: 32.0,
                          color: isLocked ? const Color(0xFFB45309) : _limeAccent,
                        ),
                        const SizedBox(width: 10.0),
                        Text(
                          isLocked ? 'Locked Group • Tap to Unlock' : 'Group (${groupMembers.length}) • Lock',
                          style: TextStyle(
                            color: isLocked ? const Color(0xFF78350F) : Colors.white,
                            fontSize: 26.0,
                            fontWeight: FontWeight.w800,
                            fontFamily: 'Inter',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    double rawXPx = 0;
    double rawYPx = 0;
    double rawWidthPx = 100;
    double rawHeightPx = 100;
    double rotDeg = 0;
    bool isLocked = false;
    SelectedElementType activeElemType = _selectedType;

    if (layerObj is CanvasOverlayItem) {
      rawXPx = layerObj.position.dx;
      rawYPx = layerObj.position.dy;
      rawWidthPx = layerObj.graphic.isImageOverlay
          ? (w * 0.9 * layerObj.scale)
          : (layerObj.graphic.defaultSize * layerObj.scale);
      rawHeightPx = layerObj.graphic.isImageOverlay ? (rawWidthPx * layerObj.aspectRatio) : rawWidthPx;
      rotDeg = layerObj.rotation;
      isLocked = layerObj.locked;
    } else if (layerObj is ImageLayer) {
      rawXPx = layerObj.x * w;
      rawYPx = layerObj.y * h;
      rawWidthPx = layerObj.width * w;
      rawHeightPx = layerObj.height * h;
      rotDeg = layerObj.rotation;
      isLocked = layerObj.locked;
    } else if (layerObj is ShapeLayer) {
      rawXPx = layerObj.x * w;
      rawYPx = layerObj.y * h;
      rawWidthPx = layerObj.width * w;
      rawHeightPx = layerObj.height * h;
      rotDeg = layerObj.rotation;
      isLocked = layerObj.locked;
    } else if (layerObj is TextLayer) {
      rawXPx = layerObj.x * w;
      rawYPx = layerObj.y * h;
      rawWidthPx = layerObj.width * w;
      rawHeightPx = _estimateTextLayerHeightPx(layerObj);
      rotDeg = layerObj.rotation;
      isLocked = layerObj.locked;
    } else {
      return const SizedBox.shrink();
    }

    final rad = rotDeg * (pi / 180.0);
    final cosR = cos(rad);
    final sinR = sin(rad);

    // For very thin lines, give visual corner box a comfortable 28px height centered on the line
    final boxPadY = rawHeightPx < 28.0 ? (28.0 - rawHeightPx) * 0.5 : 0.0;
    final boxHeightPx = rawHeightPx + 2.0 * boxPadY;

    Offset localToCanvas(double lx, double ly) {
      final adjustedLy = ly - boxPadY;
      return Offset(
        rawXPx + lx * cosR - adjustedLy * sinR,
        rawYPx + lx * sinR + adjustedLy * cosR,
      );
    }

    Offset clampCanvasPt(Offset p, double margin) => Offset(
          p.dx.clamp(margin, w - margin),
          p.dy.clamp(margin, h - margin),
        );

    final tl = clampCanvasPt(localToCanvas(0, 0), 26.0);
    final tr = clampCanvasPt(localToCanvas(rawWidthPx, 0), 26.0);
    final bl = clampCanvasPt(localToCanvas(0, boxHeightPx), 26.0);
    final br = clampCanvasPt(localToCanvas(rawWidthPx, boxHeightPx), 26.0);

    // Bottom-center rotated handle position (88px outward along rotated bottom normal)
    final bottomMid = localToCanvas(rawWidthPx * 0.5, boxHeightPx);
    final rawRotateCenter = Offset(
      bottomMid.dx - 88.0 * sinR,
      bottomMid.dy + 88.0 * cosR,
    );
    final rotateCenter = clampCanvasPt(rawRotateCenter, 52.0);

    // Upright Lock / Tap-to-Unlock pill position above (or below if near y=0) the rotated AABB
    final minY = [tl.dy, tr.dy, bl.dy, br.dy].reduce(min);
    final maxY = [tl.dy, tr.dy, bl.dy, br.dy].reduce(max);
    final midX = (tl.dx + tr.dx + bl.dx + br.dx) * 0.25;

    double pillCenterY = minY - 64.0;
    if (pillCenterY < 48.0) {
      // If rotate handle is also below maxY, offset lock pill slightly or place inside
      final candidateBelow = maxY + (isLocked ? 64.0 : 156.0);
      pillCenterY = candidateBelow <= h - 48.0
          ? candidateBelow
          : ((minY + maxY) * 0.5).clamp(48.0, h - 48.0);
    }
    final pillWidth = isLocked ? 410.0 : 210.0;
    final pillHeight = 72.0;
    final pillCenterX = midX.clamp(pillWidth * 0.5 + 12.0, w - pillWidth * 0.5 - 12.0);

    void handleCornerDrag(double sx, double sy, Offset canvasDelta) {
      if (isLocked) return;
      if (layerObj is CanvasOverlayItem) {
        _resizeOverlayFromCorner(item: layerObj, sx: sx, sy: sy, canvasDelta: canvasDelta);
      } else if (layerObj is TextLayer) {
        _resizeTextLayerFromCorner(
          layer: layerObj,
          elementType: activeElemType,
          sx: sx,
          sy: sy,
          canvasDelta: canvasDelta,
        );
      } else {
        _resizeBoxLayerFromCorner(layer: layerObj, sx: sx, sy: sy, canvasDelta: canvasDelta);
      }
    }

    return Positioned.fill(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (!isLocked) ...[
            // Stem line connecting bottom-center of selection box to rotate handle
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _RotationStemPainter(
                    start: bottomMid,
                    end: rotateCenter,
                    color: _limeAccent,
                  ),
                ),
              ),
            ),
            // 4 Center-Based Corner Resize Handles
            _buildCanvasCornerHandle(
              center: tl,
              onPanUpdate: (d) => handleCornerDrag(-1.0, -1.0, d.delta),
            ),
            _buildCanvasCornerHandle(
              center: tr,
              onPanUpdate: (d) => handleCornerDrag(1.0, -1.0, d.delta),
            ),
            _buildCanvasCornerHandle(
              center: bl,
              onPanUpdate: (d) => handleCornerDrag(-1.0, 1.0, d.delta),
            ),
            _buildCanvasCornerHandle(
              center: br,
              onPanUpdate: (d) => handleCornerDrag(1.0, 1.0, d.delta),
            ),
            // On-Canvas Circular Rotate Drag Handle
            Positioned(
              left: rotateCenter.dx - 52.0,
              top: rotateCenter.dy - 52.0,
              width: 104.0,
              height: 104.0,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (details) {
                  final canvasBox = _repaintKey.currentContext?.findRenderObject() as RenderBox?;
                  if (canvasBox == null) return;
                  final p = canvasBox.globalToLocal(details.globalPosition);
                  _rotateHandleCenterPx = _getLayerVisualCenterPx(
                    xPx: rawXPx,
                    yPx: rawYPx,
                    widthPx: rawWidthPx,
                    heightPx: rawHeightPx,
                    rotationDeg: rotDeg,
                  );
                  _rotateHandleStartAngleRad = atan2(
                    p.dy - _rotateHandleCenterPx.dy,
                    p.dx - _rotateHandleCenterPx.dx,
                  );
                  _rotateHandleBaseDeg = rotDeg;
                },
                onPanUpdate: (details) {
                  final canvasBox = _repaintKey.currentContext?.findRenderObject() as RenderBox?;
                  if (canvasBox == null) return;
                  final p = canvasBox.globalToLocal(details.globalPosition);
                  final curAngleRad = atan2(
                    p.dy - _rotateHandleCenterPx.dy,
                    p.dx - _rotateHandleCenterPx.dx,
                  );
                  final deltaDeg = (curAngleRad - _rotateHandleStartAngleRad) * (180.0 / pi);
                  double newDeg = (_rotateHandleBaseDeg + deltaDeg) % 360.0;
                  if (newDeg < 0) newDeg += 360.0;
                  for (final snap in const [0.0, 90.0, 180.0, 270.0, 360.0]) {
                    if ((newDeg - snap).abs() < 3.0) {
                      newDeg = snap == 360.0 ? 0.0 : snap;
                      break;
                    }
                  }
                  setState(() {
                    if (layerObj is CanvasOverlayItem) {
                      layerObj.rotation = newDeg;
                      layerObj.position = _topLeftPxFromVisualCenter(
                        centerPx: _rotateHandleCenterPx,
                        widthPx: rawWidthPx,
                        heightPx: rawHeightPx,
                        rotationDeg: newDeg,
                      );
                    } else if (layerObj is ImageLayer) {
                      layerObj.rotation = newDeg;
                      final tlPx = _topLeftPxFromVisualCenter(
                        centerPx: _rotateHandleCenterPx,
                        widthPx: rawWidthPx,
                        heightPx: rawHeightPx,
                        rotationDeg: newDeg,
                      );
                      layerObj.x = tlPx.dx / w;
                      layerObj.y = tlPx.dy / h;
                    } else if (layerObj is ShapeLayer) {
                      layerObj.rotation = newDeg;
                      final tlPx = _topLeftPxFromVisualCenter(
                        centerPx: _rotateHandleCenterPx,
                        widthPx: rawWidthPx,
                        heightPx: rawHeightPx,
                        rotationDeg: newDeg,
                      );
                      layerObj.x = tlPx.dx / w;
                      layerObj.y = tlPx.dy / h;
                    } else if (layerObj is TextLayer) {
                      layerObj.rotation = newDeg;
                      final tlPx = _topLeftPxFromVisualCenter(
                        centerPx: _rotateHandleCenterPx,
                        widthPx: rawWidthPx,
                        heightPx: rawHeightPx,
                        rotationDeg: newDeg,
                      );
                      layerObj.x = tlPx.dx / w;
                      layerObj.y = tlPx.dy / h;
                    }
                  });
                },
                onPanEnd: (_) => _saveState(),
                child: Center(
                  child: Container(
                    width: 68.0,
                    height: 68.0,
                    decoration: BoxDecoration(
                      color: _limeAccent,
                      shape: BoxShape.circle,
                      border: Border.all(color: _darkBlack, width: 3.5),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.24),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.rotate_right_rounded,
                      color: Colors.black,
                      size: 38.0,
                    ),
                  ),
                ),
              ),
            ),
          ],
          // Upright On-Canvas Lock / Tap-to-Unlock Floating Pill
          Positioned(
            left: pillCenterX - pillWidth * 0.5,
            top: pillCenterY - pillHeight * 0.5,
            width: pillWidth,
            height: pillHeight,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _toggleLayerLock(layerObj),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 12.0),
                  decoration: BoxDecoration(
                    color: isLocked ? const Color(0xFFFEF3C7) : const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(36.0),
                    border: Border.all(
                      color: isLocked ? const Color(0xFFD97706) : _limeAccent,
                      width: 3.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.26),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                        size: 32.0,
                        color: isLocked ? const Color(0xFFB45309) : _limeAccent,
                      ),
                      const SizedBox(width: 10.0),
                      Text(
                        isLocked ? 'Locked • Tap to Unlock' : 'Lock',
                        style: TextStyle(
                          color: isLocked ? const Color(0xFF78350F) : Colors.white,
                          fontSize: 26.0,
                          fontWeight: FontWeight.w800,
                          fontFamily: 'Inter',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCanvasCornerHandle({
    required Offset center,
    required void Function(DragUpdateDetails details) onPanUpdate,
  }) {
    return Positioned(
      left: center.dx - 36.0,
      top: center.dy - 36.0,
      width: 72.0,
      height: 72.0,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: onPanUpdate,
        onPanEnd: (_) => _saveState(),
        child: Center(
          child: Container(
            width: 28.0,
            height: 28.0,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: _darkBlack, width: 3.0),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.20),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _getAllLayersMetadata() {
    final all = <Map<String, dynamic>>[];
    for (int i = 0; i < _template.textLayers.length; i++) {
      final layer = _template.textLayers[i];
      final title = i == 0 ? 'Header' : i == 1 ? 'Name' : i == 2 ? 'Dates' : 'Tribute';
      all.add({
        'id': layer.id,
        'zIndex': layer.zIndex,
        'type': 'text',
        'title': 'Text: $title',
        'icon': Icons.text_fields_rounded,
        'obj': layer,
      });
    }
    for (var layer in _template.imageLayers.where((l) => !_isFloralOverlayLayer(l))) {
      all.add({
        'id': layer.id,
        'zIndex': layer.zIndex,
        'type': 'image',
        'title': layer.type == 'frame' ? 'Custom Photo' : 'Image Overlay',
        'icon': Icons.image_rounded,
        'obj': layer,
      });
    }
    for (var layer in _template.shapeLayers) {
      final capShape = layer.shape.isNotEmpty
          ? '${layer.shape[0].toUpperCase()}${layer.shape.substring(1)}'
          : 'Shape';
      all.add({
        'id': layer.id,
        'zIndex': layer.zIndex,
        'type': 'shape',
        'title': 'Shape: $capShape',
        'icon': layer.shape == 'line' ? Icons.horizontal_rule_rounded : Icons.category_rounded,
        'obj': layer,
      });
    }
    for (var layer in _overlayItems) {
      all.add({
        'id': layer.id,
        'zIndex': layer.zIndex,
        'type': 'flower',
        'title': layer.graphic.name,
        'icon': Icons.local_florist_rounded,
        'obj': layer,
      });
    }
    all.sort((a, b) => (b['zIndex'] as int).compareTo(a['zIndex'] as int)); // Highest zIndex at top
    return all;
  }

  Widget _buildLayersPanel() {
    final allLayers = _getAllLayersMetadata();
    
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFF8FAFC),
        border: Border(
          top: BorderSide(color: Color(0xFFE2E8F0), width: 1.5),
        ),
      ),
      child: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6), // Reduced vertical padding
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Layers',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Color(0xFF1E293B)), // Reduced font size slightly
                ),
                IconButton(
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                  onPressed: () {
                    setState(() {
                      _isLayersPanelOpen = false;
                    });
                  },
                ),
              ],
            ),
          ),
          // Draggable List
          Expanded(
            child: ReorderableListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              onReorder: (oldIndex, newIndex) {
                if (oldIndex < newIndex) {
                  newIndex -= 1;
                }
                final item = allLayers.removeAt(oldIndex);
                allLayers.insert(newIndex, item);
                
                // Re-assign z-indexes based on new list order (reversed since highest zIndex is at top)
                setState(() {
                  for (int i = 0; i < allLayers.length; i++) {
                    final newZ = allLayers.length - i;
                    final obj = allLayers[i]['obj'];
                    if (obj is TextLayer) obj.zIndex = newZ;
                    else if (obj is ImageLayer) obj.zIndex = newZ;
                    else if (obj is ShapeLayer) obj.zIndex = newZ;
                    else if (obj is CanvasOverlayItem) obj.zIndex = newZ;
                  }
                  _saveState();
                });
              },
              children: allLayers.map((layer) {
                final obj = layer['obj'];
                bool isHidden = false;
                bool isLocked = false;
                if (obj is TextLayer) { isHidden = obj.hidden; isLocked = obj.locked; }
                else if (obj is ImageLayer) { isHidden = obj.hidden; isLocked = obj.locked; }
                else if (obj is ShapeLayer) { isHidden = obj.hidden; isLocked = obj.locked; }
                else if (obj is CanvasOverlayItem) { isHidden = obj.hidden; isLocked = obj.locked; }
                bool isSelected = false;
                if (obj is TextLayer && _activeTextLayer?.id == obj.id) isSelected = true;
                if (obj is ImageLayer && _selectedOverlayId == obj.id) isSelected = true;
                if (obj is ShapeLayer && _selectedOverlayId == obj.id) isSelected = true;
                if (obj is CanvasOverlayItem && _selectedOverlayId == obj.id) isSelected = true;

                return ListTile(
                  key: ValueKey(layer['id']),
                  selected: isSelected,
                  selectedTileColor: _limeAccent.withOpacity(0.12),
                  onTap: () {
                    setState(() {
                      if (obj is TextLayer) {
                        _activeTextLayer = obj;
                        _selectedOverlayId = null;
                        final layerIndex = _template.textLayers.indexOf(obj);
                        _selectedType = layerIndex == 0 ? SelectedElementType.header : layerIndex == 1 ? SelectedElementType.name : layerIndex == 2 ? SelectedElementType.dates : SelectedElementType.tribute;
                        _openIntegratedTextTrayFor(_selectedType);
                      } else if (obj is ImageLayer) {
                        _selectedOverlayId = obj.id;
                        _selectedType = obj.type == 'frame' ? SelectedElementType.photo : SelectedElementType.templateImage;
                        _activeTray = obj.type == 'frame' ? ActiveTrayType.photo : ActiveTrayType.none;
                      } else if (obj is ShapeLayer) {
                        _selectedOverlayId = obj.id;
                        _selectedType = SelectedElementType.shape;
                        _activeTray = obj.locked ? ActiveTrayType.none : ActiveTrayType.shapes;
                      } else if (obj is CanvasOverlayItem) {
                        _selectedOverlayId = obj.id;
                        _selectedType = SelectedElementType.overlay;
                        if (!obj.graphic.isImageOverlay) _activeTray = ActiveTrayType.colors;
                      }
                      // Close layers panel when an item is selected
                      // _isLayersPanelOpen = false; // optional, users might want it to stay open
                    });
                  },
                  leading: Icon(layer['icon'] as IconData, color: isSelected ? _limeAccent : const Color(0xFF64748B)),
                  title: Text(layer['title'] as String, style: TextStyle(fontSize: 14, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Icon(isHidden ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 20),
                        onPressed: () {
                          setState(() {
                            if (obj is TextLayer) obj.hidden = !obj.hidden;
                            else if (obj is ImageLayer) obj.hidden = !obj.hidden;
                            else if (obj is ShapeLayer) obj.hidden = !obj.hidden;
                            else if (obj is CanvasOverlayItem) obj.hidden = !obj.hidden;
                          });
                          _saveState();
                        },
                      ),
                      IconButton(
                        icon: Icon(isLocked ? Icons.lock_rounded : Icons.lock_open_rounded, size: 20),
                        onPressed: () {
                          setState(() {
                            if (obj is TextLayer) obj.locked = !obj.locked;
                            else if (obj is ImageLayer) obj.locked = !obj.locked;
                            else if (obj is ShapeLayer) obj.locked = !obj.locked;
                            else if (obj is CanvasOverlayItem) obj.locked = !obj.locked;
                          });
                          _saveState();
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Colors.redAccent),
                        onPressed: () {
                          setState(() {
                            if (obj is TextLayer) _template.textLayers.remove(obj);
                            else if (obj is ImageLayer) _template.imageLayers.remove(obj);
                            else if (obj is ShapeLayer) _template.shapeLayers.remove(obj);
                            else if (obj is CanvasOverlayItem) _overlayItems.remove(obj);
                            
                            if (obj is TextLayer && _activeTextLayer?.id == obj.id) { _activeTextLayer = null; _selectedType = SelectedElementType.none; }
                            if ((obj is ImageLayer || obj is ShapeLayer || obj is CanvasOverlayItem) && _selectedOverlayId == obj.id) { _selectedOverlayId = null; _selectedType = SelectedElementType.none; }
                          });
                          _saveState();
                        },
                      ),
                      const Icon(Icons.drag_handle_rounded, color: Colors.grey),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

// UNDO/REDO STATE SNAPSHOT
class EditorStateSnapshot {
  final Map<String, dynamic> templateJson;
  final List<CanvasOverlayItem> overlayItems;
  final int frameShapeIndex;
  final String? customFrameImagePath;
  final String? localBackgroundPath;
  final String? localPhotoPath;

  EditorStateSnapshot({
    required this.templateJson,
    required this.overlayItems,
    required this.frameShapeIndex,
    this.customFrameImagePath,
    this.localBackgroundPath,
    this.localPhotoPath,
  });
}

class _RotationStemPainter extends CustomPainter {
  final Offset start;
  final Offset end;
  final Color color;

  const _RotationStemPainter({
    required this.start,
    required this.end,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final shadowPaint = Paint()
      ..color = Colors.black.withOpacity(0.35)
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final linePaint = Paint()
      ..color = color
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    canvas.drawLine(start, end, shadowPaint);
    canvas.drawLine(start, end, linePaint);
  }

  @override
  bool shouldRepaint(covariant _RotationStemPainter oldDelegate) {
    return oldDelegate.start != start ||
        oldDelegate.end != end ||
        oldDelegate.color != color;
  }
}
