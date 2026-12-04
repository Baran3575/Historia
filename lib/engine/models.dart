import 'dart:ui';

enum TerrainType {
  plains,
  forest,
  hills,
  mountains,
  urban,
  desert,
  jungle,
  tundra;

  String get label {
    switch (this) {
      case TerrainType.plains:
        return 'Plains';
      case TerrainType.forest:
        return 'Forest';
      case TerrainType.hills:
        return 'Hills';
      case TerrainType.mountains:
        return 'Mountains';
      case TerrainType.urban:
        return 'Urban';
      case TerrainType.desert:
        return 'Desert';
      case TerrainType.jungle:
        return 'Jungle';
      case TerrainType.tundra:
        return 'Tundra';
    }
  }

  /// Multiplier applied to attacker damage in this terrain.
  double get attackMultiplier {
    switch (this) {
      case TerrainType.plains:
        return 1.0;
      case TerrainType.forest:
        return 0.85;
      case TerrainType.hills:
        return 0.80;
      case TerrainType.mountains:
        return 0.55;
      case TerrainType.urban:
        return 0.70;
      case TerrainType.desert:
        return 0.95;
      case TerrainType.jungle:
        return 0.72;
      case TerrainType.tundra:
        return 0.85;
    }
  }

  /// Movement speed multiplier (lower = slower).
  double get speedMultiplier {
    switch (this) {
      case TerrainType.plains:
        return 1.0;
      case TerrainType.forest:
        return 0.82;
      case TerrainType.hills:
        return 0.75;
      case TerrainType.mountains:
        return 0.50;
      case TerrainType.urban:
        return 0.90;
      case TerrainType.desert:
        return 0.75;
      case TerrainType.jungle:
        return 0.60;
      case TerrainType.tundra:
        return 0.65;
    }
  }

  double get supplyBase {
    switch (this) {
      case TerrainType.urban:
        return 40.0;
      case TerrainType.plains:
        return 26.0;
      case TerrainType.forest:
        return 20.0;
      case TerrainType.hills:
        return 18.0;
      case TerrainType.mountains:
        return 12.0;
      case TerrainType.desert:
        return 10.0;
      case TerrainType.jungle:
        return 12.0;
      case TerrainType.tundra:
        return 10.0;
    }
  }

  Color get mapColor {
    switch (this) {
      case TerrainType.plains:
        return const Color(0xFF7FA650);
      case TerrainType.forest:
        return const Color(0xFF3E6B38);
      case TerrainType.hills:
        return const Color(0xFF8C7A53);
      case TerrainType.mountains:
        return const Color(0xFF6B6560);
      case TerrainType.urban:
        return const Color(0xFF9E9E9E);
      case TerrainType.desert:
        return const Color(0xFFD4B46A);
      case TerrainType.jungle:
        return const Color(0xFF24572D);
      case TerrainType.tundra:
        return const Color(0xFF9FB0B8);
    }
  }

  static TerrainType fromString(String s) {
    return TerrainType.values.firstWhere(
      (e) => e.name == s,
      orElse: () => TerrainType.plains,
    );
  }
}

enum MapMode {
  political('Political'),
  terrain('Terrain'),
  diplomacy('Diplomacy'),
  supply('Supply'),
  development('Economy'),
  population('Population'),
  unrest('Unrest');

  final String label;
  const MapMode(this.label);
}

enum BuildingType {
  civilianFactory('Civilian Factory', 'Boosts tax & production income +18/mo', 420, 20),
  militaryFactory('Military Factory', 'Reduces division cost & speeds recruitment', 450, 22),
  infrastructure('Infrastructure', 'Boosts movement speed, supply & local dev', 260, 14),
  fort('Land Fort', 'Adds +15% defender advantage per level (max 5)', 300, 16),
  supplyHub('Supply Hub', 'Increases province & neighbor supply limit', 340, 18),
  university('University', 'Generates +0.6 Political/Research Power/mo', 380, 20);

  final String label;
  final String description;
  final double cost;
  final int buildDays;
  const BuildingType(this.label, this.description, this.cost, this.buildDays);
}

enum UnitType {
  infantry('Infantry Division', 'INF', 12, 18, 8, 50, 100, 1.0, 1000, 160, 2.2, 2.5),
  motorized('Motorized Inf.', 'MOT', 16, 17, 13, 55, 110, 1.55, 1100, 260, 3.6, 3.5),
  armor('Armored Division', 'ARM', 28, 22, 26, 60, 130, 1.45, 900, 440, 6.0, 5.0),
  artillery('Artillery Brigade', 'ART', 24, 12, 14, 38, 85, 0.85, 800, 300, 4.0, 3.2),
  mountaineer('Mountaineers', 'MTN', 15, 22, 11, 58, 105, 1.15, 1000, 220, 2.8, 2.2),
  garrison('Garrison Militia', 'GAR', 7, 15, 4, 42, 80, 0.75, 700, 90, 1.1, 1.5);

  final String label;
  final String shortCode;
  final double attack;
  final double defense;
  final double breakthrough;
  final double orgMax;
  final double hpMax;
  final double speed;
  final int manpowerCost;
  final double goldCost;
  final double upkeep;
  final double supplyUse;

  const UnitType(
    this.label,
    this.shortCode,
    this.attack,
    this.defense,
    this.breakthrough,
    this.orgMax,
    this.hpMax,
    this.speed,
    this.manpowerCost,
    this.goldCost,
    this.upkeep,
    this.supplyUse,
  );
}

enum Ideology {
  monarchy('Monarchy', Color(0xFFD4AF37)),
  democracy('Democracy', Color(0xFF3B82F6)),
  fascism('Nationalism', Color(0xFF991B1B)),
  communism('Socialism', Color(0xFFDC2626)),
  nonAligned('Non-Aligned', Color(0xFF6B7280));

  final String label;
  final Color color;
  const Ideology(this.label, this.color);
}

enum ConscriptionLaw {
  volunteer('Volunteer Only', 0.015, 1.0),
  limited('Limited Conscription', 0.030, 0.96),
  extensive('Extensive Conscription', 0.055, 0.90),
  serviceByRequirement('All Adults Serve', 0.090, 0.80);

  final String label;
  final double recruitablePopRatio;
  final double economyFactor;
  const ConscriptionLaw(this.label, this.recruitablePopRatio, this.economyFactor);
}

enum TechId {
  infantryWeapons('Infantry Weapons', '+15% Infantry & Garrison attack/defense', 80),
  armoredDoctrine('Armored Warfare', '+20% Armor & Motorized breakthrough/speed', 110),
  industrialOutput('Industrial Efficiency', '+15% Factory & Tax income', 90),
  logistics('Modern Logistics', '+25% Supply limit & +15% division speed', 85),
  fortification('Deep Defense', '+20% Fort & defensive combat bonus', 75),
  statecraft('Grand Statecraft', '+0.4 Political Power/day & +10% Stability', 70);

  final String label;
  final String description;
  final double cost;
  const TechId(this.label, this.description, this.cost);
}

enum ScenarioId {
  year1444('1444', 'Rise of Empires', 'Late medieval & early renaissance powers'),
  year1936('1936', 'Gathering Storm', 'Interwar tensions & industrial mobilization'),
  year2025('2025', 'Modern World', '21st-century multipolar geopolitics');

  final String yearLabel;
  final String title;
  final String subtitle;
  const ScenarioId(this.yearLabel, this.title, this.subtitle);
}

class Province {
  final int id;
  final String name;
  final String iso;
  final String countryName;
  final Offset center;
  final double area;
  final TerrainType terrain;
  final List<int> neighbors;
  final Set<int> seaNeighbors;
  final List<List<Offset>> rings;
  final Rect bounds;

  String ownerId;
  String controllerId;
  Set<String> cores;

  int population;
  int taxDev;
  int prodDev;
  int manpDev;

  int infrastructure;
  int fortLevel;
  int civilianFactories;
  int militaryFactories;
  int supplyHubLevel;
  int universityLevel;

  int victoryPoints;
  bool isCapital;
  double unrest; // 0.0 - 1.0

  Province({
    required this.id,
    required this.name,
    required this.iso,
    required this.countryName,
    required this.center,
    required this.area,
    required this.terrain,
    required this.neighbors,
    required this.seaNeighbors,
    required this.rings,
    required this.bounds,
    required this.ownerId,
    required this.controllerId,
    Set<String>? cores,
    required this.population,
    required this.taxDev,
    required this.prodDev,
    required this.manpDev,
    this.infrastructure = 2,
    this.fortLevel = 0,
    this.civilianFactories = 1,
    this.militaryFactories = 0,
    this.supplyHubLevel = 0,
    this.universityLevel = 0,
    this.victoryPoints = 1,
    this.isCapital = false,
    this.unrest = 0.0,
  }) : cores = cores ?? {ownerId};

  bool isCoreOf(String cid) => cores.contains(cid);

  int get totalDev => taxDev + prodDev + manpDev;

  double get supplyLimit {
    final base = terrain.supplyBase + infrastructure * 5.0 + supplyHubLevel * 18.0;
    return base + (ownerId == controllerId ? 4.0 : 0.0);
  }

  bool get isOccupied => ownerId != controllerId;

  bool containsPoint(Offset pt) {
    if (!bounds.contains(pt)) return false;
    for (final ring in rings) {
      if (_pointInPolygon(pt, ring)) return true;
    }
    return false;
  }

  static bool _pointInPolygon(Offset p, List<Offset> poly) {
    bool inside = false;
    for (int i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      final xi = poly[i].dx;
      final yi = poly[i].dy;
      final xj = poly[j].dx;
      final yj = poly[j].dy;
      final intersect = ((yi > p.dy) != (yj > p.dy)) &&
          (p.dx < (xj - xi) * (p.dy - yi) / ((yj - yi) == 0 ? 1e-9 : (yj - yi)) + xi);
      if (intersect) inside = !inside;
    }
    return inside;
  }

  factory Province.fromJson(Map<String, dynamic> json) {
    final rawCenter = (json['center'] as List).cast<num>();
    final rawRings = json['rings'] as List;
    final rings = <List<Offset>>[];
    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = double.negativeInfinity;
    double maxY = double.negativeInfinity;

    for (final r in rawRings) {
      final flat = (r as List).cast<num>();
      final pts = <Offset>[];
      for (int i = 0; i + 1 < flat.length; i += 2) {
        final x = flat[i].toDouble();
        final y = flat[i + 1].toDouble();
        pts.add(Offset(x, y));
        if (x < minX) minX = x;
        if (y < minY) minY = y;
        if (x > maxX) maxX = x;
        if (y > maxY) maxY = y;
      }
      if (pts.length >= 3) rings.add(pts);
    }

    final area = (json['area'] as num).toDouble();
    final terrain = TerrainType.fromString(json['terrain'] as String);
    final basePop = (area * (terrain == TerrainType.urban ? 9500 : 1600)).round().clamp(40000, 35000000);
    final baseDev = (area / 35.0).round().clamp(1, 7);

    final iso = json['iso'] as String;
    return Province(
      id: json['id'] as int,
      name: json['name'] as String,
      iso: iso,
      countryName: json['countryName'] as String,
      center: Offset(rawCenter[0].toDouble(), rawCenter[1].toDouble()),
      area: area,
      terrain: terrain,
      neighbors: (json['neighbors'] as List).cast<int>(),
      seaNeighbors: (json['seaNeighbors'] as List).cast<int>().toSet(),
      rings: rings,
      bounds: Rect.fromLTRB(minX, minY, maxX, maxY),
      ownerId: iso,
      controllerId: iso,
      population: basePop,
      taxDev: baseDev + (terrain == TerrainType.urban ? 4 : 0),
      prodDev: baseDev + (terrain == TerrainType.plains ? 2 : 0),
      manpDev: baseDev,
      civilianFactories: terrain == TerrainType.urban ? 3 : 1,
      militaryFactories: terrain == TerrainType.urban ? 1 : 0,
      victoryPoints: terrain == TerrainType.urban ? 10 : 1,
    );
  }
}

class ConstructionItem {
  final String id;
  final int provinceId;
  final BuildingType type;
  int remainingDays;
  final int totalDays;

  ConstructionItem({
    required this.id,
    required this.provinceId,
    required this.type,
    required this.remainingDays,
    required this.totalDays,
  });

  double get progress => 1.0 - (remainingDays / totalDays).clamp(0.0, 1.0);
}

class RecruitmentItem {
  final String id;
  final int provinceId;
  final UnitType unitType;
  int remainingDays;
  final int totalDays;

  RecruitmentItem({
    required this.id,
    required this.provinceId,
    required this.unitType,
    required this.remainingDays,
    required this.totalDays,
  });

  double get progress => 1.0 - (remainingDays / totalDays).clamp(0.0, 1.0);
}

class Country {
  final String id;
  String name;
  Color color;
  Ideology ideology;
  double treasury;
  int manpower;
  double politicalPower;
  double stability; // 0.0 - 1.0
  double warSupport; // 0.0 - 1.0
  double taxRate; // 0.1 - 0.5
  ConscriptionLaw conscriptionLaw;
  int? capitalProvinceId;
  Set<TechId> unlockedTechs;
  FocusId? activeFocus;
  int focusProgressDays;
  Set<FocusId> completedFocuses;
  List<ConstructionItem> constructionQueue;
  List<RecruitmentItem> recruitmentQueue;
  bool isPlayer;

  // Cached per-day stats for UI
  double lastDailyIncome;
  double lastDailyExpense;

  Country({
    required this.id,
    required this.name,
    required this.color,
    this.ideology = Ideology.nonAligned,
    this.treasury = 500,
    this.manpower = 50000,
    this.politicalPower = 50,
    this.stability = 0.70,
    this.warSupport = 0.45,
    this.taxRate = 0.25,
    this.conscriptionLaw = ConscriptionLaw.limited,
    this.capitalProvinceId,
    Set<TechId>? unlockedTechs,
    this.activeFocus,
    this.focusProgressDays = 0,
    Set<FocusId>? completedFocuses,
    List<ConstructionItem>? constructionQueue,
    List<RecruitmentItem>? recruitmentQueue,
    this.isPlayer = false,
    this.lastDailyIncome = 0,
    this.lastDailyExpense = 0,
  })  : unlockedTechs = unlockedTechs ?? {},
        completedFocuses = completedFocuses ?? {},
        constructionQueue = constructionQueue ?? [],
        recruitmentQueue = recruitmentQueue ?? [];
}

class Division {
  final String id;
  String name;
  final String countryId;
  final UnitType type;
  int provinceId;
  List<int> path; // Remaining province IDs to traverse
  double moveProgress; // 0.0 -> 1.0 towards path.first
  double hp;
  double maxHp;
  double org;
  double maxOrg;
  double experience; // 0.0 - 1.0
  bool isLowSupply;

  Division({
    required this.id,
    required this.name,
    required this.countryId,
    required this.type,
    required this.provinceId,
    List<int>? path,
    this.moveProgress = 0.0,
    double? hp,
    double? org,
    this.experience = 0.1,
    this.isLowSupply = false,
  })  : path = path ?? [],
        maxHp = type.hpMax,
        hp = hp ?? type.hpMax,
        maxOrg = type.orgMax,
        org = org ?? type.orgMax;

  bool get isMoving => path.isNotEmpty;
  int? get nextProvinceId => path.isNotEmpty ? path.first : null;
}

class Battle {
  final int provinceId;
  final String attackerCountryId;
  final String defenderCountryId;
  final int startedDay;
  double attackerAdvantage; // 0.0 .. 1.0 (0.5 = even)

  Battle({
    required this.provinceId,
    required this.attackerCountryId,
    required this.defenderCountryId,
    required this.startedDay,
    this.attackerAdvantage = 0.5,
  });
}

class DiplomaticRelation {
  final String countryA;
  final String countryB;
  int opinion; // -100 .. +100
  bool atWar;
  bool allied;
  bool nonAggression;
  bool militaryAccess;
  int truceUntilDay;
  int warscoreA; // -100 .. +100 (positive = A winning)

  DiplomaticRelation({
    required this.countryA,
    required this.countryB,
    this.opinion = 0,
    this.atWar = false,
    this.allied = false,
    this.nonAggression = false,
    this.militaryAccess = false,
    this.truceUntilDay = 0,
    this.warscoreA = 0,
  });

  int warscoreFor(String countryId) => countryId == countryA ? warscoreA : -warscoreA;
  void addWarscoreFor(String countryId, int delta) {
    if (countryId == countryA) {
      warscoreA = (warscoreA + delta).clamp(-100, 100);
    } else {
      warscoreA = (warscoreA - delta).clamp(-100, 100);
    }
  }
}

class GameEvent {
  final String id;
  final String title;
  final String description;
  final String dateString;
  final bool isUrgent;

  GameEvent({
    required this.id,
    required this.title,
    required this.description,
    required this.dateString,
    this.isUrgent = false,
  });
}

enum FocusId {
  industrialHeartland('Industrialize Heartland', '+2 Civilian Factories in Capital & +150g', 25),
  militaryAcademy('Military Academy', '+15% Army Experience & +25,000 Manpower', 20),
  fortifyBorders('Fortify Frontiers', '+1 Fort Level in up to 3 border provinces', 25),
  warPropaganda('War Propaganda', '+12% War Support & +35 Political Power', 15),
  economicReform('Monetary & Tax Reform', '+8% Stability & +300 Treasury', 22),
  logisticsCommand('Logistics Command', '+1 Infrastructure in Capital & +1 Supply Hub', 24);

  final String label;
  final String description;
  final int durationDays;
  const FocusId(this.label, this.description, this.durationDays);
}

class EventChoice {
  final String label;
  final String effectSummary;
  final double treasuryDelta;
  final int manpowerDelta;
  final double ppDelta;
  final double stabilityDelta;
  final double warSupportDelta;

  const EventChoice({
    required this.label,
    required this.effectSummary,
    this.treasuryDelta = 0,
    this.manpowerDelta = 0,
    this.ppDelta = 0,
    this.stabilityDelta = 0,
    this.warSupportDelta = 0,
  });
}

class InteractiveEvent {
  final String id;
  final String title;
  final String description;
  final List<EventChoice> choices;

  const InteractiveEvent({
    required this.id,
    required this.title,
    required this.description,
    required this.choices,
  });
}
