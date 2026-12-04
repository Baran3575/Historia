import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:historia/engine/game_engine.dart';
import 'package:historia/engine/models.dart';

void main() {
  late String mapJson;

  setUpAll(() {
    mapJson = File('assets/map/world_provinces.json').readAsStringSync();
  });

  test('Loads all 3 scenarios with valid provinces, countries, and divisions', () {
    for (final s in ScenarioId.values) {
      final engine = GameEngine();
      engine.loadFromJsonString(mapJson, s, 'TUR');
      expect(engine.provinces.length, greaterThan(5000));
      expect(engine.countries.isNotEmpty, isTrue);
      expect(engine.divisions.isNotEmpty, isTrue);
      expect(engine.playerCountry, isNotNull);
      engine.dispose();
    }
  });

  test('Economy, building construction, and division recruitment advance over ticks', () {
    final engine = GameEngine();
    engine.loadFromJsonString(mapJson, ScenarioId.year1936, 'TUR');
    final player = engine.playerCountry!;
    final capId = player.capitalProvinceId!;
    final initialCiv = engine.provinces[capId].civilianFactories;
    final initialDivCount = engine.countryDivisions('TUR').length;

    expect(engine.queueBuilding(capId, BuildingType.civilianFactory), isTrue);
    expect(engine.queueRecruitment(capId, UnitType.infantry), isTrue);

    for (int i = 0; i < 25; i++) {
      engine.tickDay();
    }

    expect(engine.provinces[capId].civilianFactories, equals(initialCiv + 1));
    expect(engine.countryDivisions('TUR').length, equals(initialDivCount + 1));
    engine.dispose();
  });

  test('War declaration, movement, and peace treaty work cleanly', () {
    final engine = GameEngine();
    engine.loadFromJsonString(mapJson, ScenarioId.year2025, 'TUR');
    final turCap = engine.playerCountry!.capitalProvinceId!;
    final neighborId = engine.provinces[turCap].neighbors.firstWhere(
      (nid) => engine.provinces[nid].controllerId != 'TUR',
      orElse: () => -1,
    );
    if (neighborId != -1) {
      final enemyId = engine.provinces[neighborId].controllerId;
      expect(engine.declareWar(enemyId), isTrue);
      expect(engine.areAtWar('TUR', enemyId), isTrue);

      engine.selectDivisionsInProvince(turCap);
      engine.orderSelectedDivisionsMove(neighborId);
      for (int i = 0; i < 15; i++) {
        engine.tickDay();
      }
      engine.makePeace(enemyId, []);
      expect(engine.areAtWar('TUR', enemyId), isFalse);
    }
    engine.dispose();
  });

  test('National focuses, province development, and events work', () {
    final engine = GameEngine();
    engine.loadFromJsonString(mapJson, ScenarioId.year1936, 'TUR');
    final player = engine.playerCountry!;
    final capId = player.capitalProvinceId!;
    final initialTax = engine.provinces[capId].taxDev;

    expect(engine.developProvince(capId, 'tax'), isTrue);
    expect(engine.provinces[capId].taxDev, equals(initialTax + 1));

    expect(engine.startFocus(FocusId.warPropaganda), isTrue);
    for (int i = 0; i < 46; i++) {
      engine.tickDay();
    }
    expect(player.completedFocuses.contains(FocusId.warPropaganda), isTrue);
    expect(engine.pendingEvent, isNotNull);
    engine.resolveEventChoice(engine.pendingEvent!.choices.first);
    expect(engine.pendingEvent, isNull);
    engine.dispose();
  });
}
