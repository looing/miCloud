import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

/// 地图条带的宽高比（与采样区域一致）。
const _mapAspect = 860 / 2048;

/// 一个采样得到的点：归一化坐标 + 强度 + 是否为城市灯光。
class _MapDot {
  const _MapDot(this.u, this.v, this.intensity, this.light);

  final double u;
  final double v;
  final double intensity;
  final bool light;
}

Future<List<_MapDot>>? _dotsFuture;

/// 从地球夜景图采样生成点阵世界地图：大陆取低亮度段做淡色点，
/// 城市灯光取高亮度段做主题色亮点。全应用只计算一次。
Future<List<_MapDot>> _loadDots() {
  return _dotsFuture ??= _computeDots();
}

Future<List<_MapDot>> _computeDots() async {
  final data = await rootBundle.load('assets/images/home/earth_night.webp');
  final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
  final frame = await codec.getNextFrame();
  final image = frame.image;
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bytes == null) return const <_MapDot>[];
    final pixels = bytes.buffer.asUint8List();
    final width = image.width;
    final height = image.height;
    final top = (height * 0.06).round();
    final bottom = (height * 0.9).round();
    const cols = 100;
    final rows = ((bottom - top) * cols / width).round();
    final cellW = width / cols;
    final cellH = (bottom - top) / rows;
    final dots = <_MapDot>[];
    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        var maxLum = 0.0;
        var sumLum = 0.0;
        var count = 0;
        for (var sy = 0; sy < 5; sy++) {
          for (var sx = 0; sx < 5; sx++) {
            final x = (col * cellW + (sx + 0.5) * cellW / 5)
                .round()
                .clamp(0, width - 1);
            final y = (top + row * cellH + (sy + 0.5) * cellH / 5)
                .round()
                .clamp(0, height - 1);
            final offset = (y * width + x) * 4;
            final lum =
                0.2126 * pixels[offset] +
                0.7152 * pixels[offset + 1] +
                0.0722 * pixels[offset + 2];
            if (lum > maxLum) maxLum = lum;
            sumLum += lum;
            count++;
          }
        }
        final meanLum = sumLum / count;
        final u = (col + 0.5) / cols;
        final v = (row + 0.5) / rows;
        if (maxLum >= 55) {
          dots.add(_MapDot(u, v, ((maxLum - 55) / 120 + 0.35).clamp(0, 1), true));
        } else if (meanLum >= 9) {
          dots.add(_MapDot(u, v, ((meanLum - 8) / 20).clamp(0.15, 1), false));
        }
      }
    }
    return dots;
  } finally {
    image.dispose();
  }
}

/// 全局背景：点阵世界地图（大陆淡点 + 城市灯光亮点），
/// 首页 / 商店 / 我的 共用，保证整体视觉风格统一。
class GlobeBackdrop extends StatefulWidget {
  const GlobeBackdrop({
    super.key,
    this.active = false,
    this.alignment = 0.52,
    this.zoom = 1,
  });

  /// 代理运行中时背景更亮。
  final bool active;

  /// 地图带的垂直中心位置（占页面高度比例）。
  final double alignment;

  /// 地图放大倍率：>1 时地图带更高、两侧裁切更多，让背景更醒目。
  final double zoom;

  @override
  State<GlobeBackdrop> createState() => _GlobeBackdropState();
}

class _GlobeBackdropState extends State<GlobeBackdrop> {
  List<_MapDot>? _dots;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    try {
      final dots = await _loadDots();
      if (!mounted) return;
      setState(() {
        _dots = dots;
      });
    } catch (_) {
      // 背景数据缺失不影响主流程，保持纯色背景。
    }
  }

  @override
  Widget build(BuildContext context) {
    final dots = _dots;
    if (dots == null || dots.isEmpty) return const SizedBox.shrink();
    final colorScheme = context.colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;
    return IgnorePointer(
      child: CustomPaint(
        painter: _DotMapPainter(
          dots: dots,
          tint: colorScheme.primary,
          landTint: colorScheme.onSurfaceVariant,
          opacity: isDark
              ? (widget.active ? 1 : 0.85)
              : (widget.active ? 0.95 : 0.8),
          alignment: widget.alignment,
          zoom: widget.zoom,
        ),
      ),
    );
  }
}

class _DotMapPainter extends CustomPainter {
  const _DotMapPainter({
    required this.dots,
    required this.tint,
    required this.landTint,
    required this.opacity,
    required this.alignment,
    required this.zoom,
  });

  final List<_MapDot> dots;
  final Color tint;
  final Color landTint;
  final double opacity;
  final double alignment;
  final double zoom;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final mapWidth = size.width * zoom;
    final mapRect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height * alignment),
      width: mapWidth,
      height: mapWidth * _mapAspect,
    );
    final scale = (size.width / 453).clamp(0.75, 2.2);
    canvas.saveLayer(Offset.zero & size, Paint());
    final paint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    for (final dot in dots) {
      if (dot.light) {
        paint.color = tint.withValues(
          alpha: (0.3 + 0.55 * dot.intensity) * opacity,
        );
        canvas.drawCircle(
          Offset(
            mapRect.left + dot.u * mapRect.width,
            mapRect.top + dot.v * mapRect.height,
          ),
          1.55 * scale,
          paint,
        );
      } else {
        paint.color = landTint.withValues(
          alpha: (0.1 + 0.16 * dot.intensity) * opacity,
        );
        canvas.drawCircle(
          Offset(
            mapRect.left + dot.u * mapRect.width,
            mapRect.top + dot.v * mapRect.height,
          ),
          1.0 * scale,
          paint,
        );
      }
    }
    // 地图带上下边缘羽化，避免点阵边界生硬。
    final fadeRect = Rect.fromCenter(
      center: mapRect.center,
      width: size.width,
      height: mapRect.height * 1.6,
    );
    final fadePaint = Paint()
      ..blendMode = BlendMode.dstIn
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0x00000000),
          Color(0xFF000000),
          Color(0xFF000000),
          Color(0x00000000),
        ],
        stops: [0.0, 0.22, 0.78, 1.0],
      ).createShader(fadeRect);
    canvas.drawRect(Offset.zero & size, fadePaint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DotMapPainter oldDelegate) {
    return oldDelegate.dots != dots ||
        oldDelegate.tint != tint ||
        oldDelegate.landTint != landTint ||
        oldDelegate.opacity != opacity ||
        oldDelegate.alignment != alignment ||
        oldDelegate.zoom != zoom;
  }
}