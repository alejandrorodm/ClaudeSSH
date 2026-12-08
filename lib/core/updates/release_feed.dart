import 'dart:convert';
import 'dart:io';

/// Where CI publishes the APKs (see .github/workflows/release-apk.yml).
const releaseRepository = 'alejandrorodm/ClaudeSSH';

/// Tag of the pre-release CI rebuilds on every push to main.
const rollingBuildTag = 'latest-build';

const _apkSuffix = '.apk';

/// One downloadable APK published on GitHub Releases.
class AppRelease {
  const AppRelease({
    required this.tag,
    required this.name,
    required this.isRollingBuild,
    required this.builtAt,
    required this.apkUrl,
    required this.apkSize,
    required this.pageUrl,
    required this.notes,
    this.commit,
  });

  final String tag;
  final String name;

  /// True for the [rollingBuildTag] pre-release built from main.
  final bool isRollingBuild;

  /// Full commit hash the rolling build was made from, read from its title
  /// (`Latest build (<sha>)`). Null for versioned releases.
  final String? commit;

  /// When the APK was uploaded. For the rolling build this changes on every
  /// push even though the release itself keeps its first publish date.
  final DateTime builtAt;
  final Uri apkUrl;
  final int apkSize;
  final Uri pageUrl;
  final String notes;

  String? get shortCommit => commit?.substring(0, commit!.length.clamp(0, 7));

  /// "1.0.2" for a "v1.0.2" tag.
  String get version => tag.startsWith('v') ? tag.substring(1) : tag;
}

/// The two APKs worth offering: the newest main build and the newest
/// versioned release. Either may be missing.
class ReleaseFeed {
  const ReleaseFeed({this.latestBuild, this.latestRelease});

  final AppRelease? latestBuild;
  final AppRelease? latestRelease;
}

final _commitInName = RegExp(r'\(([0-9a-f]{7,40})\)');

/// Parses the GitHub "list releases" response. Drafts and releases with no
/// APK attached are ignored.
ReleaseFeed parseReleases(String body) {
  final list = jsonDecode(body) as List<dynamic>;
  AppRelease? build;
  AppRelease? release;
  for (final item in list.cast<Map<String, dynamic>>()) {
    if (item['draft'] == true) continue;
    final assets = (item['assets'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    final apk = assets
        .where((a) => (a['name'] as String).endsWith(_apkSuffix))
        .firstOrNull;
    if (apk == null) continue;

    final tag = item['tag_name'] as String;
    final name = (item['name'] as String?) ?? tag;
    final rolling = tag == rollingBuildTag;
    final parsed = AppRelease(
      tag: tag,
      name: name,
      isRollingBuild: rolling,
      commit: rolling ? _commitInName.firstMatch(name)?.group(1) : null,
      builtAt: DateTime.parse(
        (apk['updated_at'] ?? item['published_at']) as String,
      ),
      apkUrl: Uri.parse(apk['browser_download_url'] as String),
      apkSize: (apk['size'] as num?)?.toInt() ?? 0,
      pageUrl: Uri.parse(item['html_url'] as String),
      notes: plainNotes((item['body'] as String?) ?? ''),
    );

    if (rolling) {
      build ??= parsed;
    } else if (item['prerelease'] != true &&
        (release == null ||
            isNewerVersion(parsed.version, than: release.version))) {
      release = parsed;
    }
  }
  return ReleaseFeed(latestBuild: build, latestRelease: release);
}

final _attribution = RegExp(r'\s+by @\S+(\s+in\s+\S+)?\s*$');

/// GitHub's generated release notes as plain lines: headings, the "Full
/// Changelog" link and `by @user in <PR url>` tails dropped, list markers
/// turned into bullets and bold markers removed. Prose passes through.
String plainNotes(String body) {
  final lines = <String>[];
  for (final raw in body.replaceAll('\r\n', '\n').split('\n')) {
    var line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('**Full Changelog**')) continue;
    final bullet = line.startsWith('* ') || line.startsWith('- ');
    if (bullet) line = line.substring(2).replaceFirst(_attribution, '');
    line = line.replaceAll('**', '');
    lines.add(bullet ? '• $line' : line);
  }
  return lines.join('\n');
}

/// Numeric, part-by-part comparison of dotted versions ("1.0.10" > "1.0.9").
/// Anything after a "-" or "+" is ignored.
bool isNewerVersion(String candidate, {required String than}) {
  List<int> parts(String v) => v
      .split(RegExp(r'[-+]'))
      .first
      .split('.')
      .map((p) => int.tryParse(p) ?? 0)
      .toList();
  final a = parts(candidate);
  final b = parts(than);
  for (var i = 0; i < a.length || i < b.length; i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

enum UpdateStatus { installed, available, older, unknown }

/// The build running right now.
class InstalledBuild {
  const InstalledBuild({required this.version, required this.commit});

  /// Commit stamped in by tool/build_release.sh (`--dart-define=GIT_SHA`);
  /// empty for builds made any other way, e.g. `flutter run`.
  static const stampedCommit = String.fromEnvironment('GIT_SHA');

  final String version;
  final String commit;

  String? get shortCommit =>
      commit.isEmpty ? null : commit.substring(0, commit.length.clamp(0, 7));

  UpdateStatus statusOf(AppRelease release) {
    if (release.isRollingBuild) {
      final theirs = release.commit;
      if (commit.isEmpty || theirs == null) return UpdateStatus.unknown;
      // Either side may be abbreviated; a prefix match is the same commit.
      final same = theirs.startsWith(commit) || commit.startsWith(theirs);
      return same ? UpdateStatus.installed : UpdateStatus.available;
    }
    if (isNewerVersion(release.version, than: version)) {
      return UpdateStatus.available;
    }
    if (isNewerVersion(version, than: release.version)) {
      return UpdateStatus.older;
    }
    return UpdateStatus.installed;
  }
}

/// Reads the release list from the public GitHub API. No token: the
/// repository is public and one request per visit stays far below the
/// unauthenticated rate limit.
class ReleaseClient {
  ReleaseClient({HttpClient Function()? httpClient})
    : _httpClient = httpClient ?? HttpClient.new;

  final HttpClient Function() _httpClient;

  Future<ReleaseFeed> fetch() async {
    final client = _httpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.getUrl(
        Uri.https('api.github.com', '/repos/$releaseRepository/releases', {
          'per_page': '20',
        }),
      );
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
        ..set(HttpHeaders.userAgentHeader, 'claude-ssh-app');
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          response.statusCode == HttpStatus.forbidden
              ? 'GitHub rate limit reached, try again later'
              : 'GitHub answered ${response.statusCode}',
        );
      }
      return parseReleases(body);
    } finally {
      client.close();
    }
  }
}
