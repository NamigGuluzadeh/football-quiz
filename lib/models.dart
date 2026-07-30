// Pure Dart - no Flutter imports, so the multiplayer server can reuse
// this file. Asset loading lives in data_loader.dart.
import 'dart:convert';
import 'dart:math';

/// Lowercases and strips diacritics so "Ángel Di María" matches
/// "angel di maria".
String foldName(String s) {
  const from = 'àáâãäåāăąçćčďđèéêëēĕėęěğģìíîïĩīĭįıķĺļľłñńņňòóôõöøōŏő'
      'ŕŗřśşšťţùúûüũūŭůűųýÿžźżßæœðþ';
  const to = 'aaaaaaaaacccddeeeeeeeeeggiiiiiiiiiklllln'
      'nnnooooooooorrrsssttuuuuuuuuuuyyzzzsaodt';
  final buf = StringBuffer();
  for (final rune in s.toLowerCase().runes) {
    final ch = String.fromCharCode(rune);
    final i = from.indexOf(ch);
    buf.write(i >= 0 ? to[i] : ch);
  }
  return buf.toString();
}

class Club {
  final String id;
  final String name;

  /// Wikidata sitelink count - a fame proxy used to build the Easy mode
  /// club set.
  final int popularity;

  /// Top-5-league country ("England", "Spain", ...), or null for clubs
  /// outside those leagues.
  final String? country;

  const Club({
    required this.id,
    required this.name,
    this.popularity = 0,
    this.country,
  });

  factory Club.fromJson(Map<String, dynamic> json) => Club(
        id: json['id'] as String,
        name: json['name'] as String,
        popularity: (json['pop'] as int?) ?? 0,
        country: json['country'] as String?,
      );
}

class Player {
  final String id;
  final String name;
  final String foldedName;
  final DateTime birthDate;
  final Set<String> clubIds;

  /// Wikidata sitelink count - how likely the player is to be known.
  final int popularity;

  Player({
    required this.id,
    required this.name,
    required this.birthDate,
    required this.clubIds,
    this.popularity = 0,
  }) : foldedName = foldName(name);

  factory Player.fromJson(Map<String, dynamic> json) => Player(
        id: json['id'] as String,
        name: json['name'] as String,
        birthDate: DateTime.parse(json['birthDate'] as String),
        clubIds: (json['clubs'] as List).cast<String>().toSet(),
        popularity: (json['pop'] as int?) ?? 0,
      );

  bool playedForBoth(Club a, Club b) =>
      clubIds.contains(a.id) && clubIds.contains(b.id);

  String get birthDateLabel {
    final d = birthDate;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year}';
  }
}

class ClubPair {
  final Club a;
  final Club b;

  const ClubPair(this.a, this.b);
}

class PlayerDatabase {
  final Map<String, Club> clubsById;
  final Map<String, Player> playersById;
  final List<Player> players;

  /// clubId -> ids of every player who played there.
  final Map<String, Set<String>> _playersByClub;

  /// How many players share each folded name; >1 means the UI must show
  /// birth dates to disambiguate.
  final Map<String, int> _nameCounts;

  PlayerDatabase._(this.clubsById, this.players)
      : playersById = {for (final p in players) p.id: p},
        _playersByClub = {},
        _nameCounts = {} {
    for (final p in players) {
      _nameCounts.update(p.foldedName, (n) => n + 1, ifAbsent: () => 1);
      for (final c in p.clubIds) {
        _playersByClub.putIfAbsent(c, () => {}).add(p.id);
      }
    }
  }

  static PlayerDatabase parse(String raw) {
    final json = jsonDecode(raw) as Map<String, dynamic>;
    final clubs = (json['clubs'] as List)
        .map((c) => Club.fromJson(c as Map<String, dynamic>));
    final players = (json['players'] as List)
        .map((p) => Player.fromJson(p as Map<String, dynamic>))
        .toList();
    return PlayerDatabase._({for (final c in clubs) c.id: c}, players);
  }

  Club club(String id) => clubsById[id]!;

  /// Players whose name contains [query]: prefix matches first, most
  /// famous first within each group. Diacritic- and case-insensitive.
  /// Empty query returns nothing.
  List<Player> search(String query, {int limit = 6}) {
    final q = foldName(query.trim());
    if (q.isEmpty) return const [];
    final prefix = <Player>[];
    final contains = <Player>[];
    for (final p in players) {
      if (p.foldedName.startsWith(q)) {
        prefix.add(p);
      } else if (p.foldedName.contains(q)) {
        contains.add(p);
      }
    }
    int byFame(Player x, Player y) => y.popularity.compareTo(x.popularity);
    prefix.sort(byFame);
    contains.sort(byFame);
    return [...prefix, ...contains].take(limit).toList();
  }

  /// Every player whose exact (folded) name matches [name].
  List<Player> exactMatches(String name) {
    final n = foldName(name.trim());
    if (n.isEmpty) return const [];
    return players.where((p) => p.foldedName == n).toList();
  }

  /// True when more than one player shares this exact name.
  bool isAmbiguousName(String name) => (_nameCounts[foldName(name)] ?? 0) > 1;

  List<Player> commonPlayers(Club a, Club b) {
    final setA = _playersByClub[a.id] ?? const <String>{};
    final setB = _playersByClub[b.id] ?? const <String>{};
    final (small, large) = setA.length <= setB.length ? (setA, setB) : (setB, setA);
    return [
      for (final id in small)
        if (large.contains(id)) playersById[id]!,
    ];
  }

  /// The [n] most famous clubs by Wikidata sitelink count.
  List<Club> topClubs(int n) {
    final sorted = clubsById.values.toList()
      ..sort((a, b) => b.popularity.compareTo(a.popularity));
    return sorted.take(n).toList();
  }

  /// A random pair of distinct clubs from [pool] (defaults to every club)
  /// with at least [minCommon] shared players, so every round is solvable.
  /// If the pool cannot satisfy [minCommon], the threshold is relaxed
  /// stepwise rather than failing.
  ClubPair randomPair(Random rng, {List<Club>? pool, int minCommon = 3}) {
    final clubs = pool ?? clubsById.values.toList();
    assert(clubs.length >= 2);
    for (var threshold = minCommon; threshold >= 1; threshold ~/= 2) {
      for (var attempt = 0; attempt < 500; attempt++) {
        final a = clubs[rng.nextInt(clubs.length)];
        final b = clubs[rng.nextInt(clubs.length)];
        if (a.id == b.id) continue;
        if (commonPlayers(a, b).length >= threshold) return ClubPair(a, b);
      }
    }
    throw StateError('No solvable club pair found in dataset');
  }
}
