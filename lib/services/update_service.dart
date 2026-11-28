import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import '../theme/colors.dart';
import 'notification_service.dart';
import 'download_service.dart';

class UpdateService {
  // Repo that publishes the app (GitHub Actions builds APK + IPA on every push
  // to main). App auto-update reads the latest GitHub Release from here.
  static const String _githubReleaseUrl =
      "https://api.github.com/repos/pozzra/Cute-Browser/releases/latest";

  static Future<void> checkAndPromptUpdate(BuildContext context, {bool silent = false}) async {
    try {
      // Bound the update check so a slow network can NEVER stall app/page open.
      final dio = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 8),
        sendTimeout: const Duration(seconds: 8),
      ));
      // Added User-Agent for GitHub API
      final response = await dio.get(
        _githubReleaseUrl,
        options: Options(headers: {"User-Agent": "Flutter-Cute-Browser"}),
      );

      if (response.statusCode == 200) {
        final data = response.data;
        final latestTag = data['tag_name'] as String;
        final latestVersion = latestTag.replaceAll('v', '');
        final releaseNotes = data['body'] as String? ?? "New version available! ✨";
        final assets = data['assets'] as List<dynamic>;

        // Find the right download URL for the current platform
        String? downloadUrl;
        if (defaultTargetPlatform == TargetPlatform.android) {
          downloadUrl = assets
              .firstWhere(
                (a) => (a['name'] as String).endsWith('.apk'),
                orElse: () => null,
              )?['browser_download_url'];
        } else if (defaultTargetPlatform == TargetPlatform.iOS) {
           downloadUrl = assets
              .firstWhere(
                (a) => (a['name'] as String).endsWith('.ipa'),
                orElse: () => null,
              )?['browser_download_url'];
        }

        if (downloadUrl == null) {
          debugPrint("No compatible update asset found for this platform.");
          return;
        }

        final packageInfo = await PackageInfo.fromPlatform();
        final currentVersion = packageInfo.version;

        if (!context.mounted) return;

        if (_isNewerVersion(currentVersion, latestVersion)) {
          _showUpdateDialog(context, latestVersion, downloadUrl, releaseNotes);
        } else if (!silent) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("You are on the latest version! ✨")),
          );
        }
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
    final savePath = "${tempDir.path}/cute_browser_v$version.apk";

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
