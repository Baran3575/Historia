import 'dart:math';

import 'package:flutter/material.dart';

import '../engine/game_engine.dart';
import '../engine/models.dart';

class MapPathCache {
  final List<Path> provincePaths;

  MapPathCache._(this.provincePaths);

  factory MapPathCache.build(List<Province> provinces) {
    final paths = <Path>[];
    for (final p in provinces) {
      final path = Path();
      for (final ring in p.rings) {
        if (ring.isEmpty) continue;
        path.moveTo(ring.first.dx, ring.first.dy);
        for (int i = 1; i < ring.length; i++) {
          path.lineTo(ring[i].dx, ring[i].dy);
        }
        path.close();
      }
      paths.add(path);
    }
    return MapPathCache._(paths);
  }
}

class WorldMapPainter extends CustomPainter {
  final GameEngine engine;
  final MapPathCache pathCache;
  final double zoomScale;

  WorldMapPainter({
    required this.engine,
    required this.pathCache,
    required this.zoomScale,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Ocean background
    final oceanPaint = Paint()..color = const Color(0xFF0C1928);
    canvas.drawRect(Rect.fromLTWH(0, 0, engine.mapWidth, engine.mapHeight), oceanPaint);

    // Subtle lat/lon graticule
    final gridPaint = Paint()
      ..color = const Color(0xFF14273D)
      ..strokeWidth = 0.6 / zoomScale.clamp(0.5, 4.0);
    for (double x = 0; x <= engine.mapWidth; x += 100) {
      canvas.drawLine(Offset(x, 0), Offset(x, engine.mapHeight), gridPaint);
    }
    for (double y = 0; y <= engine.mapHeight; y += 100) {
      canvas.drawLine(Offset(0, y), Offset(engine.mapWidth, y), gridPaint);
    }

    // Precompute supply use per province if needed
    Map<int, double>? supplyUsed;
    if (engine.mapMode == MapMode.supply) {
      supplyUsed = {};
      for (final d in engine.divisions) {
        supplyUsed[d.provinceId] = (supplyUsed[d.provinceId] ?? 0) + d.type.supplyUse;
      }
    }

    final fillPaint = Paint()..style = PaintingStyle.fill;
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0xFF111827)
      ..strokeWidth = (0.7 / zoomScale).clamp(0.15, 0.85);

    final occupiedOverlayPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = const Color(0x55000000);

    // 2. Draw provinces
    for (int i = 0; i < engine.provinces.length; i++) {
      final p = engine.provinces[i];
      final path = pathCache.provincePaths[i];
      fillPaint.color = _provinceColor(p, supplyUsed);
      canvas.drawPath(path, fillPaint);

      if (p.isOccupied && engine.mapMode == MapMode.political) {
        canvas.drawPath(path, occupiedOverlayPaint);
      }

      canvas.drawPath(path, borderPaint);
    }

    // 3. Highlight selected province & its neighbors
    if (engine.selectedProvinceId != null) {
      final selId = engine.selectedProvinceId!;
      if (selId >= 0 && selId < pathCache.provincePaths.length) {
        final selProv = engine.provinces[selId];
        // Subtle neighbor highlight when divisions are selected
        if (engine.selectedDivisionIds.isNotEmpty) {
          final reachPaint = Paint()
            ..style = PaintingStyle.stroke
            ..color = const Color(0x9934D399)
            ..strokeWidth = (1.4 / zoomScale).clamp(0.4, 2.0);
          for (final nid in selProv.neighbors) {
            if (engine.canEnterProvince(engine.playerCountryId, nid)) {
              canvas.drawPath(pathCache.provincePaths[nid], reachPaint);
            }
          }
        }

        final selPaint = Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0xFFFBBF24)
          ..strokeWidth = (2.4 / zoomScale).clamp(0.8, 3.5);
        canvas.drawPath(pathCache.provincePaths[selId], selPaint);
      }
    }

    // 4. Capital stars (visible when zoomed in slightly)
    if (zoomScale >= 1.1) {
      final starPaint = Paint()..color = const Color(0xFFFDE047);
      final r = (2.8 / zoomScale).clamp(1.0, 3.2);
      for (final p in engine.provinces) {
        if (p.isCapital) {
          canvas.drawCircle(p.center, r, starPaint);
        }
      }
    }

    // 5. Movement arrows
    final arrowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (2.2 / zoomScale).clamp(0.8, 3.0);

    for (final d in engine.divisions) {
      if (d.path.isEmpty) continue;
      final from = engine.provinces[d.provinceId].center;
      final to = engine.provinces[d.path.first].center;
      // Avoid wrapping across 0..2000 dateline visually
      if ((from.dx - to.dx).abs() > engine.mapWidth * 0.5) continue;
      final isAttack = engine.areAtWar(d.countryId, engine.provinces[d.path.first].controllerId);
      arrowPaint.color = isAttack ? const Color(0xFFEF4444) : const Color(0xFF22C55E);
      canvas.drawLine(from, to, arrowPaint);
      _drawArrowHead(canvas, from, to, arrowPaint.color, (4.5 / zoomScale).clamp(1.5, 5.5));
    }

    // 6. Group divisions by province & draw compact HOI4-style counters
    final divsByProv = <int, List<Division>>{};
    for (final d in engine.divisions) {
      divsByProv.putIfAbsent(d.provinceId, () => []).add(d);
    }

    final badgeScale = (1.0 / sqrt(zoomScale)).clamp(0.32, 1.0);
    for (final entry in divsByProv.entries) {
      final prov = engine.provinces[entry.key];
      final list = entry.value;
      final first = list.first;
      final cColor = engine.countries[first.countryId]?.color ?? Colors.grey;
      final isSelected = list.any((d) => engine.selectedDivisionIds.contains(d.id));
      final avgOrg = list.fold<double>(0, (s, d) => s + d.org / d.maxOrg) / list.length;
      final avgHp = list.fold<double>(0, (s, d) => s + d.hp / d.maxHp) / list.length;
      final anyLowSupply = list.any((d) => d.isLowSupply);

      _drawArmyCounter(
        canvas: canvas,
        pos: prov.center,
        count: list.length,
        color: cColor,
        isPlayer: first.countryId == engine.playerCountryId,
        isSelected: isSelected,
        orgRatio: avgOrg.clamp(0.0, 1.0),
        hpRatio: avgHp.clamp(0.0, 1.0),
        lowSupply: anyLowSupply,
        scale: badgeScale,
      );
    }

    // 7. Battle indicators
    for (final b in engine.battles) {
      final pos = engine.provinces[b.provinceId].center + Offset(0, -10 * badgeScale);
      final rad = 6.5 * badgeScale;
      final bg = Paint()..color = const Color(0xFF111827);
      canvas.drawCircle(pos, rad + 1.2 * badgeScale, bg);

      final atkPaint = Paint()..color = const Color(0xFF22C55E);
      final defPaint = Paint()..color = const Color(0xFFEF4444);
      final rect = Rect.fromCircle(center: pos, radius: rad);
      canvas.drawArc(rect, -pi / 2, 2 * pi * b.attackerAdvantage, true, atkPaint);
      canvas.drawArc(rect, -pi / 2 + 2 * pi * b.attackerAdvantage, 2 * pi * (1 - b.attackerAdvantage), true, defPaint);
    }
  }

  Color _provinceColor(Province p, Map<int, double>? supplyUsed) {
    switch (engine.mapMode) {
      case MapMode.political:
        return engine.countries[p.controllerId]?.color ?? const Color(0xFF4B5563);
      case MapMode.terrain:
        return p.terrain.mapColor;
      case MapMode.diplomacy:
        if (p.controllerId == engine.playerCountryId) {
          return const Color(0xFF2563EB);
        }
        final rel = engine.getRelation(engine.playerCountryId, p.controllerId);
        if (rel.atWar) return const Color(0xFFDC2626);
        if (rel.allied) return const Color(0xFF16A34A);
        if (rel.opinion >= 25) return const Color(0xFF65A30D);
        if (rel.opinion <= -25) return const Color(0xFFEA580C);
        return const Color(0xFF475569);
      case MapMode.supply:
        final used = supplyUsed?[p.id] ?? 0;
        final ratio = (used / p.supplyLimit).clamp(0.0, 1.5);
        if (ratio > 1.0) return const Color(0xFFDC2626);
        if (ratio > 0.65) return const Color(0xFFF59E0B);
        final t = (p.supplyLimit / 55.0).clamp(0.0, 1.0);
        return Color.lerp(const Color(0xFF1E3A5F), const Color(0xFF10B981), t)!;
      case MapMode.development:
        final score = ((p.totalDev + p.civilianFactories * 2 + p.militaryFactories * 2) / 28.0).clamp(0.0, 1.0);
        return Color.lerp(const Color(0xFF1F2937), const Color(0xFFF59E0B), score)!;
    }
  }

  void _drawArrowHead(Canvas canvas, Offset from, Offset to, Color color, double size) {
    final angle = atan2(to.dy - from.dy, to.dx - from.dx);
    final p1 = Offset(to.dx - size * cos(angle - 0.5), to.dy - size * sin(angle - 0.5));
    final p2 = Offset(to.dx - size * cos(angle + 0.5), to.dy - size * sin(angle + 0.5));
    final path = Path()
      ..moveTo(to.dx, to.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _drawArmyCounter({
    required Canvas canvas,
    required Offset pos,
    required int count,
    required Color color,
    required bool isPlayer,
    required bool isSelected,
    required double orgRatio,
    required double hpRatio,
    required bool lowSupply,
    required double scale,
  }) {
    final w = 18.0 * scale;
    final h = 11.0 * scale;
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: pos, width: w, height: h),
      Radius.circular(2.5 * scale),
    );

    canvas.drawRRect(rect, Paint()..color = const Color(0xEE111827));
    canvas.drawRRect(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = isSelected
            ? const Color(0xFFFBBF24)
            : (lowSupply ? const Color(0xFFEF4444) : (isPlayer ? const Color(0xFF60A5FA) : const Color(0xFF6B7280)))
        ..strokeWidth = (isSelected ? 1.6 : 0.8) * scale,
    );

    // Left country color strip
    final strip = Rect.fromLTWH(rect.left + 1 * scale, rect.top + 1 * scale, 3 * scale, h - 2 * scale);
    canvas.drawRect(strip, Paint()..color = color);

    // Org & HP micro bars at bottom
    final barW = w - 6 * scale;
    final barLeft = rect.left + 5 * scale;
    canvas.drawRect(
      Rect.fromLTWH(barLeft, rect.bottom - 3.2 * scale, barW * orgRatio, 1.2 * scale),
      Paint()..color = const Color(0xFF22C55E),
    );
    canvas.drawRect(
      Rect.fromLTWH(barLeft, rect.bottom - 1.8 * scale, barW * hpRatio, 1.0 * scale),
      Paint()..color = const Color(0xFFF97316),
    );

    // Division count text
    final tp = TextPainter(
      text: TextSpan(
        text: '$count',
        style: TextStyle(
          color: Colors.white,
          fontSize: (6.5 * scale).clamp(3.0, 12.0),
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(barLeft + (barW - tp.width) / 2, rect.top + 1.0 * scale));
  }

  @override
  bool shouldRepaint(covariant WorldMapPainter oldDelegate) => true;
}
