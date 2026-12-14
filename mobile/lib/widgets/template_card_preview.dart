import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/template.dart';
import '../services/api_service.dart';
import 'shape_frame_clippers.dart';

class TemplateCardPreview extends StatelessWidget {
  final Template template;

  const TemplateCardPreview({
    super.key,
    required this.template,
  });

  Color _parseHexColor(String hexString, {Color fallback = Colors.transparent}) {
    try {
      final buffer = StringBuffer();
      if (hexString.startsWith('#')) {
        if (hexString.length == 7) buffer.write('ff');
        buffer.write(hexString.replaceFirst('#', ''));
      } else if (hexString.length == 6 || hexString.length == 8) {
        if (hexString.length == 6) buffer.write('ff');
        buffer.write(hexString);
      } else {
        return fallback;
      }
      return Color(int.parse(buffer.toString(), radix: 16));
    } catch (_) {
      return fallback;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (template.thumbnailUrl.isNotEmpty &&
        (template.thumbnailUrl.startsWith('http') ||
         template.thumbnailUrl.startsWith('/') ||
         template.thumbnailUrl.startsWith('assets/'))) {
      final resolvedUrl = ApiService.resolveImageUrl(template.thumbnailUrl);
      return CachedNetworkImage(
        imageUrl: resolvedUrl,
        fit: BoxFit.cover,
        placeholder: (_, __) => _buildLiveCanvas(context),
        errorWidget: (_, __, ___) => _buildLiveCanvas(context),
      );
    }

    return _buildLiveCanvas(context);
  }

  Widget _buildLiveCanvas(BuildContext context) {
    final w = template.width > 0 ? template.width : 1080.0;
    final h = template.height > 0 ? template.height : 1920.0;

    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        alignment: Alignment.center,
        child: SizedBox(
          width: w,
          height: h,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(child: _buildBackground(w, h)),
              ..._buildSortedLayers(w, h),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBackground(double w, double h) {
    final bg = template.background;
    final bgOpacity = bg.opacity.clamp(0.0, 1.0);
    Widget bgChild = Container(color: Colors.white);

    if (bg.type == 'image' && bg.value.isNotEmpty) {
      final resolved = ApiService.resolveImageUrl(bg.value);
      if (resolved.startsWith('data:image/')) {
        try {
          final bytes = base64Decode(resolved.split(',').last);
          bgChild = Image.memory(
            bytes,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(color: Colors.white),
          );
        } catch (_) {}
      } else if (resolved.startsWith('assets/')) {
        bgChild = Image.asset(
          resolved,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(color: Colors.white),
        );
      } else {
        bgChild = CachedNetworkImage(
          imageUrl: resolved,
          fit: BoxFit.cover,
          placeholder: (_, __) => Container(color: const Color(0xFFF1F5F9)),
          errorWidget: (_, __, ___) => Container(color: Colors.white),
        );
      }
    } else if (bg.type == 'color' && bg.value.isNotEmpty) {
      bgChild = Container(
        color: _parseHexColor(bg.value, fallback: Colors.white),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        Container(color: Colors.white),
        Opacity(
          opacity: bgOpacity,
          child: bgChild,
        ),
      ],
    );
  }

  List<Widget> _buildSortedLayers(double w, double h) {
    final items = <Map<String, dynamic>>[];

    for (var layer in template.imageLayers) {
      if (!layer.hidden) {
        items.add({
          'zIndex': layer.zIndex,
          'widget': _buildImageLayer(layer, w, h),
        });
      }
    }

    for (var layer in template.shapeLayers) {
      if (!layer.hidden) {
        items.add({
          'zIndex': layer.zIndex,
          'widget': _buildShapeLayer(layer, w, h),
        });
      }
    }

    for (var layer in template.textLayers) {
      if (!layer.hidden) {
        items.add({
          'zIndex': layer.zIndex,
          'widget': _buildTextLayer(layer, w, h),
        });
      }
    }

    items.sort((a, b) => (a['zIndex'] as int).compareTo(b['zIndex'] as int));
    return items.map((e) => e['widget'] as Widget).toList();
  }

  Widget _buildShapeLayer(ShapeLayer layer, double w, double h) {
    final colorStr = layer.color.trim();
    final shapeRadius = (layer.borderRadius ?? 0) > 0
        ? (layer.borderRadius! * w)
        : (layer.shape == 'rounded-rectangle' ? 24.0 : 0.0);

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
      solidColor = _parseHexColor(colorStr, fallback: const Color(0xFF4A6572));
    }

    Widget shapeWidget = Opacity(
      opacity: layer.opacity.clamp(0.0, 1.0),
      child: CustomPaint(
        painter: MemorialShapePainter(
          shape: layer.shape,
          fillColor: solidColor,
          gradient: gradient,
          borderColor: _parseHexColor(layer.borderColor, fallback: Colors.black),
          borderWidth: layer.borderWidth > 0 ? layer.borderWidth * w : 0.0,
          borderRadius: shapeRadius,
        ),
        child: const SizedBox.expand(),
      ),
    );

    if (layer.rotation != 0) {
      shapeWidget = Transform(
        alignment: Alignment.topLeft,
        transform: Matrix4.rotationZ(layer.rotation * (pi / 180.0)),
        child: shapeWidget,
      );
    }

    return Positioned(
      left: layer.x * w,
      top: layer.y * h,
      width: layer.width * w,
      height: layer.height * h,
      child: shapeWidget,
    );
  }

  Widget _buildImageLayer(ImageLayer layer, double w, double h) {
    final isSticker = layer.type == 'sticker';
    final resolvedUrl = ApiService.resolveImageUrl(layer.url);
    Widget imageContent;

    if (isSticker) {
      final stickerFit = ((layer.height * h) - (layer.width * w)).abs() > 2.0 ? BoxFit.fill : BoxFit.contain;
      if (resolvedUrl.startsWith('data:image/')) {
        try {
          final bytes = base64Decode(resolvedUrl.split(',').last);
          imageContent = Image.memory(
            bytes,
            fit: stickerFit,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          );
        } catch (_) {
          imageContent = const SizedBox.shrink();
        }
      } else if (resolvedUrl.startsWith('assets/')) {
        imageContent = Image.asset(
          resolvedUrl,
          fit: stickerFit,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        );
      } else if (resolvedUrl.contains('/flowers/')) {
        final cleanFileName = resolvedUrl.split('/flowers/').last.split('?').first;
        imageContent = Image.asset(
          'assets/flowers/$cleanFileName',
          fit: stickerFit,
          errorBuilder: (_, __, ___) => CachedNetworkImage(
            imageUrl: resolvedUrl,
            fit: stickerFit,
            errorWidget: (_, __, ___) => const SizedBox.shrink(),
          ),
        );
      } else if (resolvedUrl.isNotEmpty) {
        imageContent = CachedNetworkImage(
          imageUrl: resolvedUrl,
          fit: BoxFit.fill,
          errorWidget: (_, __, ___) => const SizedBox.shrink(),
        );
      } else {
        imageContent = const SizedBox.shrink();
      }
    } else {
      Widget rawPhoto;
      if (resolvedUrl.startsWith('data:image/')) {
        try {
          final bytes = base64Decode(resolvedUrl.split(',').last);
          rawPhoto = Image.memory(
            bytes,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _buildPlaceholderPhoto(),
          );
        } catch (_) {
          rawPhoto = _buildPlaceholderPhoto();
        }
      } else if (resolvedUrl.startsWith('assets/')) {
        rawPhoto = Image.asset(
          resolvedUrl,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _buildPlaceholderPhoto(),
        );
      } else if (resolvedUrl.isNotEmpty) {
        rawPhoto = CachedNetworkImage(
          imageUrl: resolvedUrl,
          fit: BoxFit.cover,
          placeholder: (_, __) => _buildPlaceholderPhoto(),
          errorWidget: (_, __, ___) => _buildPlaceholderPhoto(),
        );
      } else {
        rawPhoto = _buildPlaceholderPhoto();
      }

      // Resolve frame shape from frameStyle (persisted by mobile editor) with fallback to maskShape
      final style = layer.frameStyle.trim().toLowerCase();
      String resolvedShape = 'square';
      String? customFrameUrl;
      if (style == 'circle') {
        resolvedShape = 'circle';
      } else if (style == 'oval') {
        resolvedShape = 'oval';
      } else if (style == 'square') {
        resolvedShape = 'rounded-rectangle';
      } else if (style == 'arch') {
        resolvedShape = 'arch';
      } else if (style == 'diamond') {
        resolvedShape = 'diamond';
      } else if (style == 'triangle') {
        resolvedShape = 'triangle';
      } else if (style == 'heart') {
        resolvedShape = 'heart';
      } else if (style == 'hexagon') {
        resolvedShape = 'hexagon';
      } else if (style.startsWith('custom')) {
        resolvedShape = 'custom';
        if (layer.frameStyle.contains(':')) {
          customFrameUrl = layer.frameStyle.substring(layer.frameStyle.indexOf(':') + 1);
        }
      } else {
        if (layer.maskShape == 'circle') {
          resolvedShape = 'circle';
        } else if (layer.maskShape == 'rounded_rect') {
          resolvedShape = 'rounded-rectangle';
        } else {
          resolvedShape = 'none';
        }
      }

      if (resolvedShape == 'custom' && customFrameUrl != null && customFrameUrl.isNotEmpty) {
        final resolvedCustomFrame = ApiService.resolveImageUrl(customFrameUrl);
        imageContent = SilhouetteMask(
          content: rawPhoto,
          mask: CachedNetworkImage(
            imageUrl: resolvedCustomFrame,
            fit: BoxFit.fill,
            errorWidget: (_, __, ___) => Container(color: Colors.white),
          ),
        );
      } else if (resolvedShape != 'none' && resolvedShape != 'custom') {
        imageContent = ClipPath(
          clipper: MemorialShapeClipper(shape: resolvedShape, borderRadius: 24.0),
          child: rawPhoto,
        );
      } else {
        imageContent = rawPhoto;
      }

      if (layer.borderWidth > 0 && resolvedShape != 'custom') {
        imageContent = Stack(
          fit: StackFit.expand,
          children: [
            imageContent,
            IgnorePointer(
              child: CustomPaint(
                painter: MemorialShapePainter(
                  shape: resolvedShape == 'none' ? 'square' : resolvedShape,
                  borderColor: _parseHexColor(layer.borderColor, fallback: Colors.black),
                  borderWidth: layer.borderWidth * w,
                  borderRadius: resolvedShape == 'rounded-rectangle' ? 24.0 : 0.0,
                ),
              ),
            ),
          ],
        );
      }
    }

    imageContent = Transform.scale(
      scaleX: layer.flipHorizontal ? -1.0 : 1.0,
      scaleY: layer.flipVertical ? -1.0 : 1.0,
      child: imageContent,
    );

    Widget interactiveChild = Opacity(
      opacity: layer.opacity.clamp(0.0, 1.0),
      child: imageContent,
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

  Widget _buildPlaceholderPhoto() {
    return Container(
      color: const Color(0xFFE2E8F0),
      child: const Center(
        child: Icon(
          Icons.person_rounded,
          size: 48,
          color: Color(0xFF94A3B8),
        ),
      ),
    );
  }

  Widget _buildTextLayer(TextLayer layer, double w, double h) {
    Color textColor = _parseHexColor(layer.color, fallback: Colors.black87);
    TextStyle style;

    try {
      style = GoogleFonts.getFont(
        layer.fontFamily,
        fontSize: layer.fontSize * w,
        fontWeight: layer.fontWeight == 'bold' ? FontWeight.w700 : FontWeight.w400,
        fontStyle: layer.fontStyle == 'italic' ? FontStyle.italic : FontStyle.normal,
        decoration: layer.textDecoration == 'underline' ? TextDecoration.underline : TextDecoration.none,
        decorationColor: textColor,
        color: textColor,
        letterSpacing: layer.letterSpacing * w,
        height: layer.lineHeight,
      );
    } catch (_) {
      style = TextStyle(
        fontFamily: layer.fontFamily,
        fontSize: layer.fontSize * w,
        fontWeight: layer.fontWeight == 'bold' ? FontWeight.w700 : FontWeight.w400,
        fontStyle: layer.fontStyle == 'italic' ? FontStyle.italic : FontStyle.normal,
        decoration: layer.textDecoration == 'underline' ? TextDecoration.underline : TextDecoration.none,
        decorationColor: textColor,
        color: textColor,
        letterSpacing: layer.letterSpacing * w,
        height: layer.lineHeight,
      );
    }

    Widget textWidget = Text(
      layer.textTransform == 'uppercase' ? layer.content.toUpperCase() : layer.content,
      style: style,
      textAlign: layer.alignment == 'center'
          ? TextAlign.center
          : (layer.alignment == 'right' ? TextAlign.right : TextAlign.left),
      overflow: TextOverflow.clip,
    );

    if (layer.rotation != 0) {
      textWidget = Transform(
        alignment: Alignment.topLeft,
        transform: Matrix4.rotationZ(layer.rotation * (pi / 180.0)),
        child: textWidget,
      );
    }

    return Positioned(
      left: layer.x * w,
      top: layer.y * h,
      width: layer.width > 0 ? layer.width * w : null,
      child: textWidget,
    );
  }
}
