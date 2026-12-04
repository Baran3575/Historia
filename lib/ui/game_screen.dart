import 'package:flutter/material.dart';

import '../engine/game_engine.dart';
import '../engine/models.dart';
import '../map/map_painter.dart';

enum _DrawerTab { focus, army, economy, diplomacy, tech, ledger }

class GameScreen extends StatefulWidget {
  final GameEngine engine;
  const GameScreen({super.key, required this.engine});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  static const _bg = Color(0xFF0A0E14);
  static const _surface = Color(0xEC121926);
  static const _surfaceSolid = Color(0xFF121926);
  static const _border = Color(0xFF2B384E);
  static const _gold = Color(0xFFE0A83A);
  static const _textPrimary = Color(0xFFF1F5F9);
  static const _textMuted = Color(0xFF94A3B8);

  late final MapPathCache _pathCache;
  final TransformationController _transformCtrl = TransformationController();
  double _currentScale = 2.4;
  bool _centeredOnce = false;
  bool _is25D = true;
  bool _quickMoveMode = false;
  _DrawerTab? _activeTab;

  @override
  void initState() {
    super.initState();
    _pathCache = MapPathCache.build(widget.engine.provinces);
    _transformCtrl.addListener(() {
      final s = _transformCtrl.value.getMaxScaleOnAxis();
      if ((s - _currentScale).abs() > 0.05) {
        setState(() => _currentScale = s);
      }
    });
  }

  @override
  void dispose() {
    _transformCtrl.dispose();
    _pathCache.dispose();
    widget.engine.dispose();
    super.dispose();
  }

  Matrix4 _perspectiveMatrix(Size viewport) {
    if (!_is25D) return Matrix4.identity();
    final cx = viewport.width / 2;
    final cy = viewport.height / 2;
    return Matrix4.identity()
      ..translate(cx, cy)
      ..setEntry(3, 2, 0.00045)
      ..rotateX(-0.25)
      ..translate(-cx, -cy);
  }

  void _centerOnProvince(int provinceId, Size viewport) {
    if (provinceId < 0 || provinceId >= widget.engine.provinces.length) return;
    final c = widget.engine.provinces[provinceId].center;
    const scale = 3.2;
    final tx = viewport.width / 2 - c.dx * scale;
    final ty = viewport.height / 2 - c.dy * scale;
    _transformCtrl.value = Matrix4.identity()
      ..translate(tx, ty)
      ..scale(scale);
    _currentScale = scale;
  }

  void _handleMapTap(TapUpDetails details, Size viewport) {
    Offset localPt = details.localPosition;
    if (_is25D) {
      final inv = Matrix4.tryInvert(_perspectiveMatrix(viewport));
      if (inv != null) {
        localPt = MatrixUtils.transformPoint(inv, localPt);
      }
    }
    final scenePt = _transformCtrl.toScene(localPt);
    final hitId = widget.engine.hitTestProvince(scenePt);

    if (hitId != null &&
        _quickMoveMode &&
        widget.engine.selectedDivisionIds.isNotEmpty &&
        widget.engine.canEnterProvince(widget.engine.playerCountryId, hitId)) {
      widget.engine.orderSelectedDivisionsMove(hitId);
    }
    widget.engine.selectProvince(hitId);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.engine,
      builder: (context, _) {
        final player = widget.engine.playerCountry;
        if (player == null) {
          return const Scaffold(
            backgroundColor: _bg,
            body: Center(child: CircularProgressIndicator(color: _gold)),
          );
        }

        return Scaffold(
          backgroundColor: _bg,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final viewport = constraints.biggest;
              if (!_centeredOnce && player.capitalProvinceId != null) {
                _centeredOnce = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _centerOnProvince(player.capitalProvinceId!, viewport);
                });
              }

              final mapWidget = GestureDetector(
                onTapUp: (d) => _handleMapTap(d, viewport),
                child: InteractiveViewer(
                  transformationController: _transformCtrl,
                  constrained: false,
                  boundaryMargin: const EdgeInsets.all(350),
                  minScale: 0.45,
                  maxScale: 18.0,
                  child: SizedBox(
                    width: widget.engine.mapWidth,
                    height: widget.engine.mapHeight,
                    child: CustomPaint(
                      painter: WorldMapPainter(
                        engine: widget.engine,
                        pathCache: _pathCache,
                        zoomScale: _currentScale,
                        is25D: _is25D,
                      ),
                    ),
                  ),
                ),
              );

              return Stack(
                children: [
                  Positioned.fill(
                    child: _is25D
                        ? Transform(transform: _perspectiveMatrix(viewport), child: mapWidget)
                        : mapWidget,
                  ),

                  // Top-Left Nation & Resource Bar
                  Positioned(left: 12, top: 10, child: _buildTopLeftBar(player)),

                  // Top-Right Date & Speed Bar
                  Positioned(right: 12, top: 10, child: _buildTopRightSpeedBar()),

                  // Left Slide-Over Drawer
                  if (_activeTab != null)
                    Positioned(
                      left: 12,
                      top: 58,
                      bottom: 12,
                      width: 345,
                      child: _buildSideDrawer(player, viewport),
                    ),

                  // Bottom-Left Province Bar
                  if (widget.engine.selectedProvince != null)
                    Positioned(
                      left: _activeTab != null ? 368 : 12,
                      bottom: 12,
                      child: _buildProvinceBar(widget.engine.selectedProvince!),
                    ),

                  // Bottom-Center Army Command Bar (when divisions are selected)
                  if (widget.engine.selectedDivisionIds.isNotEmpty)
                    Positioned(
                      top: 56,
                      left: _activeTab != null ? 368 : 12,
                      right: 12,
                      child: Center(child: _buildArmyCommandBar()),
                    ),

                  // Bottom-Right Map Mode & Camera Controls
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: _buildBottomRightMapControls(player, viewport),
                  ),

                  // Interactive Event Modal
                  if (widget.engine.pendingEvent != null)
                    Positioned.fill(
                      child: Container(
                        color: Colors.black54,
                        alignment: Alignment.center,
                        child: _buildEventDialog(widget.engine.pendingEvent!),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildTopLeftBar(Country player) {
    final net = player.lastDailyIncome - player.lastDailyExpense;
    final netStr = '${net >= 0 ? '+' : ''}${net.toStringAsFixed(1)}';

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 42,
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _border),
          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 10)],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: () => setState(() {
                _activeTab = _activeTab == null ? _DrawerTab.army : null;
              }),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                height: double.infinity,
                color: _activeTab != null ? _gold.withValues(alpha: 0.16) : Colors.transparent,
                child: Row(
                  children: [
                    Container(
                      width: 26,
                      height: 18,
                      decoration: BoxDecoration(
                        color: player.color,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: _gold),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      player.name,
                      style: const TextStyle(color: _textPrimary, fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _activeTab != null ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                      color: _gold,
                      size: 16,
                    ),
                  ],
                ),
              ),
            ),
            _vDiv(),
            _topMetric('Treasury', '${player.treasury.round()} ($netStr)', _gold),
            _vDiv(),
            _topMetric('Manpower', _formatCompact(player.manpower), _textPrimary),
            _vDiv(),
            _topMetric('PP', '${player.politicalPower.round()}', _textPrimary),
            _vDiv(),
            _topMetric('Stab', '${(player.stability * 100).round()}%', _textPrimary),
          ],
        ),
      ),
    );
  }

  Widget _vDiv() => Container(width: 1, height: 22, color: _border);

  Widget _topMetric(String label, String value, Color valueColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: _textMuted, fontSize: 10, height: 1.0)),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              color: valueColor,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              height: 1.0,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopRightSpeedBar() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 42,
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _border),
          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 10)],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: widget.engine.togglePause,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Icon(
                      widget.engine.speed == 0 ? Icons.play_arrow_rounded : Icons.pause_rounded,
                      color: widget.engine.speed == 0 ? const Color(0xFFEF4444) : _gold,
                      size: 18,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      widget.engine.formattedDate,
                      style: const TextStyle(
                        color: _textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            _vDiv(),
            for (int s = 1; s <= 5; s++)
              InkWell(
                onTap: () => widget.engine.setSpeed(s),
                child: Container(
                  width: 28,
                  height: double.infinity,
                  alignment: Alignment.center,
                  color: widget.engine.speed == s ? _gold : Colors.transparent,
                  child: Text(
                    '$s',
                    style: TextStyle(
                      color: widget.engine.speed == s ? _bg : _textMuted,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ---- Proper Smooth Army Command Bar ----
  Widget _buildArmyCommandBar() {
    final selectedDivs = widget.engine.divisions
        .where((d) => widget.engine.selectedDivisionIds.contains(d.id))
        .toList();

    return Container(
      constraints: const BoxConstraints(maxWidth: 540),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _gold.withValues(alpha: 0.7)),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.military_tech_rounded, color: _gold, size: 18),
              const SizedBox(width: 6),
              Text(
                '${selectedDivs.length} Division${selectedDivs.length == 1 ? '' : 's'} Ready',
                style: const TextStyle(color: _textPrimary, fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 10),
              // Quick Move Toggle
              GestureDetector(
                onTap: () => setState(() => _quickMoveMode = !_quickMoveMode),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: _quickMoveMode ? const Color(0xFF16A34A) : const Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _quickMoveMode ? 'Quick Move: ON' : 'Quick Move: OFF',
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              if (selectedDivs.length > 1)
                GestureDetector(
                  onTap: () {
                    final half = selectedDivs.take((selectedDivs.length / 2).ceil()).map((d) => d.id).toSet();
                    setState(() => widget.engine.selectedDivisionIds = half);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text('Split Half', style: TextStyle(color: _gold, fontSize: 11, fontWeight: FontWeight.w600)),
                  ),
                ),
              const Spacer(),
              GestureDetector(
                onTap: widget.engine.clearDivisionSelection,
                child: const Icon(Icons.close_rounded, color: _textMuted, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: selectedDivs.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, idx) {
                final d = selectedDivs[idx];
                return GestureDetector(
                  onTap: () {
                    setState(() => widget.engine.selectedDivisionIds.remove(d.id));
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A2436),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: _border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(_unitIcon(d.type), color: _gold, size: 14),
                        const SizedBox(width: 5),
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(d.type.shortCode,
                                style: const TextStyle(color: _textPrimary, fontSize: 10.5, fontWeight: FontWeight.w700)),
                            SizedBox(
                              width: 34,
                              height: 3,
                              child: LinearProgressIndicator(
                                value: (d.org / d.maxOrg).clamp(0.0, 1.0),
                                backgroundColor: Colors.black38,
                                color: const Color(0xFF22C55E),
                              ),
                            ),
                          ],
                        ),
                      ],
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

  IconData _unitIcon(UnitType t) {
    return switch (t) {
      UnitType.infantry => Icons.directions_run_rounded,
      UnitType.motorized => Icons.local_shipping_rounded,
      UnitType.armor => Icons.shield_rounded,
      UnitType.artillery => Icons.gps_fixed_rounded,
      UnitType.mountaineer => Icons.terrain_rounded,
      UnitType.garrison => Icons.security_rounded,
    };
  }

  Widget _buildBottomRightMapControls(Country player, Size viewport) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(
            decoration: BoxDecoration(
              color: _surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _miniToggle('2.5D', _is25D, () => setState(() => _is25D = !_is25D)),
                _vDiv(),
                InkWell(
                  onTap: () {
                    if (player.capitalProvinceId != null) {
                      _centerOnProvince(player.capitalProvinceId!, viewport);
                    }
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    child: Icon(Icons.my_location_rounded, color: _gold, size: 15),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(
            decoration: BoxDecoration(
              color: _surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final m in [
                  MapMode.political,
                  MapMode.terrain,
                  MapMode.diplomacy,
                  MapMode.supply,
                  MapMode.population,
                ])
                  _miniToggle(m.label, widget.engine.mapMode == m, () => widget.engine.setMapMode(m)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _miniToggle(String label, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(
          color: active ? _gold.withValues(alpha: 0.2) : Colors.transparent,
          border: Border(bottom: BorderSide(color: active ? _gold : Colors.transparent, width: 2)),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? _gold : _textMuted,
            fontSize: 11.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildProvinceBar(Province p) {
    final controller = widget.engine.countries[p.controllerId];
    final owner = widget.engine.countries[p.ownerId];
    final divs = widget.engine.divisionsInProvince(p.id);
    final playerDivs = divs.where((d) => d.countryId == widget.engine.playerCountryId).toList();
    final isOwnedByPlayer = p.ownerId == widget.engine.playerCountryId;
    final isControlledByPlayer = p.controllerId == widget.engine.playerCountryId;
    final canMoveHere = widget.engine.selectedDivisionIds.isNotEmpty &&
        widget.engine.canEnterProvince(widget.engine.playerCountryId, p.id);
    final isEnemy = widget.engine.areAtWar(widget.engine.playerCountryId, p.controllerId);
    final isCore = p.isCoreOf(widget.engine.playerCountryId);

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 390,
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _border),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 14)],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Container(
                    width: 18,
                    height: 13,
                    decoration: BoxDecoration(
                      color: controller?.color ?? Colors.grey,
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(color: Colors.white24),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${p.name} — ${controller?.name ?? p.controllerId}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _textPrimary, fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(p.terrain.label, style: const TextStyle(color: _gold, fontSize: 11.5, fontWeight: FontWeight.w600)),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () => widget.engine.selectProvince(null),
                    child: const Icon(Icons.close_rounded, color: _textMuted, size: 16),
                  ),
                ],
              ),
            ),
            if (p.isOccupied)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                child: Text('Occupied territory (Owner: ${owner?.name ?? p.ownerId})',
                    style: const TextStyle(color: _gold, fontSize: 11.5)),
              ),
            const Divider(height: 1, color: _border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _provStat('Pop', _formatCompact(p.population)),
                  _provStat('Dev', '${p.taxDev}/${p.prodDev}/${p.manpDev}'),
                  _provStat('Civ/Mil', '${p.civilianFactories}/${p.militaryFactories}'),
                  _provStat('Infra/Fort', '${p.infrastructure}/${p.fortLevel}'),
                  _provStat('Supply', '${p.supplyLimit.round()}'),
                ],
              ),
            ),
            if (isOwnedByPlayer && !p.isOccupied) ...[
              const Divider(height: 1, color: _border),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(
                  children: [
                    const Text('Develop (20 PP):', style: TextStyle(color: _textMuted, fontSize: 11.5)),
                    const SizedBox(width: 8),
                    _inlineLink('+Tax', () => widget.engine.developProvince(p.id, 'tax')),
                    const SizedBox(width: 10),
                    _inlineLink('+Prod', () => widget.engine.developProvince(p.id, 'prod')),
                    const SizedBox(width: 10),
                    _inlineLink('+Pop', () => widget.engine.developProvince(p.id, 'manp')),
                    if (!isCore) ...[
                      const Spacer(),
                      _inlineLink('Assimilate (25 PP)', () => widget.engine.assimilateProvince(p.id)),
                    ],
                  ],
                ),
              ),
            ],
            const Divider(height: 1, color: _border),
            Row(
              children: [
                if (canMoveHere)
                  Expanded(
                    child: _provAction(
                      isEnemy ? 'Attack' : 'Move Here',
                      isEnemy ? const Color(0xFFDC2626) : const Color(0xFF16A34A),
                      () => widget.engine.orderSelectedDivisionsMove(p.id),
                    ),
                  ),
                if (playerDivs.isNotEmpty)
                  Expanded(
                    child: _provAction(
                      'Select ${playerDivs.length} Divs',
                      const Color(0xFF2563EB),
                      () => widget.engine.selectDivisionsInProvince(p.id),
                    ),
                  ),
                if (isControlledByPlayer) ...[
                  Expanded(
                    child: _provAction('Build', _surfaceSolid, () => _openProvinceBuildSheet(p), textColor: _gold),
                  ),
                  Expanded(
                    child: _provAction('Recruit', _surfaceSolid, () => _openRecruitSheet(p.id), textColor: _textPrimary),
                  ),
                ] else if (!isEnemy)
                  Expanded(
                    child: _provAction(
                      'Diplomacy',
                      _surfaceSolid,
                      () => setState(() => _activeTab = _DrawerTab.diplomacy),
                      textColor: _gold,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _provStat(String label, String val) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: _textMuted, fontSize: 10.5)),
        Text(
          val,
          style: const TextStyle(
            color: _textPrimary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _inlineLink(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Text(label, style: const TextStyle(color: _gold, fontSize: 11.5, fontWeight: FontWeight.w700)),
    );
  }

  Widget _provAction(String label, Color bg, VoidCallback onTap, {Color textColor = Colors.white}) {
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          border: const Border(right: BorderSide(color: _border)),
        ),
        child: Text(label, style: TextStyle(color: textColor, fontSize: 12, fontWeight: FontWeight.w700)),
      ),
    );
  }

  Widget _buildSideDrawer(Country player, Size viewport) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _border),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 14)],
        ),
        child: Column(
          children: [
            Container(
              height: 38,
              decoration: const BoxDecoration(
                color: Color(0xFF0C1018),
                border: Border(bottom: BorderSide(color: _border)),
              ),
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _drawerTabBtn('Army', _DrawerTab.army),
                  _drawerTabBtn('Focus', _DrawerTab.focus),
                  _drawerTabBtn('Economy', _DrawerTab.economy),
                  _drawerTabBtn('Diplomacy', _DrawerTab.diplomacy),
                  _drawerTabBtn('Tech', _DrawerTab.tech),
                  _drawerTabBtn('Ledger', _DrawerTab.ledger),
                ],
              ),
            ),
            Expanded(
              child: switch (_activeTab!) {
                _DrawerTab.focus => _buildFocusTab(player),
                _DrawerTab.army => _buildArmyTab(player, viewport),
                _DrawerTab.economy => _buildEconomyTab(player),
                _DrawerTab.diplomacy => _buildDiplomacyTab(player),
                _DrawerTab.tech => _buildTechTab(player),
                _DrawerTab.ledger => _buildLedgerTab(),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _drawerTabBtn(String label, _DrawerTab tab) {
    final active = _activeTab == tab;
    return InkWell(
      onTap: () => setState(() => _activeTab = tab),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? _gold.withValues(alpha: 0.16) : Colors.transparent,
          border: Border(bottom: BorderSide(color: active ? _gold : Colors.transparent, width: 2)),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? _gold : _textMuted,
            fontSize: 12,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildFocusTab(Country player) {
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: FocusId.values.length,
      separatorBuilder: (_, __) => const Divider(height: 16, color: _border),
      itemBuilder: (_, idx) {
        final f = FocusId.values[idx];
        final done = player.completedFocuses.contains(f);
        final active = player.activeFocus == f;
        return Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.label, style: const TextStyle(color: _textPrimary, fontSize: 13.5, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text('${f.description} (${f.durationDays}d)', style: const TextStyle(color: _textMuted, fontSize: 11.5)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (done)
              const Icon(Icons.check_circle_rounded, color: Color(0xFF22C55E), size: 18)
            else if (active)
              Text('${player.focusProgressDays}/${f.durationDays}d',
                  style: const TextStyle(color: _gold, fontSize: 12, fontWeight: FontWeight.w700))
            else
              TextButton(
                onPressed: player.activeFocus == null ? () => widget.engine.startFocus(f) : null,
                child: const Text('Start', style: TextStyle(color: _gold, fontWeight: FontWeight.w700)),
              ),
          ],
        );
      },
    );
  }

  Widget _buildArmyTab(Country player, Size viewport) {
    final divs = widget.engine.countryDivisions(player.id);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            Text('Armed Forces (${divs.length})',
                style: const TextStyle(color: _textPrimary, fontSize: 14, fontWeight: FontWeight.w700)),
            const Spacer(),
            if (player.capitalProvinceId != null)
              ElevatedButton.icon(
                onPressed: () => _openRecruitSheet(player.capitalProvinceId!),
                icon: const Icon(Icons.add_rounded, size: 15),
                label: const Text('Recruit', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _gold,
                  foregroundColor: _bg,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  visualDensity: VisualDensity.compact,
                ),
              ),
          ],
        ),
        if (player.recruitmentQueue.isNotEmpty) ...[
          const SizedBox(height: 8),
          ...player.recruitmentQueue.map((q) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Training ${q.unitType.shortCode} in ${widget.engine.provinces[q.provinceId].name}',
                        style: const TextStyle(color: _textMuted, fontSize: 12)),
                    Text('${q.remainingDays}d', style: const TextStyle(color: _gold, fontSize: 12, fontWeight: FontWeight.w700)),
                  ],
                ),
              )),
        ],
        const Divider(height: 18, color: _border),
        ...divs.map((d) {
          final prov = widget.engine.provinces[d.provinceId];
          final selected = widget.engine.selectedDivisionIds.contains(d.id);
          return InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              widget.engine.selectProvince(d.provinceId);
              widget.engine.selectDivisionsInProvince(d.provinceId);
              _centerOnProvince(d.provinceId, viewport);
            },
            child: Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: selected ? _gold.withValues(alpha: 0.14) : const Color(0xFF172030),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: selected ? _gold : _border),
              ),
              child: Row(
                children: [
                  Icon(_unitIcon(d.type), color: _gold, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${d.name} (${d.type.shortCode})',
                            style: const TextStyle(color: _textPrimary, fontSize: 12.5, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 3),
                        Text(
                          '${prov.name}${d.isLowSupply ? ' • Low Supply' : ''}',
                          style: TextStyle(color: d.isLowSupply ? const Color(0xFFEF4444) : _textMuted, fontSize: 11),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: LinearProgressIndicator(
                                value: (d.org / d.maxOrg).clamp(0.0, 1.0),
                                backgroundColor: Colors.black38,
                                color: const Color(0xFF22C55E),
                                minHeight: 3,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: LinearProgressIndicator(
                                value: (d.hp / d.maxHp).clamp(0.0, 1.0),
                                backgroundColor: Colors.black38,
                                color: const Color(0xFFF97316),
                                minHeight: 3,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.my_location_rounded, color: _textMuted, size: 15),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildEconomyTab(Country player) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text(
          'Daily Income +${player.lastDailyIncome.toStringAsFixed(1)}  |  Upkeep -${player.lastDailyExpense.toStringAsFixed(1)}',
          style: const TextStyle(
            color: _textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 12),
        Text('Tax Rate: ${(player.taxRate * 100).round()}%', style: const TextStyle(color: _textMuted, fontSize: 12)),
        Slider(
          value: player.taxRate,
          min: 0.10,
          max: 0.50,
          divisions: 8,
          activeColor: _gold,
          onChanged: widget.engine.setTaxRate,
        ),
        const Divider(color: _border),
        const SizedBox(height: 6),
        const Text('Conscription Law (25 PP)',
            style: TextStyle(color: _textPrimary, fontSize: 13, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        ...ConscriptionLaw.values.map((law) {
          final active = player.conscriptionLaw == law;
          return InkWell(
            onTap: () => widget.engine.setConscriptionLaw(law),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(
                    active ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    color: active ? _gold : _textMuted,
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  Text(law.label, style: TextStyle(color: active ? _gold : _textPrimary, fontSize: 13)),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildDiplomacyTab(Country player) {
    final others = widget.engine.countries.values
        .where((c) => c.id != player.id && widget.engine.ownedProvinces(c.id).isNotEmpty)
        .toList()
      ..sort((a, b) {
        final warA = widget.engine.areAtWar(player.id, a.id) ? 0 : 1;
        final warB = widget.engine.areAtWar(player.id, b.id) ? 0 : 1;
        if (warA != warB) return warA.compareTo(warB);
        return widget.engine.ownedProvinces(b.id).length.compareTo(widget.engine.ownedProvinces(a.id).length);
      });

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: others.length,
      separatorBuilder: (_, __) => const Divider(height: 14, color: _border),
      itemBuilder: (_, idx) {
        final c = others[idx];
        final rel = widget.engine.getRelation(player.id, c.id);
        final ws = rel.warscoreFor(player.id);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 14,
                  height: 10,
                  decoration: BoxDecoration(color: c.color, borderRadius: BorderRadius.circular(2)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(c.name, style: const TextStyle(color: _textPrimary, fontSize: 13, fontWeight: FontWeight.w700)),
                ),
                Text(
                  rel.atWar ? 'WAR $ws%' : '${rel.opinion}',
                  style: TextStyle(
                    color: rel.atWar ? const Color(0xFFEF4444) : _textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                if (!rel.atWar) ...[
                  _inlineLink('Declare War', () => widget.engine.declareWar(c.id)),
                  const SizedBox(width: 12),
                  _inlineLink('Improve', () => widget.engine.improveRelations(c.id)),
                  const SizedBox(width: 12),
                  _inlineLink(rel.allied ? 'Break Ally' : 'Ally', () => widget.engine.toggleAlliance(c.id)),
                ] else
                  _inlineLink('Peace Conference', () => _openPeaceConference(c)),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildTechTab(Country player) {
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: TechId.values.length,
      separatorBuilder: (_, __) => const Divider(height: 16, color: _border),
      itemBuilder: (_, idx) {
        final t = TechId.values[idx];
        final unlocked = player.unlockedTechs.contains(t);
        final canUnlock = !unlocked && player.politicalPower >= t.cost;
        return Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.label, style: const TextStyle(color: _textPrimary, fontSize: 13.5, fontWeight: FontWeight.w700)),
                  Text(t.description, style: const TextStyle(color: _textMuted, fontSize: 11.5)),
                ],
              ),
            ),
            if (unlocked)
              const Icon(Icons.check_circle_rounded, color: Color(0xFF22C55E), size: 18)
            else
              TextButton(
                onPressed: canUnlock ? () => widget.engine.unlockTech(t) : null,
                child: Text('${t.cost.round()} PP', style: const TextStyle(color: _gold, fontWeight: FontWeight.w700)),
              ),
          ],
        );
      },
    );
  }

  Widget _buildLedgerTab() {
    final list = widget.engine.countries.values
        .where((c) => widget.engine.ownedProvinces(c.id).isNotEmpty)
        .toList()
      ..sort((a, b) => widget.engine.ownedProvinces(b.id).length.compareTo(widget.engine.ownedProvinces(a.id).length));

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: list.take(25).length,
      separatorBuilder: (_, __) => const Divider(height: 12, color: _border),
      itemBuilder: (_, idx) {
        final c = list[idx];
        final provs = widget.engine.ownedProvinces(c.id).length;
        final divs = widget.engine.countryDivisions(c.id).length;
        return Row(
          children: [
            SizedBox(
              width: 24,
              child: Text('${idx + 1}.', style: const TextStyle(color: _gold, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
            Expanded(
              child: Text(c.name, style: const TextStyle(color: _textPrimary, fontSize: 13, fontWeight: FontWeight.w600)),
            ),
            Text('$provs p • $divs div',
                style: const TextStyle(
                  color: _textMuted,
                  fontSize: 11.5,
                  fontFeatures: [FontFeature.tabularFigures()],
                )),
          ],
        );
      },
    );
  }

  Widget _buildEventDialog(InteractiveEvent ev) {
    return Container(
      width: 420,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _surfaceSolid,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _gold, width: 1.5),
        boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 20)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(ev.title, style: const TextStyle(color: _textPrimary, fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(ev.description, style: const TextStyle(color: _textMuted, fontSize: 13)),
          const SizedBox(height: 14),
          ...ev.choices.map((ch) => Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 6),
                child: OutlinedButton(
                  onPressed: () => widget.engine.resolveEventChoice(ch),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: _border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(ch.label, style: const TextStyle(color: _textPrimary, fontWeight: FontWeight.w700, fontSize: 13)),
                      Text(ch.effectSummary, style: const TextStyle(color: _gold, fontSize: 11.5)),
                    ],
                  ),
                ),
              )),
        ],
      ),
    );
  }

  void _openProvinceBuildSheet(Province p) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: _surfaceSolid,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: _border)),
        title: Text('Construct in ${p.name}', style: const TextStyle(color: _textPrimary, fontSize: 16)),
        content: SizedBox(
          width: 380,
          height: 240,
          child: ListView(
            children: BuildingType.values.map((b) {
              final canAfford = (widget.engine.playerCountry?.treasury ?? 0) >= b.cost;
              return ListTile(
                dense: true,
                title: Text(b.label, style: const TextStyle(color: _textPrimary, fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: Text('${b.description} • ${b.buildDays}d', style: const TextStyle(color: _textMuted, fontSize: 11.5)),
                trailing: TextButton(
                  onPressed: canAfford
                      ? () {
                          widget.engine.queueBuilding(p.id, b);
                          Navigator.pop(context);
                        }
                      : null,
                  child: Text('${b.cost.round()}g', style: const TextStyle(color: _gold, fontWeight: FontWeight.w700)),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  void _openRecruitSheet(int provinceId) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: _surfaceSolid,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: _border)),
        title: Text('Recruit in ${widget.engine.provinces[provinceId].name}',
            style: const TextStyle(color: _textPrimary, fontSize: 16)),
        content: SizedBox(
          width: 380,
          height: 240,
          child: ListView(
            children: UnitType.values.map((u) {
              final player = widget.engine.playerCountry!;
              final canAfford = player.treasury >= u.goldCost && player.manpower >= u.manpowerCost;
              return ListTile(
                dense: true,
                leading: Icon(_unitIcon(u), color: _gold, size: 18),
                title: Text('${u.label} (${u.shortCode})',
                    style: const TextStyle(color: _textPrimary, fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: Text(
                  'ATK ${u.attack.round()} • DEF ${u.defense.round()} • MP ${u.manpowerCost}',
                  style: const TextStyle(color: _textMuted, fontSize: 11.5),
                ),
                trailing: TextButton(
                  onPressed: canAfford
                      ? () {
                          widget.engine.queueRecruitment(provinceId, u);
                          Navigator.pop(context);
                        }
                      : null,
                  child: Text('${u.goldCost.round()}g', style: const TextStyle(color: _gold, fontWeight: FontWeight.w700)),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  void _openPeaceConference(Country target) {
    final occupiedByPlayer = widget.engine.provinces
        .where((p) => p.ownerId == target.id && p.controllerId == widget.engine.playerCountryId)
        .toList();
    final selectedToAnnex = <int>{...occupiedByPlayer.map((p) => p.id)};

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final rel = widget.engine.getRelation(widget.engine.playerCountryId, target.id);
          final ws = rel.warscoreFor(widget.engine.playerCountryId);
          return AlertDialog(
            backgroundColor: _surfaceSolid,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: _border)),
            title: Text('Peace with ${target.name} (Warscore: $ws%)',
                style: const TextStyle(color: _textPrimary, fontSize: 16)),
            content: SizedBox(
              width: 360,
              height: 210,
              child: occupiedByPlayer.isEmpty
                  ? const Center(
                      child: Text(
                        'Occupy enemy provinces to demand them, or sign a White Peace.',
                        style: TextStyle(color: _textMuted, fontSize: 13),
                      ),
                    )
                  : ListView(
                      children: occupiedByPlayer.map((p) {
                        final checked = selectedToAnnex.contains(p.id);
                        return CheckboxListTile(
                          dense: true,
                          value: checked,
                          activeColor: _gold,
                          title: Text(p.name, style: const TextStyle(color: _textPrimary, fontSize: 13)),
                          onChanged: (v) {
                            setDialogState(() {
                              if (v == true) {
                                selectedToAnnex.add(p.id);
                              } else {
                                selectedToAnnex.remove(p.id);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: () {
                  widget.engine.makePeace(target.id, selectedToAnnex.toList());
                  Navigator.pop(ctx);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: _gold,
                  foregroundColor: _bg,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                child: Text(selectedToAnnex.isEmpty ? 'White Peace' : 'Annex ${selectedToAnnex.length} & Peace'),
              ),
            ],
          );
        },
      ),
    );
  }

  String _formatCompact(int v) {
    if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(1)}M';
    if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}K';
    return '$v';
  }
}
