import 'dart:ui' show AppLifecycleState;

import 'package:arman_vpn/app_info.dart';
import 'package:arman_vpn/app_settings.dart';
import 'package:arman_vpn/core/core_controller.dart';
import 'package:arman_vpn/core/native_update.dart';
import 'package:arman_vpn/core/updates.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('app/android');
const _version = '9.9.9';
const _release = 'https://github.com/Amir3M/POL/releases';
const _digest =
    'f36b01b24d3301f3a5f2d44433d01d17ad46ba4d7fa6b1192fe58ad69dd9be82';
const _apk = 'amir-vpn-android.apk';
const _deb = 'amir-vpn-linux-x64.deb';
const _tar = 'amir-vpn-linux-x64.tar.gz';

Map<String, Object?> _metadata({
  bool withDigest = true,
  String repo = _release,
}) => {
  'draft': false,
  'prerelease': false,
  'tag_name': 'v$_version',
  'html_url': '$repo/tag/v$_version',
  'assets': [
    for (final file in [
      _apk,
      _deb,
      _tar,
      'SHA256SUMS.txt',
      'SHA256SUMS.txt.sig',
    ])
      {
        'name': file,
        'browser_download_url': '$repo/download/v$_version/$file',
        'state': 'uploaded',
        'size': 100000,
        if (withDigest) 'digest': 'sha256:$_digest',
      },
  ],
};

Release _offer({bool withDigest = true}) => amirReleaseFromGitHub(
  _metadata(withDigest: withDigest),
  os: 'android',
  current: '1.0.3',
)!;

CoreController _core() => CoreController(
  () async => throw StateError('Test does not start the core'),
);

void main() {
  testWidgets('a startup check initiates one verified install per version', (
    tester,
  ) async {
    final release = _offer();
    final calls = <MethodCall>[];
    final core = _core();
    final settings = AppSettings();
    var checks = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return 'installSubmitted';
    });
    addTearDown(() {
      Updates.reset();
      core.dispose();
      messenger.setMockMethodCallHandler(_channel, null);
    });
    Updates.platformOverride = 'android';
    Updates.checkOverride = () async {
      checks++;
      return release;
    };
    Updates.start(core, settings);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(checks, 1);
    expect(calls.single.method, 'installUpdate');
    expect(calls.single.arguments, {
      'url': '$_release/download/v$_version/$_apk',
      'version': _version,
      'sha256': _digest,
    });
    expect(settings.nativeUpdatePrompted, _version);
    Updates.found(release);
    await tester.pump();
    expect(calls, hasLength(1));
  });

  testWidgets('permission and cancellation can be retried explicitly', (
    tester,
  ) async {
    final release = _offer();
    final core = _core();
    final settings = AppSettings();
    final messenger = tester.binding.defaultBinaryMessenger;
    var launches = 0;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      launches++;
      return launches == 1 ? 'permissionRequired' : 'installerOpened';
    });
    addTearDown(() {
      Updates.reset();
      core.dispose();
      messenger.setMockMethodCallHandler(_channel, null);
    });
    Updates.platformOverride = 'android';
    Updates.start(core, settings);
    Updates.found(release);
    await tester.pump();
    expect(launches, 1);
    expect(Updates.failure.value, contains('Android settings'));
    Updates.found(release);
    await tester.pump();
    expect(launches, 1);
    await Updates.update(release);
    expect(launches, 2);
    expect(Updates.failure.value, isNull);
  });

  testWidgets('returning from Android settings resumes only after permission', (
    tester,
  ) async {
    final release = _offer();
    final core = _core();
    final messenger = tester.binding.defaultBinaryMessenger;
    var allowed = false;
    var launches = 0;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'canInstallUpdates') return allowed;
      launches++;
      return allowed ? 'installerOpened' : 'permissionRequired';
    });
    addTearDown(() {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      Updates.reset();
      core.dispose();
      messenger.setMockMethodCallHandler(_channel, null);
    });
    Updates.platformOverride = 'android';
    Updates.start(core, AppSettings());
    Updates.found(release);
    await tester.pump();
    expect(launches, 1);
    void resume() {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }

    resume();
    await tester.pump();
    expect(launches, 1);
    allowed = true;
    resume();
    await tester.pump();
    expect(launches, 2);
    resume();
    await tester.pump();
    expect(launches, 2);
  });

  testWidgets('foreign offers and offers without hashes never auto-install', (
    tester,
  ) async {
    final core = _core();
    final messenger = tester.binding.defaultBinaryMessenger;
    var launches = 0;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      launches++;
      return 'installerOpened';
    });
    addTearDown(() {
      Updates.reset();
      core.dispose();
      messenger.setMockMethodCallHandler(_channel, null);
    });
    Updates.platformOverride = 'android';
    Updates.start(core, AppSettings());
    Updates.found(const Release(
      _version,
      'https://github.com/another/project/releases/tag/v$_version',
    ));
    expect(Updates.available.value, isNull);
    final release = _offer(withDigest: false);
    Updates.found(release);
    await tester.pump();
    expect(Updates.available.value, release);
    expect(launches, 0);
  });

  test('selected Debian download and Linux portable signature survive parsing', () async {
    final release = amirReleaseFromGitHub(
      _metadata(),
      os: 'linux',
      current: '1.0.3',
    )!;
    final cached = releaseFromJson(release.toJson())!;
    expect(
      await downloadUrl(cached, os: 'linux', debInstalled: true),
      '$_release/download/v$_version/$_deb',
    );
    expect(
      nativeUpdateAsset(cached, os: 'linux', debInstall: true)?.sha256,
      _digest,
    );
    expect(cached.installSource(os: 'linux')?['file'], _tar);
    expect(
      cached.installSource(os: 'linux')?['signature_url'],
      '$_release/download/v$_version/SHA256SUMS.txt.sig',
    );
  });

  test('release redirects are restricted to this repository storage', () {
    const suffix = '/github-production-release-asset/1470071874/'
        'fd316896-cc64-4e1b-8cf3-62341ea849ac';
    expect(isAmirReleaseStorage(Uri.parse(
      'https://release-assets.githubusercontent.com$suffix?token=abc',
    )), isTrue);
    expect(isAmirReleaseStorage(Uri.parse(
      'https://example.com$suffix',
    )), isFalse);
    expect(isAmirReleaseStorage(Uri.parse(
      'https://release-assets.githubusercontent.com'
      '${suffix.replaceFirst('1470071874', '1')}',
    )), isFalse);
  });
}
