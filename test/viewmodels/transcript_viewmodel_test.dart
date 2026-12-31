import 'package:flutter_test/flutter_test.dart';

import 'package:open_parliament/viewmodels/transcript_viewmodel.dart';

import '../support/reader_fake_service.dart';

void main() {
  Future<TranscriptViewModel> load(
    ReaderFakeService service, {
    String? debate,
  }) async {
    final vm = TranscriptViewModel(
      service,
      date: '2026-12-09',
      initialDebateId: debate,
    );
    await vm.loadSpeeches();
    return vm;
  }

  group('header times', () {
    final service = ReaderFakeService(
      debates: [
        debateOf('chamber', 'House of Commons', 'Commons', 'Debate'),
        debateOf('hall', 'Cyber-security', 'Westminster Hall', 'WestHall'),
      ],
      speeches: [
        speechOf('met', 'chamber',
            text: 'The House met at half-past Eleven o’clock',
            hrsTag: 'hs_6fDate'),
        speechOf('a', 'hall', name: 'Gordon McKee', time: '09:30:00'),
      ],
    );

    test('a Westminster Hall debate does not take the chamber time', () async {
      final vm = await load(service, debate: 'hall');
      expect(vm.sittingStartTimeLabel, isNull);
      expect(vm.debateStartTimeLabel, '09:30');
    });

    test('a chamber debate keeps the chamber time', () async {
      final vm = await load(service, debate: 'chamber');
      expect(vm.sittingStartTimeLabel, '11:30');
    });

    test('one question is timed from the whole debate', () async {
      final vm = await load(
        ReaderFakeService(
          debates: [debateOf('oral', 'Oral Answers', 'Commons', 'Debate')],
          speeches: [
            speechOf('z', 'q1', root: 'oral', name: 'Z', time: '10:12:00'),
            speechOf('a', 'q1', root: 'oral', name: 'A', time: '10:18:00'),
            // A stale stamp, on the first line of the second question.
            speechOf('b', 'q2', root: 'oral', name: 'B', time: '09:30:00'),
            speechOf('c', 'q2', root: 'oral', name: 'C', time: '10:25:00'),
          ],
        ),
        debate: 'q2',
      );
      expect(vm.speeches.map((s) => s.id), ['b', 'c']);
      expect(vm.debateStartTimeLabel, isNot('09:30'));
    });
  });

  group('PMQs', () {
    final service = pmqsService();

    test('counts words by speaker, Prime Minister first, no Speaker',
        () async {
      final vm = await load(service, debate: 'oral');
      expect(vm.isPmqs, isTrue);
      expect(vm.primaryDebateTitle, "Prime Minister's Questions");
      expect(vm.pmqsStartIndex, 1);
      expect(
        [for (final s in vm.pmqsFloor) (s.name, s.words)],
        [('Andy Burnham', 4), ('Kemi Badenoch', 6), ('Ed Davey', 2)],
      );
      expect(vm.debateStartTimeLabel, '12:00');
    });

    test('an ordinary debate is not PMQs', () async {
      final vm = await load(service, debate: 'welsh');
      expect(vm.isPmqs, isFalse);
      expect(vm.pmqsFloor, isEmpty);
    });
  });
}
