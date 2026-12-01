import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;

import '../app_info.dart';
import '../app_settings.dart';
import 'android_core.dart';
import 'announcements.dart';
import 'core_api.dart';
import 'core_controller.dart';
import 'models.dart';
import 'native_update.dart';

/// The release's APKs, one per processor type (scripts/build-android.ps1,
/// .github/workflows/build.yml); others get the universal one.
const _apkAbis = {'arm64-v8a', 'armeabi-v7a', 'x86_64'};

/// Where the Download button goes: the release's file for this copy of the
/// app, which the browser downloads at once (no page to choose from): on a
/// phone the APK for its processor; on Windows the installer for an
/// installed copy (its uninstaller is beside it) and the zip for a portable
/// one; on macOS the disk image; on Linux the archive for the processor.
Future<String> downloadUrl(
  Release release, {
  String? os,
  String? abi,
  bool? installed,
  String? platformVersion,
  bool? debInstalled,
}) async {
  final system = os ?? Platform.operatingSystem;
  if (release.downloads.isNotEmpty) {
    final String key;
    switch (system) {
      case 'android':
        final cpu = abi ?? await AndroidCore.abi().catchError((Object _) => '');
        key = release.downloads.containsKey(cpu) ? cpu : 'universal';
      case 'windows':
        final dir = File(Platform.resolvedExecutable).parent.path;
        final setup =
            installed ??
            File('$dir${Platform.pathSeparator}unins000.exe').existsSync();
        key = setup ? 'installer-x64' : 'archive-x64';
      case 'linux':
        key = (debInstalled ?? isAmirDebInstall) &&
                release.downloads.containsKey('deb-amd64')
            ? 'deb-amd64'
            : archiveKey(system, platformVersion ?? Platform.version);
      case 'macos':
        key = 'installer';
      default:
        key = archiveKey(system, platformVersion ?? Platform.version);
    }
    final asset = release.downloads[key];
    if (asset == null) {
      throw const FormatException('No download for this system');
    }
    return asset.url;
  }
  if (!release.url.contains('/releases/tag/')) return release.url;
  final String name;
  if (Platform.isAndroid) {
    final abi = await AndroidCore.abi().catchError((Object _) => '');
    name = apkName(abi);
  } else if (Platform.isWindows) {
    final dir = File(Platform.resolvedExecutable).parent.path;
    final installed = File('$dir${Platform.pathSeparator}unins000.exe');
    name = windowsName(installed: installed.existsSync());
  } else if (Platform.isMacOS) {
    name = 'macOS.dmg';
  } else if (Platform.isLinux) {
    name = linuxName(Platform.version);
  } else {
    return release.url;
  }
  return releaseFileUrl(release.url, name);
}

/// The APK's name part for processor [abi].
String apkName(String abi) =>
    'Android-${_apkAbis.contains(abi) ? abi : 'universal'}.apk';

/// The Windows file's name part: the installer, or the portable zip.
String windowsName({required bool installed}) =>
    installed ? 'Windows-Setup-x64.exe' : 'Windows-x64.zip';

/// The file `Arman-VPN-<version>-[name]` in the release whose page is
/// [releaseUrl] (".../releases/tag/v1.2.3"): its versioned name, so the
/// downloaded file says which version it is.
String releaseFileUrl(String releaseUrl, String name) {
  final tag = releaseUrl.substring(releaseUrl.lastIndexOf('/') + 1);
  final version = tag.replaceFirst(RegExp('^[vV]'), '');
  return '${releaseUrl.replaceFirst('/releases/tag/', '/releases/download/')}'
      '/Arman-VPN-$version-$name';
}

/// The APK for processor [abi] in the release whose page is [releaseUrl].
String apkUrl(String releaseUrl, String abi) =>
    releaseFileUrl(releaseUrl, apkName(abi));

/// The local proxy for GitHub requests, on networks that block GitHub: the
/// VPN's own while it runs without a proxy login; null otherwise.
String? updateProxy(CoreStatus? status) {
  final proxy = status?.proxy;
  if (status?.state.phase != Phase.running || proxy == null) return null;
  if (proxy.loginRequired) return null;
  return CoreLocator.listenUri(proxy.listen).authority;
}

/// Looks for a newer release on GitHub daily: the app looks a minute
/// after it starts, and then every hour, whether a day has passed since
/// the last look that worked. What it finds is kept in the settings, so the
/// home page shows it after a restart too. The computer also shows a
/// notification while the window is in the tray. The About page checks on
/// demand. New stable AMiR VPN releases install through verified OS packages
/// or signed desktop archives. A browser download is always available.
abstract final class Updates {
  /// How long a successful look holds.
  static const every = Duration(days: 1);

  /// The newer release, once one was found.
  static final available = ValueNotifier<Release?>(null);
  static final announcements = ValueNotifier<AnnouncementStore?>(null);

  /// The app installs a downloaded version at its start (automatic
  /// updates) and quits in a moment, so it does not connect first.
  static final installingAtStart = ValueNotifier<bool>(false);

  /// Why the app's last request to install failed, when the core could not
  /// say it in its status.
  static final failure = ValueNotifier<String?>(null);
  static final nativeBusy = ValueNotifier<bool>(false);
  static final nativeStatus = ValueNotifier<String?>(null);

  /// The notice of what the last update did was closed.
  static final resultSeen = ValueNotifier<bool>(false);

  /// Quits the app (the desktop's Quit), once an install has started.
  static Future<void> Function()? quitApp;

  /// Whether the window is in the tray: the new version starts there too.
  static bool Function() windowHidden = () => false;

  static Timer? _first;
  static Timer? _timer;
  static CoreController? _core;
  static AppSettings? _settings;

  static bool _checking = false;
  static bool _legacyUpdates = false;
  static bool _retryNative = false;
  static String? _freshVersion;
  static String? _pendingNative;
  static String? _manualArchiveVersion;
  static AppLifecycleListener? _androidLifecycle;
  static Release? _permissionPending;
  static bool _checkingPermission = false;

  @visibleForTesting
  static String? platformOverride;

  @visibleForTesting
  static Future<Release?> Function()? checkOverride;

  static String get _os => platformOverride ?? Platform.operatingSystem;

  /// The app's arguments that its next start keeps (core/internal/update
  /// AppArgs, and a copy's own --data-dir).
  static List<String> _startArgs = const [];

  /// The version the user asked to install: it installs once downloaded.
  static String? _wanted;

  /// Whether the first status since the start was looked at.
  static bool _started = false;

  /// The versions automatic updates asked to download in this run, so a
  /// failed one waits for the next start.
  static final _downloadsAsked = <String>{};

  /// Starts looking. [args] are the app's own (`--autostart`, `--hidden`,
  /// `--data-dir=`), which a new version installed at the start keeps; an
  /// install from the Update button keeps `--data-dir=`.
  static void start(
    CoreController core,
    AppSettings settings, {
    List<String> args = const [],
    bool legacyUpdatesForTesting = false,
  }) {
    if (githubRepo.isEmpty || _timer != null) return;
    _core = core;
    _settings = settings;
    _legacyUpdates = legacyUpdatesForTesting;
    if (_os == 'android') {
      _androidLifecycle = AppLifecycleListener(onResume: _resumeAndroidInstall);
    }
    announcements.value = AnnouncementStore(settings, version: appVersion);
    _startArgs = [
      for (final a in args)
        if (a == '--autostart' ||
            a == '--hidden' ||
            a == '--show' ||
            a.startsWith('--data-dir='))
          a,
    ];
    // Ignore offers cached by an older build that checked upstream.
    final cached = releaseFromJson(settings.updateDetails);
    if (cached != null &&
        isAmirDownload(cached, os: _os) &&
        newerVersion(cached.version, appVersion)) {
      available.value = cached;
    }
    core.addListener(_onStatus);
    _first = Timer(const Duration(seconds: 5), () => _due(force: true));
    _timer = Timer.periodic(const Duration(hours: 1), (_) => _due());
  }

  /// Forgets everything, for the next test.
  @visibleForTesting
  static void reset() {
    _first?.cancel();
    _timer?.cancel();
    _androidLifecycle?.dispose();
    _androidLifecycle = null;
    _permissionPending = null;
    _checkingPermission = false;
    _core?.removeListener(_onStatus);
    _first = _timer = _core = _settings = _wanted = null;
    _started = false;
    _checking = _legacyUpdates = _retryNative = false;
    _freshVersion = _pendingNative = _manualArchiveVersion = null;
    platformOverride = null;
    checkOverride = null;
    nativeBusy.value = false;
    nativeStatus.value = null;
    _startArgs = const [];
    _downloadsAsked.clear();
    available.value = null;
    announcements.value?.dispose();
    announcements.value = null;
    installingAtStart.value = false;
    failure.value = null;
    resultSeen.value = false;
    quitApp = null;
    windowHidden = () => false;
  }

  /// Follows the core's update: a version downloaded before installs at
  /// the start (automatic updates), the one the user asked for once it is
  /// downloaded, and a version found downloads by itself.
  static void _onStatus() {
    final core = _core, settings = _settings;
    final update = core?.status?.update;
    if (core == null || settings == null || update == null) return;
    final release = available.value;
    if (release?.browserDownloadOnly == true) return;
    if (!_legacyUpdates) {
      if (release == null || !_signedArchive(release)) return;
      if (update.ready &&
          update.version == release.version &&
          _wanted == release.version &&
          (settings.nativeUpdatePrompted != release.version ||
              _manualArchiveVersion == release.version)) {
        _wanted = _manualArchiveVersion = null;
        unawaited(_installSignedArchive(release.version));
      } else if (update.failed && update.version == _wanted) {
        _wanted = _manualArchiveVersion = null;
      }
      _downloadInBackground();
      return;
    }
    if (!_started) {
      _started = true;
      // Not right after an update that failed (the old version started
      // again): the next start tries again, so a lasting failure is no loop.
      final justFailed = update.last != null && !update.last!.ok;
      // A version downloaded before is not installed when a newer one has
      // been found since (the user skipped 1.0.18, and 1.0.19 is out): it
      // would only be replaced at once by a second update. The newer one
      // downloads instead, below, and installs at the next start.
      final superseded = newerVersion(settings.updateVersion, update.version);
      if (update.ready &&
          !justFailed &&
          !superseded &&
          newerVersion(update.version, appVersion)) {
        installingAtStart.value = true;
        unawaited(
          _install(update.version, _startArgs).then((ok) {
            if (!ok) installingAtStart.value = false;
          }),
        );
        return;
      }
    }
    final wanted = _wanted;
    if (wanted != null && update.version == wanted) {
      if (update.ready) {
        _wanted = null;
        unawaited(_installReady(update));
        return;
      }
      if (update.failed) _wanted = null;
    }
    _downloadInBackground();
  }

  /// With automatic updates, downloads the version found (once per run).
  static void _downloadInBackground() {
    final core = _core, settings = _settings;
    final release = available.value;
    final update = core?.status?.update;
    if (core == null || settings == null || release == null || update == null) {
      return;
    }
    if ((!_legacyUpdates && !_signedArchive(release)) ||
        release.browserDownloadOnly ||
        !newerVersion(release.version, appVersion)) {
      return;
    }
    if (!_legacyUpdates) {
      if (settings.nativeUpdatePrompted == release.version) return;
      if (update.ready && update.version == release.version) {
        if (_wanted != release.version) {
          unawaited(_installSignedArchive(release.version));
        }
        return;
      }
    }
    if (update.downloading || update.installing) return;
    if (update.ready && update.version == release.version) return;
    if (!_downloadsAsked.add(release.version)) return;
    if (!_legacyUpdates) _wanted = release.version;
    final Map<String, Object?>? source;
    try {
      source = release.installSource();
    } on FormatException catch (e) {
      failure.value = '$e';
      return;
    }
    unawaited(
      core.downloadUpdate(release.version, source: source).catchError((
        Object _,
      ) {
        // The core's status says why.
      }),
    );
  }

  /// The Update button: downloads [release] when needed, then installs it;
  /// the app closes and opens again as the new version.
  static Future<void> update(Release release) async {
    if (canInstallNative(release)) {
      await _updateNative(release, manual: true);
      return;
    }
    if (release.browserDownloadOnly ||
        (!_legacyUpdates && !_signedArchive(release, requireFresh: false))) {
      return;
    }
    final core = _core;
    if (core == null) return;
    failure.value = null;
    final current = core.status?.update;
    if (current != null &&
        current.ready &&
        current.version == release.version) {
      if (_legacyUpdates) {
        await _installReady(current);
      } else {
        await _installSignedArchive(release.version);
      }
      return;
    }
    _wanted = release.version;
    if (!_legacyUpdates) _manualArchiveVersion = release.version;
    try {
      await core.downloadUpdate(
        release.version,
        source: release.installSource(),
      );
    } on Exception catch (e) {
      _wanted = _manualArchiveVersion = null;
      failure.value = '$e';
    }
  }

  /// Installs the downloaded [update] by the core, the app closing and
  /// opening again.
  static Future<bool> _installReady(UpdateState update) =>
      _install(update.version, _restartArgs());

  /// The arguments of the next start after an install now: in the tray if
  /// the window is there, and with this copy's own data folder.
  static List<String> _restartArgs() => [
    if (windowHidden()) '--hidden',
    for (final a in _startArgs)
      if (a.startsWith('--data-dir=')) a,
  ];

  /// Asks the core to install [version], then quits the app; false when the
  /// core refused (the reason in [failure] or the core's status).
  static Future<bool> _install(String version, List<String> args) async {
    final core = _core;
    if (core == null) return false;
    try {
      await core.installUpdate(version, pid, args);
    } on Exception catch (e) {
      failure.value = '$e';
      return false;
    }
    await quitApp?.call();
    return true;
  }

  static bool _signedArchive(Release? release, {bool requireFresh = true}) =>
      release != null &&
      !release.browserDownloadOnly &&
      !isAmirDebInstall &&
      isAmirDownload(release, os: _os) &&
      newerVersion(release.version, appVersion) &&
      (!requireFresh ||
          _freshVersion == release.version ||
          _manualArchiveVersion == release.version);

  static Future<void> _installSignedArchive(String version) async {
    final settings = _settings;
    if (settings == null || installingAtStart.value) return;
    installingAtStart.value = true;
    try {
      await settings.rememberNativeUpdatePrompt(version);
      if (_settings == settings && available.value?.version == version) {
        await _install(version, _restartArgs());
      }
    } finally {
      installingAtStart.value = false;
    }
  }

  static bool canInstallNative(Release release) =>
      newerVersion(release.version, appVersion) &&
      nativeUpdateAsset(
        release,
        os: _os,
        debInstall: isAmirDebInstall,
      ) != null;

  static Future<void> _updateNative(
    Release release, {
    required bool manual,
  }) async {
    final settings = _settings;
    if (settings == null ||
        _pendingNative != null ||
        !canInstallNative(release) ||
        (!manual &&
            (_freshVersion != release.version ||
                settings.nativeUpdatePrompted == release.version))) {
      return;
    }
    final version = release.version;
    _permissionPending = null;
    _pendingNative = version;
    _retryNative = false;
    nativeBusy.value = true;
    nativeStatus.value = null;
    failure.value = null;
    var prompted = false;
    final previousPrompt = settings.nativeUpdatePrompted;
    try {
      final result = await launchNativeUpdate(
        release,
        os: _os,
        debInstall: isAmirDebInstall,
        proxy: updateProxy(_core?.status),
        beforePrompt: () async {
          if (_settings != settings || available.value?.version != version) {
            return false;
          }
          await settings.rememberNativeUpdatePrompt(version);
          prompted = true;
          return _settings == settings && available.value?.version == version;
        },
      );
      if (_settings != settings) return;
      switch (result) {
        case NativeUpdateResult.permissionRequired:
          _permissionPending = release;
          failure.value =
              'Allow AMiR VPN to install apps in Android settings, then retry.';
        case NativeUpdateResult.installerOpened:
          nativeStatus.value =
              'Android will ask you to confirm the installation if needed.';
        case NativeUpdateResult.restartRequired:
          await quitApp?.call();
      }
    } on PlatformException catch (error) {
      if (_settings != settings) return;
      if (error.code == 'deb-update-cancelled') {
        failure.value = 'Update cancelled. You can try again.';
      } else {
        failure.value = 'Could not install this update. You can try again.';
      }
      _retryNative = !prompted || error.code == 'update_download';
      if (_retryNative && prompted && previousPrompt != version) {
        await settings.rememberNativeUpdatePrompt(previousPrompt);
      }
    } on Exception {
      if (_settings == settings) {
        failure.value = 'Could not download or verify this update.';
        _retryNative = !prompted;
      }
    } on StateError {
      if (_settings == settings) {
        failure.value = 'This update is no longer available.';
      }
    } finally {
      if (_settings == settings) {
        _pendingNative = null;
        nativeBusy.value = false;
      }
    }
  }

  static Future<void> _resumeAndroidInstall() async {
    final release = _permissionPending;
    final settings = _settings;
    if (release == null ||
        settings == null ||
        _pendingNative != null ||
        _checkingPermission ||
        available.value?.version != release.version) {
      return;
    }
    _checkingPermission = true;
    try {
      if (await androidCanInstallUpdates() &&
          _settings == settings &&
          _permissionPending == release &&
          available.value?.version == release.version) {
        await _updateNative(release, manual: true);
      }
    } on PlatformException {
      // The visible Retry action remains available.
    } on MissingPluginException {
      // There is no native permission probe on this bridge.
    } finally {
      if (_settings == settings) _checkingPermission = false;
    }
  }

  static Future<void> _due({bool force = false}) async {
    final settings = _settings;
    if (settings == null || _checking) return;
    final last = settings.updateCheckedAt;
    final fromAnotherRepo =
        settings.updateVersion.isNotEmpty &&
        !isAmirDownload(releaseFromJson(settings.updateDetails), os: _os);
    if (!force && !_retryNative && !fromAnotherRepo &&
        last != null &&
        DateTime.now().difference(last) < every) {
      return;
    }
    _checking = true;
    try {
      final release = await (checkOverride?.call() ??
          checkForUpdate(
            proxy: updateProxy(_core?.status),
            onAnnouncements: receiveAnnouncements,
          ));
      if (_settings == settings) found(release);
    } on Exception {
      // No network, or GitHub not reachable: the next hour tries again.
    } finally {
      if (_settings == settings) _checking = false;
    }
  }

  /// The result of a look that worked, here or on the About page: a newer
  /// [release], or null when this version is the newest.
  static void found(
    Release? release, {
    UpdateCheck check = UpdateCheck.automatic,
    String? os,
  }) {
    final android = (os ?? _os) == 'android';
    if (release != null && !_legacyUpdates && !isAmirDownload(release, os: _os)) {
      return;
    }
    _freshVersion = release?.version;
    final previous = available.value;
    // The next scheduled check can recommend an older release than one
    // already found manually. Keep the newer download across restarts.
    if (android &&
        check == UpdateCheck.automatic &&
        previous != null &&
        newerVersion(previous.version, appVersion) &&
        (release == null || newerVersion(previous.version, release.version))) {
      release = release?.mandatory == true && !previous.mandatory
          ? releaseFromJson({...previous.toJson(), 'mandatory': true})
          : previous;
    }
    if (previous?.version != release?.version) {
      failure.value = null;
      nativeStatus.value = null;
    }
    available.value = release;
    _settings?.update(
      updateCheckedAt: android && check == UpdateCheck.manual
          ? null
          : DateTime.now(),
      updateVersion: release?.version ?? '',
      updateUrl: release?.url ?? '',
      updateDetails: release?.toJson() ?? const {},
    );
    if (release != null && canInstallNative(release)) {
      unawaited(_updateNative(release, manual: false));
    } else {
      _downloadInBackground();
    }
  }

  static void receiveAnnouncements(List<Announcement> items) =>
      announcements.value?.receive(items);
}
