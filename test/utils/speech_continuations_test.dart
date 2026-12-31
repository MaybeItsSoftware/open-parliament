import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/models/speech.dart';
import 'package:open_parliament/services/api_services.dart';
import 'package:open_parliament/utils/speech_normaliser.dart';

/// Trimmed items from real Hansard debates, one situation per case.
final _cases =
    jsonDecode(
          File('test/fixtures/hansard_speech_parsing.json').readAsStringSync(),
        )
        as Map<String, dynamic>;

List<Speech> _raw(String name) {
  final c = _cases[name] as Map<String, dynamic>;
  return HansardApiService().parseDebateSpeeches(
    {
      'Overview': {'ExtId': c['debateId'], 'Title': c['title']},
      'Items': c['items'],
    },
    c['debateId'] as String,
    c['title'] as String,
  );
}

List<Speech> _read(List<Speech> raw) =>
    normaliseSpeeches(raw: raw, date: '2026-01-01').speeches;

void main() {
  test('follow-on paragraphs belong to the person speaking', () {
    // Hansard splits a speech where it prints the time, and names nobody
    // after the break.
    final rows = _read(_raw('longSpeech'));
    expect(rows, hasLength(3));
    for (final row in rows.skip(1)) {
      expect(row.memberId, rows.first.memberId);
      expect(row.attributedTo, rows.first.attributedTo);
      expect(row.isContinuation, isTrue);
      expect(row.isProceduralText, isFalse);
    }
    expect(rows.first.isContinuation, isFalse);
  });

  test('a debate cached before this rule is fixed on read', () {
    final cached = [
      for (final s in _raw('longSpeech')) Speech.fromDb(s.toDb()),
    ];
    expect(_read(cached).where((s) => s.isProceduralText), isEmpty);
  });

  test('a quotation stays inside the speech that reads it out', () {
    expect(
      _read(_raw('quoteInSpeech')).where((s) => s.isProceduralText),
      isEmpty,
    );
  });

  test('an interjection does not take the floor from the speaker', () {
    final raw = _raw('longSpeech');
    final shout = Speech.fromDb({
      ...raw[0].toDb(),
      'id': 'shout',
      'member_id': null,
      'member_name': 'Hon. Members',
      'attributed_to': 'Hon. Members',
      'speech_text': 'Oh!',
    });
    final rows = _read([raw[0], shout, ...raw.skip(1)]);
    expect(rows[2].memberId, rows[0].memberId);
    expect(rows[2].isContinuation, isFalse, reason: 'needs its name again');
  });

  test('a sentence ending "withdrawn." is not a vote outcome', () {
    final row = _raw('withdrawnSentence')[1];
    expect(row.speechText, endsWith('to be withdrawn.'));
    expect(row.isEventTag, isFalse);
  });

  test('a broken-off sentence is speech, not a stage direction', () {
    for (final name in ['brokenOffSentence', 'interrupted']) {
      final row = _raw(name).single;
      expect(row.speechText, endsWith('—'));
      expect(row.isAction, isFalse, reason: name);
    }
  });

  test('a clause ending in a dash is neither an action nor speech', () {
    final row = _read(_raw('amendmentClause')).last;
    expect(row.isAction, isFalse);
    expect(row.isProceduralText, isTrue);
  });

  test('a repeated statement reads as quoted words, naming nobody', () {
    final rows = _read(_raw('quotedStatement'));
    expect(rows.skip(1).every((s) => s.isQuotedText), isTrue);
    expect(rows.skip(1).any((s) => s.hasNamedSpeaker), isFalse);
  });

  test('a notice after a speech stays a notice', () {
    final last = _read(_raw('sittingSuspended')).last;
    expect(last.speechText, 'Sitting suspended.');
    expect(last.hasNamedSpeaker, isFalse);
  });

  test('a speech does not carry over into the next debate', () {
    final raw = _raw('longSpeech');
    final other = Speech.fromDb({...raw[2].toDb(), 'debate_id': 'another'});
    expect(_read([raw[0], other]).last.isProceduralText, isTrue);
  });
}
