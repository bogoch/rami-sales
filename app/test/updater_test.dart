import 'package:flutter_test/flutter_test.dart';
import 'package:rami_sales/updater.dart';

const good = 'https://github.com/bogoch/rami-sales/releases/download/v0.1.42/rami-sales.apk';
const sha = 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';

Map<String, dynamic> release({String url = good, Object? digest, String tag = 'v0.1.42'}) => {
      'tag_name': tag,
      'html_url': 'https://github.com/bogoch/rami-sales/releases/tag/$tag',
      'body': 'notes',
      'assets': [
        {'name': 'rami-sales.apk', 'browser_download_url': url, if (digest != null) 'digest': digest},
      ],
    };

void main() {
  test('accepts only https release-download links of this repo', () {
    expect(isTrustedApkUrl(good), isTrue);
    expect(isTrustedApkUrl('https://GitHub.com/bogoch/rami-sales/releases/download/v0.1.42/rami-sales.apk'), isTrue);
    for (final bad in [
      'http://github.com/bogoch/rami-sales/releases/download/v0.1.42/rami-sales.apk',
      'https://github.com/evil/rami-sales/releases/download/v0.1.42/rami-sales.apk',
      'https://github.com/bogoch/rami-sales-fork/releases/download/v0.1.42/rami-sales.apk',
      'https://github.com.evil.com/bogoch/rami-sales/releases/download/v0.1.42/rami-sales.apk',
      'https://evil.com/bogoch/rami-sales/releases/download/v0.1.42/rami-sales.apk',
      'https://evil.github.com/bogoch/rami-sales/releases/download/v0.1.42/rami-sales.apk',
      'https://github.com@evil.com/bogoch/rami-sales/releases/download/v0.1.42/rami-sales.apk',
      'https://user@github.com/bogoch/rami-sales/releases/download/v0.1.42/rami-sales.apk',
      'https://github.com:8443/bogoch/rami-sales/releases/download/v0.1.42/rami-sales.apk',
      'https://github.com/bogoch/rami-sales/../other/releases/download/v0.1.42/x.apk',
      'https://github.com/bogoch/rami-sales/releases/download/../../../other/x.apk',
      'https://github.com/bogoch/rami-sales/releases/download/v0.1.42/%2e%2e/x.apk',
      'https://github.com/bogoch/rami-sales/releases/download/./x.apk',
      'https://github.com/bogoch/rami-sales/releases/download//x.apk',
      'https://github.com/bogoch/rami-sales/releases/download/v0.1.42/a/b.apk',
      'https://github.com/bogoch/rami-sales/releases/download/v0.1.42/x.apk?r=https://evil.com/x.apk',
      'https://github.com/bogoch/rami-sales/releases/download/v0.1.42/x.apk#frag',
      'https://github.com/bogoch/rami-sales/releases/download/v0.1.42/x.exe',
      'https://github.com/bogoch/rami-sales/blob/main/x.apk',
      'https:\\\\github.com\\bogoch/rami-sales/releases/download/v0.1.42/x.apk',
      'javascript:alert(1)//github.com/bogoch/rami-sales/releases/download/v/x.apk',
      '',
      'not a url',
    ]) {
      expect(isTrustedApkUrl(bad), isFalse, reason: bad);
    }
  });

  test('sha256 digest is parsed, other algorithms ignored, malformed refused', () {
    expect(sha256FromDigest('sha256:$sha'), sha);
    expect(sha256FromDigest('sha256:${sha.toUpperCase()}'), sha);
    expect(sha256FromDigest(null), isNull);
    expect(sha256FromDigest('sha512:abc'), isNull);
    expect(() => sha256FromDigest('sha256:1234'), throwsFormatException);
  });

  test('a release is offered only with a trusted link, carrying its checksum', () {
    final r = releaseFromJson(release(digest: 'sha256:$sha'), currentBuild: 41)!;
    expect(r.build, 42);
    expect(r.name, '0.1.42');
    expect(r.apkUrl, good);
    expect(r.sha256, sha);
    expect(releaseFromJson(release(), currentBuild: 41)!.sha256, isNull);
    expect(releaseFromJson(release(url: 'https://evil.com/x.apk'), currentBuild: 41), isNull);
    expect(releaseFromJson(release(digest: 'sha256:zz'), currentBuild: 41), isNull);
  });

  test('version comparison is unchanged: not newer means no update', () {
    expect(releaseFromJson(release(), currentBuild: 42), isNull);
    expect(releaseFromJson(release(), currentBuild: 50), isNull);
    expect(releaseFromJson(release(tag: 'garbage'), currentBuild: 0), isNull);
  });
}
