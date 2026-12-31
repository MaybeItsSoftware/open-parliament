import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../models/saved_speech.dart';
import '../utils/quote_image.dart';
import '../utils/speech_share.dart';
import '../widgets/common/screen_app_bar.dart';

/// The picture as it will be sent, with one button to send it.
class QuoteImageView extends StatefulWidget {
  final SavedSpeech speech;

  const QuoteImageView({super.key, required this.speech});

  @override
  State<QuoteImageView> createState() => _QuoteImageViewState();
}

class _QuoteImageViewState extends State<QuoteImageView> {
  late final Future<Uint8List> _image = renderQuoteImage(widget.speech);

  Future<void> _share(BuildContext context, Uint8List png) async {
    final speech = widget.speech;
    // iPad requires an anchor rect for the share popover.
    final box = context.findRenderObject() as RenderBox?;
    await Share.shareXFiles(
      [XFile.fromData(png, mimeType: 'image/png', name: 'hansard-quote.png')],
      fileNameOverrides: ['hansard-quote.png'],
      // The link travels alongside, for apps that keep a caption.
      text: buildSpeechAttribution(
        speakerName: speech.speakerName,
        debateTitle: speech.debateTitle,
        displayDate: speech.displayDate,
        sourceUrl: speech.sourceUrl,
      ),
      sharePositionOrigin:
          box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const ScreenAppBar(title: 'Quote image'),
      body: FutureBuilder<Uint8List>(
        future: _image,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text("Couldn't make the image."));
          }
          final png = snapshot.data;
          if (png == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                      child: DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(
                          border: Border.all(
                            color:
                                Theme.of(context).colorScheme.outlineVariant,
                          ),
                        ),
                        child: Image.memory(
                          png,
                          semanticLabel: widget.speech.speechText,
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: Builder(
                      builder: (context) => FilledButton.icon(
                        onPressed: () => _share(context, png),
                        icon: const Icon(Icons.share_outlined),
                        label: const Text('Share image'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
