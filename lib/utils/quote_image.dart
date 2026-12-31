import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../models/saved_speech.dart';

/// Past this the type is too small to read on a phone, and the picture too
/// tall for some apps to accept.
const quoteImageMaxCharacters = 900;

const _width = 1080.0;
const _margin = 88.0;
const _paper = Color(0xFFF5FBF4);
const _ink = Color(0xFF171D19);
const _muted = Color(0xFF56605A);
const _accent = Color(0xFF006B3C);

/// A quotation as a PNG: the words, then who said them, where and when.
Future<Uint8List> renderQuoteImage(SavedSpeech speech) async {
  TextPainter paint(String text, double size, Color color,
          {FontWeight weight = FontWeight.w400, double height = 1.35}) =>
      TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: 'Roboto',
            fontSize: size,
            height: height,
            color: color,
            fontWeight: weight,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: _width - 2 * _margin);

  final words = speech.speechText.trim();
  final quote = paint('“$words”', words.length < 280 ? 56 : 42, _ink,
      height: 1.45);
  final where = [speech.debateTitle, speech.displayDate]
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .join(', ');
  final credit = [
    if (speech.speakerName.trim().isNotEmpty)
      paint(speech.speakerName.trim(), 40, _ink, weight: FontWeight.w700),
    if (where.isNotEmpty) paint(where, 32, _muted),
    paint('Source: Hansard, hansard.parliament.uk', 28, _muted),
  ];

  const ruleGap = 56.0;
  final creditHeight =
      credit.fold<double>(0, (sum, p) => sum + p.height + 10);
  final content = quote.height + ruleGap * 2 + creditHeight;
  // Short quotations sit in a square rather than a letterbox.
  final height = content + 2 * _margin > _width
      ? (content + 2 * _margin).ceilToDouble()
      : _width;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, _width, height),
    Paint()..color = _paper,
  );
  var y = (height - content) / 2;
  quote.paint(canvas, Offset(_margin, y));
  y += quote.height + ruleGap;
  canvas.drawRect(
    Rect.fromLTWH(_margin, y, 120, 6),
    Paint()..color = _accent,
  );
  y += ruleGap;
  for (final line in credit) {
    line.paint(canvas, Offset(_margin, y));
    y += line.height + 10;
  }

  final picture = recorder.endRecording();
  final image = await picture.toImage(_width.toInt(), height.toInt());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}
