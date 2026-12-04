import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine/game_engine.dart';
import '../engine/models.dart';
import '../map/map_painter.dart';
import 'game_screen.dart';

class ScenarioSelectScreen extends StatefulWidget {
  const ScenarioSelectScreen({super.key});

  @override
  State<ScenarioSelectScreen> createState() => _ScenarioSelectScreenState();
}

class _ScenarioSelectScreenState extends State<ScenarioSelectScreen> {
  static const _bg = Color(0xFF0A0E14);
  static const _surface = Color(0xEC111722);
  static const _border = Color(0xFF283244);
  static const _gold = Color(0xFFC89B3C);
  static const _textPrimary = Color(0xFFF1F5F9);
  static const _textMuted = Color(0xFF94A3B8);

  ScenarioId _scenario = ScenarioId.year1936;
  String _search = '';
  String? _rawMapJson;
  final GameEngine _previewEngine = GameEngine();
  MapPathCache? _pathCache;
  final TransformationController _transformCtrl = TransformationController();
  double _zoomScale = 1.2;
  bool _loading = true;
  String _selectedCountryId = 'TUR';

  @override
  void initState() {
    super.initState();
    _transformCtrl.addListener(() {
      final s = _transformCtrl.value.getMaxScaleOnAxis();
      if ((s - _zoomScale).abs() > 0.06) {
        setState(() => _zoomScale = s);
      }
    });
    _loadMap();
  }

  Future<void> _loadMap() async {
    final jsonStr = await rootBundle.loadString('assets/map/world_provinces.json');
    _rawMapJson = jsonStr;
    _rebuildPreview();
  }

  void _rebuildPreview() {
    if (_rawMapJson == null) return;
    setState(() => _loading = true);
    _previewEngine.loadFromJsonString(_rawMapJson!, _scenario, 'TUR');
    _pathCache = MapPathCache.build(_previewEngine.provinces);
    if (!_previewEngine.countries.containsKey(_selectedCountryId)) {
      _selectedCountryId = _previewEngine.countries.keys.first;
    }
    _previewEngine.playerCountryId = _selectedCountryId;
    _previewEngine.selectedProvinceId = _previewEngine.countries[_selectedCountryId]?.capitalProvinceId;
    setState(() => _loading = false);
  }

  @override
  void dispose() {
    _transformCtrl.dispose();
    _previewEngine.dispose();
    super.dispose();
  }

  void _selectCountry(String countryId, {Size? viewport}) {
    setState(() {
      _selectedCountryId = countryId;
      _previewEngine.playerCountryId = countryId;
      final capId = _previewEngine.countries[countryId]?.capitalProvinceId;
      _previewEngine.selectedProvinceId = capId;
      if (capId != null && viewport != null) {
        final c = _previewEngine.provinces[capId].center;
        const scale = 2.0;
        final tx = (viewport.width - 280) / 2 - c.dx * scale;
        final ty = viewport.height / 2 - c.dy * scale;
        _transformCtrl.value = Matrix4.identity()
          ..translate(tx, ty)
          ..scale(scale);
        _zoomScale = scale;
      }
    });
  }

  void _handleMapTap(TapUpDetails details) {
    final scenePt = _transformCtrl.toScene(details.localPosition);
    final hitId = _previewEngine.hitTestProvince(scenePt);
    if (hitId != null) {
      _selectCountry(_previewEngine.provinces[hitId].ownerId);
    }
  }

  void _startGame(String countryId) {
    if (_rawMapJson == null) return;
    final engine = GameEngine();
    engine.loadFromJsonString(_rawMapJson!, _scenario, countryId);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => GameScreen(engine: engine)),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _pathCache == null) {
      return const Scaffold(
        backgroundColor: _bg,
        body: Center(child: CircularProgressIndicator(color: _gold)),
      );
    }

    final countries = _previewEngine.countries.values.toList();
    final provCounts = <String, int>{};
    final popCounts = <String, int>{};
    for (final p in _previewEngine.provinces) {
      provCounts[p.ownerId] = (provCounts[p.ownerId] ?? 0) + 1;
      popCounts[p.ownerId] = (popCounts[p.ownerId] ?? 0) + p.population;
    }

    countries.sort((a, b) {
      final pa = provCounts[a.id] ?? 0;
      final pb = provCounts[b.id] ?? 0;
      if (pb != pa) return pb.compareTo(pa);
      return (popCounts[b.id] ?? 0).compareTo(popCounts[a.id] ?? 0);
    });

    final filtered = countries.where((c) {
      if (_search.isEmpty) return true;
      final q = _search.toLowerCase();
      return c.name.toLowerCase().contains(q) || c.id.toLowerCase().contains(q);
    }).toList();

    final selected = _previewEngine.countries[_selectedCountryId] ?? countries.first;
    final selProvs = provCounts[selected.id] ?? 0;
    final selPop = popCounts[selected.id] ?? 0;

    return Scaffold(
      backgroundColor: _bg,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final viewport = constraints.biggest;
          return Stack(
            children: [
              // Full-bleed interactive 2.5D world map
              Positioned.fill(
                child: GestureDetector(
                  onTapUp: _handleMapTap,
                  child: InteractiveViewer(
                    transformationController: _transformCtrl,
                    constrained: false,
                    boundaryMargin: const EdgeInsets.all(300),
                    minScale: 0.45,
                    maxScale: 10.0,
                    child: SizedBox(
                      width: _previewEngine.mapWidth,
                      height: _previewEngine.mapHeight,
                      child: CustomPaint(
                        painter: WorldMapPainter(
                          engine: _previewEngine,
                          pathCache: _pathCache!,
                          zoomScale: _zoomScale,
                          is25D: true,
                          showUnits: false,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Top-left masthead + Era segmented control
              Positioned(
                left: 14,
                top: 14,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: _surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _border),
                    boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12)],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'HISTORIA',
                        style: TextStyle(
                          color: _textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Container(width: 1, height: 20, color: _border),
                      const SizedBox(width: 12),
                      ...ScenarioId.values.map((s) {
                        final active = s == _scenario;
                        return GestureDetector(
                          onTap: () {
                            if (s != _scenario) {
                              _scenario = s;
                              _rebuildPreview();
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: active ? _gold.withValues(alpha: 0.18) : Colors.transparent,
                              border: Border(
                                bottom: BorderSide(
                                  color: active ? _gold : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                            ),
                            child: Text(
                              '${s.yearLabel} ${s.title}',
                              style: TextStyle(
                                color: active ? _gold : _textMuted,
                                fontSize: 13,
                                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                              ),
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),

              // Right AoH2-style Nation Selection Drawer
              Positioned(
                top: 12,
                bottom: 12,
                right: 12,
                width: 288,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    decoration: BoxDecoration(
                      color: _surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _border),
                      boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 14)],
                    ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Search header
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                        child: TextField(
                          onChanged: (v) => setState(() => _search = v.trim()),
                          style: const TextStyle(color: _textPrimary, fontSize: 13),
                          decoration: InputDecoration(
                            hintText: 'Search nation...',
                            hintStyle: const TextStyle(color: _textMuted, fontSize: 13),
                            prefixIcon: const Icon(Icons.search, color: _textMuted, size: 18),
                            filled: true,
                            fillColor: _bg,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(vertical: 8),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(color: _border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(color: _border),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(color: _gold),
                            ),
                          ),
                        ),
                      ),
                      const Divider(height: 1, color: _border),
                      // Nation list
                      Expanded(
                        child: ListView.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const Divider(height: 1, color: _border),
                          itemBuilder: (_, idx) {
                            final c = filtered[idx];
                            final isSel = c.id == _selectedCountryId;
                            final provs = provCounts[c.id] ?? 0;
                            return InkWell(
                              onTap: () => _selectCountry(c.id, viewport: viewport),
                              child: Container(
                                color: isSel ? _gold.withValues(alpha: 0.14) : Colors.transparent,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 22,
                                      height: 16,
                                      decoration: BoxDecoration(
                                        color: c.color,
                                        border: Border.all(color: Colors.white24),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        c.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: isSel ? _gold : _textPrimary,
                                          fontSize: 13.5,
                                          fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '$provs',
                                      style: const TextStyle(
                                        color: _textMuted,
                                        fontSize: 12,
                                        fontFeatures: [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const Divider(height: 1, color: _border),
                      // Selected nation summary + single Play CTA
                      Container(
                        padding: const EdgeInsets.all(14),
                        color: const Color(0xFF0C1018),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: selected.color,
                                    border: Border.all(color: _gold),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    selected.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: _textPrimary,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${selected.ideology.label}  |  $selProvs provinces  |  ${_formatPop(selPop)}',
                              style: const TextStyle(
                                color: _textMuted,
                                fontSize: 12,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: () => _startGame(selected.id),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _gold,
                                  foregroundColor: const Color(0xFF0A0E14),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  padding: const EdgeInsets.symmetric(vertical: 11),
                                ),
                                child: const Text(
                                  'Play Campaign',
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  String _formatPop(int pop) {
    if (pop >= 1000000) return '${(pop / 1000000).toStringAsFixed(1)}M';
    if (pop >= 1000) return '${(pop / 1000).toStringAsFixed(0)}K';
    return '$pop';
  }
}
