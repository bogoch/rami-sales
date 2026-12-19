import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Reads one stored value, falling back to [fallback] when it is missing the right type or is corrupt.
/// A broken value (bad backup, old format) must never stop the app from starting; the other values load as usual.
/// Nothing is written back, so the stored value stays until the user's next change replaces it.
T loadOr<T>(String key, T fallback, T Function() read) {
  try {
    return read();
  } catch (e) {
    debugPrint('stored "$key" unreadable, using default: $e');
    return fallback;
  }
}

/// Decodes a stored JSON list, keeping the entries that parse and skipping the broken ones.
List<T> decodeListOr<T>(String key, String? raw, T Function(Map<String, dynamic> j) parse) {
  if (raw == null) return [];
  return loadOr(key, <T>[], () {
    final out = <T>[];
    for (final e in jsonDecode(raw) as List) {
      try {
        out.add(parse(e as Map<String, dynamic>));
      } catch (err) {
        debugPrint('stored "$key": skipped a broken entry: $err');
      }
    }
    return out;
  });
}
