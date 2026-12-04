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
  String _selectedCountryId = 'TUR';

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
    if (!_previewEngine.countries.containsKey(_selectedCountryId)) {
      _selectedCountryId = _previewEngine.countries.keys.first;
    }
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

    final selectedCountry = _previewEngine.countries[_selectedCountryId] ?? countries.firstOrNull;

    return Scaffold(
      backgroundColor: const Color(0xFF080E17),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: Color(0xFFFBBF24)))
            : Row(
                children: [
                  // Left Column: Branding + Scenario Picker + Selected Nation Briefing
                  Container(
                    width: 320,
                    padding: const EdgeInsets.all(14),
                    decoration: const BoxDecoration(
                      color: Color(0xFF0F1725),
                      border: Border(right: BorderSide(color: Color(0xFF223047))),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.public, color: Color(0xFFFBBF24), size: 24),
                            const SizedBox(width: 8),
                            const Text(
                              'HISTORIA',
                              style: TextStyle(
                                color: Color(0xFFF8FAFC),
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 2.5,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              '${_previewEngine.provinces.length} Provs',
                              style: const TextStyle(color: Color(0xFF64748B), fontSize: 11),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        const Text('SELECT ERA',
                            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1.2)),
                        const SizedBox(height: 6),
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
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              decoration: BoxDecoration(
                                color: active ? const Color(0xFF1E3A5F) : const Color(0xFF151F30),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: active ? const Color(0xFFFBBF24) : const Color(0xFF243247),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Text(
                                    s.yearLabel,
                                    style: TextStyle(
                                      color: active ? const Color(0xFFFDE047) : Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      s.title,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                        const Spacer(),
                        if (selectedCountry != null) ...[
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF131D2E),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFF2B3B55)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 28,
                                      height: 28,
                                      decoration: BoxDecoration(
                                        color: selectedCountry.color,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: Colors.white24),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(selectedCountry.id,
                                          style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold)),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        selectedCountry.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '${selectedCountry.ideology.label} • ${provCounts[selectedCountry.id] ?? 0} Provinces • '
                                  '${_previewEngine.countryDivisions(selectedCountry.id).length} Divisions',
                                  style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                                ),
                                const SizedBox(height: 10),
                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton.icon(
                                    onPressed: () => _startGame(selectedCountry.id),
                                    icon: const Icon(Icons.play_arrow, size: 18),
                                    label: const Text('START CAMPAIGN', style: TextStyle(fontWeight: FontWeight.bold)),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFFD97706),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(vertical: 10),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Right Column: Searchable Nation List
                  Expanded(
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                          child: TextField(
                            onChanged: (v) => setState(() => _search = v.trim()),
                            style: const TextStyle(color: Colors.white, fontSize: 13),
                            decoration: InputDecoration(
                              hintText: 'Search country or tag (Turkey, Germany, Ottoman, USA...)',
                              hintStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                              prefixIcon: const Icon(Icons.search, color: Color(0xFF64748B), size: 18),
                              filled: true,
                              fillColor: const Color(0xFF111927),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(vertical: 9),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: const BorderSide(color: Color(0xFF263244)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: const BorderSide(color: Color(0xFF263244)),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: GridView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 260,
                              childAspectRatio: 3.1,
                              crossAxisSpacing: 8,
                              mainAxisSpacing: 8,
                            ),
                            itemCount: filtered.length,
                            itemBuilder: (_, idx) {
                              final c = filtered[idx];
                              final isSel = c.id == _selectedCountryId;
                              final provs = provCounts[c.id] ?? 0;
                              final pop = popCounts[c.id] ?? 0;
                              return GestureDetector(
                                onTap: () => setState(() => _selectedCountryId = c.id),
                                onDoubleTap: () => _startGame(c.id),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: isSel ? const Color(0xFF1E3A5F) : const Color(0xFF121B29),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isSel ? const Color(0xFFFBBF24) : const Color(0xFF223047),
                                      width: isSel ? 1.5 : 1,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 28,
                                        height: 28,
                                        decoration: BoxDecoration(
                                          color: c.color,
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(c.id,
                                            style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold)),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Text(
                                              c.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12),
                                            ),
                                            Text(
                                              '$provs Prov • ${_formatPop(pop)}',
                                              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10),
                                            ),
                                          ],
                                        ),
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
