import 'package:flutter/material.dart';

import '../engine/game_engine.dart';
import '../engine/models.dart';
import '../map/map_painter.dart';

class GameScreen extends StatefulWidget {
  final GameEngine engine;
  const GameScreen({super.key, required this.engine});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  late final MapPathCache _pathCache;
  final TransformationController _transformCtrl = TransformationController();
  double _currentScale = 2.0;
  bool _centeredOnce = false;
  bool _is25D = true;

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
      ..rotateX(-0.26)
      ..translate(-cx, -cy);
  }

  void _centerOnProvince(int provinceId, Size viewport) {
    if (provinceId < 0 || provinceId >= widget.engine.provinces.length) return;
    final c = widget.engine.provinces[provinceId].center;
    const scale = 2.6;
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
    int? hitId;
    for (final p in widget.engine.provinces) {
      if (p.containsPoint(scenePt)) {
        hitId = p.id;
        break;
      }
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
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }

        return Scaffold(
          backgroundColor: const Color(0xFF071320),
          body: SafeArea(
            child: Column(
              children: [
                _buildLandscapeTopBar(player),
                Expanded(
                  child: LayoutBuilder(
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
                          maxScale: 16.0,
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
                                ? Transform(
                                    transform: _perspectiveMatrix(viewport),
                                    child: mapWidget,
                                  )
                                : mapWidget,
                          ),

                          // Left Vertical Grand Strategy Dock
                          Positioned(
                            left: 8,
                            top: 8,
                            child: _buildLeftDock(player),
                          ),

                          // Right Map Modes & Camera Controls
                          Positioned(
                            right: 8,
                            top: 8,
                            child: _buildRightControls(player, viewport),
                          ),

                          // Selected army banner (top-center)
                          if (widget.engine.selectedDivisionIds.isNotEmpty)
                            Positioned(
                              top: 8,
                              left: 96,
                              right: 96,
                              child: Center(child: _buildSelectedArmyBanner()),
                            ),

                          // Compact Bottom-Left Province Inspector (landscape friendly)
                          if (widget.engine.selectedProvince != null)
                            Positioned(
                              left: 86,
                              bottom: 8,
                              child: SizedBox(
                                width: 375,
                                child: _buildProvinceCard(widget.engine.selectedProvince!),
                              ),
                            ),

                          // Interactive Event Popup Overlay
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
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildLandscapeTopBar(Country player) {
    final net = player.lastDailyIncome - player.lastDailyExpense;
    final netStr = '${net >= 0 ? '+' : ''}${net.toStringAsFixed(1)}';
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: const BoxDecoration(
        color: Color(0xFF0F1725),
        border: Border(bottom: BorderSide(color: Color(0xFF263348))),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: player.color,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: Colors.white30),
            ),
            child: Text(player.id,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11)),
          ),
          const SizedBox(width: 6),
          Text(player.name,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
          const SizedBox(width: 10),
          _statChip(Icons.monetization_on, '${player.treasury.round()} ($netStr)', const Color(0xFFFBBF24)),
          const SizedBox(width: 5),
          _statChip(Icons.groups, _formatCompact(player.manpower), const Color(0xFF60A5FA)),
          const SizedBox(width: 5),
          _statChip(Icons.bolt, '${player.politicalPower.round()}', const Color(0xFFC084FC)),
          const SizedBox(width: 5),
          _statChip(Icons.balance, '${(player.stability * 100).round()}%', const Color(0xFF34D399)),
          const SizedBox(width: 5),
          _statChip(Icons.local_fire_department, 'WT ${widget.engine.worldTension.round()}%', const Color(0xFFF87171)),
          const Spacer(),
          if (player.activeFocus != null)
            GestureDetector(
              onTap: _openFocusSheet,
              child: Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E3A5F),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: const Color(0xFF60A5FA)),
                ),
                child: Text(
                  '${player.activeFocus!.label} (${player.focusProgressDays}/${player.activeFocus!.durationDays}d)',
                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          GestureDetector(
            onTap: widget.engine.togglePause,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: widget.engine.speed == 0 ? const Color(0xFF7F1D1D) : const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: const Color(0xFF334155)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(widget.engine.speed == 0 ? Icons.play_arrow : Icons.pause, color: Colors.white, size: 13),
                  const SizedBox(width: 3),
                  Text(widget.engine.formattedDate,
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          for (int s = 1; s <= 5; s++)
            GestureDetector(
              onTap: () => widget.engine.setSpeed(s),
              child: Container(
                margin: const EdgeInsets.only(left: 3),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                decoration: BoxDecoration(
                  color: widget.engine.speed == s ? const Color(0xFFD97706) : const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text('${s}x',
                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _statChip(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(color: const Color(0xFF1A2436), borderRadius: BorderRadius.circular(5)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 12),
          const SizedBox(width: 3),
          Text(text, style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _buildLeftDock(Country player) {
    return Container(
      width: 68,
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      decoration: BoxDecoration(
        color: const Color(0xE80F1725),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF263348)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _dockBtn(Icons.flag, 'Focus', _openFocusSheet,
              badge: player.activeFocus == null ? '!' : null),
          _dockBtn(Icons.military_tech, 'Army', _openArmySheet),
          _dockBtn(Icons.account_balance, 'Economy', _openEconomySheet),
          _dockBtn(Icons.public, 'Diplomacy', () => _openDiplomacySheet()),
          _dockBtn(Icons.science, 'Tech', _openTechSheet),
          _dockBtn(Icons.leaderboard, 'Ledger', _openLedgerSheet),
          _dockBtn(Icons.article, 'Log', _openEventsSheet),
        ],
      ),
    );
  }

  Widget _dockBtn(IconData icon, String label, VoidCallback onTap, {String? badge}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: const Color(0xFFE2E8F0), size: 17),
                const SizedBox(height: 1),
                Text(label, style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 9.5)),
              ],
            ),
            if (badge != null)
              Positioned(
                right: 8,
                top: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: const BoxDecoration(color: Color(0xFFD97706), shape: BoxShape.circle),
                  child: Text(badge, style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRightControls(Country player, Size viewport) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        // 2.5D & Capital Camera buttons
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xE80F1725),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF263348)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: () => setState(() => _is25D = !_is25D),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  decoration: BoxDecoration(
                    color: _is25D ? const Color(0xFF2563EB) : const Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(_is25D ? '2.5D' : '2D',
                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: () {
                  if (player.capitalProvinceId != null) {
                    _centerOnProvince(player.capitalProvinceId!, viewport);
                  }
                },
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: const Icon(Icons.my_location, color: Color(0xFFFBBF24), size: 14),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        // Map Modes
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xE80F1725),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF263348)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: MapMode.values.map((m) {
              final active = widget.engine.mapMode == m;
              return GestureDetector(
                onTap: () => widget.engine.setMapMode(m),
                child: Container(
                  width: 68,
                  margin: const EdgeInsets.symmetric(vertical: 1.5),
                  padding: const EdgeInsets.symmetric(vertical: 3.5, horizontal: 4),
                  decoration: BoxDecoration(
                    color: active ? const Color(0xFFD97706) : Colors.transparent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    m.label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: active ? Colors.white : const Color(0xFF94A3B8),
                      fontSize: 9.5,
                      fontWeight: active ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildSelectedArmyBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xEE1E3A5F),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFBBF24)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.military_tech, color: Color(0xFFFBBF24), size: 16),
          const SizedBox(width: 6),
          Text(
            '${widget.engine.selectedDivisionIds.length} div(s) selected — tap target province',
            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: widget.engine.clearDivisionSelection,
            child: const Icon(Icons.close, color: Colors.white70, size: 16),
          ),
        ],
      ),
    );
  }

  Widget _buildProvinceCard(Province p) {
    final owner = widget.engine.countries[p.ownerId];
    final controller = widget.engine.countries[p.controllerId];
    final divs = widget.engine.divisionsInProvince(p.id);
    final playerDivs = divs.where((d) => d.countryId == widget.engine.playerCountryId).toList();
    final isOwnedByPlayer = p.ownerId == widget.engine.playerCountryId;
    final isControlledByPlayer = p.controllerId == widget.engine.playerCountryId;
    final canMoveHere = widget.engine.selectedDivisionIds.isNotEmpty &&
        widget.engine.canEnterProvince(widget.engine.playerCountryId, p.id);
    final isEnemy = widget.engine.areAtWar(widget.engine.playerCountryId, p.controllerId);
    final isCore = p.isCoreOf(widget.engine.playerCountryId);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xF20F1725),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF334155)),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(color: controller?.color ?? Colors.grey, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${p.name} (${controller?.name ?? p.controllerId})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: p.terrain.mapColor.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(p.terrain.label, style: const TextStyle(color: Colors.white, fontSize: 10)),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => widget.engine.selectProvince(null),
                child: const Icon(Icons.close, color: Colors.white54, size: 16),
              ),
            ],
          ),
          if (p.isOccupied)
            Text('Occupied (Owner: ${owner?.name ?? p.ownerId})',
                style: const TextStyle(color: Color(0xFFFBBF24), fontSize: 10.5)),
          const SizedBox(height: 5),
          Wrap(
            spacing: 8,
            runSpacing: 3,
            children: [
              _miniInfo('Pop', _formatCompact(p.population)),
              _miniInfo('Dev', '${p.taxDev}/${p.prodDev}/${p.manpDev}'),
              _miniInfo('Civ', '${p.civilianFactories}'),
              _miniInfo('Mil', '${p.militaryFactories}'),
              _miniInfo('Infra', '${p.infrastructure}'),
              _miniInfo('Fort', '${p.fortLevel}'),
              _miniInfo('Sup', '${p.supplyLimit.round()}'),
            ],
          ),
          if (isOwnedByPlayer && !p.isOccupied) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                _devBtn('+Tax (20 PP)', () => widget.engine.developProvince(p.id, 'tax')),
                const SizedBox(width: 4),
                _devBtn('+Prod (20 PP)', () => widget.engine.developProvince(p.id, 'prod')),
                const SizedBox(width: 4),
                _devBtn('+Pop (20 PP)', () => widget.engine.developProvince(p.id, 'manp')),
                if (!isCore) ...[
                  const SizedBox(width: 4),
                  _devBtn('Core (25PP)', () => widget.engine.assimilateProvince(p.id), color: const Color(0xFF7C3AED)),
                ],
              ],
            ),
          ],
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (canMoveHere)
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: ElevatedButton.icon(
                      onPressed: () => widget.engine.orderSelectedDivisionsMove(p.id),
                      icon: Icon(isEnemy ? Icons.gps_fixed : Icons.arrow_forward, size: 13),
                      label: Text(isEnemy ? 'ATTACK' : 'MOVE', style: const TextStyle(fontSize: 10.5)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isEnemy ? const Color(0xFFDC2626) : const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
                if (playerDivs.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: ElevatedButton.icon(
                      onPressed: () => widget.engine.selectDivisionsInProvince(p.id),
                      icon: const Icon(Icons.shield, size: 13),
                      label: Text('Select ${playerDivs.length}', style: const TextStyle(fontSize: 10.5)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
                if (isControlledByPlayer) ...[
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: OutlinedButton.icon(
                      onPressed: () => _openProvinceBuildSheet(p),
                      icon: const Icon(Icons.construction, size: 13, color: Color(0xFFFBBF24)),
                      label: const Text('Build', style: TextStyle(color: Colors.white, fontSize: 10.5)),
                      style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _openRecruitSheet(p.id),
                    icon: const Icon(Icons.add_circle_outline, size: 13, color: Color(0xFF34D399)),
                    label: const Text('Recruit', style: TextStyle(color: Colors.white, fontSize: 10.5)),
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                  ),
                ] else if (!isEnemy)
                  OutlinedButton.icon(
                    onPressed: () => _openDiplomacySheet(initialCountryId: p.controllerId),
                    icon: const Icon(Icons.handshake, size: 13, color: Color(0xFF60A5FA)),
                    label: const Text('Diplomacy', style: TextStyle(color: Colors.white, fontSize: 10.5)),
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _devBtn(String label, VoidCallback onTap, {Color color = const Color(0xFF1E293B)}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: const Color(0xFF334155)),
        ),
        child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _miniInfo(String label, String val) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$label ', style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5)),
          TextSpan(text: val, style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildEventDialog(InteractiveEvent ev) {
    return Container(
      width: 420,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFBBF24), width: 1.5),
        boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 20)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_stories, color: Color(0xFFFBBF24), size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(ev.title,
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(ev.description, style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12.5)),
          const SizedBox(height: 12),
          ...ev.choices.map((ch) => Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 6),
                child: ElevatedButton(
                  onPressed: () => widget.engine.resolveEventChoice(ch),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E293B),
                    foregroundColor: Colors.white,
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(ch.label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                      Text(ch.effectSummary, style: const TextStyle(color: Color(0xFFFBBF24), fontSize: 10.5)),
                    ],
                  ),
                ),
              )),
        ],
      ),
    );
  }

  void _openFocusSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF111827),
      isScrollControlled: true,
      builder: (_) => ListenableBuilder(
        listenable: widget.engine,
        builder: (_, __) {
          final player = widget.engine.playerCountry!;
          return Padding(
            padding: const EdgeInsets.all(14),
            child: SizedBox(
              height: 290,
              child: ListView(
                children: [
                  const Text('National Focuses & Decisions',
                      style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ...FocusId.values.map((f) {
                    final completed = player.completedFocuses.contains(f);
                    final active = player.activeFocus == f;
                    return ListTile(
                      dense: true,
                      title: Text(f.label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                      subtitle: Text('${f.description} (${f.durationDays} days)',
                          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11)),
                      trailing: completed
                          ? const Icon(Icons.check_circle, color: Color(0xFF22C55E))
                          : active
                              ? Text('${player.focusProgressDays}/${f.durationDays}d',
                                  style: const TextStyle(color: Color(0xFFFBBF24), fontWeight: FontWeight.bold))
                              : ElevatedButton(
                                  onPressed: player.activeFocus == null ? () => widget.engine.startFocus(f) : null,
                                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB)),
                                  child: const Text('Start', style: TextStyle(fontSize: 11)),
                                ),
                    );
                  }),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openLedgerSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF111827),
      isScrollControlled: true,
      builder: (_) {
        final list = widget.engine.countries.values
            .where((c) => widget.engine.ownedProvinces(c.id).isNotEmpty)
            .toList()
          ..sort((a, b) => widget.engine.ownedProvinces(b.id).length.compareTo(widget.engine.ownedProvinces(a.id).length));
        return Padding(
          padding: const EdgeInsets.all(14),
          child: SizedBox(
            height: 300,
            child: ListView.builder(
              itemCount: list.take(25).length + 1,
              itemBuilder: (_, idx) {
                if (idx == 0) {
                  return const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text('World Ledger — Great Powers',
                        style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                  );
                }
                final c = list[idx - 1];
                final provs = widget.engine.ownedProvinces(c.id).length;
                final divs = widget.engine.countryDivisions(c.id).length;
                return ListTile(
                  dense: true,
                  leading: Text('#$idx', style: const TextStyle(color: Color(0xFFFBBF24), fontWeight: FontWeight.bold)),
                  title: Text(c.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                  trailing: Text('$provs Provs • $divs Divs • +${c.lastDailyIncome.round()}g/d',
                      style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11)),
                );
              },
            ),
          ),
        );
      },
    );
  }

  void _openProvinceBuildSheet(Province p) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF111827),
      builder: (_) => ListenableBuilder(
        listenable: widget.engine,
        builder: (context, __) {
          return Padding(
            padding: const EdgeInsets.all(14),
            child: SizedBox(
              height: 280,
              child: ListView(
                children: [
                  Text('Construct in ${p.name}',
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ...BuildingType.values.map((b) {
                    final canAfford = (widget.engine.playerCountry?.treasury ?? 0) >= b.cost;
                    return ListTile(
                      dense: true,
                      title: Text(b.label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                      subtitle: Text('${b.description} • ${b.buildDays}d',
                          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11)),
                      trailing: ElevatedButton(
                        onPressed: canAfford ? () => widget.engine.queueBuilding(p.id, b) : null,
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD97706)),
                        child: Text('${b.cost.round()}g', style: const TextStyle(fontSize: 12)),
                      ),
                    );
                  }),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openRecruitSheet(int provinceId) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF111827),
      builder: (_) => ListenableBuilder(
        listenable: widget.engine,
        builder: (context, __) {
          final player = widget.engine.playerCountry!;
          return Padding(
            padding: const EdgeInsets.all(14),
            child: SizedBox(
              height: 280,
              child: ListView(
                children: [
                  Text('Recruit Division in ${widget.engine.provinces[provinceId].name}',
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ...UnitType.values.map((u) {
                    final canAfford = player.treasury >= u.goldCost && player.manpower >= u.manpowerCost;
                    return ListTile(
                      dense: true,
                      title: Text('${u.label} (${u.shortCode})',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        'ATK ${u.attack.round()} • DEF ${u.defense.round()} • BRK ${u.breakthrough.round()} • MP ${u.manpowerCost}',
                        style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                      ),
                      trailing: ElevatedButton(
                        onPressed: canAfford ? () => widget.engine.queueRecruitment(provinceId, u) : null,
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
                        child: Text('${u.goldCost.round()}g', style: const TextStyle(fontSize: 12)),
                      ),
                    );
                  }),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openArmySheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF111827),
      isScrollControlled: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        builder: (context, scrollCtrl) => ListenableBuilder(
          listenable: widget.engine,
          builder: (_, __) {
            final divs = widget.engine.countryDivisions(widget.engine.playerCountryId);
            final queue = widget.engine.playerCountry?.recruitmentQueue ?? [];
            return Padding(
              padding: const EdgeInsets.all(14),
              child: ListView(
                controller: scrollCtrl,
                children: [
                  Row(
                    children: [
                      Text('Armed Forces (${divs.length} Divisions)',
                          style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                      const Spacer(),
                      if (widget.engine.playerCountry?.capitalProvinceId != null)
                        ElevatedButton(
                          onPressed: () {
                            Navigator.pop(context);
                            _openRecruitSheet(widget.engine.playerCountry!.capitalProvinceId!);
                          },
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
                          child: const Text('Recruit', style: TextStyle(fontSize: 12)),
                        ),
                    ],
                  ),
                  if (queue.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    const Text('Training Queue', style: TextStyle(color: Color(0xFFFBBF24), fontSize: 12)),
                    ...queue.map((q) => ListTile(
                          dense: true,
                          title: Text('${q.unitType.label} -> ${widget.engine.provinces[q.provinceId].name}',
                              style: const TextStyle(color: Colors.white, fontSize: 12)),
                          trailing: Text('${q.remainingDays}d', style: const TextStyle(color: Color(0xFF34D399))),
                        )),
                  ],
                  const Divider(color: Color(0xFF263244)),
                  ...divs.map((d) {
                    final prov = widget.engine.provinces[d.provinceId];
                    return ListTile(
                      dense: true,
                      title: Text('${d.name} (${d.type.shortCode})',
                          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        '${prov.name} • Org ${d.org.round()}/${d.maxOrg.round()} • HP ${d.hp.round()}/${d.maxHp.round()}'
                        '${d.isLowSupply ? ' • LOW SUPPLY' : ''}',
                        style: TextStyle(
                          color: d.isLowSupply ? const Color(0xFFEF4444) : const Color(0xFF94A3B8),
                          fontSize: 11,
                        ),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.my_location, color: Color(0xFF60A5FA), size: 18),
                        onPressed: () {
                          Navigator.pop(context);
                          widget.engine.selectProvince(d.provinceId);
                          widget.engine.selectDivisionsInProvince(d.provinceId);
                        },
                      ),
                    );
                  }),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  void _openEconomySheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF111827),
      isScrollControlled: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        builder: (context, scrollCtrl) => ListenableBuilder(
          listenable: widget.engine,
          builder: (_, __) {
            final p = widget.engine.playerCountry!;
            return Padding(
              padding: const EdgeInsets.all(14),
              child: ListView(
                controller: scrollCtrl,
                children: [
                  const Text('Economy & National Laws',
                      style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  Text(
                    'Daily Income: +${p.lastDailyIncome.toStringAsFixed(1)}g  |  Upkeep: -${p.lastDailyExpense.toStringAsFixed(1)}g',
                    style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  Text('Tax Rate: ${(p.taxRate * 100).round()}%',
                      style: const TextStyle(color: Colors.white, fontSize: 13)),
                  Slider(
                    value: p.taxRate,
                    min: 0.10,
                    max: 0.50,
                    divisions: 8,
                    activeColor: const Color(0xFFFBBF24),
                    onChanged: widget.engine.setTaxRate,
                  ),
                  const SizedBox(height: 8),
                  const Text('Conscription Law (25 Political Power)',
                      style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: ConscriptionLaw.values.map((law) {
                      final active = p.conscriptionLaw == law;
                      return ChoiceChip(
                        label: Text(law.label, style: const TextStyle(fontSize: 11)),
                        selected: active,
                        selectedColor: const Color(0xFFD97706),
                        onSelected: (_) => widget.engine.setConscriptionLaw(law),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  const Text('Construction Queue',
                      style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                  if (p.constructionQueue.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text('No active construction. Tap a province -> Build.',
                          style: TextStyle(color: Color(0xFF64748B), fontSize: 12)),
                    ),
                  ...p.constructionQueue.map((item) => ListTile(
                        dense: true,
                        title: Text('${item.type.label} in ${widget.engine.provinces[item.provinceId].name}',
                            style: const TextStyle(color: Colors.white, fontSize: 12)),
                        trailing: Text('${item.remainingDays}d', style: const TextStyle(color: Color(0xFFFBBF24))),
                      )),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  void _openDiplomacySheet({String? initialCountryId}) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF111827),
      isScrollControlled: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        builder: (context, scrollCtrl) => ListenableBuilder(
          listenable: widget.engine,
          builder: (_, __) {
            final others = widget.engine.countries.values
                .where((c) => c.id != widget.engine.playerCountryId && widget.engine.ownedProvinces(c.id).isNotEmpty)
                .toList();
            others.sort((a, b) {
              if (a.id == initialCountryId) return -1;
              if (b.id == initialCountryId) return 1;
              final warA = widget.engine.areAtWar(widget.engine.playerCountryId, a.id) ? 0 : 1;
              final warB = widget.engine.areAtWar(widget.engine.playerCountryId, b.id) ? 0 : 1;
              if (warA != warB) return warA.compareTo(warB);
              return widget.engine.ownedProvinces(b.id).length.compareTo(widget.engine.ownedProvinces(a.id).length);
            });

            return Padding(
              padding: const EdgeInsets.all(14),
              child: ListView.builder(
                controller: scrollCtrl,
                itemCount: others.length + 1,
                itemBuilder: (_, idx) {
                  if (idx == 0) {
                    return const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text('Diplomacy & Foreign Affairs',
                          style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                    );
                  }
                  final c = others[idx - 1];
                  final rel = widget.engine.getRelation(widget.engine.playerCountryId, c.id);
                  final ws = rel.warscoreFor(widget.engine.playerCountryId);

                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: rel.atWar
                            ? const Color(0xFFDC2626)
                            : (rel.allied ? const Color(0xFF16A34A) : const Color(0xFF334155)),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(width: 12, height: 12, color: c.color),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(c.name,
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                            ),
                            Text(
                              rel.atWar ? 'AT WAR ($ws%)' : 'Opinion: ${rel.opinion}',
                              style: TextStyle(
                                color: rel.atWar ? const Color(0xFFEF4444) : const Color(0xFF94A3B8),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          children: [
                            if (!rel.atWar) ...[
                              ElevatedButton(
                                onPressed: () => widget.engine.declareWar(c.id),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFDC2626),
                                  visualDensity: VisualDensity.compact,
                                ),
                                child: const Text('Declare War (15 PP)', style: TextStyle(fontSize: 11)),
                              ),
                              OutlinedButton(
                                onPressed: () => widget.engine.improveRelations(c.id),
                                style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                child: const Text('Improve (+25)', style: TextStyle(color: Colors.white, fontSize: 11)),
                              ),
                              OutlinedButton(
                                onPressed: () => widget.engine.toggleAlliance(c.id),
                                style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                child: Text(rel.allied ? 'Break Alliance' : 'Ally (20+ Op)',
                                    style: const TextStyle(color: Colors.white, fontSize: 11)),
                              ),
                            ] else
                              ElevatedButton(
                                onPressed: () => _openPeaceConference(c),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFD97706),
                                  visualDensity: VisualDensity.compact,
                                ),
                                child: const Text('Peace Conference', style: TextStyle(fontSize: 11)),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            );
          },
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
            backgroundColor: const Color(0xFF111827),
            title: Text('Peace with ${target.name} (Warscore: $ws%)',
                style: const TextStyle(color: Colors.white, fontSize: 16)),
            content: SizedBox(
              width: 360,
              height: 220,
              child: occupiedByPlayer.isEmpty
                  ? const Center(
                      child: Text(
                        'Occupy enemy provinces to demand them in the peace treaty, or sign a White Peace.',
                        style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                      ),
                    )
                  : ListView(
                      children: occupiedByPlayer.map((p) {
                        final checked = selectedToAnnex.contains(p.id);
                        return CheckboxListTile(
                          dense: true,
                          value: checked,
                          title: Text(p.name, style: const TextStyle(color: Colors.white, fontSize: 13)),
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
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD97706)),
                child: Text(selectedToAnnex.isEmpty ? 'White Peace' : 'Annex ${selectedToAnnex.length} & Peace'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openTechSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF111827),
      builder: (_) => ListenableBuilder(
        listenable: widget.engine,
        builder: (_, __) {
          final player = widget.engine.playerCountry!;
          return Padding(
            padding: const EdgeInsets.all(14),
            child: SizedBox(
              height: 280,
              child: ListView(
                children: [
                  Text('Technology & Doctrines (PP: ${player.politicalPower.round()})',
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ...TechId.values.map((t) {
                    final unlocked = player.unlockedTechs.contains(t);
                    final canUnlock = !unlocked && player.politicalPower >= t.cost;
                    return ListTile(
                      dense: true,
                      title: Text(t.label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                      subtitle: Text(t.description, style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11)),
                      trailing: unlocked
                          ? const Icon(Icons.check_circle, color: Color(0xFF22C55E))
                          : ElevatedButton(
                              onPressed: canUnlock ? () => widget.engine.unlockTech(t) : null,
                              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF7C3AED)),
                              child: Text('${t.cost.round()} PP', style: const TextStyle(fontSize: 11)),
                            ),
                    );
                  }),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openEventsSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF111827),
      builder: (_) => ListenableBuilder(
        listenable: widget.engine,
        builder: (_, __) => Padding(
          padding: const EdgeInsets.all(14),
          child: SizedBox(
            height: 280,
            child: ListView(
              children: [
                const Text('Chronicle & Events',
                    style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ...widget.engine.events.map((e) => ListTile(
                      dense: true,
                      leading: Icon(
                        e.isUrgent ? Icons.warning_amber : Icons.article,
                        color: e.isUrgent ? const Color(0xFFEF4444) : const Color(0xFFFBBF24),
                      ),
                      title: Text(e.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                      subtitle: Text('${e.dateString} — ${e.description}',
                          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11)),
                    )),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _formatCompact(int v) {
    if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(1)}M';
    if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}K';
    return '$v';
  }
}
