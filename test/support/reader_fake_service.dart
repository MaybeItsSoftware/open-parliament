import 'package:open_parliament/models/debate.dart';
import 'package:open_parliament/models/member.dart';
import 'package:open_parliament/models/speech.dart';
import 'package:open_parliament/services/parliamentary_data_service.dart';

/// Just what the transcript view-model reads to load a day.
class ReaderFakeService implements ParliamentaryDataService {
  final List<Debate> debates;
  final List<Speech> speeches;
  final List<Member> members;

  ReaderFakeService({
    required this.debates,
    required this.speeches,
    this.members = const [],
  });

  @override
  Future<List<Speech>?> getCachedSpeeches(String date) async => null;
  @override
  Future<List<Speech>> getSpeeches(String date) async => speeches;
  @override
  Future<List<Debate>> getDebatesForDate(String date) async => debates;
  @override
  Future<List<Member>> getMembers() async => members;
  @override
  Future<Member?> getMemberById(int memberId) async =>
      members.where((m) => m.id == memberId).firstOrNull;
  @override
  Future<Member?> fetchAndCacheMemberById(int id) async => null;
  @override
  Future<Map<String, int>> getSpeakerAliasMemberIds(
    Iterable<String> aliasKeys,
  ) async => {};
  @override
  Future<void> saveSpeakerAliasMemberIds(Map<String, int> aliases) async {}
  @override
  Future<int?> findBillId(String billTitle) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Debate debateOf(String id, String title, String house, String section) => Debate(
  id: id,
  title: title,
  house: house,
  section: section,
  orderIndex: 0,
);

Speech speechOf(
  String id,
  String debate, {
  String? root,
  String title = 'Debate',
  String name = '',
  String? attributedTo,
  int? memberId,
  String text = 'Words.',
  String hrsTag = '',
  String itemType = 'Contribution',
  String? time,
}) => Speech(
  id: id,
  debateId: debate,
  debateTitle: title,
  rootDebateId: root ?? debate,
  itemType: itemType,
  hrsTag: hrsTag,
  memberId: memberId,
  memberName: name,
  attributedTo: attributedTo ?? name,
  speechText: text,
  timecode: time,
  orderIndex: 0,
);

/// Welsh Questions and then PMQs, filed under one root as Hansard does.
ReaderFakeService pmqsService() {
  Speech pmqs(String id, String who, String text, {String? time}) => speechOf(
    id,
    'engagements',
    root: 'oral',
    title: 'Engagements',
    name: who.startsWith('The Prime') ? 'Andy Burnham' : who.split(' (').first,
    attributedTo: who,
    text: text,
    time: time,
  );
  return ReaderFakeService(
    debates: [
      debateOf('oral', 'Oral Answers to Questions', 'Commons', 'Debate'),
    ],
    speeches: [
      speechOf('w', 'welsh', root: 'oral', title: 'Wales', name: 'A Member'),
      pmqs('a', 'Kemi Badenoch (Con)', 'one two three', time: '12:00:00'),
      pmqs('b', 'The Prime Minister (Andy Burnham)', 'one two three four'),
      pmqs('c', 'Mr Speaker', 'Order. Let the Prime Minister answer.'),
      pmqs('d', 'Kemi Badenoch (Con)', 'four five six'),
      pmqs('e', 'Ed Davey (LD)', 'one two'),
    ],
  );
}
