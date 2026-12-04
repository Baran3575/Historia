import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine/game_engine.dart';
import '../engine/models.dart';
import 'game_screen.dart';

class ScenarioSelectScreen extends StatefulWidget {
  const ScenarioSelectScreen({super.key});

  @override
  State<ScenarioSelectScreen> createState() => _ScenarioSelectScreenState();
}

class _ScenarioSelectScreenState extends State<ScenarioSelectScreen> {
  ScenarioId _scenario = ScenarioId.year1936;
  String _search = '';
  String? _rawMapJson;
  final GameEngine _previewEngine = GameEngine();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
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
    setState(() => _loading = false);
  }

  @override
  void dispose() {
    _previewEngine.dispose();
    super.dispose();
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

    return Scaffold(
      backgroundColor: const Color(0xFF0B111A),
      body: SafeArea(
        child: Column(
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              decoration: const BoxDecoration(
                color: Color(0xFF111927),
                border: Border(bottom: BorderSide(color: Color(0xFF263244))),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.public, color: Color(0xFFFBBF24), size: 28),
                      const SizedBox(width: 10),
                      const Text(
                        'HISTORIA',
                        style: TextStyle(
                          color: Color(0xFFF8FAFC),
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2.2,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF334155)),
                        ),
                        child: Text(
                          '${_previewEngine.provinces.length} Provinces',
                          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Scenario selector pills
                  SizedBox(
                    height: 62,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: ScenarioId.values.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (context, idx) {
                        final s = ScenarioId.values[idx];
                        final selected = s == _scenario;
                        return GestureDetector(
                          onTap: () {
                            if (s != _scenario) {
                              _scenario = s;
                              _rebuildPreview();
                            }
                          },
                          child: Container(
                            width: 185,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: selected ? const Color(0xFF1E3A5F) : const Color(0xFF172030),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: selected ? const Color(0xFFFBBF24) : const Color(0xFF2B3A4E),
                                width: selected ? 1.5 : 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '${s.yearLabel} • ${s.title}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: selected ? const Color(0xFFFDE047) : Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  s.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Search field
                  TextField(
                    onChanged: (v) => setState(() => _search = v.trim()),
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'Search country or tag (e.g. Turkey, Germany, Ottoman)...',
                      hintStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
                      prefixIcon: const Icon(Icons.search, color: Color(0xFF64748B), size: 20),
                      filled: true,
                      fillColor: const Color(0xFF0F172A),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Color(0xFF263244)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Color(0xFF263244)),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Country list
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(color: Color(0xFFFBBF24)))
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: filtered.length,
                      itemBuilder: (context, idx) {
                        final c = filtered[idx];
                        final provs = provCounts[c.id] ?? 0;
                        final pop = popCounts[c.id] ?? 0;
                        final divs = _previewEngine.countryDivisions(c.id).length;

                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF131C2B),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFF233044)),
                          ),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            leading: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: c.color,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.white24),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                c.id,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11,
                                  shadows: [Shadow(color: Colors.black, blurRadius: 3)],
                                ),
                              ),
                            ),
                            title: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    c.name,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: c.ideology.color.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: c.ideology.color.withValues(alpha: 0.6)),
                                  ),
                                  child: Text(
                                    c.ideology.label,
                                    style: TextStyle(color: c.ideology.color, fontSize: 10, fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '$provs Provs  •  $divs Divs  •  Pop ${_formatPop(pop)}',
                                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                              ),
                            ),
                            trailing: ElevatedButton(
                              onPressed: () => _startGame(c.id),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFD97706),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                              child: const Text('PLAY', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatPop(int pop) {
    if (pop >= 1000000) return '${(pop / 1000000).toStringAsFixed(1)}M';
    if (pop >= 1000) return '${(pop / 1000).toStringAsFixed(0)}K';
    return '$pop';
  }
}
