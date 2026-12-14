import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';

/// Builds normalized/pixel [Path]s for both Portrait Frame shapes and Canvas ShapeLayers.
class MemorialShapePathBuilder {
  static Path buildPath(String shape, Size size, {double borderRadius = 24.0}) {
    final w = size.width;
    final h = size.height;
    final clean = shape.trim().toLowerCase();

    switch (clean) {
      case 'circle':
      case 'oval_full':
        return Path()..addOval(Rect.fromLTWH(0, 0, w, h));

      case 'oval':
        // Classic soft memorial portrait oval / pill-oval
        return Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(0, 0, w, h),
              Radius.elliptical(w * 0.48, h * 0.48),
            ),
          );

      case 'rounded-rectangle':
      case 'rounded_rect':
        return Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(0, 0, w, h),
              Radius.circular(borderRadius.clamp(4.0, min(w, h) / 2)),
            ),
          );

      case 'square':
      case 'rectangle':
        if (borderRadius > 0) {
          return Path()
            ..addRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(0, 0, w, h),
                Radius.circular(borderRadius.clamp(0.0, min(w, h) / 2)),
              ),
            );
        }
        return Path()..addRect(Rect.fromLTWH(0, 0, w, h));

      case 'arch':
        final topR = w / 2.0;
        final bottomR = min(16.0, min(w, h) * 0.08);
        return Path()
          ..addRRect(
            RRect.fromRectAndCorners(
              Rect.fromLTWH(0, 0, w, h),
              topLeft: Radius.circular(topR),
              topRight: Radius.circular(topR),
              bottomLeft: Radius.circular(bottomR),
              bottomRight: Radius.circular(bottomR),
            ),
          );

      case 'diamond':
        return Path()
          ..moveTo(w / 2.0, 0)
          ..lineTo(w, h / 2.0)
          ..lineTo(w / 2.0, h)
          ..lineTo(0, h / 2.0)
          ..close();

      case 'triangle':
        return Path()
          ..moveTo(w / 2.0, 0)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close();

      case 'hexagon':
        return Path()
          ..moveTo(w * 0.5, 0)
          ..lineTo(w, h * 0.25)
          ..lineTo(w, h * 0.75)
          ..lineTo(w * 0.5, h)
          ..lineTo(0, h * 0.75)
          ..lineTo(0, h * 0.25)
          ..close();

      case 'heart':
        final path = Path();
        path.moveTo(w * 0.5, h * 0.26);
        path.cubicTo(w * 0.20, -h * 0.06, -w * 0.12, h * 0.36, w * 0.5, h * 0.96);
        path.moveTo(w * 0.5, h * 0.26);
        path.cubicTo(w * 0.80, -h * 0.06, w * 1.12, h * 0.36, w * 0.5, h * 0.96);
        path.close();
        return path;

      case 'line':
        final lineH = h.clamp(2.0, h);
        final top = (h - lineH) / 2.0;
        return Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(0, top, w, lineH),
              Radius.circular(lineH / 2.0),
            ),
          );

      default:
        return Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(0, 0, w, h),
              Radius.circular(borderRadius.clamp(0.0, min(w, h) / 2)),
            ),
          );
    }
  }
}

class MemorialShapeClipper extends CustomClipper<Path> {
  final String shape;
  final double borderRadius;

  const MemorialShapeClipper({
    required this.shape,
    this.borderRadius = 24.0,
  });

  @override
  Path getClip(Size size) {
    return MemorialShapePathBuilder.buildPath(shape, size, borderRadius: borderRadius);
  }

  @override
  bool shouldReclip(covariant MemorialShapeClipper oldClipper) {
    return oldClipper.shape != shape || oldClipper.borderRadius != borderRadius;
  }
}

class MemorialShapePainter extends CustomPainter {
  final String shape;
  final Color? fillColor;
  final Gradient? gradient;
  final Color borderColor;
  final double borderWidth;
  final double borderRadius;

  const MemorialShapePainter({
    required this.shape,
    this.fillColor,
    this.gradient,
    this.borderColor = Colors.transparent,
    this.borderWidth = 0.0,
    this.borderRadius = 0.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final path = MemorialShapePathBuilder.buildPath(
      shape,
      size,
      borderRadius: borderRadius,
    );

    if (gradient != null) {
      final fillPaint = Paint()
        ..style = PaintingStyle.fill
        ..isAntiAlias = true
        ..shader = gradient!.createShader(Offset.zero & size);
      canvas.drawPath(path, fillPaint);
    } else if (fillColor != null && fillColor!.opacity > 0) {
      final fillPaint = Paint()
        ..style = PaintingStyle.fill
        ..isAntiAlias = true
        ..color = fillColor!;
      canvas.drawPath(path, fillPaint);
    }

    if (borderWidth > 0 && borderColor.opacity > 0) {
      final strokePaint = Paint()
        ..style = PaintingStyle.stroke
        ..isAntiAlias = true
        ..strokeWidth = borderWidth
        ..strokeJoin = StrokeJoin.round
        ..color = borderColor;
      canvas.drawPath(path, strokePaint);
    }
  }

  @override
  bool shouldRepaint(covariant MemorialShapePainter oldDelegate) {
    return oldDelegate.shape != shape ||
        oldDelegate.fillColor != fillColor ||
        oldDelegate.gradient != gradient ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.borderWidth != borderWidth ||
        oldDelegate.borderRadius != borderRadius;
  }
}

enum _MaskSlot { content, mask }

/// Composites [content] (e.g. user portrait photo) strictly inside the alpha channel of [mask]
/// using isolated [Canvas.saveLayer] + [BlendMode.dstIn].
/// Transparent pixels in [mask] clip [content] to 100% transparent (no outer square box).
class SilhouetteMask extends RenderObjectWidget {
  final Widget content;
  final Widget mask;

  const SilhouetteMask({
    super.key,
    required this.content,
    required this.mask,
  });

  @override
  RenderObjectElement createElement() => _SilhouetteMaskElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSilhouetteMask();
}

class _SilhouetteMaskElement extends RenderObjectElement {
  _SilhouetteMaskElement(SilhouetteMask super.widget);

  Element? _content;
  Element? _mask;

  @override
  SilhouetteMask get widget => super.widget as SilhouetteMask;

  @override
  _RenderSilhouetteMask get renderObject => super.renderObject as _RenderSilhouetteMask;

  @override
  void visitChildren(ElementVisitor visitor) {
    if (_content != null) visitor(_content!);
    if (_mask != null) visitor(_mask!);
  }

  @override
  void forgetChild(Element child) {
    if (child == _content) _content = null;
    if (child == _mask) _mask = null;
    super.forgetChild(child);
  }

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    _content = updateChild(_content, widget.content, _MaskSlot.content);
    _mask = updateChild(_mask, widget.mask, _MaskSlot.mask);
  }

  @override
  void update(SilhouetteMask newWidget) {
    super.update(newWidget);
    _content = updateChild(_content, widget.content, _MaskSlot.content);
    _mask = updateChild(_mask, widget.mask, _MaskSlot.mask);
  }

  @override
  void insertRenderObjectChild(RenderObject child, _MaskSlot slot) {
    final renderBox = child as RenderBox;
    if (slot == _MaskSlot.content) {
      renderObject.content = renderBox;
    } else {
      renderObject.mask = renderBox;
    }
  }

  @override
  void moveRenderObjectChild(RenderObject child, _MaskSlot oldSlot, _MaskSlot newSlot) {}

  @override
  void removeRenderObjectChild(RenderObject child, _MaskSlot slot) {
    if (slot == _MaskSlot.content) {
      renderObject.content = null;
    } else {
      renderObject.mask = null;
    }
  }
}

class _RenderSilhouetteMask extends RenderBox {
  RenderBox? _content;
  RenderBox? _mask;

  set content(RenderBox? value) {
    if (_content == value) return;
    if (_content != null) dropChild(_content!);
    _content = value;
    if (_content != null) adoptChild(_content!);
    markNeedsLayout();
  }

  set mask(RenderBox? value) {
    if (_mask == value) return;
    if (_mask != null) dropChild(_mask!);
    _mask = value;
    if (_mask != null) adoptChild(_mask!);
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _content?.attach(owner);
    _mask?.attach(owner);
  }

  @override
  void detach() {
    super.detach();
    _content?.detach();
    _mask?.detach();
  }

  @override
  void visitChildren(RenderObjectVisitor visitor) {
    if (_content != null) visitor(_content!);
    if (_mask != null) visitor(_mask!);
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void performLayout() {
    size = constraints.biggest;
    final tight = BoxConstraints.tight(size);
    _content?.layout(tight);
    _mask?.layout(tight);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_content == null) return;
    if (_mask == null) {
      context.paintChild(_content!, offset);
      return;
    }
    final rect = offset & size;
    context.canvas.saveLayer(rect, Paint());
    context.paintChild(_content!, offset);
    context.canvas.saveLayer(rect, Paint()..blendMode = BlendMode.dstIn);
    context.paintChild(_mask!, offset);
    context.canvas.restore();
    context.canvas.restore();
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return _content?.hitTest(result, position: position) ?? false;
  }
}

/// Converts any user-picked shape image from gallery (transparent PNG silhouette OR
/// solid shape on a white/solid background) into a clean pure-alpha silhouette `.png` mask.
Future<String> prepareCustomShapeMaskFile(String sourcePath) async {
  try {
    final bytes = await File(sourcePath).readAsBytes();
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 1024,
    );
    final frame = await codec.getNextFrame();
    final srcImage = frame.image;
    final imgW = srcImage.width;
    final imgH = srcImage.height;
    final byteData = await srcImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (byteData == null) return sourcePath;

    final rgba = Uint8List.fromList(byteData.buffer.asUint8List());
    final totalPixels = imgW * imgH;

    // 1. Check whether the image already has meaningful alpha transparency
    int transparentCount = 0;
    for (int i = 0; i < totalPixels; i++) {
      if (rgba[i * 4 + 3] < 225) {
        transparentCount++;
      }
    }

    final hasExistingTransparency = transparentCount > (totalPixels * 0.02);

    if (hasExistingTransparency) {
      // Keep original alpha channel, normalize RGB to white so BlendMode.dstIn uses pure alpha
      for (int i = 0; i < totalPixels; i++) {
        final idx = i * 4;
        final a = rgba[idx + 3];
        rgba[idx] = 255;
        rgba[idx + 1] = 255;
        rgba[idx + 2] = 255;
        rgba[idx + 3] = a;
      }
    } else {
      // Opaque image (e.g. black/colored triangle on white background, or white shape on dark background).
      // Sample the 4 corners to detect the background color and key it out smoothly!
      List<int> pixelAt(int x, int y) {
        final idx = (y * imgW + x) * 4;
        return [rgba[idx], rgba[idx + 1], rgba[idx + 2]];
      }

      final corners = [
        pixelAt(0, 0),
        pixelAt(imgW - 1, 0),
        pixelAt(0, imgH - 1),
        pixelAt(imgW - 1, imgH - 1),
      ];
      final bgR = (corners[0][0] + corners[1][0] + corners[2][0] + corners[3][0]) ~/ 4;
      final bgG = (corners[0][1] + corners[1][1] + corners[2][1] + corners[3][1]) ~/ 4;
      final bgB = (corners[0][2] + corners[1][2] + corners[2][2] + corners[3][2]) ~/ 4;

      for (int i = 0; i < totalPixels; i++) {
        final idx = i * 4;
        final dr = (rgba[idx] - bgR).abs();
        final dg = (rgba[idx + 1] - bgG).abs();
        final db = (rgba[idx + 2] - bgB).abs();
        final dist = max(dr, max(dg, db));

        int outAlpha;
        if (dist <= 28) {
          outAlpha = 0;
        } else if (dist >= 64) {
          outAlpha = 255;
        } else {
          outAlpha = (((dist - 28) / (64 - 28)) * 255).round().clamp(0, 255);
        }

        rgba[idx] = 255;
        rgba[idx + 1] = 255;
        rgba[idx + 2] = 255;
        rgba[idx + 3] = outAlpha;
      }
    }

    final completerCodec = await ui.ImmutableBuffer.fromUint8List(rgba);
    final descriptor = ui.ImageDescriptor.raw(
      completerCodec,
      width: imgW,
      height: imgH,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final outCodec = await descriptor.instantiateCodec();
    final outFrame = await outCodec.getNextFrame();
    final pngBytes = await outFrame.image.toByteData(format: ui.ImageByteFormat.png);
    if (pngBytes == null) return sourcePath;

    final tempDir = await getTemporaryDirectory();
    final outPath = '${tempDir.path}/custom_shape_mask_${DateTime.now().millisecondsSinceEpoch}.png';
    await File(outPath).writeAsBytes(pngBytes.buffer.asUint8List());
    return outPath;
  } catch (_) {
    return sourcePath;
  }
}
