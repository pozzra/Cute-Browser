import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/colors.dart';
import 'notification_service.dart';
import 'download_service.dart';

class UpdateService {
  // Repo that publishes the app (GitHub Actions builds APK + IPA on every push
  // to main). Used as a FALLBACK update source.
  static const String _githubReleaseUrl =
      "https://api.github.com/repos/pozzra/Cute-Browser/releases/latest";

  /// SharedPreferences key holding the user's self-hosted update server URL,
  /// e.g. `http://192.168.1.10:8080`. Empty/null => GitHub-only.
  static const String updateServerUrlPrefKey = "updateServerUrl";

  /// Self-hosted server app endpoints (see `server/server.js`).
  static const String serverLatestPath = "/api/updates/latest";

  static final Dio _dio = Dio(BaseOptions(
    // Bound every update check so a slow network can NEVER stall app/page open.
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 8),
    sendTimeout: const Duration(seconds: 8),
    headers: const {"User-Agent": "Flutter-Cute-Browser"},
  ));

  /// "My server first, GitHub fallback."
  static Future<void> checkAndPromptUpdate(BuildContext context, {bool silent = false}) async {
    try {
      final latest = await _fetchLatestRelease();

      if (latest == null) {
        debugPrint("No update info available.");
        return;
      }

      final downloadUrl = _downloadUrlForPlatform(latest);
      if (downloadUrl == null) {
        debugPrint("No compatible update asset found for this platform.");
        return;
      }

      final packageInfo = await PackageInfo.fromPlatform();
      final currentVersion = packageInfo.version;

      if (!context.mounted) return;

      if (_isNewerVersion(currentVersion, latest.version)) {
        _showUpdateDialog(context, latest.version, downloadUrl, latest.notes);
      } else if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("You are on the latest version! ✨")),
        );
      }
    } catch (e) {
      debugPrint("Update check failed: $e");
      if (!silent && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Could not check for updates: $e ❌")),
        );
      }
    }
  }

  /// Reads the user's self-hosted update server URL (empty => GitHub only).
  static Future<String> getUpdateServerUrl() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getString(updateServerUrlPrefKey) ?? "").trim();
    } catch (_) {
      return "";
    }
  }

  /// Persist (or clear) the self-hosted update server URL.
  static Future<void> setUpdateServerUrl(String? url) async {
    final prefs = await SharedPreferences.getInstance();
    final v = (url ?? "").trim();
    if (v.isEmpty) {
      await prefs.remove(updateServerUrlPrefKey);
    } else {
      // normalize: strip trailing slash
      await prefs.setString(updateServerUrlPrefKey, v.replaceAll(RegExp(r'/+$'), ''));
    }
  }

  /// Tries my server first, then GitHub Releases. Returns null if neither works.
  ///
  /// Crucially, a source only "wins" if it has a DOWNLOADABLE asset for THIS
  /// platform. A my-server response with no APK/IPA (or no platform URL) does
  /// NOT block the GitHub fallback — previously it returned early and users
  /// silently got no update.
  static Future<_LatestRelease?> _fetchLatestRelease() async {
    // 1) Self-hosted server.
    final serverUrl = await getUpdateServerUrl();
    if (serverUrl.isNotEmpty) {
      try {
        final res = await _dio.get("$serverUrl$serverLatestPath");
        final parsed = _parseRelease(res.data);
        if (parsed != null && _downloadUrlForPlatform(parsed) != null) {
          return parsed;
        }
        debugPrint("Update server reachable but no $_platformName asset; falling back to GitHub");
      } catch (e) {
        debugPrint("Update server check failed ($serverUrl): $e — falling back to GitHub");
      }
    }

    // 2) GitHub Releases fallback.
    try {
      final res = await _dio.get(_githubReleaseUrl);
      final parsed = _parseRelease(res.data);
      if (parsed != null && _downloadUrlForPlatform(parsed) != null) return parsed;
      // Still return whatever we got (caller re-checks asset); nothing else to try.
      return parsed;
    } catch (e) {
      debugPrint("GitHub update check failed: $e");
      return null;
    }
  }

  static String get _platformName =>
      defaultTargetPlatform == TargetPlatform.iOS ? "iOS/IPA" : "Android/APK";

  /// Normalizes BOTH my-server format AND GitHub Releases format.
  static _LatestRelease? _parseRelease(dynamic data) {
    if (data == null) return null;
    if (data is! Map) return null;

    String version = '';
    if (data['version'] != null) {
      version = data['version'].toString();
    } else if (data['tag_name'] != null) {
      version = data['tag_name'].toString();
    }
    version = version.replaceAll(RegExp(r'^v', caseSensitive: false), '').trim();
    if (version.isEmpty) return null;

    final notes = (data['notes'] ?? data['body'] ?? "New version available! ✨").toString();

    String? androidUrl = data['androidUrl']?.toString();
    String? iosUrl = data['iosUrl']?.toString();

    // GitHub-style assets list (also produced by my server).
    final assets = data['assets'];
    if (assets is List) {
      for (final a in assets) {
        if (a is! Map) continue;
        final name = (a['name'] ?? '').toString().toLowerCase();
        final dl = (a['browser_download_url'] ?? a['url'] ?? '').toString();
        if (dl.isEmpty) continue;
        if (name.endsWith('.apk')) androidUrl ??= dl;
        if (name.endsWith('.ipa')) iosUrl ??= dl;
      }
    }

    return _LatestRelease(
      version: version,
      notes: notes,
      androidUrl: androidUrl,
      iosUrl: iosUrl,
    );
  }

  static String? _downloadUrlForPlatform(_LatestRelease r) {
    if (defaultTargetPlatform == TargetPlatform.android) return r.androidUrl;
    if (defaultTargetPlatform == TargetPlatform.iOS) return r.iosUrl;
    return r.androidUrl ?? r.iosUrl;
  }

  static bool _isNewerVersion(String current, String latest) {
    List<int> currentParts = _versionParts(current);
    List<int> latestParts = _versionParts(latest);

    final len = latestParts.length > currentParts.length
        ? latestParts.length
        : currentParts.length;
    for (var i = 0; i < len; i++) {
      int l = i < latestParts.length ? latestParts[i] : 0;
      int c = i < currentParts.length ? currentParts[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }

  /// Parses "2.1.0+3", "v2.1.0", "2.1.0-beta" into [2, 1, 0] safely.
  static List<int> _versionParts(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'^v', caseSensitive: false), '')
        .split('+')
        .first
        .split('-')
        .first
        .trim();
    return cleaned.split('.').map((p) {
      final m = RegExp(r'\d+').firstMatch(p);
      return m != null ? int.parse(m.group(0)!) : 0;
    }).toList();
  }

  static void _showUpdateDialog(
    BuildContext context,
    String version,
    String url,
    String notes,
  ) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text("New Update Available! (v$version) 🚀"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "What's new:",
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(notes),
            const SizedBox(height: 16),
            const Text("Would you like to download and install it now?"),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Later", style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              _startDownload(context, url, version);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: CuteColors.primary,
            ),
            child: const Text(
              "Download & Install",
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  static Future<void> _startDownload(
    BuildContext context,
    String url,
    String version,
  ) async {
    final dio = Dio();
    final cancelToken = CancelToken();
    const int updateNotificationId = 100;
    final String fileName = "Cute Browser v$version (Update)";

    DownloadService.registerActiveDownload(
      updateNotificationId,
      cancelToken,
      fileName: fileName,
    );

    final tempDir =
        await getExternalStorageDirectory() ?? await getTemporaryDirectory();
    // Keep the correct artifact type (APK on Android, IPA on iOS) for parity.
    final ext = url.toLowerCase().endsWith('.ipa') ? 'ipa' : 'apk';
    final savePath = "${tempDir.path}/cute_browser_v$version.$ext";

    if (!context.mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        double progress = 0;
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: const Text("Downloading Update... 📥"),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LinearProgressIndicator(
                    value: progress,
                    backgroundColor: Colors.grey[200],
                    valueColor: AlwaysStoppedAnimation<Color>(
                      CuteColors.secondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text("${(progress * 100).toInt()}%"),
                ],
              ),
            );
          },
        );
      },
    );

    try {
      int lastProgress = -1;
      await dio.download(
        url,
        savePath,
        cancelToken: cancelToken,
        onReceiveProgress: (count, total) {
          if (total != -1) {
            int currentProgress = (count / total * 100).toInt();

            // Update the dialog UI if it's still showing
            // We use a workaround to pass state out of the builder
            if (currentProgress != lastProgress) {
              lastProgress = currentProgress;

              // Note: In a real app, you'd use a more robust state management
              // but for this simple service we can use late binding or a stream.
              // For now, let's just focus on the notification as requested.
              NotificationService.showDownloadProgress(
                id: 100,
                title: "Cute Browser Update",
                progress: currentProgress,
                maxProgress: 100,
              );
            }
          }
        },
      );

      NotificationService.cancel(updateNotificationId);
      DownloadService.unregisterActiveDownload(updateNotificationId);

      // Save to download history
      await DownloadService.saveToHistory(
        DownloadItem(
          fileName: "Cute Browser v$version (Update)",
          url: url,
          path: savePath,
          date: DateTime.now(),
        ),
      );

      if (!context.mounted) return;

      final result = await OpenFile.open(savePath);
      if (result.type != ResultType.done) {
        throw Exception(result.message);
      }
    } catch (e) {
      DownloadService.unregisterActiveDownload(updateNotificationId);
      if (e is DioException && e.type == DioExceptionType.cancel) {
        debugPrint("Update download cancelled by user.");
        return;
      }
      if (context.mounted) {
        Navigator.pop(context); // Close download dialog
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Download failed: $e ❌")));
      }
    }
  }
}

/// Normalized latest-release info from my server OR GitHub Releases.
class _LatestRelease {
  final String version;
  final String notes;
  final String? androidUrl;
  final String? iosUrl;

  const _LatestRelease({
    required this.version,
    required this.notes,
    this.androidUrl,
    this.iosUrl,
  });
}
