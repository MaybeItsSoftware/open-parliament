import 'package:flutter/material.dart';
import '../models/member.dart';
import '../services/parliamentary_data_service.dart';
import '../utils/party_colors.dart' as party_util;

enum HouseType { commons, lords }

/// Which part of the chamber a seat belongs to.
enum Bench { chair, government, opposition, crossbench }

class SeatingSeat {
  final Member member;
  final Bench bench;

  /// Canonical party token, used to highlight a party.
  final String party;
  final Color color;

  const SeatingSeat({
    required this.member,
    required this.bench,
    required this.party,
    required this.color,
  });
}

class PartyBreakdown {
  /// Canonical party token; empty for the "Others" tally.
  final String party;
  final String label;
  final int count;
  final Color color;

  const PartyBreakdown({
    this.party = '',
    required this.label,
    required this.count,
    required this.color,
  });
}

class HouseSeatingViewModel extends ChangeNotifier {
  final ParliamentaryDataService _service;

  bool _isLoading = false;
  String? _error;
  HouseType _house = HouseType.commons;
  final Map<HouseType, List<SeatingSeat>> _seatsByHouse = {};
  final Map<HouseType, List<PartyBreakdown>> _breakdownsByHouse = {};

  HouseSeatingViewModel(this._service);

  bool get isLoading => _isLoading;
  String? get error => _error;
  HouseType get house => _house;

  /// Every member of [house], each party together, the largest first.
  List<SeatingSeat> get seats => _seatsByHouse[_house] ?? const [];
  List<PartyBreakdown> get breakdown => _breakdownsByHouse[_house] ?? const [];
  int get totalMembers => seats.length;

  List<SeatingSeat> bench(Bench bench) => [
    for (final seat in seats)
      if (seat.bench == bench) seat,
  ];

  /// The three largest parties, then everyone else as "Others".
  List<PartyBreakdown> get tallies {
    final named =
        breakdown.where((p) => p.party != 'speaker').take(3).toList();
    final rest =
        totalMembers - named.fold<int>(0, (sum, party) => sum + party.count);
    return [
      ...named,
      if (rest > 0)
        PartyBreakdown(
          label: 'Others',
          count: rest,
          color: const Color(0xFF909090),
        ),
    ];
  }

  /// Whether [seat] is counted in [tally].
  bool counts(PartyBreakdown tally, SeatingSeat seat) =>
      tally.party.isNotEmpty
          ? seat.party == tally.party
          : !tallies.any((t) => t.party == seat.party);

  Future<void> load(HouseType house) async {
    _house = house;
    if (_seatsByHouse.containsKey(house)) {
      _error = null;
      notifyListeners();
      return;
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final members = await _service.getMembers();
      final groups = _groupByParty([
        for (final m in members)
          if (_matchesHouse(m, house)) m,
      ]);

      _seatsByHouse[house] = [
        for (final group in groups)
          for (final member in group.members)
            SeatingSeat(
              member: member,
              bench: _benchFor(group.token, house),
              party: group.token,
              color: group.color,
            ),
      ];
      _breakdownsByHouse[house] = [
        for (final group in groups)
          PartyBreakdown(
            party: group.token,
            label: group.label,
            count: group.members.length,
            color: group.color,
          ),
      ];
    } catch (e) {
      _error = e.toString();
    }

    _isLoading = false;
    notifyListeners();
  }

  Future<void> refresh() async {
    _seatsByHouse.clear();
    _breakdownsByHouse.clear();
    await load(_house);
  }

  Bench _benchFor(String party, HouseType house) {
    if (party == 'speaker') return Bench.chair;
    if (party == 'labour') return Bench.government;
    if (house == HouseType.lords && party == 'crossbench') {
      return Bench.crossbench;
    }
    return Bench.opposition;
  }

  bool _matchesHouse(Member member, HouseType house) {
    return house == HouseType.commons
        ? member.constituency.isNotEmpty
        : member.constituency.isEmpty;
  }

  List<_PartyGroup> _groupByParty(List<Member> members) {
    final groups = <String, _PartyGroup>{};
    for (final member in members) {
      final label = _partyLabel(member);
      final token =
          party_util.canonicalPartyToken(_partyKey(member)) ??
          label.toLowerCase();
      final color = party_util.partyColor(token);
      final group = groups.putIfAbsent(
        token,
        () => _PartyGroup(token, label, color),
      );
      group.members.add(member);
    }

    final list = groups.values.toList();
    list.sort((a, b) {
      final count = b.members.length.compareTo(a.members.length);
      if (count != 0) return count;
      return a.label.compareTo(b.label);
    });

    for (final group in list) {
      group.members.sort((a, b) => a.name.compareTo(b.name));
    }
    return list;
  }

  String _partyKey(Member member) {
    if (member.partyAbbreviation.isNotEmpty) return member.partyAbbreviation;
    if (member.party.isNotEmpty) return member.party;
    return 'Independent';
  }

  String _partyLabel(Member member) {
    if (member.party.isNotEmpty) return member.party;
    if (member.partyAbbreviation.isNotEmpty) return member.partyAbbreviation;
    return 'Independent';
  }
}

class _PartyGroup {
  final String token;
  final String label;
  final Color color;
  final List<Member> members = [];

  _PartyGroup(this.token, this.label, this.color);
}
