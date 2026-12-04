import 'dart:math';
import 'dart:ui';

import 'models.dart';

class ScenarioSetupResult {
  final DateTime startDate;
  final Map<String, Country> countries;
  final List<Division> divisions;
  final Map<String, DiplomaticRelation> relations;

  ScenarioSetupResult({
    required this.startDate,
    required this.countries,
    required this.divisions,
    required this.relations,
  });
}

class ScenarioBuilder {
  static const Map<String, Color> _knownColors = {
    'TUR': Color(0xFFD9383A),
    'OTT': Color(0xFF4CAF50),
    'DEU': Color(0xFF545E66),
    'GER': Color(0xFF454E56),
    'FRA': Color(0xFF2B6CB0),
    'GBR': Color(0xFFC53030),
    'ENG': Color(0xFFC53030),
    'USA': Color(0xFF2C5282),
    'RUS': Color(0xFF2F855A),
    'SOV': Color(0xFFB81D24),
    'MUS': Color(0xFF38A169),
    'CHN': Color(0xFFDD6B20),
    'CHI': Color(0xFFD69E2E),
    'MING': Color(0xFFC05621),
    'ITA': Color(0xFF2F9E44),
    'ESP': Color(0xFFECC94B),
    'CAS': Color(0xFFF6E05E),
    'POL': Color(0xFFED64A6),
    'PLC': Color(0xFFD53F8C),
    'UKR': Color(0xFFECC94B),
    'JPN': Color(0xFFE53E3E),
    'IND': Color(0xFFED8936),
    'BRA': Color(0xFF38A169),
    'CAN': Color(0xFFE53E3E),
    'AUS': Color(0xFF3182CE),
    'MEX': Color(0xFF276749),
    'ARG': Color(0xFF63B3ED),
    'EGY': Color(0xFFD69E2E),
    'MAM': Color(0xFFD69E2E),
    'SAU': Color(0xFF22543D),
    'IRN': Color(0xFF319795),
    'TIM': Color(0xFF805AD5),
    'HAB': Color(0xFFE2E8F0),
    'KAL': Color(0xFF9B2C2C),
    'SWE': Color(0xFF2B6CB0),
    'NOR': Color(0xFF2C5282),
    'FIN': Color(0xFF90CDF4),
    'KOR': Color(0xFF3182CE),
    'PRK': Color(0xFF9B2C2C),
    'IDN': Color(0xFFC53030),
    'PAK': Color(0xFF276749),
    'NGA': Color(0xFF2F855A),
    'ZAF': Color(0xFF319795),
    'GRC': Color(0xFF4299E1),
    'HUN': Color(0xFF48BB78),
    'ROU': Color(0xFFD69E2E),
    'ETH': Color(0xFF68D391),
    'AZT': Color(0xFF38B2AC),
    'INC': Color(0xFFFBD38D),
    'DLH': Color(0xFF4FD1C5),
    'VIJ': Color(0xFFF6AD55),
    'GLH': Color(0xFF9F7AEA),
  };

  static Color _colorForId(String id) {
    if (_knownColors.containsKey(id)) return _knownColors[id]!;
    final hash = id.codeUnits.fold<int>(17, (acc, c) => acc * 31 + c);
    final rng = Random(hash);
    final h = (rng.nextDouble() * 360.0);
    final s = 0.42 + rng.nextDouble() * 0.30;
    final l = 0.36 + rng.nextDouble() * 0.22;
    return _hslToColor(h, s, l);
  }

  static Color _hslToColor(double h, double s, double l) {
    final c = (1 - (2 * l - 1).abs()) * s;
    final x = c * (1 - ((h / 60) % 2 - 1).abs());
    final m = l - c / 2;
    double r = 0, g = 0, b = 0;
    if (h < 60) {
      r = c; g = x;
    } else if (h < 120) {
      r = x; g = c;
    } else if (h < 180) {
      g = c; b = x;
    } else if (h < 240) {
      g = x; b = c;
    } else if (h < 300) {
      r = x; b = c;
    } else {
      r = c; b = x;
    }
    return Color.fromARGB(
      255,
      ((r + m) * 255).round().clamp(0, 255),
      ((g + m) * 255).round().clamp(0, 255),
      ((b + m) * 255).round().clamp(0, 255),
    );
  }

  static String relationKey(String a, String b) {
    return a.compareTo(b) < 0 ? '$a|$b' : '$b|$a';
  }

  static ScenarioSetupResult build(ScenarioId scenario, List<Province> provinces) {
    final countries = <String, Country>{};
    final divisions = <Division>[];
    final relations = <String, DiplomaticRelation>{};

    // Reset province ownership to default modern ISO first
    for (final p in provinces) {
      p.ownerId = p.iso;
      p.controllerId = p.iso;
      p.cores = {p.iso};
      p.isCapital = false;
    }

    DateTime startDate;
    if (scenario == ScenarioId.year1444) {
      startDate = DateTime(1444, 11, 11);
      _apply1444(provinces);
    } else if (scenario == ScenarioId.year1936) {
      startDate = DateTime(1936, 1, 1);
      _apply1936(provinces);
    } else {
      startDate = DateTime(2025, 1, 1);
    }

    // Group provinces by ownerId to build countries
    final byOwner = <String, List<Province>>{};
    for (final p in provinces) {
      byOwner.putIfAbsent(p.ownerId, () => []).add(p);
    }

    final customMeta = _countryMetadata(scenario);
    int divCounter = 1;

    for (final entry in byOwner.entries) {
      final cid = entry.key;
      final owned = entry.value;
      owned.sort((a, b) => (b.victoryPoints + b.totalDev).compareTo(a.victoryPoints + a.totalDev));
      final capital = owned.first;
      capital.isCapital = true;
      capital.victoryPoints = max(capital.victoryPoints, 15);

      final meta = customMeta[cid];
      final totalPop = owned.fold<int>(0, (sum, p) => sum + p.population);
      final totalDev = owned.fold<int>(0, (sum, p) => sum + p.totalDev);

      final country = Country(
        id: cid,
        name: meta?.$1 ?? owned.first.countryName,
        color: _colorForId(cid),
        ideology: meta?.$2 ?? Ideology.nonAligned,
        treasury: (300 + totalDev * 18).toDouble(),
        manpower: max(18000, (totalPop * 0.018).round()),
        politicalPower: 65,
        stability: 0.72,
        warSupport: scenario == ScenarioId.year1936 ? 0.58 : 0.45,
        capitalProvinceId: capital.id,
        conscriptionLaw: scenario == ScenarioId.year1936
            ? ConscriptionLaw.limited
            : ConscriptionLaw.volunteer,
      );
      countries[cid] = country;

      // Spawn starting divisions scaled by country size (balanced for 5,000+ province map)
      final numDivs = (owned.length / 18).ceil().clamp(1, 18);
      for (int i = 0; i < numDivs; i++) {
        final prov = owned[i % owned.length];
        UnitType uType = UnitType.infantry;
        if (scenario != ScenarioId.year1444 && i == 1 && numDivs >= 4) {
          uType = UnitType.armor;
        } else if (i % 3 == 2 && numDivs >= 3) {
          uType = UnitType.artillery;
        } else if (prov.terrain == TerrainType.mountains) {
          uType = UnitType.mountaineer;
        }
        divisions.add(Division(
          id: 'div_${divCounter++}',
          name: '${i + 1}. ${uType.shortCode} (${country.name})',
          countryId: cid,
          type: uType,
          provinceId: prov.id,
        ));
      }
    }

    // Add scenario-specific starting wars & alliances
    void addRelation(String a, String b, {bool atWar = false, bool allied = false, int opinion = 0}) {
      if (!countries.containsKey(a) || !countries.containsKey(b)) return;
      final k = relationKey(a, b);
      relations[k] = DiplomaticRelation(
        countryA: a.compareTo(b) < 0 ? a : b,
        countryB: a.compareTo(b) < 0 ? b : a,
        atWar: atWar,
        allied: allied,
        opinion: opinion,
      );
    }

    if (scenario == ScenarioId.year1936) {
      addRelation('ITA', 'ETH', atWar: true, opinion: -100);
      addRelation('GBR', 'FRA', allied: true, opinion: 80);
      addRelation('GER', 'ITA', opinion: 45);
      addRelation('GER', 'SOV', opinion: -65);
      addRelation('GER', 'POL', opinion: -55);
    } else if (scenario == ScenarioId.year1444) {
      addRelation('OTT', 'HAB', opinion: -80);
      addRelation('OTT', 'MAM', opinion: -50);
      addRelation('ENG', 'FRA', opinion: -75);
      addRelation('CAS', 'POR', allied: true, opinion: 65);
      addRelation('HAB', 'PLC', opinion: 40);
    } else {
      addRelation('USA', 'GBR', allied: true, opinion: 85);
      addRelation('USA', 'FRA', allied: true, opinion: 70);
      addRelation('USA', 'DEU', allied: true, opinion: 70);
      addRelation('USA', 'TUR', allied: true, opinion: 50);
      addRelation('RUS', 'UKR', atWar: true, opinion: -100);
      addRelation('RUS', 'CHN', opinion: 55);
      addRelation('USA', 'CHN', opinion: -35);
    }

    return ScenarioSetupResult(
      startDate: startDate,
      countries: countries,
      divisions: divisions,
      relations: relations,
    );
  }

  static void _reassign(List<Province> provinces, Set<String> fromIsos, String toId) {
    for (final p in provinces) {
      if (fromIsos.contains(p.iso)) {
        p.ownerId = toId;
        p.controllerId = toId;
        p.cores.add(toId);
      }
    }
  }

  static void _apply1444(List<Province> provinces) {
    _reassign(provinces, {'TUR', 'GRC', 'BGR', 'MKD', 'ALB', 'SRB'}, 'OTT');
    _reassign(provinces, {'EGY', 'SYR', 'JOR', 'LBN', 'PSE', 'ISR'}, 'MAM');
    _reassign(provinces, {'IRN', 'AFG', 'TKM', 'UZB', 'AZE'}, 'TIM');
    _reassign(provinces, {'CHN'}, 'MING');
    _reassign(provinces, {'GBR', 'IRL'}, 'ENG');
    _reassign(provinces, {'ESP'}, 'CAS');
    _reassign(provinces, {'AUT', 'HUN', 'CZE', 'SVK', 'SVN', 'HRV'}, 'HAB');
    _reassign(provinces, {'POL', 'LTU', 'BLR', 'UKR'}, 'PLC');
    _reassign(provinces, {'SWE', 'NOR', 'DNK', 'FIN', 'ISL'}, 'KAL');
    _reassign(provinces, {'PER', 'BOL', 'ECU'}, 'INC');
    _reassign(provinces, {'MEX'}, 'AZT');

    // Split Russia & India roughly for 1444 flavor
    for (final p in provinces) {
      if (p.iso == 'RUS') {
        final name = p.name.toLowerCase();
        if (name.contains('moscow') || name.contains('moskva') || name.contains('tver') || name.contains('vladimir') || name.contains('ryazan') || name.contains('smolensk')) {
          p.ownerId = 'MUS';
          p.controllerId = 'MUS';
          p.cores.add('MUS');
        } else if (p.center.dy > 260 && p.center.dx < 1350) {
          p.ownerId = 'GLH';
          p.controllerId = 'GLH';
          p.cores.add('GLH');
        } else {
          p.ownerId = 'MUS';
          p.controllerId = 'MUS';
          p.cores.add('MUS');
        }
      } else if (p.iso == 'IND') {
        if (p.center.dy < 435) {
          p.ownerId = 'DLH';
          p.controllerId = 'DLH';
          p.cores.add('DLH');
        } else {
          p.ownerId = 'VIJ';
          p.controllerId = 'VIJ';
          p.cores.add('VIJ');
        }
      }
    }
  }

  static void _apply1936(List<Province> provinces) {
    _reassign(provinces, {'DEU'}, 'GER');
    _reassign(provinces, {'RUS', 'UKR', 'BLR', 'KAZ', 'UZB', 'TKM', 'KGZ', 'TJK', 'GEO', 'ARM', 'AZE'}, 'SOV');
    _reassign(provinces, {'GBR', 'IND', 'PAK', 'BGD', 'MMR', 'MYS', 'CAN', 'AUS', 'NZL', 'EGY', 'SDN', 'NGA', 'KEN', 'ZAF', 'ZMB', 'ZWE', 'GHA', 'TZA', 'UGA', 'YEM', 'OMN', 'IRQ', 'JOR', 'ISR', 'PSE'}, 'GBR');
    _reassign(provinces, {'FRA', 'DZA', 'MAR', 'TUN', 'MLI', 'NER', 'TCD', 'SEN', 'GIN', 'CIV', 'BFA', 'BEN', 'COG', 'GAB', 'CMR', 'MDG', 'VNM', 'LAO', 'KHM', 'SYR', 'LBN'}, 'FRA');
    _reassign(provinces, {'ITA', 'LBY', 'ERI', 'SOM'}, 'ITA');
    _reassign(provinces, {'JPN', 'KOR', 'PRK', 'TWN'}, 'JPN');
    _reassign(provinces, {'USA', 'PHL'}, 'USA');
    _reassign(provinces, {'CHN'}, 'CHI');
  }

  static Map<String, (String, Ideology)> _countryMetadata(ScenarioId s) {
    if (s == ScenarioId.year1444) {
      return {
        'OTT': ('Ottoman Empire', Ideology.monarchy),
        'MAM': ('Mamluk Sultanate', Ideology.monarchy),
        'TIM': ('Timurid Empire', Ideology.monarchy),
        'MING': ('Ming Dynasty', Ideology.monarchy),
        'MUS': ('Grand Duchy of Muscovy', Ideology.monarchy),
        'GLH': ('Golden Horde', Ideology.monarchy),
        'ENG': ('Kingdom of England', Ideology.monarchy),
        'FRA': ('Kingdom of France', Ideology.monarchy),
        'CAS': ('Crown of Castile', Ideology.monarchy),
        'HAB': ('Archduchy of Austria', Ideology.monarchy),
        'PLC': ('Poland-Lithuania', Ideology.monarchy),
        'KAL': ('Kalmar Union', Ideology.monarchy),
        'INC': ('Inca Empire', Ideology.monarchy),
        'AZT': ('Aztec Empire', Ideology.monarchy),
        'DLH': ('Delhi Sultanate', Ideology.monarchy),
        'VIJ': ('Vijayanagara Empire', Ideology.monarchy),
      };
    } else if (s == ScenarioId.year1936) {
      return {
        'GER': ('German Reich', Ideology.fascism),
        'SOV': ('Soviet Union', Ideology.communism),
        'GBR': ('British Empire', Ideology.democracy),
        'FRA': ('French Republic', Ideology.democracy),
        'ITA': ('Kingdom of Italy', Ideology.fascism),
        'USA': ('United States', Ideology.democracy),
        'JPN': ('Empire of Japan', Ideology.fascism),
        'CHI': ('Republic of China', Ideology.nonAligned),
        'TUR': ('Republic of Turkey', Ideology.nonAligned),
        'POL': ('Second Polish Republic', Ideology.nonAligned),
        'ESP': ('Spanish Republic', Ideology.democracy),
      };
    }
    return {
      'TUR': ('Republic of Turkey', Ideology.democracy),
      'USA': ('United States', Ideology.democracy),
      'CHN': ('China', Ideology.communism),
      'RUS': ('Russian Federation', Ideology.nonAligned),
      'DEU': ('Germany', Ideology.democracy),
      'FRA': ('France', Ideology.democracy),
      'GBR': ('United Kingdom', Ideology.democracy),
      'ITA': ('Italy', Ideology.democracy),
      'JPN': ('Japan', Ideology.democracy),
      'IND': ('India', Ideology.democracy),
      'BRA': ('Brazil', Ideology.democracy),
      'UKR': ('Ukraine', Ideology.democracy),
      'POL': ('Poland', Ideology.democracy),
      'KOR': ('South Korea', Ideology.democracy),
    };
  }
}
