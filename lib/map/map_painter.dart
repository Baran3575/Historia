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
  final bool is25D;
  final bool showUnits;

  WorldMapPainter({
    required this.engine,
    required this.pathCache,
    required this.zoomScale,
    this.is25D = true,
    this.showUnits = true,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final mapRect = Rect.fromLTWH(0, 0, engine.mapWidth, engine.mapHeight);

    // 1. Deep bathymetric ocean gradient
    final oceanPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF071320), Color(0xFF0D2238), Color(0xFF071320)],
      ).createShader(mapRect);
    canvas.drawRect(mapRect, oceanPaint);

    // Subtle nautical graticule
    final gridPaint = Paint()
      ..color = const Color(0xFF132942)
      ..strokeWidth = (0.55 / zoomScale).clamp(0.15, 0.8);
    for (double x = 0; x <= engine.mapWidth; x += 100) {
      canvas.drawLine(Offset(x, 0), Offset(x, engine.mapHeight), gridPaint);
    }
    for (double y = 0; y <= engine.mapHeight; y += 100) {
      canvas.drawLine(Offset(0, y), Offset(engine.mapWidth, y), gridPaint);
    }

    // 2. Shallow coastal shelf glow + 2.5D landmass cliff extrusion
    final shelfPaint = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0xFF163D59)
      ..strokeWidth = (5.0 / zoomScale).clamp(1.6, 5.5)
      ..strokeJoin = StrokeJoin.round;
    for (final path in pathCache.provincePaths) {
      canvas.drawPath(path, shelfPaint);
    }

    if (is25D) {
      canvas.save();
      canvas.translate(0, 3.2);
      final cliffPaint = Paint()
        ..style = PaintingStyle.fill
        ..color = const Color(0xFF060A11);
      for (final path in pathCache.provincePaths) {
        canvas.drawPath(path, cliffPaint);
      }
      canvas.restore();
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
    final bevelPaint = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0x22FFFFFF)
      ..strokeWidth = (0.9 / zoomScale).clamp(0.25, 1.0);
    final internalBorderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0xFF0F172A)
      ..strokeWidth = (0.55 / zoomScale).clamp(0.15, 0.75);
    final occupiedOverlayPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = const Color(0x5A000000);

    // 3. Draw provinces with 2.5D bevel & terrain relief
    for (int i = 0; i < engine.provinces.length; i++) {
      final p = engine.provinces[i];
      final path = pathCache.provincePaths[i];
      fillPaint.color = _provinceColor(p, supplyUsed);
      canvas.drawPath(path, fillPaint);

      if (p.isOccupied && engine.mapMode == MapMode.political) {
        canvas.drawPath(path, occupiedOverlayPaint);
      }

      if (is25D) {
        canvas.drawPath(path, bevelPaint);
      }
      canvas.drawPath(path, internalBorderPaint);

      // Subtle mountain relief peaks
      if (zoomScale >= 1.4 && (p.terrain == TerrainType.mountains || p.terrain == TerrainType.hills)) {
        _drawMountainRelief(canvas, p.center, p.terrain == TerrainType.mountains);
      }
    }

    // 4. Country name labels (EU4/HOI4/AoH3 style)
    _drawCountryLabels(canvas);

    // 4b. HOI4-style city/province dots & names when zoomed in
    if (zoomScale >= 1.75) {
      _drawProvinceCities(canvas);
    }

    // 5. Highlight selected province & reachable neighbors
    if (engine.selectedProvinceId != null) {
      final selId = engine.selectedProvinceId!;
      if (selId >= 0 && selId < pathCache.provincePaths.length) {
        final selProv = engine.provinces[selId];
        if (engine.selectedDivisionIds.isNotEmpty) {
          final reachPaint = Paint()
            ..style = PaintingStyle.stroke
            ..color = const Color(0xAA34D399)
            ..strokeWidth = (1.6 / zoomScale).clamp(0.45, 2.2);
          for (final nid in selProv.neighbors) {
            if (engine.canEnterProvince(engine.playerCountryId, nid)) {
              canvas.drawPath(pathCache.provincePaths[nid], reachPaint);
            }
          }
        }

        final selGlow = Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0x55FBBF24)
          ..strokeWidth = (4.8 / zoomScale).clamp(1.5, 6.0);
        final selPaint = Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0xFFFDE047)
          ..strokeWidth = (2.2 / zoomScale).clamp(0.8, 3.2);
        canvas.drawPath(pathCache.provincePaths[selId], selGlow);
        canvas.drawPath(pathCache.provincePaths[selId], selPaint);
      }
    }

    // 6. Capital markers (2.5D gold star with shadow)
    if (zoomScale >= 0.9) {
      final r = (3.0 / sqrt(zoomScale)).clamp(1.2, 3.6);
      final shadowP = Paint()..color = const Color(0xAA000000);
      final starP = Paint()..color = const Color(0xFFFDE047);
      for (final p in engine.provinces) {
        if (p.isCapital) {
          canvas.drawCircle(p.center + const Offset(0.7, 1.0), r, shadowP);
          canvas.drawCircle(p.center, r, starP);
        }
      }
    }

    if (showUnits) {
      // 7. Movement arrows
      final arrowShadow = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x88000000)
        ..strokeWidth = (3.0 / zoomScale).clamp(1.0, 4.0);
      final arrowPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = (2.2 / zoomScale).clamp(0.8, 3.0);

      for (final d in engine.divisions) {
        if (d.path.isEmpty) continue;
        final from = engine.provinces[d.provinceId].center;
        final to = engine.provinces[d.path.first].center;
        if ((from.dx - to.dx).abs() > engine.mapWidth * 0.5) continue;
        final isAttack = engine.areAtWar(d.countryId, engine.provinces[d.path.first].controllerId);
        arrowPaint.color = isAttack ? const Color(0xFFEF4444) : const Color(0xFF22C55E);
        canvas.drawLine(from + const Offset(0, 1.2), to + const Offset(0, 1.2), arrowShadow);
        canvas.drawLine(from, to, arrowPaint);
        _drawArrowHead(canvas, from, to, arrowPaint.color, (4.8 / zoomScale).clamp(1.6, 5.5));
      }

      // 8. 2.5D Unit counters grouped by province
      final divsByProv = <int, List<Division>>{};
      for (final d in engine.divisions) {
        divsByProv.putIfAbsent(d.provinceId, () => []).add(d);
      }

      final badgeScale = (1.0 / sqrt(zoomScale)).clamp(0.32, 1.05);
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
          shortCode: first.type.shortCode,
          color: cColor,
          isPlayer: first.countryId == engine.playerCountryId,
          isSelected: isSelected,
          orgRatio: avgOrg.clamp(0.0, 1.0),
          hpRatio: avgHp.clamp(0.0, 1.0),
          lowSupply: anyLowSupply,
          scale: badgeScale,
        );
      }

      // 9. Battle indicators
      for (final b in engine.battles) {
        final pos = engine.provinces[b.provinceId].center + Offset(0, -11 * badgeScale);
        final rad = 6.8 * badgeScale;
        canvas.drawCircle(pos + Offset(0, 1.2 * badgeScale), rad + 1.4 * badgeScale, Paint()..color = Colors.black87);

        final atkPaint = Paint()..color = const Color(0xFF22C55E);
        final defPaint = Paint()..color = const Color(0xFFEF4444);
        final rect = Rect.fromCircle(center: pos, radius: rad);
        canvas.drawArc(rect, -pi / 2, 2 * pi * b.attackerAdvantage, true, atkPaint);
        canvas.drawArc(rect, -pi / 2 + 2 * pi * b.attackerAdvantage, 2 * pi * (1 - b.attackerAdvantage), true, defPaint);
      }
    }
  }

  void _drawProvinceCities(Canvas canvas) {
    final dotR = (2.2 / sqrt(zoomScale)).clamp(0.7, 2.4);
    final fontSize = (5.8 / sqrt(zoomScale)).clamp(2.4, 7.2);
    final urbanPaint = Paint()..color = const Color(0xFFFDE047);
    final townPaint = Paint()..color = const Color(0xFFD1D5DB);
    final strokeP = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.black
      ..strokeWidth = (0.7 / sqrt(zoomScale)).clamp(0.25, 0.9);

    for (final p in engine.provinces) {
      if (p.area < 6.0 && !p.isCapital && p.terrain != TerrainType.urban) continue;
      final isUrban = p.terrain == TerrainType.urban || p.isCapital;
      if (isUrban) {
        final rect = Rect.fromCenter(center: p.center, width: dotR * 2.1, height: dotR * 2.1);
        canvas.drawRect(rect, urbanPaint);
        canvas.drawRect(rect, strokeP);
      } else {
        canvas.drawCircle(p.center, dotR * 0.8, townPaint);
        canvas.drawCircle(p.center, dotR * 0.8, strokeP);
      }

      if (zoomScale >= 2.2 || isUrban) {
        final tp = TextPainter(
          text: TextSpan(
            text: p.name,
            style: TextStyle(
              color: isUrban ? const Color(0xFFF8FAFC) : const Color(0xCCCBD5E1),
              fontSize: fontSize,
              fontWeight: isUrban ? FontWeight.w700 : FontWeight.w500,
              shadows: const [Shadow(color: Colors.black, blurRadius: 2.5)],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(p.center.dx - tp.width / 2, p.center.dy + dotR * 1.6));
      }
    }
  }

  void _drawMountainRelief(Canvas canvas, Offset center, bool isMountain) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..color = isMountain ? const Color(0x44FFFFFF) : const Color(0x28000000)
      ..strokeWidth = (0.9 / zoomScale).clamp(0.3, 1.1);
    final s = (4.5 / zoomScale).clamp(1.6, 5.0);
    final path = Path()
      ..moveTo(center.dx - s, center.dy + s * 0.5)
      ..lineTo(center.dx, center.dy - s * 0.6)
      ..lineTo(center.dx + s, center.dy + s * 0.5);
    canvas.drawPath(path, p);
  }

  void _drawCountryLabels(Canvas canvas) {
    final byCountry = <String, List<Province>>{};
    for (final p in engine.provinces) {
      byCountry.putIfAbsent(p.controllerId, () => []).add(p);
    }

    for (final entry in byCountry.entries) {
      final cid = entry.key;
      final provs = entry.value;
      if (provs.length < 2 && zoomScale < 1.8) continue;

      final country = engine.countries[cid];
      if (country == null) continue;

      // Compute weighted centroid & span
      double sumX = 0, sumY = 0, sumArea = 0;
      double minX = double.infinity, maxX = double.negativeInfinity;
      for (final p in provs) {
        sumX += p.center.dx * p.area;
        sumY += p.center.dy * p.area;
        sumArea += p.area;
        if (p.center.dx < minX) minX = p.center.dx;
        if (p.center.dx > maxX) maxX = p.center.dx;
      }
      if (sumArea <= 0) continue;
      // Skip dateline-spanning countries like Russia if centroid wraps
      final span = (maxX - minX).clamp(12.0, 260.0);
      final cx = sumX / sumArea;
      final cy = sumY / sumArea;

      final fontSize = (span / max(5, country.name.length) * 1.15).clamp(4.0, 16.0);
      final tp = TextPainter(
        text: TextSpan(
          text: country.name.toUpperCase(),
          style: TextStyle(
            color: const Color(0xCCFFFFFF),
            fontSize: fontSize,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.1,
            shadows: const [
              Shadow(color: Color(0xEE000000), blurRadius: 3, offset: Offset(0.8, 1.0)),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(cx - tp.width / 2, cy - tp.height / 2));
    }
  }

  Color _provinceColor(Province p, Map<int, double>? supplyUsed) {
    switch (engine.mapMode) {
      case MapMode.political:
        return engine.countries[p.controllerId]?.color ?? const Color(0xFF4B5563);
      case MapMode.terrain:
        return p.terrain.mapColor;
      case MapMode.diplomacy:
        if (p.controllerId == engine.playerCountryId) return const Color(0xFF2563EB);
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
      case MapMode.population:
        final t = (p.population / 18000000.0).clamp(0.0, 1.0);
        return Color.lerp(const Color(0xFF1E293B), const Color(0xFF38BDF8), t)!;
      case MapMode.unrest:
        if (p.unrest <= 0.01 && p.isCoreOf(p.ownerId)) return const Color(0xFF15803D);
        final t = (p.unrest + (p.isCoreOf(p.ownerId) ? 0.0 : 0.35)).clamp(0.0, 1.0);
        return Color.lerp(const Color(0xFFCA8A04), const Color(0xFFDC2626), t)!;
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
    required String shortCode,
    required Color color,
    required bool isPlayer,
    required bool isSelected,
    required double orgRatio,
    required double hpRatio,
    required bool lowSupply,
    required double scale,
  }) {
    final w = 22.0 * scale;
    final h = 12.0 * scale;
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: pos, width: w, height: h),
      Radius.circular(2.5 * scale),
    );

    // 2.5D drop shadow
    canvas.drawRRect(
      rect.shift(Offset(0.8 * scale, 1.6 * scale)),
      Paint()..color = const Color(0xAA000000),
    );

    canvas.drawRRect(rect, Paint()..color = const Color(0xF0111827));
    canvas.drawRRect(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = isSelected
            ? const Color(0xFFFDE047)
            : (lowSupply ? const Color(0xFFEF4444) : (isPlayer ? const Color(0xFF60A5FA) : const Color(0xFF6B7280)))
        ..strokeWidth = (isSelected ? 1.6 : 0.85) * scale,
    );

    // Left country color strip
    final strip = Rect.fromLTWH(rect.left + 1 * scale, rect.top + 1 * scale, 3.2 * scale, h - 2 * scale);
    canvas.drawRect(strip, Paint()..color = color);

    // Org & HP micro bars at bottom
    final barW = w - 6.2 * scale;
    final barLeft = rect.left + 5.2 * scale;
    canvas.drawRect(
      Rect.fromLTWH(barLeft, rect.bottom - 3.2 * scale, barW * orgRatio, 1.2 * scale),
      Paint()..color = const Color(0xFF22C55E),
    );
    canvas.drawRect(
      Rect.fromLTWH(barLeft, rect.bottom - 1.8 * scale, barW * hpRatio, 1.0 * scale),
      Paint()..color = const Color(0xFFF97316),
    );

    final tp = TextPainter(
      text: TextSpan(
        text: '$count',
        style: TextStyle(
          color: Colors.white,
          fontSize: (6.6 * scale).clamp(3.0, 12.0),
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(barLeft + (barW - tp.width) / 2, rect.top + 0.8 * scale));
  }

  @override
  bool shouldRepaint(covariant WorldMapPainter oldDelegate) => true;
}
