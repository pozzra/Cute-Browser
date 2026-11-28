import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import '../providers/browser_provider.dart';
import '../theme/colors.dart';
import 'history_screen.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/update_service.dart';
import 'video_downloader_screen.dart';
// ignore: unused_import
import '../widgets/animated_press.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final browserProvider = Provider.of<BrowserProvider>(context);

    // Seven preset colors
    final List<Color> themeColors = [
      CuteColors.pastelPink,
      CuteColors.mintGreen,
      CuteColors.lavender,
      CuteColors.softPurple,
      Colors.blueAccent.withValues(alpha: 0.5),
      Colors.orangeAccent.withValues(alpha: 0.5),
      Colors.tealAccent.withValues(alpha: 0.5),
    ];

    return Scaffold(
      backgroundColor: CuteColors.cream,
      appBar: AppBar(
        title: Text(
          "Settings",
          style: TextStyle(color: browserProvider.adaptiveTextColor),
        ),
        backgroundColor: browserProvider.themeColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_rounded,
            color: browserProvider.adaptiveTextColor,
          ),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _buildSectionTitle(context, "Appearance"),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Theme Color",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    ...themeColors.map((color) {
                      return GestureDetector(
                        onTap: () => browserProvider.updateThemeColor(color),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: browserProvider.themeColor == color
                                ? Border.all(color: Colors.black54, width: 2)
                                : null,
                          ),
                        ),
                      );
                    }),
                    GestureDetector(
                      onTap: () {
                        showDialog(
                          context: context,
                          builder: (context) {
                            return AlertDialog(
                              title: const Text('Pick a color!'),
                              content: SingleChildScrollView(
                                child: ColorPicker(
                                  pickerColor: browserProvider.themeColor,
                                  onColorChanged: (color) {
                                    browserProvider.updateThemeColor(color);
                                  },
                                ),
                              ),
                              actions: <Widget>[
                                ElevatedButton(
                                  child: const Text('Got it'),
                                  onPressed: () {
                                    Navigator.of(context).pop();
                                  },
                                ),
                              ],
                            );
                          },
                        );
                      },
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Colors.red, Colors.blue, Colors.green],
                          ),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.grey[300]!,
                            width: 2,
                          ),
                        ),
                        child: const Icon(
                          Icons.colorize,
                          size: 20,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _buildSectionTitle(context, "Quick Link Management"),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              children: [
                ...browserProvider.shortcuts.asMap().entries.map((entry) {
                  final index = entry.key;
                  final shortcut = entry.value;
                  return ListTile(
                    leading: CircleAvatar(
                      backgroundColor: Color(
                        int.parse(shortcut.color),
                      ).withValues(alpha: 0.2),
                      child: Text(shortcut.icon),
                    ),
                    title: Text(shortcut.name),
                    subtitle: Text(
                      shortcut.url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                      onPressed: () {
                        browserProvider.removeShortcut(index);
                      },
                    ),
                  );
                }),
                const Divider(),
                ListTile(
                  leading: const Icon(
                    Icons.add_link_rounded,
                    color: CuteColors.pastelPink,
                  ),
                  title: const Text(
                    "Add New Quick Link",
                    style: TextStyle(
                      color: CuteColors.pastelPink,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  onTap: () {
                    _showAddShortcutDialog(context, browserProvider);
                  },
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(
                    Icons.restore_rounded,
                    color: Colors.grey,
                  ),
                  title: const Text("Restore Default Quick Links"),
                  onTap: () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text("Restore Defaults?"),
                        content: const Text(
                          "This will replace your custom links with the default ones. Continue?",
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text("Cancel"),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text(
                              "Restore",
                              style: TextStyle(color: Colors.red),
                            ),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true) {
                      browserProvider.restoreDefaultShortcuts();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text("Default links restored! 🌸"),
                          ),
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _buildSectionTitle(context, "General"),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(
                    Icons.history_rounded,
                    color: CuteColors.darkText,
                  ),
                  title: const Text("Browsing History"),
                  trailing: const Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 16,
                  ),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const HistoryScreen()),
                    );
                  },
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text("Block Ads"),
                  subtitle: const Text("Hide common ads on webpages"),
                  secondary: const Icon(
                    Icons.block_rounded,
                    color: CuteColors.darkText,
                  ),
                  value: browserProvider.isAdBlockEnabled,
                  activeThumbColor: browserProvider.themeColor,
                  onChanged: (value) {
                    browserProvider.toggleAdBlock(value);
                  },
                ),
                SwitchListTile(
                  title: const Text("Background Play"),
                  subtitle: const Text(
                    "Keep audio playing when screen is off (YouTube)",
                  ),
                  secondary: const Icon(
                    Icons.music_note_rounded,
                    color: CuteColors.darkText,
                  ),
                  value: browserProvider.isBackgroundPlayEnabled,
                  activeThumbColor: browserProvider.themeColor,
                  onChanged: (value) {
                    browserProvider.toggleBackgroundPlay(value);
                  },
                ),
                SwitchListTile(
                  title: const Text("Desktop Mode"),
                  subtitle: const Text("Request desktop version of websites"),
                  secondary: const Icon(
                    Icons.desktop_mac_rounded,
                    color: CuteColors.darkText,
                  ),
                  value: browserProvider.isDesktopMode,
                  activeThumbColor: browserProvider.themeColor,
                  onChanged: (value) {
                    browserProvider.toggleDesktopMode(value);
                  },
                ),
                SwitchListTile(
                  title: const Text("Safe Browsing"),
                  subtitle: const Text(
                    "Alert when a website is not safe (HTTP)",
                  ),
                  secondary: const Icon(
                    Icons.security_rounded,
                    color: CuteColors.darkText,
                  ),
                  value: browserProvider.isSafeBrowsingEnabled,
                  activeThumbColor: browserProvider.themeColor,
                  onChanged: (value) {
                    browserProvider.toggleSafeBrowsing(value);
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.video_collection_rounded,
                    color: CuteColors.darkText,
                  ),
                  title: const Text("Video Downloader"),
                  subtitle: const Text("Paste link to download videos"),
                  trailing: const Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 16,
                  ),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const VideoDownloaderScreen(),
                      ),
                    );
                  },
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(
                    Icons.star_rounded,
                    color: CuteColors.darkText,
                  ),
                  title: const Text("Favorite Web Page"),
                  subtitle: Text(
                    browserProvider.favoriteUrl.isEmpty
                        ? "None (Loads Dashboard)"
                        : browserProvider.favoriteUrl,
                  ),
                  trailing: const Icon(Icons.edit_rounded, size: 20),
                  onTap: () {
                    _showFavoriteDialog(context, browserProvider);
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.add_to_home_screen_rounded,
                    color: CuteColors.darkText,
                  ),
                  title: const Text("Set Current Page as Favorite"),
                  subtitle: const Text(
                    "Quickly set the active tab as your home",
                  ),
                  onTap: () {
                    if (browserProvider.currentUrl.isNotEmpty &&
                        browserProvider.currentUrl != "about:blank") {
                      browserProvider.updateFavoriteUrl(
                        browserProvider.currentUrl,
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text("Current page set as favorite! 💖"),
                        ),
                      );
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text("Can't favorite the home dashboard! ✨"),
                        ),
                      );
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.groups_rounded,
                    color: Colors.blueAccent,
                  ),
                  title: const Text(
                    "Join Official Office",
                    style: TextStyle(color: Colors.blueAccent),
                  ),
                  subtitle: const Text("Get the latest updates on Telegram"),
                  onTap: () async {
                    final url = Uri.parse("https://t.me/kun_amra");
                    if (await canLaunchUrl(url)) {
                      await launchUrl(
                        url,
                        mode: LaunchMode.externalApplication,
                      );
                    }
                  },
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(
                    Icons.delete_forever_rounded,
                    color: Colors.redAccent,
                  ),
                  title: const Text(
                    "Clear All Data & Reset Login",
                    style: TextStyle(color: Colors.redAccent),
                  ),
                  subtitle: const Text(
                    "Fixes Google login and clears all session data",
                  ),
                  onTap: () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text("Clear All Data?"),
                        content: const Text(
                          "This will sign you out of all websites and clear your cache. Continue?",
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text("Cancel"),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text(
                              "Clear",
                              style: TextStyle(color: Colors.red),
                            ),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true) {
                      await browserProvider.clearAllData();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text("All data cleared! ✨")),
                        );
                      }
                    }
                  },
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(
                    Icons.info_outline_rounded,
                    color: CuteColors.darkText,
                  ),
                  title: const Text("About Cute Browser"),
                  trailing: const Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 16,
                  ),
                  onTap: () => _showAboutDialog(context, browserProvider),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.dns_rounded,
                    color: CuteColors.darkText,
                  ),
                  title: const Text("Update Server"),
                  subtitle: const Text("My server first; GitHub fallback"),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
                  onTap: () => _showUpdateServerDialog(context),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.system_update_rounded,
                    color: CuteColors.darkText,
                  ),
                  title: const Text("Check for Updates"),
                  subtitle: const Text("Check if a new version is available"),
                  onTap: () {
                    UpdateService.checkAndPromptUpdate(context);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showUpdateServerDialog(BuildContext context) async {
    final current = await UpdateService.getUpdateServerUrl();
    if (!context.mounted) return;
    final controller = TextEditingController(text: current);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        title: const Text("Update Server 🛰️"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "URL of your self-hosted update server. Phones auto-update from it first, then fall back to GitHub. Leave empty for GitHub only.",
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                hintText: "http://192.168.1.10:8080",
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await UpdateService.setUpdateServerUrl(null);
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            },
            child: const Text("Clear"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            onPressed: () async {
              await UpdateService.setUpdateServerUrl(controller.text);
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("Update server saved ✨")),
                );
              }
            },
            child: const Text("Save"),
          ),
        ],
      ),
    );
  }

  void _showAddShortcutDialog(
    BuildContext context,
    BrowserProvider browserProvider,
  ) {
    final nameController = TextEditingController();
    final urlController = TextEditingController();
    final iconController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
          title: const Text("Add Quick Link ✨"),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: const InputDecoration(
                  labelText: "Name (e.g. Google)",
                  hintText: "Enter a cute name",
                ),
              ),
              TextField(
                controller: urlController,
                decoration: const InputDecoration(
                  labelText: "URL (e.g. google.com)",
                  hintText: "Enter website link",
                ),
              ),
              TextField(
                controller: iconController,
                decoration: const InputDecoration(
                  labelText: "Icon Emoji (Optional)",
                  hintText: "Leave blank for random ✨",
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancel"),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: browserProvider.themeColor,
                foregroundColor: browserProvider.adaptiveTextColor,
              ),
              onPressed: () {
                final name = nameController.text.trim();
                final url = urlController.text.trim();
                final icon = iconController.text.trim();

                if (name.isNotEmpty && url.isNotEmpty) {
                  browserProvider.addShortcut(
                    name,
                    url,
                    icon: icon.isEmpty ? null : icon,
                  );
                  Navigator.pop(context);
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text("Name and URL are required! 🎀"),
                    ),
                  );
                }
              },
              child: const Text("Add Link"),
            ),
          ],
        );
      },
    );
  }

  void _showAboutDialog(BuildContext context, BrowserProvider browserProvider) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: Image.asset(
                'assets/image/logo.png',
                width: 30,
                height: 30,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => Icon(
                  Icons.star_rounded,
                  size: 30,
                  color: browserProvider.themeColor,
                ),
              ),
            ),
            const SizedBox(width: 10),
            const Text("Cute Browser"),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 15),
            const Text(
              "Version: 2.0.0",
              style: TextStyle(color: CuteColors.lightText, fontSize: 13),
            ),
            // const SizedBox(height: 15),
            const Text("The cutest browser in the world!💖"),
            const SizedBox(height: 15),
            GestureDetector(
              onTap: () async {
                final url = Uri.parse("https://t.me/kun_amra");
                if (await canLaunchUrl(url)) {
                  await launchUrl(url, mode: LaunchMode.externalApplication);
                }
              },
              child: const Text(
                "Telegram: Admin",
                style: TextStyle(
                  color: Colors.blue,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              "© ${DateTime.now().year} by KUN AMRA",
              style: const TextStyle(fontSize: 12, color: CuteColors.lightText),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              "Close",
              style: TextStyle(color: browserProvider.themeColor),
            ),
          ),
        ],
      ),
    );
  }

  void _showFavoriteDialog(BuildContext context, BrowserProvider provider) {
    final controller = TextEditingController(text: provider.favoriteUrl);
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          title: const Text("Set Favorite Web Page"),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(
              hintText: "https://example.com",
              labelText: "URL",
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancel"),
            ),
            TextButton(
              onPressed: () {
                provider.updateFavoriteUrl(controller.text.trim());
                Navigator.pop(context);
              },
              child: const Text("Save"),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSectionTitle(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: CuteColors.darkText,
        ),
      ),
    );
  }
}
