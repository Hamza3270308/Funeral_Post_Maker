import 'dart:convert';

Map<String, dynamic>? _decodeLayerMeta(dynamic rawName) {
  if (rawName is String && rawName.startsWith('__fpm_meta__:')) {
    try {
      final decoded = json.decode(rawName.substring('__fpm_meta__:'.length));
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
  }
  return null;
}

String? _encodeLayerMeta({
  String? plainName,
  String? groupId,
  bool hidden = false,
  bool locked = false,
  String? extraShape,
}) {
  final hasMeta = (groupId != null && groupId.isNotEmpty) ||
      hidden ||
      locked ||
      (extraShape != null && extraShape.isNotEmpty);
  if (!hasMeta) {
    return plainName;
  }
  return '__fpm_meta__:${json.encode({
    if (plainName != null && plainName.isNotEmpty && !plainName.startsWith('__fpm_meta__:')) 'n': plainName,
    if (groupId != null && groupId.isNotEmpty) 'g': groupId,
    if (hidden) 'h': true,
    if (locked) 'l': true,
    if (extraShape != null && extraShape.isNotEmpty) 's': extraShape,
  })}';
}

class Template {
  String id;
  String title;
  String status;
  String thumbnailUrl;
  double width;
  double height;
  Background background;
  final List<TextLayer> textLayers;
  final List<ImageLayer> imageLayers;
  final List<ShapeLayer> shapeLayers;
  int viewsCount;
  int downloadsCount;
  int favoritesCount;
  int recentActivityCount;
  DateTime? createdAt;
  DateTime? lastEngagedAt;

  Template({
    required this.id,
    required this.title,
    required this.status,
    required this.thumbnailUrl,
    required this.width,
    required this.height,
    required this.background,
    required this.textLayers,
    required this.imageLayers,
    required this.shapeLayers,
    this.viewsCount = 0,
    this.downloadsCount = 0,
    this.favoritesCount = 0,
    this.recentActivityCount = 0,
    this.createdAt,
    this.lastEngagedAt,
  });

  int get popularityScore => downloadsCount * 3 + favoritesCount * 2 + viewsCount;

  double get trendingScore {
    final refDate = lastEngagedAt ?? createdAt;
    final ageHours = refDate != null
        ? DateTime.now().difference(refDate).inHours.clamp(0, 24 * 365)
        : 24 * 30;
    final baseScore = (recentActivityCount > 0 ? recentActivityCount : popularityScore).toDouble();
    final recencyBoost = 1.0 / (1.0 + ageHours / 48.0);
    return baseScore * (1.0 + recencyBoost * 2.0) + recencyBoost;
  }

  static int _safeInt(dynamic v) =>
      v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? 0}') ?? 0);

  factory Template.fromJson(Map<String, dynamic> json) {
    return Template(
      id: json['_id'] ?? '',
      title: json['title'] ?? '',
      status: json['status'] ?? 'draft',
      thumbnailUrl: json['thumbnailUrl'] ?? '',
      width: (json['width'] ?? 1080).toDouble(),
      height: (json['height'] ?? 1080).toDouble(),
      background: Background.fromJson(json['background'] ?? {}),
      textLayers: (json['textLayers'] as List<dynamic>?)?.map((l) => TextLayer.fromJson(l)).toList() ?? [],
      imageLayers: (json['imageLayers'] as List<dynamic>?)?.map((l) => ImageLayer.fromJson(l)).toList() ?? [],
      shapeLayers: (json['shapeLayers'] as List<dynamic>?)?.map((l) => ShapeLayer.fromJson(l)).toList() ?? [],
      viewsCount: _safeInt(json['viewsCount']),
      downloadsCount: _safeInt(json['downloadsCount']),
      favoritesCount: _safeInt(json['favoritesCount']),
      recentActivityCount: _safeInt(json['recentActivityCount']),
      createdAt: json['createdAt'] != null ? DateTime.tryParse('${json['createdAt']}') : null,
      lastEngagedAt: json['lastEngagedAt'] != null ? DateTime.tryParse('${json['lastEngagedAt']}') : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      '_id': id,
      'title': title,
      'status': status,
      'thumbnailUrl': thumbnailUrl,
      'width': width,
      'height': height,
      'background': background.toJson(),
      'textLayers': textLayers.map((l) => l.toJson()).toList(),
      'imageLayers': imageLayers.map((l) => l.toJson()).toList(),
      'shapeLayers': shapeLayers.map((l) => l.toJson()).toList(),
      'viewsCount': viewsCount,
      'downloadsCount': downloadsCount,
      'favoritesCount': favoritesCount,
      'recentActivityCount': recentActivityCount,
      if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
      if (lastEngagedAt != null) 'lastEngagedAt': lastEngagedAt!.toIso8601String(),
    };
  }

  Template copyWith({
    String? title,
    String? thumbnailUrl,
    Background? background,
    List<TextLayer>? textLayers,
    List<ImageLayer>? imageLayers,
    List<ShapeLayer>? shapeLayers,
  }) {
    return Template(
      id: id,
      title: title ?? this.title,
      status: status,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      width: width,
      height: height,
      background: background ?? this.background,
      textLayers: textLayers ?? this.textLayers,
      imageLayers: imageLayers ?? this.imageLayers,
      shapeLayers: shapeLayers ?? this.shapeLayers,
      viewsCount: viewsCount,
      downloadsCount: downloadsCount,
      favoritesCount: favoritesCount,
      recentActivityCount: recentActivityCount,
      createdAt: createdAt,
      lastEngagedAt: lastEngagedAt,
    );
  }
}

class Background {
  String type; // 'color' | 'image'
  String value;
  double opacity;

  Background({required this.type, required this.value, this.opacity = 1.0});

  factory Background.fromJson(Map<String, dynamic> json) {
    return Background(
      type: json['type'] ?? 'color',
      value: json['value'] ?? '#FFFFFF',
      opacity: (json['opacity'] ?? 1.0).toDouble().clamp(0.0, 1.0),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'type': type,
      'value': value,
      'opacity': opacity,
    };
  }
}

class TextLayer {
  String id;
  String content;
  String fontFamily;
  double fontSize;
  String color;
  String alignment;
  double x;
  double y;
  double width;
  double height;
  String fontWeight;
  String fontStyle;
  String textDecoration;
  String textTransform;
  double opacity;
  double rotation;
  bool hasShadow;
  String shadowColor;
  double shadowBlur;
  double shadowOffsetX;
  double shadowOffsetY;
  double glowBlur;
  String glowColor;
  double echoOffsetX;
  double echoOffsetY;
  String echoColor;
  double neonIntensity;
  String neonColor;
  double curveIntensity;
  double outlineWidth;
  String outlineColor;
  String textBackgroundColor;
  double letterSpacing;
  double lineHeight;
  int zIndex;
  bool flipHorizontal;
  bool flipVertical;
  bool hidden;
  bool locked;
  String? groupId;

  TextLayer({
    required this.id,
    required this.content,
    required this.fontFamily,
    required this.fontSize,
    required this.color,
    required this.alignment,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.fontWeight,
    required this.fontStyle,
    required this.textDecoration,
    this.textTransform = 'none',
    required this.opacity,
    this.rotation = 0.0,
    this.hasShadow = false,
    this.shadowColor = '#000000',
    this.shadowBlur = 0.0,
    this.shadowOffsetX = 0.0,
    this.shadowOffsetY = 0.0,
    this.glowBlur = 0.0,
    this.glowColor = '#ffffff',
    this.echoOffsetX = 0.0,
    this.echoOffsetY = 0.0,
    this.echoColor = '#000000',
    this.neonIntensity = 0.0,
    this.neonColor = '#000000',
    this.curveIntensity = 0.0,
    this.outlineWidth = 0.0,
    this.outlineColor = '#000000',
    this.textBackgroundColor = '',
    this.letterSpacing = 0.0,
    this.lineHeight = 1.2,
    this.zIndex = 0,
    this.flipHorizontal = false,
    this.flipVertical = false,
    this.hidden = false,
    this.locked = false,
    this.groupId,
  });

  factory TextLayer.fromJson(Map<String, dynamic> json) {
    final meta = _decodeLayerMeta(json['name']);
    return TextLayer(
      id: json['id'] ?? '',
      content: json['content'] ?? '',
      fontFamily: json['fontFamily'] ?? 'Inter',
      fontSize: (json['fontSize'] ?? 16).toDouble(),
      color: json['color'] ?? '#000000',
      alignment: json['alignment'] ?? 'center',
      x: (json['x'] ?? 0).toDouble(),
      y: (json['y'] ?? 0).toDouble(),
      width: (json['width'] ?? 200).toDouble(),
      height: (json['height'] ?? 40).toDouble(),
      fontWeight: json['fontWeight'] ?? 'normal',
      fontStyle: json['fontStyle'] ?? 'normal',
      textDecoration: json['textDecoration'] ?? 'none',
      textTransform: json['textTransform'] ?? 'none',
      opacity: (json['opacity'] ?? 1.0).toDouble(),
      rotation: (json['rotation'] ?? 0.0).toDouble(),
      hasShadow: json['hasShadow'] ?? false,
      shadowColor: json['shadowColor'] ?? '#000000',
      shadowBlur: (json['shadowBlur'] ?? 0.0).toDouble(),
      shadowOffsetX: (json['shadowOffsetX'] ?? 0.0).toDouble(),
      shadowOffsetY: (json['shadowOffsetY'] ?? 0.0).toDouble(),
      glowBlur: (json['glowBlur'] ?? 0.0).toDouble(),
      glowColor: json['glowColor'] ?? '#ffffff',
      echoOffsetX: (json['echoOffsetX'] ?? 0.0).toDouble(),
      echoOffsetY: (json['echoOffsetY'] ?? 0.0).toDouble(),
      echoColor: json['echoColor'] ?? '#000000',
      neonIntensity: (json['neonIntensity'] ?? 0.0).toDouble(),
      neonColor: json['neonColor'] ?? '#000000',
      curveIntensity: (json['curveIntensity'] ?? 0.0).toDouble(),
      outlineWidth: (json['outlineWidth'] ?? 0.0).toDouble(),
      outlineColor: json['outlineColor'] ?? '#000000',
      textBackgroundColor: json['textBackgroundColor'] ?? '',
      letterSpacing: (json['letterSpacing'] ?? 0.0).toDouble(),
      lineHeight: (json['lineHeight'] ?? 1.2).toDouble(),
      zIndex: json['zIndex'] ?? 0,
      flipHorizontal: json['flipHorizontal'] ?? false,
      flipVertical: json['flipVertical'] ?? false,
      hidden: (json['hidden'] as bool?) ?? (meta?['h'] == true),
      locked: (json['locked'] as bool?) ?? (meta?['l'] == true),
      groupId: (json['groupId'] as String?) ?? (meta?['g'] as String?),
    );
  }

  Map<String, dynamic> toJson() {
    final encodedName = _encodeLayerMeta(
      groupId: groupId,
      hidden: hidden,
      locked: locked,
    );
    return {
      'id': id,
      if (encodedName != null) 'name': encodedName,
      'content': content,
      'fontFamily': fontFamily,
      'fontSize': fontSize,
      'color': color,
      'alignment': alignment,
      'x': x,
      'y': y,
      'width': width,
      'height': height,
      'fontWeight': fontWeight,
      'fontStyle': fontStyle,
      'textDecoration': textDecoration,
      'textTransform': textTransform,
      'opacity': opacity,
      'rotation': rotation,
      'hasShadow': hasShadow,
      'shadowColor': shadowColor,
      'shadowBlur': shadowBlur,
      'shadowOffsetX': shadowOffsetX,
      'shadowOffsetY': shadowOffsetY,
      'glowBlur': glowBlur,
      'glowColor': glowColor,
      'echoOffsetX': echoOffsetX,
      'echoOffsetY': echoOffsetY,
      'echoColor': echoColor,
      'neonIntensity': neonIntensity,
      'neonColor': neonColor,
      'curveIntensity': curveIntensity,
      'zIndex': zIndex,
      'flipHorizontal': flipHorizontal,
      'flipVertical': flipVertical,
      'hidden': hidden,
      'locked': locked,
      if (groupId != null) 'groupId': groupId,
    };
  }

  TextLayer copyWith({
    String? content,
    String? fontFamily,
    double? fontSize,
    String? fontWeight,
    String? fontStyle,
    String? textDecoration,
    String? alignment,
    String? color,
    double? x,
    double? y,
    double? width,
    double? height,
    double? opacity,
    double? rotation,
    int? zIndex,
    bool? flipHorizontal,
    bool? flipVertical,
    bool? hidden,
    bool? locked,
    String? groupId,
  }) {
    return TextLayer(
      id: this.id,
      content: content ?? this.content,
      fontFamily: fontFamily ?? this.fontFamily,
      fontSize: fontSize ?? this.fontSize,
      color: color ?? this.color,
      alignment: alignment ?? this.alignment,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      fontWeight: fontWeight ?? this.fontWeight,
      fontStyle: fontStyle ?? this.fontStyle,
      textDecoration: textDecoration ?? this.textDecoration,
      textTransform: this.textTransform,
      opacity: opacity ?? this.opacity,
      rotation: rotation ?? this.rotation,
      hasShadow: this.hasShadow,
      shadowColor: this.shadowColor,
      shadowBlur: this.shadowBlur,
      shadowOffsetX: this.shadowOffsetX,
      shadowOffsetY: this.shadowOffsetY,
      glowBlur: this.glowBlur,
      glowColor: this.glowColor,
      echoOffsetX: this.echoOffsetX,
      echoOffsetY: this.echoOffsetY,
      echoColor: this.echoColor,
      neonIntensity: this.neonIntensity,
      neonColor: this.neonColor,
      curveIntensity: this.curveIntensity,
      outlineWidth: this.outlineWidth,
      outlineColor: this.outlineColor,
      textBackgroundColor: this.textBackgroundColor,
      letterSpacing: this.letterSpacing,
      lineHeight: this.lineHeight,
      zIndex: zIndex ?? this.zIndex,
      flipHorizontal: flipHorizontal ?? this.flipHorizontal,
      flipVertical: flipVertical ?? this.flipVertical,
      hidden: hidden ?? this.hidden,
      locked: locked ?? this.locked,
      groupId: groupId ?? this.groupId,
    );
  }
}

class ImageLayer {
  String id;
  String type; // 'frame' | 'sticker'
  String url;
  String maskShape; // 'none' | 'circle' | 'rounded_rect'
  String frameStyle; // 'simple' | 'circle' | 'oval' | 'square' | 'arch' | 'diamond' | 'custom:...'
  double x;
  double y;
  double width;
  double height;
  double rotation;
  double opacity;
  double borderWidth;
  String borderColor;
  String mixBlendMode;
  int zIndex;
  bool flipHorizontal;
  bool flipVertical;
  bool hidden;
  bool locked;
  String? groupId;

  ImageLayer({
    required this.id,
    required this.type,
    required this.url,
    required this.maskShape,
    this.frameStyle = 'simple',
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.rotation,
    required this.opacity,
    required this.borderWidth,
    required this.borderColor,
    this.mixBlendMode = 'normal',
    this.zIndex = 0,
    this.flipHorizontal = false,
    this.flipVertical = false,
    this.hidden = false,
    this.locked = false,
    this.groupId,
  });

  factory ImageLayer.fromJson(Map<String, dynamic> json) {
    final meta = _decodeLayerMeta(json['name']);
    return ImageLayer(
      id: json['id'] ?? '',
      type: json['type'] ?? 'frame',
      url: json['url'] ?? '',
      maskShape: json['maskShape'] ?? 'none',
      frameStyle: json['frameStyle'] ?? 'simple',
      x: (json['x'] ?? 0).toDouble(),
      y: (json['y'] ?? 0).toDouble(),
      width: (json['width'] ?? 100).toDouble(),
      height: (json['height'] ?? 100).toDouble(),
      rotation: (json['rotation'] ?? 0).toDouble(),
      opacity: (json['opacity'] ?? 1.0).toDouble(),
      borderWidth: (json['borderWidth'] ?? 0).toDouble(),
      borderColor: json['borderColor'] ?? '#000000',
      mixBlendMode: json['mixBlendMode'] ?? 'normal',
      zIndex: json['zIndex'] ?? 0,
      flipHorizontal: json['flipHorizontal'] ?? json['flipX'] ?? false,
      flipVertical: json['flipVertical'] ?? json['flipY'] ?? false,
      hidden: (json['hidden'] as bool?) ?? (meta?['h'] == true),
      locked: (json['locked'] as bool?) ?? (meta?['l'] == true),
      groupId: (json['groupId'] as String?) ?? (meta?['g'] as String?),
    );
  }

  Map<String, dynamic> toJson() {
    final encodedName = _encodeLayerMeta(
      groupId: groupId,
      hidden: hidden,
      locked: locked,
    );
    return {
      'id': id,
      if (encodedName != null) 'name': encodedName,
      'type': type,
      'url': url,
      'maskShape': maskShape,
      'frameStyle': frameStyle,
      'x': x,
      'y': y,
      'width': width,
      'height': height,
      'rotation': rotation,
      'opacity': opacity,
      'borderWidth': borderWidth,
      'borderColor': borderColor,
      'mixBlendMode': mixBlendMode,
      'zIndex': zIndex,
      'flipHorizontal': flipHorizontal,
      'flipVertical': flipVertical,
      'flipX': flipHorizontal,
      'flipY': flipVertical,
      'hidden': hidden,
      'locked': locked,
      if (groupId != null) 'groupId': groupId,
    };
  }

  ImageLayer copyWith({
    String? url,
    String? maskShape,
    String? frameStyle,
    double? borderWidth,
    String? borderColor,
    String? mixBlendMode,
    double? x,
    double? y,
    double? width,
    double? height,
    double? opacity,
    double? rotation,
    int? zIndex,
    bool? flipHorizontal,
    bool? flipVertical,
    bool? hidden,
    bool? locked,
    String? groupId,
  }) {
    return ImageLayer(
      id: id,
      type: type,
      url: url ?? this.url,
      maskShape: maskShape ?? this.maskShape,
      frameStyle: frameStyle ?? this.frameStyle,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      rotation: rotation ?? this.rotation,
      opacity: opacity ?? this.opacity,
      borderWidth: borderWidth ?? this.borderWidth,
      borderColor: borderColor ?? this.borderColor,
      mixBlendMode: mixBlendMode ?? this.mixBlendMode,
      zIndex: zIndex ?? this.zIndex,
      flipHorizontal: flipHorizontal ?? this.flipHorizontal,
      flipVertical: flipVertical ?? this.flipVertical,
      hidden: hidden ?? this.hidden,
      locked: locked ?? this.locked,
      groupId: groupId ?? this.groupId,
    );
  }
}

class ShapeLayer {
  String id;
  String shape; // 'circle' | 'square' | 'rounded-rectangle' | 'oval' | 'arch' | 'line' | 'triangle' | 'diamond' | 'heart' | 'hexagon'
  String color;
  double x;
  double y;
  double width;
  double height;
  double opacity;
  double rotation;
  double? borderRadius;
  double borderWidth;
  String borderColor;
  int zIndex;
  bool hidden;
  bool locked;
  String? groupId;

  static const Set<String> _serverSupportedShapes = {
    'circle',
    'square',
    'rounded-rectangle',
    'oval',
    'arch',
    'line',
    'triangle',
  };

  ShapeLayer({
    required this.id,
    required this.shape,
    required this.color,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.opacity,
    this.rotation = 0.0,
    this.borderRadius,
    required this.borderWidth,
    required this.borderColor,
    this.zIndex = 0,
    this.hidden = false,
    this.locked = false,
    this.groupId,
  });

  factory ShapeLayer.fromJson(Map<String, dynamic> json) {
    final meta = _decodeLayerMeta(json['name']);
    final resolvedShape = (meta?['s'] as String?) ?? (json['shape'] as String?) ?? 'square';
    return ShapeLayer(
      id: json['id'] ?? '',
      shape: resolvedShape,
      color: json['color'] ?? '#C5A880',
      x: (json['x'] ?? 0).toDouble(),
      y: (json['y'] ?? 0).toDouble(),
      width: (json['width'] ?? 100).toDouble(),
      height: (json['height'] ?? 100).toDouble(),
      opacity: (json['opacity'] ?? 1.0).toDouble(),
      rotation: (json['rotation'] ?? 0.0).toDouble(),
      borderRadius: json['borderRadius'] != null ? (json['borderRadius'] as num).toDouble() : null,
      borderWidth: (json['borderWidth'] ?? 0).toDouble(),
      borderColor: json['borderColor'] ?? '#000000',
      zIndex: json['zIndex'] ?? 0,
      hidden: (json['hidden'] as bool?) ?? (meta?['h'] == true),
      locked: (json['locked'] as bool?) ?? (meta?['l'] == true),
      groupId: (json['groupId'] as String?) ?? (meta?['g'] as String?),
    );
  }

  Map<String, dynamic> toJson() {
    final isServerShape = _serverSupportedShapes.contains(shape);
    final wireShape = isServerShape ? shape : 'square';
    final encodedName = _encodeLayerMeta(
      groupId: groupId,
      hidden: hidden,
      locked: locked,
      extraShape: isServerShape ? null : shape,
    );
    return {
      'id': id,
      if (encodedName != null) 'name': encodedName,
      'shape': wireShape,
      'color': color,
      'x': x,
      'y': y,
      'width': width,
      'height': height,
      'opacity': opacity,
      'rotation': rotation,
      if (borderRadius != null) 'borderRadius': borderRadius,
      'borderWidth': borderWidth,
      'borderColor': borderColor,
      'zIndex': zIndex,
      'hidden': hidden,
      'locked': locked,
      if (groupId != null) 'groupId': groupId,
    };
  }

  ShapeLayer copyWith({
    String? shape,
    String? color,
    double? x,
    double? y,
    double? width,
    double? height,
    double? opacity,
    double? rotation,
    double? borderRadius,
    double? borderWidth,
    String? borderColor,
    int? zIndex,
    bool? hidden,
    bool? locked,
    String? groupId,
  }) {
    return ShapeLayer(
      id: this.id,
      shape: shape ?? this.shape,
      color: color ?? this.color,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      opacity: opacity ?? this.opacity,
      rotation: rotation ?? this.rotation,
      borderRadius: borderRadius ?? this.borderRadius,
      borderWidth: borderWidth ?? this.borderWidth,
      borderColor: borderColor ?? this.borderColor,
      zIndex: zIndex ?? this.zIndex,
      hidden: hidden ?? this.hidden,
      locked: locked ?? this.locked,
      groupId: groupId ?? this.groupId,
    );
  }
}
