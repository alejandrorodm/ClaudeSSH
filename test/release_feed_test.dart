import 'dart:convert';

import 'package:claude_ssh/core/updates/release_feed.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _release({
  required String tag,
  required String name,
  bool prerelease = false,
  String published = '2026-10-28T14:46:14Z',
  String assetUpdated = '2026-10-28T14:46:14Z',
  String body = '',
  List<String> assets = const ['claude-ssh-release.apk'],
}) => {
  'tag_name': tag,
  'name': name,
  'prerelease': prerelease,
  'draft': false,
  'published_at': published,
  'html_url': 'https://github.com/o/r/releases/tag/$tag',
  'body': body,
  'assets': [
    for (final asset in assets)
      {
        'name': asset,
        'size': 59641541,
        'updated_at': assetUpdated,
        'browser_download_url':
            'https://github.com/o/r/releases/download/$tag/$asset',
      },
  ],
};

void main() {
  group('parseReleases', () {
    test('splits the rolling main build from versioned releases', () {
      final feed = parseReleases(
        jsonEncode([
          _release(tag: 'v1.0.2', name: 'v1.0.2', body: 'Fixes'),
          _release(
            tag: 'latest-build',
            name: 'Latest build (0a58b4d60208d0251ad7ebd0e10c1634887ea3f3)',
            prerelease: true,
            published: '2026-10-28T10:45:59Z',
            assetUpdated: '2026-10-28T15:02:30Z',
          ),
          _release(tag: 'v1.0.1', name: 'v1.0.1'),
        ]),
      );

      final build = feed.latestBuild!;
      expect(build.isRollingBuild, isTrue);
      expect(build.commit, '0a58b4d60208d0251ad7ebd0e10c1634887ea3f3');
      expect(build.shortCommit, '0a58b4d');
      // The rolling release keeps its first publish date; the APK's upload
      // time is when this build actually happened.
      expect(build.builtAt, DateTime.utc(2026, 10, 28, 15, 2, 30));
      expect(
        build.apkUrl.toString(),
        'https://github.com/o/r/releases/download/latest-build/'
        'claude-ssh-release.apk',
      );
      expect(build.apkSize, 59641541);

      final release = feed.latestRelease!;
      expect(release.tag, 'v1.0.2');
      expect(release.version, '1.0.2');
      expect(release.notes, 'Fixes');
      expect(release.isRollingBuild, isFalse);
    });

    test('skips releases without an APK and drafts', () {
      final draft = _release(tag: 'v9.0.0', name: 'v9.0.0')..['draft'] = true;
      final feed = parseReleases(
        jsonEncode([
          draft,
          _release(tag: 'v2.0.0', name: 'v2.0.0', assets: const ['notes.txt']),
          _release(tag: 'v1.0.0', name: 'v1.0.0'),
        ]),
      );

      expect(feed.latestRelease!.tag, 'v1.0.0');
      expect(feed.latestBuild, isNull);
    });

    test('picks the highest version, not the first listed', () {
      final feed = parseReleases(
        jsonEncode([
          _release(tag: 'v1.0.9', name: 'v1.0.9'),
          _release(tag: 'v1.0.10', name: 'v1.0.10'),
        ]),
      );

      expect(feed.latestRelease!.tag, 'v1.0.10');
    });
  });

  group('plainNotes', () {
    test("turns GitHub's generated notes into plain bullet lines", () {
      const body =
          "## What's Changed\r\n"
          '* fix(workspace): drive scroll from raw deltas by @someone in '
          'https://github.com/o/r/pull/4\r\n'
          '- feat(settings): show the **app** version by @someone in '
          'https://github.com/o/r/pull/3\r\n'
          '\r\n'
          '**Full Changelog**: https://github.com/o/r/compare/v1.0.1...v1.0.2';

      expect(
        plainNotes(body),
        '• fix(workspace): drive scroll from raw deltas\n'
        '• feat(settings): show the app version',
      );
    });

    test('keeps hand-written prose as it is', () {
      expect(plainNotes('Faster reconnects.'), 'Faster reconnects.');
    });
  });

  group('isNewerVersion', () {
    test('compares numerically, part by part', () {
      expect(isNewerVersion('1.0.10', than: '1.0.9'), isTrue);
      expect(isNewerVersion('1.1.0', than: '1.0.9'), isTrue);
      expect(isNewerVersion('1.0.2', than: '1.0.2'), isFalse);
      expect(isNewerVersion('1.0.1', than: '1.0.2'), isFalse);
      expect(isNewerVersion('2.0', than: '1.9.9'), isTrue);
    });
  });

  group('InstalledBuild.statusOf', () {
    const installed = InstalledBuild(version: '1.0.2', commit: '0a58b4d6');

    AppRelease build(String commit) => parseReleases(
      jsonEncode([
        _release(
          tag: 'latest-build',
          name: 'Latest build ($commit)',
          prerelease: true,
        ),
      ]),
    ).latestBuild!;

    AppRelease release(String tag) =>
        parseReleases(jsonEncode([_release(tag: tag, name: tag)]))
            .latestRelease!;

    test('the main build is installed when the commits match', () {
      expect(
        installed.statusOf(build('0a58b4d60208d0251ad7ebd0e10c1634887ea3f3')),
        UpdateStatus.installed,
      );
    });

    test('a main build from another commit is available', () {
      expect(
        installed.statusOf(build('b93a049aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa')),
        UpdateStatus.available,
      );
    });

    test('a build without a stamped commit cannot tell', () {
      const local = InstalledBuild(version: '1.0.2', commit: '');
      expect(
        local.statusOf(build('0a58b4d60208d0251ad7ebd0e10c1634887ea3f3')),
        UpdateStatus.unknown,
      );
    });

    test('versioned releases compare by version', () {
      expect(installed.statusOf(release('v1.0.3')), UpdateStatus.available);
      expect(installed.statusOf(release('v1.0.2')), UpdateStatus.installed);
      expect(installed.statusOf(release('v1.0.1')), UpdateStatus.older);
    });
  });
}
