import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Text shared to the app from another one ("שיתוף" on a WhatsApp message), waiting for the list screen, which
/// shows what is in it and clears it. Empty when what was shared has no text.
final sharedListText = ValueNotifier<String?>(null);

/// The other end is MainActivity (tool/android_share). It keeps the text until it is taken, so nothing is lost
/// when the share itself is what started the app.
const _channel = MethodChannel('rami_sales/share');

Future<void> listenForSharedText() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'shared') await _take();
  });
  await _take();
}

Future<void> _take() async {
  try {
    final text = await _channel.invokeMethod<String>('take');
    if (text != null) sharedListText.value = text;
  } catch (_) {
    // no such channel (tests, an Android folder that wasn't patched): the app works without sharing
  }
}
