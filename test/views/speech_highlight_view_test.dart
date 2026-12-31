import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_parliament/models/saved_speech.dart';
import 'package:open_parliament/services/saved_speeches_service.dart';
import 'package:open_parliament/utils/quote_image.dart';
import 'package:open_parliament/views/speech_highlight_view.dart';
import 'package:open_parliament/widgets/speech_actions_sheet.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _speech = SavedSpeech(
  speechId: 's1',
  date: '2026-05-25',
  displayDate: '25 May 2026',
  debateId: 'deb-1',
  debateTitle: 'Finance Bill',
  speakerName: 'Jane Smith',
  speechText: 'First point.\n\nSecond point.',
  savedAt: DateTime(2026, 5, 25),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('saves a section highlighted across two paragraphs', (
    tester,
  ) async {
    final saved = SavedSpeechesService();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: saved,
        child: MaterialApp(home: SpeechHighlightView(speech: _speech)),
      ),
    );
    final button = find.byType(FilledButton);
    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    final text = tester.state<EditableTextState>(find.byType(EditableText));
    text.userUpdateTextEditingValue(
      text.textEditingValue.copyWith(
        selection: const TextSelection(baseOffset: 6, extentOffset: 20),
      ),
      SelectionChangedCause.drag,
    );
    await tester.pump();
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.byType(SpeechActionsSheet), findsOneWidget);
    expect(find.text('Highlight a section'), findsOneWidget); // the app bar
    await tester.tap(find.text('Save in app'));
    await tester.pumpAndSettle();

    expect(saved.saved.single.speechText, '…point.\n\nSecond…');
    expect(saved.saved.single.speakerName, 'Jane Smith');
  });

  testWidgets('renders a quote as a PNG at sharing width', (tester) async {
    final png = (await tester.runAsync(() => renderQuoteImage(_speech)))!;
    expect(png.sublist(1, 4), 'PNG'.codeUnits);
    // Width from the IHDR chunk.
    expect(png.buffer.asByteData().getUint32(16), 1080);
  });
}
