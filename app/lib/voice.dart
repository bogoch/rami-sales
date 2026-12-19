import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'ui.dart';

final _speech = SpeechToText();

/// Listens for one phrase in Hebrew and returns it (null if cancelled or nothing was heard).
/// Uses the phone's own speech recognizer, so there is no cost and no account.
Future<String?> listenOnce(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  String? err;
  final ok = await _speech.initialize().catchError((_) => false);
  _speech.errorListener = (e) => err = e.errorMsg; // initialize() keeps the first listener after the first call
  if (!ok) {
    messenger.showSnackBar(const SnackBar(
      content: Text('אין גישה למיקרופון או לזיהוי דיבור. אפשר לאשר את המיקרופון בהגדרות הטלפון.'),
    ));
    return null;
  }
  if (!context.mounted) return null;
  Haptics.select();
  final text = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (_) => const _ListenSheet(),
  );
  if (_speech.isListening) await _speech.cancel();
  if (err != null && (text == null || text.isEmpty)) {
    messenger.showSnackBar(const SnackBar(content: Text('לא שמעתי. נסה שוב, קרוב יותר לטלפון.')));
  }
  final t = text?.trim();
  return t == null || t.isEmpty ? null : t;
}

class _ListenSheet extends StatefulWidget {
  const _ListenSheet();

  @override
  State<_ListenSheet> createState() => _ListenSheetState();
}

class _ListenSheetState extends State<_ListenSheet> {
  String _words = '';
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _speech.statusListener = (s) {
      if (s == SpeechToText.doneStatus) _finish();
    };
    _speech.listen(
      onResult: _onResult,
      listenOptions: SpeechListenOptions(
        localeId: 'he_IL',
        partialResults: true,
        cancelOnError: true,
        listenFor: const Duration(seconds: 20),
        pauseFor: const Duration(seconds: 3),
      ),
    );
  }

  void _onResult(SpeechRecognitionResult r) {
    if (!mounted) return;
    setState(() => _words = r.recognizedWords);
    if (r.finalResult) _finish();
  }

  void _finish() {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(_words);
  }

  @override
  void dispose() {
    _speech.statusListener = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.mic_rounded, size: 44, color: cs.primary),
          const SizedBox(height: 12),
          Text(
            _words.isEmpty ? 'מקשיב… אמור מה לחפש' : _words,
            textAlign: TextAlign.center,
            style: _words.isEmpty ? tt.bodyLarge?.copyWith(color: cs.onSurfaceVariant) : display(context, 22),
          ),
          const SizedBox(height: 20),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            TextButton(
              onPressed: () {
                _closed = true;
                Navigator.of(context).pop();
              },
              child: const Text('ביטול'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _words.isEmpty
                  ? null
                  : () {
                      _speech.stop();
                      _finish();
                    },
              child: const Text('סיימתי'),
            ),
          ]),
        ]),
      ),
    );
  }
}
