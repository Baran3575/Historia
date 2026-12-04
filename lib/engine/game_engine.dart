import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'models.dart';
import 'scenarios.dart';

class GameEngine extends ChangeNotifier {
  double mapWidth = 2000.0;
  double mapHeight = 1000.0;

  ScenarioId scenario = ScenarioId.year1936;
  DateTime currentDate = DateTime(1936, 1, 1);
  int dayCount = 0;
  int speed = 0; // 0 = paused, 1..5
  Timer? _timer;

  List<Province> provinces = [];
  Map<String, Country> countries = {};
  List<Division> divisions = [];
  Map<String, DiplomaticRelation> relations = {};
  List<Battle> battles = [];
  List<GameEvent> events = [];
  InteractiveEvent? pendingEvent;
  double worldTension = 10.0;

  String playerCountryId = 'TUR';
  int? selectedProvinceId;
  Set<String> selectedDivisionIds = {};
  MapMode mapMode = MapMode.political;
  int mapRenderVersion = 0;

  // Spatial hash grid for O(1) province hit-testing across 5,000+ provinces
  static const double _gridCell = 14.0;
  final Map<int, List<int>> _spatialGrid = {};

  int _uidCounter = 1;
  final Random _rng = Random(42);

  Country? get playerCountry => countries[playerCountryId];

  Province? get selectedProvince =>
      selectedProvinceId != null && selectedProvinceId! >= 0 && selectedProvinceId! < provinces.length
          ? provinces[selectedProvinceId!]
          : null;

  void loadFromJsonString(String jsonStr, ScenarioId selectedScenario, String playerId) {
    stopTimer();
    final data = jsonDecode(jsonStr) as Map<String, dynamic>;
    mapWidth = (data['width'] as num).toDouble();
    mapHeight = (data['height'] as num).toDouble();
    final rawProvs = data['provinces'] as List;
    provinces = rawProvs.map((e) => Province.fromJson(e as Map<String, dynamic>)).toList();

    scenario = selectedScenario;
    final setup = ScenarioBuilder.build(selectedScenario, provinces);
    currentDate = setup.startDate;
    dayCount = 0;
    countries = setup.countries;
    divisions = setup.divisions;
    relations = setup.relations;
    battles = [];
    pendingEvent = null;
    worldTension = selectedScenario == ScenarioId.year1936 ? 22.0 : 10.0;
    events = [
      GameEvent(
        id: 'ev_start',
        title: '${selectedScenario.yearLabel}: ${selectedScenario.title}',
        description: 'Command your armies, grow your industry, and shape history.',
        dateString: formattedDate,
      ),
    ];

    playerCountryId = countries.containsKey(playerId) ? playerId : countries.keys.first;
    for (final c in countries.values) {
      c.isPlayer = (c.id == playerCountryId);
    }
    selectedProvinceId = playerCountry?.capitalProvinceId;
    selectedDivisionIds.clear();
    speed = 0;
    _buildSpatialGrid();
    mapRenderVersion++;
    _recomputeEconomySnapshot();
    notifyListeners();
  }

  void _buildSpatialGrid() {
    _spatialGrid.clear();
    for (final p in provinces) {
      final gx0 = (p.bounds.left / _gridCell).floor();
      final gx1 = (p.bounds.right / _gridCell).floor();
      final gy0 = (p.bounds.top / _gridCell).floor();
      final gy1 = (p.bounds.bottom / _gridCell).floor();
      for (int gx = gx0; gx <= gx1; gx++) {
        for (int gy = gy0; gy <= gy1; gy++) {
          final key = (gx << 16) ^ gy;
          _spatialGrid.putIfAbsent(key, () => []).add(p.id);
        }
      }
    }
  }

  int? hitTestProvince(Offset scenePt) {
    final gx = (scenePt.dx / _gridCell).floor();
    final gy = (scenePt.dy / _gridCell).floor();
    final candidates = _spatialGrid[(gx << 16) ^ gy];
    if (candidates == null) return null;
    for (final pid in candidates) {
      if (provinces[pid].containsPoint(scenePt)) {
        return pid;
      }
    }
    return null;
  }

  String get formattedDate {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${currentDate.day} ${months[currentDate.month - 1]} ${currentDate.year}';
  }

  void setSpeed(int newSpeed) {
    speed = newSpeed.clamp(0, 5);
    stopTimer();
    if (speed > 0) {
      const intervals = [0, 750, 450, 260, 140, 75];
      _timer = Timer.periodic(Duration(milliseconds: intervals[speed]), (_) {
        tickDay();
      });
    }
    notifyListeners();
  }

  void togglePause() {
    setSpeed(speed == 0 ? 2 : 0);
  }

  void stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    stopTimer();
    super.dispose();
  }

  void setMapMode(MapMode mode) {
    mapMode = mode;
    mapRenderVersion++;
    notifyListeners();
  }

  void selectProvince(int? provinceId) {
    selectedProvinceId = provinceId;
    notifyListeners();
  }

  void selectDivisionsInProvince(int provinceId, {bool onlyPlayer = true}) {
    selectedDivisionIds = divisions
        .where((d) => d.provinceId == provinceId && (!onlyPlayer || d.countryId == playerCountryId))
        .map((d) => d.id)
        .toSet();
    notifyListeners();
  }

  void clearDivisionSelection() {
    selectedDivisionIds.clear();
    notifyListeners();
  }

  DiplomaticRelation getRelation(String a, String b) {
    final key = ScenarioBuilder.relationKey(a, b);
    return relations.putIfAbsent(
      key,
      () => DiplomaticRelation(
        countryA: a.compareTo(b) < 0 ? a : b,
        countryB: a.compareTo(b) < 0 ? b : a,
      ),
    );
  }

  bool areAtWar(String a, String b) {
    if (a == b) return false;
    return getRelation(a, b).atWar;
  }

  bool areAllied(String a, String b) {
    if (a == b) return true;
    return getRelation(a, b).allied;
  }

  bool canEnterProvince(String countryId, int provinceId) {
    final prov = provinces[provinceId];
    if (prov.controllerId == countryId) return true;
    final rel = getRelation(countryId, prov.controllerId);
    return rel.atWar || rel.allied || rel.militaryAccess;
  }

  List<Province> ownedProvinces(String countryId) =>
      provinces.where((p) => p.ownerId == countryId).toList();

  List<Province> controlledProvinces(String countryId) =>
      provinces.where((p) => p.controllerId == countryId).toList();

  List<Division> divisionsInProvince(int provinceId) =>
      divisions.where((d) => d.provinceId == provinceId).toList();

  List<Division> countryDivisions(String countryId) =>
      divisions.where((d) => d.countryId == countryId).toList();

  /// Advance simulation by 1 day.
  void tickDay() {
    dayCount++;
    currentDate = currentDate.add(const Duration(days: 1));

    _tickEconomyAndQueues();
    _tickSupplyAndRecovery();
    _tickMovement();
    _tickBattles();

    _tickAI();
    if (dayCount % 45 == 0 && pendingEvent == null) {
      _triggerRandomPlayerEvent();
    }

    notifyListeners();
  }

  void _recomputeEconomySnapshot() {
    final provsByController = <String, List<Province>>{};
    for (final p in provinces) {
      provsByController.putIfAbsent(p.controllerId, () => []).add(p);
    }
    final divsByCountry = <String, List<Division>>{};
    for (final d in divisions) {
      divsByCountry.putIfAbsent(d.countryId, () => []).add(d);
    }

    for (final c in countries.values) {
      final ctrl = provsByController[c.id] ?? const [];
      double tax = 0;
      double prod = 0;
      int forts = 0;
      int unis = 0;
      for (final p in ctrl) {
        final occFactor = p.isOccupied ? 0.35 : 1.0;
        tax += (p.taxDev * 1.4 + p.population / 250000.0) * c.taxRate * occFactor;
        prod += (p.prodDev * 0.9 + p.civilianFactories * 2.1) * occFactor;
        forts += p.fortLevel;
        unis += p.universityLevel;
      }
      final techBonus = c.unlockedTechs.contains(TechId.industrialOutput) ? 1.15 : 1.0;
      final stabBonus = 0.75 + c.stability * 0.35;
      final income = (tax + prod) * techBonus * stabBonus * c.conscriptionLaw.economyFactor;

      final divs = divsByCountry[c.id] ?? const [];
      final divUpkeep = divs.fold<double>(0.0, (s, d) => s + d.type.upkeep);
      final expense = divUpkeep + forts * 0.9 + unis * 0.7;

      c.lastDailyIncome = income;
      c.lastDailyExpense = expense;
    }
  }

  void _tickEconomyAndQueues() {
    _recomputeEconomySnapshot();
    final isNewMonth = currentDate.day == 1;

    for (final c in countries.values) {
      c.treasury += (c.lastDailyIncome - c.lastDailyExpense);
      if (c.treasury < -500) c.treasury = -500;

      final unis = provinces.where((p) => p.controllerId == c.id).fold<int>(0, (s, p) => s + p.universityLevel);
      final ppGain = 0.75 + unis * 0.12 + (c.unlockedTechs.contains(TechId.statecraft) ? 0.4 : 0.0);
      c.politicalPower = (c.politicalPower + ppGain).clamp(0.0, 999.0);

      if (isNewMonth) {
        final ownedPop = provinces
            .where((p) => p.ownerId == c.id && !p.isOccupied)
            .fold<int>(0, (s, p) => s + (p.isCoreOf(c.id) ? p.population : (p.population * 0.25).round()));
        final monthlyMp = (ownedPop * c.conscriptionLaw.recruitablePopRatio * 0.025).round();
        c.manpower += monthlyMp;
      }

      // National Focus advancement
      if (c.activeFocus != null) {
        c.focusProgressDays++;
        if (c.focusProgressDays >= c.activeFocus!.durationDays) {
          final done = c.activeFocus!;
          c.activeFocus = null;
          c.focusProgressDays = 0;
          c.completedFocuses.add(done);
          _applyFocusReward(c, done);
        }
      }

      // Construction queue (civilian factories speed up builds)
      if (c.constructionQueue.isNotEmpty) {
        final item = c.constructionQueue.first;
        item.remainingDays--;
        if (item.remainingDays <= 0) {
          c.constructionQueue.removeAt(0);
          _applyBuilding(item.provinceId, item.type);
          if (c.isPlayer) {
            _addEvent('${item.type.label} Completed', 'Finished in ${provinces[item.provinceId].name}.');
          }
        }
      }

      // Recruitment queue
      final milFactories = provinces
          .where((p) => p.controllerId == c.id)
          .fold<int>(0, (s, p) => s + p.militaryFactories);
      final speedStep = 1 + (milFactories >= 8 ? 1 : 0);
      final finishedRecruits = <RecruitmentItem>[];
      for (final r in c.recruitmentQueue) {
        r.remainingDays -= speedStep;
        if (r.remainingDays <= 0) {
          finishedRecruits.add(r);
        }
      }
      for (final r in finishedRecruits) {
        c.recruitmentQueue.remove(r);
        int spawnProv = r.provinceId;
        if (provinces[spawnProv].controllerId != c.id) {
          final fallback = controlledProvinces(c.id);
          if (fallback.isEmpty) continue;
          spawnProv = fallback.first.id;
        }
        final div = Division(
          id: 'div_${_uidCounter++}',
          name: '${countryDivisions(c.id).length + 1}. ${r.unitType.shortCode}',
          countryId: c.id,
          type: r.unitType,
          provinceId: spawnProv,
        );
        divisions.add(div);
        if (c.isPlayer) {
          _addEvent('Division Deployed', '${div.name} deployed in ${provinces[spawnProv].name}.');
        }
      }
    }
  }

  void _applyBuilding(int provinceId, BuildingType type) {
    final p = provinces[provinceId];
    switch (type) {
      case BuildingType.civilianFactory:
        p.civilianFactories++;
        p.prodDev++;
        break;
      case BuildingType.militaryFactory:
        p.militaryFactories++;
        break;
      case BuildingType.infrastructure:
        p.infrastructure = (p.infrastructure + 1).clamp(1, 10);
        break;
      case BuildingType.fort:
        p.fortLevel = (p.fortLevel + 1).clamp(0, 5);
        break;
      case BuildingType.supplyHub:
        p.supplyHubLevel = (p.supplyHubLevel + 1).clamp(0, 3);
        break;
      case BuildingType.university:
        p.universityLevel = (p.universityLevel + 1).clamp(0, 5);
        break;
    }
  }

  void _tickSupplyAndRecovery() {
    final supplyUsedByProv = <int, double>{};
    for (final d in divisions) {
      supplyUsedByProv[d.provinceId] = (supplyUsedByProv[d.provinceId] ?? 0) + d.type.supplyUse;
    }

    for (final d in divisions) {
      final p = provinces[d.provinceId];
      final c = countries[d.countryId];
      final techSupply = (c?.unlockedTechs.contains(TechId.logistics) ?? false) ? 1.25 : 1.0;
      final limit = p.supplyLimit * techSupply;
      final used = supplyUsedByProv[d.provinceId] ?? 0;
      d.isLowSupply = used > limit;

      final inBattle = battles.any((b) => b.provinceId == d.provinceId &&
          (b.attackerCountryId == d.countryId || b.defenderCountryId == d.countryId));

      if (!inBattle) {
        if (d.isLowSupply) {
          d.org = (d.org - 1.5).clamp(5.0, d.maxOrg);
          d.hp = (d.hp - 0.8).clamp(10.0, d.maxHp);
        } else {
          final recovery = p.controllerId == d.countryId ? 3.5 : 1.5;
          d.org = (d.org + recovery).clamp(0.0, d.maxOrg);
          if (d.hp < d.maxHp && c != null && c.manpower > 50) {
            final heal = min(2.0, d.maxHp - d.hp);
            d.hp += heal;
            c.manpower = max(0, c.manpower - (heal * 8).round());
          }
        }
      }
    }
  }

  void _tickMovement() {
    for (final d in divisions) {
      if (d.path.isEmpty) continue;
      final nextId = d.path.first;
      if (!canEnterProvince(d.countryId, nextId)) {
        d.path.clear();
        d.moveProgress = 0;
        continue;
      }

      final curProv = provinces[d.provinceId];
      final nextProv = provinces[nextId];
      final c = countries[d.countryId];
      final logiBonus = (c?.unlockedTechs.contains(TechId.logistics) ?? false) ? 1.15 : 1.0;
      final armorBonus = ((d.type == UnitType.armor || d.type == UnitType.motorized) &&
              (c?.unlockedTechs.contains(TechId.armoredDoctrine) ?? false))
          ? 1.15
          : 1.0;
      final infraBonus = 0.85 + curProv.infrastructure * 0.08;
      final supplyMod = d.isLowSupply ? 0.65 : 1.0;

      // Base: ~3-5 days per province depending on speed & terrain
      final step = 0.24 * d.type.speed * nextProv.terrain.speedMultiplier * infraBonus * logiBonus * armorBonus * supplyMod;
      d.moveProgress += step;

      if (d.moveProgress >= 1.0) {
        final enemyDivs = divisions
            .where((other) => other.provinceId == nextId && areAtWar(d.countryId, other.countryId))
            .toList();

        if (enemyDivs.isNotEmpty) {
          // Engage in battle at nextId
          d.moveProgress = 0.95;
          final existing = battles.where((b) => b.provinceId == nextId).firstOrNull;
          if (existing == null) {
            battles.add(Battle(
              provinceId: nextId,
              attackerCountryId: d.countryId,
              defenderCountryId: enemyDivs.first.countryId,
              startedDay: dayCount,
            ));
          }
        } else {
          // Move into province (occupy if at war with controller)
          d.provinceId = nextId;
          d.path.removeAt(0);
          d.moveProgress = 0.0;
          if (areAtWar(d.countryId, nextProv.controllerId)) {
            _occupyProvince(nextProv, d.countryId);
          }
        }
      }
    }
  }

  void _occupyProvince(Province prov, String conquerorId) {
    final prevController = prov.controllerId;
    prov.controllerId = conquerorId;
    mapRenderVersion++;
    final rel = getRelation(conquerorId, prevController);
    rel.addWarscoreFor(conquerorId, prov.victoryPoints.clamp(1, 15));
    // Also add warscore against owner if different
    if (prov.ownerId != prevController && areAtWar(conquerorId, prov.ownerId)) {
      getRelation(conquerorId, prov.ownerId).addWarscoreFor(conquerorId, prov.victoryPoints.clamp(1, 12));
    }
  }

  void _tickBattles() {
    final endedBattles = <Battle>[];
    final destroyedDivs = <Division>[];

    for (final b in battles) {
      final prov = provinces[b.provinceId];
      final attackers = divisions
          .where((d) =>
              d.countryId == b.attackerCountryId &&
              d.nextProvinceId == b.provinceId &&
              d.moveProgress >= 0.90)
          .toList();
      final defenders = divisions
          .where((d) => d.countryId == b.defenderCountryId && d.provinceId == b.provinceId)
          .toList();

      if (attackers.isEmpty || defenders.isEmpty) {
        endedBattles.add(b);
        continue;
      }

      final atkCountry = countries[b.attackerCountryId];
      final defCountry = countries[b.defenderCountryId];

      double atkPower = 0;
      for (final d in attackers) {
        double mult = 1.0;
        if ((d.type == UnitType.infantry || d.type == UnitType.garrison) &&
            (atkCountry?.unlockedTechs.contains(TechId.infantryWeapons) ?? false)) {
          mult *= 1.15;
        }
        if ((d.type == UnitType.armor || d.type == UnitType.motorized) &&
            (atkCountry?.unlockedTechs.contains(TechId.armoredDoctrine) ?? false)) {
          mult *= 1.20;
        }
        if (d.isLowSupply) mult *= 0.65;
        atkPower += (d.type.attack + d.type.breakthrough * 0.4) * mult * (d.hp / d.maxHp);
      }
      atkPower *= prov.terrain.attackMultiplier;
      atkPower *= (1.0 - prov.fortLevel * 0.12).clamp(0.35, 1.0);

      double defPower = 0;
      for (final d in defenders) {
        double mult = 1.0;
        if ((d.type == UnitType.infantry || d.type == UnitType.garrison) &&
            (defCountry?.unlockedTechs.contains(TechId.infantryWeapons) ?? false)) {
          mult *= 1.15;
        }
        if (defCountry?.unlockedTechs.contains(TechId.fortification) ?? false) {
          mult *= 1.15;
        }
        if (d.isLowSupply) mult *= 0.70;
        defPower += (d.type.defense + d.type.attack * 0.35) * mult * (d.hp / d.maxHp);
      }

      final total = atkPower + defPower;
      b.attackerAdvantage = total > 0 ? (atkPower / total).clamp(0.05, 0.95) : 0.5;

      // Apply daily combat damage
      final dmgToDef = (atkPower / max(1, defenders.length)) * 0.38;
      final dmgToAtk = (defPower / max(1, attackers.length)) * 0.32;

      for (final d in defenders) {
        d.org -= dmgToDef * (0.85 + _rng.nextDouble() * 0.3);
        d.hp -= dmgToDef * 0.28;
      }
      for (final d in attackers) {
        d.org -= dmgToAtk * (0.85 + _rng.nextDouble() * 0.3);
        d.hp -= dmgToAtk * 0.25;
      }

      // Remove shattered/retreating defenders
      final survivingDef = <Division>[];
      for (final d in defenders) {
        if (d.hp <= 0) {
          destroyedDivs.add(d);
        } else if (d.org <= 0) {
          final retreatTo = prov.neighbors.where((nid) => provinces[nid].controllerId == d.countryId).toList();
          if (retreatTo.isNotEmpty) {
            d.provinceId = retreatTo.first;
            d.path.clear();
            d.moveProgress = 0;
            d.org = 8.0;
          } else {
            // Encircled and destroyed!
            destroyedDivs.add(d);
          }
        } else {
          survivingDef.add(d);
        }
      }

      // Check attacker retreat
      final survivingAtk = <Division>[];
      for (final d in attackers) {
        if (d.hp <= 0) {
          destroyedDivs.add(d);
        } else if (d.org <= 0) {
          d.path.clear();
          d.moveProgress = 0;
          d.org = 8.0;
        } else {
          survivingAtk.add(d);
        }
      }

      if (survivingDef.isEmpty && survivingAtk.isNotEmpty) {
        // Attackers win the province!
        _occupyProvince(prov, b.attackerCountryId);
        for (final d in survivingAtk) {
          d.provinceId = b.provinceId;
          if (d.path.isNotEmpty && d.path.first == b.provinceId) {
            d.path.removeAt(0);
          }
          d.moveProgress = 0;
          d.experience = (d.experience + 0.05).clamp(0.0, 1.0);
        }
        getRelation(b.attackerCountryId, b.defenderCountryId).addWarscoreFor(b.attackerCountryId, 3);
        endedBattles.add(b);
      } else if (survivingAtk.isEmpty) {
        getRelation(b.attackerCountryId, b.defenderCountryId).addWarscoreFor(b.defenderCountryId, 2);
        endedBattles.add(b);
      }
    }

    for (final d in destroyedDivs) {
      divisions.remove(d);
      selectedDivisionIds.remove(d.id);
    }
    for (final b in endedBattles) {
      battles.remove(b);
    }
  }

  void _tickAI() {
    int idx = 0;
    for (final c in countries.values) {
      idx++;
      if (c.isPlayer) continue;
      if (idx % 10 != dayCount % 10) continue;
      final ctrl = controlledProvinces(c.id);
      if (ctrl.isEmpty) continue;

      // 1. Build economy/forts if rich
      if (c.constructionQueue.isEmpty && c.treasury > 520) {
        final targetProv = ctrl[_rng.nextInt(ctrl.length)];
        final bType = _rng.nextDouble() < 0.55
            ? BuildingType.civilianFactory
            : (_rng.nextDouble() < 0.6 ? BuildingType.militaryFactory : BuildingType.fort);
        queueBuildingFor(c.id, targetProv.id, bType);
      }

      // 2. Recruit divisions up to sustainable limit
      final myDivs = countryDivisions(c.id);
      final desiredDivs = (ctrl.length * 0.8 + 2).round().clamp(2, 24);
      if (c.recruitmentQueue.length < 2 && myDivs.length < desiredDivs && c.treasury > 240 && c.manpower > 1500) {
        final spawn = c.capitalProvinceId != null && provinces[c.capitalProvinceId!].controllerId == c.id
            ? c.capitalProvinceId!
            : ctrl.first.id;
        queueRecruitmentFor(c.id, spawn, _rng.nextDouble() < 0.75 ? UnitType.infantry : UnitType.artillery);
      }

      // 3. Wartime movement
      final enemies = countries.keys.where((other) => areAtWar(c.id, other)).toList();
      if (enemies.isNotEmpty) {
        final idleDivs = myDivs.where((d) => !d.isMoving).toList();
        for (final d in idleDivs) {
          final cur = provinces[d.provinceId];
          final hostileNeighbors = cur.neighbors
              .where((nid) => enemies.contains(provinces[nid].controllerId))
              .toList();
          if (hostileNeighbors.isNotEmpty) {
            final target = hostileNeighbors[_rng.nextInt(hostileNeighbors.length)];
            d.path = [target];
            d.moveProgress = 0;
          } else {
            // Move toward nearest enemy province
            final enemyProv = provinces.where((p) => enemies.contains(p.controllerId)).firstOrNull;
            if (enemyProv != null) {
              final path = findPath(d.countryId, d.provinceId, enemyProv.id);
              if (path.isNotEmpty) {
                d.path = path;
                d.moveProgress = 0;
              }
            }
          }
        }
      }
    }
  }

  // ---- Pathfinding (BFS shortest path across accessible provinces) ----
  List<int> findPath(String countryId, int startId, int targetId) {
    if (startId == targetId) return [];
    final queue = Queue<int>()..add(startId);
    final cameFrom = <int, int?>{startId: null};

    while (queue.isNotEmpty) {
      final cur = queue.removeFirst();
      if (cur == targetId) break;
      for (final next in provinces[cur].neighbors) {
        if (cameFrom.containsKey(next)) continue;
        if (next == targetId ? canEnterProvince(countryId, next) : canEnterProvince(countryId, next)) {
          cameFrom[next] = cur;
          queue.add(next);
        }
      }
    }

    if (!cameFrom.containsKey(targetId)) return [];
    final path = <int>[];
    int? curr = targetId;
    while (curr != null && curr != startId) {
      path.add(curr);
      curr = cameFrom[curr];
    }
    return path.reversed.toList();
  }

  // ---- Player & Country Actions ----
  bool queueBuilding(int provinceId, BuildingType type) =>
      queueBuildingFor(playerCountryId, provinceId, type);

  bool queueBuildingFor(String countryId, int provinceId, BuildingType type) {
    final c = countries[countryId];
    if (c == null) return false;
    final p = provinces[provinceId];
    if (p.controllerId != countryId) return false;
    if (c.treasury < type.cost) return false;
    if (type == BuildingType.fort && p.fortLevel >= 5) return false;
    if (type == BuildingType.infrastructure && p.infrastructure >= 10) return false;

    c.treasury -= type.cost;
    c.constructionQueue.add(ConstructionItem(
      id: 'bld_${_uidCounter++}',
      provinceId: provinceId,
      type: type,
      remainingDays: type.buildDays,
      totalDays: type.buildDays,
    ));
    notifyListeners();
    return true;
  }

  bool queueRecruitment(int provinceId, UnitType unitType) =>
      queueRecruitmentFor(playerCountryId, provinceId, unitType);

  bool queueRecruitmentFor(String countryId, int provinceId, UnitType unitType) {
    final c = countries[countryId];
    if (c == null) return false;
    if (provinces[provinceId].controllerId != countryId) return false;
    if (c.treasury < unitType.goldCost || c.manpower < unitType.manpowerCost) return false;

    c.treasury -= unitType.goldCost;
    c.manpower -= unitType.manpowerCost;
    const days = 12;
    c.recruitmentQueue.add(RecruitmentItem(
      id: 'rec_${_uidCounter++}',
      provinceId: provinceId,
      unitType: unitType,
      remainingDays: days,
      totalDays: days,
    ));
    notifyListeners();
    return true;
  }

  void orderSelectedDivisionsMove(int targetProvinceId) {
    for (final id in selectedDivisionIds) {
      final d = divisions.where((div) => div.id == id).firstOrNull;
      if (d == null) continue;
      final path = findPath(d.countryId, d.provinceId, targetProvinceId);
      if (path.isNotEmpty) {
        d.path = path;
        d.moveProgress = 0;
      }
    }
    notifyListeners();
  }

  bool declareWar(String targetCountryId) {
    if (targetCountryId == playerCountryId) return false;
    final rel = getRelation(playerCountryId, targetCountryId);
    if (rel.atWar) return false;
    final p = playerCountry;
    if (p == null || p.politicalPower < 15) return false;

    p.politicalPower -= 15;
    rel.atWar = true;
    rel.allied = false;
    rel.nonAggression = false;
    rel.militaryAccess = false;
    rel.opinion = (rel.opinion - 80).clamp(-100, 100);
    rel.warscoreA = 0;
    worldTension = (worldTension + 12.0).clamp(0.0, 100.0);

    _addEvent(
      'War Declared!',
      '${p.name} has declared war on ${countries[targetCountryId]?.name ?? targetCountryId}.',
      isUrgent: true,
    );
    notifyListeners();
    return true;
  }

  void makePeace(String targetCountryId, List<int> annexedProvinceIds) {
    final rel = getRelation(playerCountryId, targetCountryId);
    if (!rel.atWar) return;

    for (final pid in annexedProvinceIds) {
      final prov = provinces[pid];
      if (prov.ownerId == targetCountryId || prov.controllerId == playerCountryId) {
        prov.ownerId = playerCountryId;
        prov.controllerId = playerCountryId;
        if (!prov.isCoreOf(playerCountryId)) {
          prov.unrest = (prov.unrest + 0.45).clamp(0.0, 1.0);
        }
      }
    }
    if (annexedProvinceIds.isNotEmpty) {
      worldTension = (worldTension + annexedProvinceIds.length * 1.5).clamp(0.0, 100.0);
    }
    mapRenderVersion++;

    // Return any remaining non-annexed occupied provinces
    for (final prov in provinces) {
      if (prov.ownerId == targetCountryId && prov.controllerId == playerCountryId) {
        prov.controllerId = targetCountryId;
      } else if (prov.ownerId == playerCountryId && prov.controllerId == targetCountryId) {
        prov.controllerId = playerCountryId;
      }
    }

    rel.atWar = false;
    rel.truceUntilDay = dayCount + 180;
    rel.warscoreA = 0;
    battles.removeWhere((b) =>
        (b.attackerCountryId == playerCountryId && b.defenderCountryId == targetCountryId) ||
        (b.attackerCountryId == targetCountryId && b.defenderCountryId == playerCountryId));

    _addEvent(
      'Peace Treaty Signed',
      'Peace concluded with ${countries[targetCountryId]?.name ?? targetCountryId}. ${annexedProvinceIds.length} provinces annexed.',
    );
    notifyListeners();
  }

  bool toggleAlliance(String targetCountryId) {
    final rel = getRelation(playerCountryId, targetCountryId);
    if (rel.atWar) return false;
    if (rel.allied) {
      rel.allied = false;
      rel.opinion = (rel.opinion - 25).clamp(-100, 100);
      notifyListeners();
      return true;
    }
    if (rel.opinion >= 20) {
      rel.allied = true;
      rel.militaryAccess = true;
      _addEvent('Alliance Formed', 'Allied with ${countries[targetCountryId]?.name ?? targetCountryId}.');
      notifyListeners();
      return true;
    }
    return false;
  }

  void improveRelations(String targetCountryId) {
    final p = playerCountry;
    if (p == null || p.politicalPower < 10) return;
    p.politicalPower -= 10;
    final rel = getRelation(playerCountryId, targetCountryId);
    rel.opinion = (rel.opinion + 25).clamp(-100, 100);
    notifyListeners();
  }

  bool unlockTech(TechId tech) {
    final p = playerCountry;
    if (p == null || p.unlockedTechs.contains(tech) || p.politicalPower < tech.cost) return false;
    p.politicalPower -= tech.cost;
    p.unlockedTechs.add(tech);
    if (tech == TechId.statecraft) {
      p.stability = (p.stability + 0.10).clamp(0.0, 1.0);
    }
    _addEvent('Technology Unlocked', '${tech.label}: ${tech.description}');
    notifyListeners();
    return true;
  }

  void setTaxRate(double rate) {
    final p = playerCountry;
    if (p == null) return;
    p.taxRate = rate.clamp(0.10, 0.50);
    _recomputeEconomySnapshot();
    notifyListeners();
  }

  void setConscriptionLaw(ConscriptionLaw law) {
    final p = playerCountry;
    if (p == null || p.conscriptionLaw == law) return;
    if (p.politicalPower < 25) return;
    p.politicalPower -= 25;
    p.conscriptionLaw = law;
    _recomputeEconomySnapshot();
    notifyListeners();
  }

  bool startFocus(FocusId focus) {
    final p = playerCountry;
    if (p == null || p.activeFocus != null || p.completedFocuses.contains(focus)) return false;
    p.activeFocus = focus;
    p.focusProgressDays = 0;
    notifyListeners();
    return true;
  }

  void _applyFocusReward(Country c, FocusId focus) {
    final capId = c.capitalProvinceId ?? controlledProvinces(c.id).firstOrNull?.id;
    switch (focus) {
      case FocusId.industrialHeartland:
        if (capId != null) {
          provinces[capId].civilianFactories += 2;
        }
        c.treasury += 150;
        break;
      case FocusId.militaryAcademy:
        c.manpower += 25000;
        for (final d in countryDivisions(c.id)) {
          d.experience = (d.experience + 0.15).clamp(0.0, 1.0);
        }
        break;
      case FocusId.fortifyBorders:
        final borderProvs = ownedProvinces(c.id)
            .where((p) => p.neighbors.any((nid) => provinces[nid].ownerId != c.id))
            .take(3);
        for (final p in borderProvs) {
          p.fortLevel = (p.fortLevel + 1).clamp(0, 5);
        }
        break;
      case FocusId.warPropaganda:
        c.warSupport = (c.warSupport + 0.12).clamp(0.0, 1.0);
        c.politicalPower += 35;
        break;
      case FocusId.economicReform:
        c.stability = (c.stability + 0.08).clamp(0.0, 1.0);
        c.treasury += 300;
        break;
      case FocusId.logisticsCommand:
        if (capId != null) {
          provinces[capId].infrastructure = (provinces[capId].infrastructure + 1).clamp(1, 10);
          provinces[capId].supplyHubLevel = (provinces[capId].supplyHubLevel + 1).clamp(0, 3);
        }
        break;
    }
    if (c.isPlayer) {
      _addEvent('Focus Completed: ${focus.label}', focus.description);
    }
  }

  bool developProvince(int provinceId, String kind) {
    final c = playerCountry;
    final p = provinces[provinceId];
    if (c == null || p.ownerId != c.id || p.isOccupied) return false;
    const cost = 20.0;
    if (c.politicalPower < cost) return false;
    c.politicalPower -= cost;
    if (kind == 'tax') {
      p.taxDev++;
    } else if (kind == 'prod') {
      p.prodDev++;
    } else {
      p.manpDev++;
      p.population = (p.population * 1.04).round();
    }
    _recomputeEconomySnapshot();
    notifyListeners();
    return true;
  }

  bool assimilateProvince(int provinceId) {
    final c = playerCountry;
    final p = provinces[provinceId];
    if (c == null || p.ownerId != c.id || p.isCoreOf(c.id)) return false;
    const ppCost = 25.0;
    const goldCost = 120.0;
    if (c.politicalPower < ppCost || c.treasury < goldCost) return false;
    c.politicalPower -= ppCost;
    c.treasury -= goldCost;
    p.cores.add(c.id);
    p.unrest = 0.0;
    _recomputeEconomySnapshot();
    _addEvent('Province Integrated', '${p.name} is now a core province.');
    notifyListeners();
    return true;
  }

  void resolveEventChoice(EventChoice choice) {
    final c = playerCountry;
    if (c != null) {
      c.treasury += choice.treasuryDelta;
      c.manpower = max(0, c.manpower + choice.manpowerDelta);
      c.politicalPower = (c.politicalPower + choice.ppDelta).clamp(0.0, 999.0);
      c.stability = (c.stability + choice.stabilityDelta).clamp(0.0, 1.0);
      c.warSupport = (c.warSupport + choice.warSupportDelta).clamp(0.0, 1.0);
    }
    pendingEvent = null;
    notifyListeners();
  }

  void _triggerRandomPlayerEvent() {
    const pool = [
      InteractiveEvent(
        id: 'ev_boom',
        title: 'Industrial Boom',
        description: 'Private investors and state engineers propose expanding domestic manufacturing.',
        choices: [
          EventChoice(label: 'Subsidize Industry', effectSummary: '-150g, +25 PP, +4% Stability', treasuryDelta: -150, ppDelta: 25, stabilityDelta: 0.04),
          EventChoice(label: 'Tax the Windfall', effectSummary: '+220g, -3% Stability', treasuryDelta: 220, stabilityDelta: -0.03),
        ],
      ),
      InteractiveEvent(
        id: 'ev_academy',
        title: 'Generals Demand Reform',
        description: 'Young officers advocate modernizing tactics and expanding recruitment.',
        choices: [
          EventChoice(label: 'Embrace Reform', effectSummary: '-120g, +18,000 Manpower, +5% War Support', treasuryDelta: -120, manpowerDelta: 18000, warSupportDelta: 0.05),
          EventChoice(label: 'Maintain Tradition', effectSummary: '+20 PP, +3% Stability', ppDelta: 20, stabilityDelta: 0.03),
        ],
      ),
      InteractiveEvent(
        id: 'ev_diplomacy',
        title: 'International Trade Fair',
        description: 'Foreign envoys gather to negotiate tariffs and diplomatic prestige.',
        choices: [
          EventChoice(label: 'Host Grand Pavilion', effectSummary: '-100g, +30 PP', treasuryDelta: -100, ppDelta: 30),
          EventChoice(label: 'Focus on Domestic Trade', effectSummary: '+140g, +2% Stability', treasuryDelta: 140, stabilityDelta: 0.02),
        ],
      ),
    ];
    pendingEvent = pool[_rng.nextInt(pool.length)];
  }

  void _addEvent(String title, String description, {bool isUrgent = false}) {
    events.insert(
      0,
      GameEvent(
        id: 'ev_${_uidCounter++}',
        title: title,
        description: description,
        dateString: formattedDate,
        isUrgent: isUrgent,
      ),
    );
    if (events.length > 30) {
      events.removeLast();
    }
  }
}
