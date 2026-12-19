import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ui.dart';

/// Build number baked in by CI (`--dart-define=BUILD_NUMBER=<run number>`); 0 for local builds.
const int kBuildNumber = int.fromEnvironment('BUILD_NUMBER');
const String kVersionName = String.fromEnvironment('VERSION_NAME', defaultValue: 'dev');

const _latestApi = 'https://api.github.com/repos/bogoch/rami-sales/releases/latest';

class Release {
  final int build;
  final String name;
  final String apkUrl;
  final String pageUrl;
  final String notes;

  /// Lowercase hex SHA-256 of the APK, from the asset's `digest` field when GitHub provides one.
  final String? sha256;
  Release(this.build, this.name, this.apkUrl, this.pageUrl, this.notes, {this.sha256});
}

const _apkPathPrefix = '/bogoch/rami-sales/releases/download/';

/// True only for an https download link to an asset of this repo's GitHub releases:
/// `https://github.com/bogoch/rami-sales/releases/download/<tag>/<file>.apk`. Anything else (another host
/// or repo, http, credentials, ports, queries, dot segments or escapes that could reshape the path) is
/// refused, so a tampered API answer can't make the app download and install an APK from elsewhere.
bool isTrustedApkUrl(String url) {
  // Reject before parsing: Uri.parse resolves `..` and decodes escapes, which would hide path tricks.
  if (url.contains('..') || url.contains('%') || url.contains('\\') || url.contains('@')) return false;
  final u = Uri.tryParse(url);
  if (u == null) return false;
  if (u.scheme != 'https' || u.host != 'github.com' || u.userInfo.isNotEmpty) return false;
  if (u.hasPort && u.port != 443) return false;
  if (u.hasQuery || u.hasFragment) return false;
  if (!u.path.startsWith(_apkPathPrefix) || !u.path.endsWith('.apk')) return false;
  final rest = u.path.substring(_apkPathPrefix.length).split('/');
  // exactly <tag>/<file>.apk, no empty or dot segments
  return rest.length == 2 && rest.every((s) => s.isNotEmpty && s != '.');
}

final _sha256Hex = RegExp(r'^[0-9a-f]{64}$');

/// The hex SHA-256 from a release asset's `digest` field ("sha256:<hex>"); null when it is missing or uses
/// another algorithm. Throws [FormatException] for a malformed sha256 digest, so no update is offered.
String? sha256FromDigest(Object? digest) {
  if (digest is! String || !digest.startsWith('sha256:')) return null;
  final hex = digest.substring(7).toLowerCase();
  if (!_sha256Hex.hasMatch(hex)) throw const FormatException('bad sha256 digest');
  return hex;
}

/// Builds the [Release] to offer from the GitHub "latest release" JSON, or null when it isn't newer than
/// [currentBuild], has no APK, or the APK link/digest fails the checks above.
Release? releaseFromJson(Map<String, dynamic> j, {int currentBuild = kBuildNumber}) {
  final tag = (j['tag_name'] ?? '') as String; // v0.1.<build>
  final build = int.tryParse(tag.split('.').last) ?? 0;
  final assets = (j['assets'] as List? ?? []).cast<Map<String, dynamic>>();
  final apk = assets.firstWhere((a) => (a['name'] as String).endsWith('.apk'), orElse: () => {});
  if (build <= currentBuild || apk.isEmpty) return null;
  final url = apk['browser_download_url'];
  if (url is! String || !isTrustedApkUrl(url)) return null;
  final String? sha;
  try {
    sha = sha256FromDigest(apk['digest']);
  } on FormatException {
    return null;
  }
  return Release(build, tag.replaceFirst('v', ''), url, (j['html_url'] ?? '') as String, (j['body'] ?? '') as String,
      sha256: sha);
}

class Updater extends ChangeNotifier {
  Release? available;
  bool checking = false;
  String? lastError;

  bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  int _lastCheck = 0; // this run of the app only, so a cold start always checks

  /// Checks GitHub for a newer release: always on the first call after the app starts, then at most hourly
  /// (the app calls it again when it comes back to the foreground). [force] skips the hourly limit.
  ///
  /// The limit used to be 6 hours and persisted across restarts, while [available] lives only in memory:
  /// after a restart the app skipped the check and showed nothing until "check for update" was pressed.
  Future<Release?> check({bool force = false}) async {
    if (!supported || checking) return available;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force && _lastCheck != 0 && now - _lastCheck < const Duration(hours: 1).inMilliseconds) {
      return available;
    }
    _lastCheck = now;
    final prefs = await SharedPreferences.getInstance();
    checking = true;
    lastError = null;
    notifyListeners();
    try {
      final res = await http
          .get(Uri.parse(_latestApi), headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
      final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      await prefs.setInt('updateCheckedAt', now);
      available = releaseFromJson(j);
    } catch (e) {
      lastError = 'לא הצלחתי לבדוק עדכונים';
    } finally {
      checking = false;
      notifyListeners();
    }
    return available;
  }
}

/// Bottom sheet that downloads and launches the installer, with live progress.
Future<void> showUpdateSheet(BuildContext context, Release r) => showModalBottomSheet(
      context: context,
      isDismissible: true,
      showDragHandle: true,
      builder: (_) => _UpdateSheet(release: r),
    );

class _UpdateSheet extends StatefulWidget {
  final Release release;
  const _UpdateSheet({required this.release});

  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> {
  double? _progress; // null = not started
  String? _status;
  bool _failed = false;

  void _start() {
    Haptics.commit();
    setState(() {
      _progress = 0;
      _status = 'מוריד…';
      _failed = false;
    });
    try {
      OtaUpdate()
          .execute(widget.release.apkUrl, destinationFilename: 'rami-sales-${widget.release.build}.apk')
          // sha256 is parsed but not passed as sha256checksum yet: ota_update's check uses commons-codec, which can
          // clash with the copy some Android 7-9 phones ship. Turn it on after one real update on an older phone.
          .listen((e) {
        if (!mounted) return;
        setState(() {
          switch (e.status) {
            case OtaStatus.DOWNLOADING:
              _progress = (double.tryParse(e.value ?? '') ?? 0) / 100;
              _status = 'מוריד… ${e.value ?? 0}%';
            case OtaStatus.INSTALLING:
              _progress = 1;
              _status = 'פותח את ההתקנה — אשר בחלון של אנדרואיד';
            case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
              _failed = true;
              _status = 'צריך לאשר לאפליקציה להתקין עדכונים (הגדרות ← התקנת אפליקציות לא מוכרות)';
            case OtaStatus.CHECKSUM_ERROR:
              _failed = true;
              _status = 'הקובץ שהורד לא תקין, נסה שוב';
            default:
              if (e.status.toString().contains('ERROR') || e.status == OtaStatus.CANCELED) {
                _failed = true;
                _status = 'ההורדה נכשלה';
              }
          }
        });
      }, onError: (_) {
        if (mounted) {
          setState(() {
            _failed = true;
            _status = 'ההורדה נכשלה';
          });
        }
      });
    } catch (_) {
      setState(() {
        _failed = true;
        _status = 'ההורדה נכשלה';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final r = widget.release;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('גרסה חדשה ${r.name}', style: display(context, 22, weight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('הגרסה שלך: $kVersionName', style: tt.bodySmall),
        if (r.notes.trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(r.notes.trim(), maxLines: 6, overflow: TextOverflow.ellipsis),
        ],
        const SizedBox(height: 20),
        if (_progress != null && !_failed) ...[
          LinearProgressIndicator(value: _progress == 0 ? null : _progress, borderRadius: BorderRadius.circular(8)),
          const SizedBox(height: 8),
          Text(_status ?? '', style: tt.bodyMedium),
        ] else ...[
          if (_failed) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_status ?? '')),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              icon: const Icon(Icons.system_update_rounded),
              label: Text(_failed ? 'נסה שוב' : 'עדכן עכשיו'),
              onPressed: _start,
            ),
          ),
          if (_failed)
            TextButton(
              onPressed: () => launchUrl(Uri.parse(r.apkUrl), mode: LaunchMode.externalApplication),
              child: const Text('הורד דרך הדפדפן במקום'),
            ),
        ],
      ]),
    );
  }
}
