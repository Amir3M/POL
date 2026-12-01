import 'dart:io';

import 'package:flutter/services.dart';

import '../app_info.dart';

const _android = MethodChannel('app/android');
const _desktop = MethodChannel('app/desktop');

Future<bool> androidCanInstallUpdates() async =>
    await _android.invokeMethod<bool>('canInstallUpdates') ?? false;

bool get isAmirDebInstall =>
    Platform.isLinux &&
    Platform.resolvedExecutable == '/usr/lib/amir-vpn/arman-vpn';

enum NativeUpdateResult { installerOpened, permissionRequired, restartRequired }

ReleaseDownload? nativeUpdateAsset(
  Release release, {
  required String os,
  required bool debInstall,
  String? platformVersion,
}) {
  if (!isAmirDownload(
    release,
    os: os,
    platformVersion: platformVersion,
  )) {
    return null;
  }
  final key = switch (os) {
    'android' => 'universal',
    'linux' when debInstall => 'deb-amd64',
    _ => null,
  };
  if (key == null) return null;
  final asset = release.downloads[key];
  if (asset == null || !validUpdateSha256(asset.sha256)) return null;
  if (key == 'deb-amd64' && (asset.size ?? 0) <= 0) return null;
  return asset;
}

/// The Android installer verifies the downloaded APK and its APK signer.
/// Debian installations stage and verify an exact file before launching dpkg.
Future<NativeUpdateResult> launchNativeUpdate(
  Release release, {
  required String os,
  required bool debInstall,
  required String? proxy,
  required Future<bool> Function() beforePrompt,
}) async {
  final asset = nativeUpdateAsset(release, os: os, debInstall: debInstall);
  if (asset == null) throw StateError('No verified update for this device');
  final proxyUri = proxy == null ? null : Uri.tryParse('http://$proxy');
  final proxyPort = proxyUri?.host == '127.0.0.1' ? proxyUri?.port : null;
  if (os == 'android') {
    if (!await beforePrompt()) throw StateError('Update changed');
    final result = await _android.invokeMethod<String>('installUpdate', {
      'url': asset.url,
      'version': release.version,
      'sha256': asset.sha256,
      if (proxyPort != null && proxyPort > 0) 'proxyPort': proxyPort,
    });
    return switch (result) {
      'installerOpened' || 'installSubmitted' => NativeUpdateResult.installerOpened,
      'permissionRequired' => NativeUpdateResult.permissionRequired,
      _ => throw StateError('Android did not open the package installer'),
    };
  }
  final staging = await Directory.systemTemp.createTemp('amir-vpn-update-');
  try {
    final file = File('${staging.path}/${asset.file}');
    await _downloadDeb(asset, file, proxyPort: proxyPort);
    if (!await beforePrompt()) throw StateError('Update changed');
    await _desktop.invokeMethod<void>('installDebUpdate', {
      'path': file.path,
      'version': release.version,
      'sha256': asset.sha256,
    });
    await _desktop.invokeMethod<void>('restartDebUpdate');
    return NativeUpdateResult.restartRequired;
  } finally {
    try {
      await staging.delete(recursive: true);
    } on FileSystemException {
      // A stale staging directory is never used for a later attempt.
    }
  }
}

const _assetHosts = {
  'release-assets.githubusercontent.com',
  'objects.githubusercontent.com',
  'github-releases.githubusercontent.com',
};

bool isAmirReleaseStorage(Uri uri) {
  final parts = uri.pathSegments;
  return uri.scheme == 'https' &&
      uri.port == 443 &&
      uri.userInfo.isEmpty &&
      !uri.hasFragment &&
      _assetHosts.contains(uri.host) &&
      parts.length == 3 &&
      parts[0] == 'github-production-release-asset' &&
      parts[1] == '1470071874' &&
      RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(parts[2]);
}

Future<void> _downloadDeb(
  ReleaseDownload asset,
  File file, {
  required int? proxyPort,
}) async {
  const maxBytes = 250 * 1024 * 1024;
  const timeout = Duration(seconds: 30);
  final expected = asset.size!;
  if (expected > maxBytes) throw const FormatException('Update is too large');
  final client = HttpClient()
    ..connectionTimeout = timeout
    ..autoUncompress = false
    ..findProxy = (_) => proxyPort != null && proxyPort > 0
        ? 'PROXY 127.0.0.1:$proxyPort; DIRECT'
        : 'DIRECT';
  Future<HttpClientResponse> get(Uri uri) async {
    final request = await client.getUrl(uri).timeout(timeout);
    request.followRedirects = false;
    return request.close().timeout(timeout);
  }

  try {
    final origin = Uri.parse(asset.url);
    var response = await get(origin);
    if (response.isRedirect) {
      final location = response.headers.value(HttpHeaders.locationHeader);
      final destination = location == null ? null : origin.resolve(location);
      if (destination == null || !isAmirReleaseStorage(destination)) {
        throw const FormatException('Invalid GitHub release storage redirect');
      }
      await response.drain<void>().timeout(timeout);
      response = await get(destination);
    }
    if (response.statusCode != HttpStatus.ok ||
        (response.contentLength != -1 && response.contentLength != expected)) {
      throw const HttpException('Could not download update package');
    }
    var received = 0;
    final sink = file.openWrite();
    try {
      await sink.addStream(response.timeout(timeout).map((chunk) {
        received += chunk.length;
        if (received > expected) {
          throw const FormatException('Update package size mismatch');
        }
        return chunk;
      }));
    } finally {
      await sink.close();
    }
    if (received != expected) {
      throw const FormatException('Update package size mismatch');
    }
    final result = await Process.run('/usr/bin/sha256sum', ['--', file.path]);
    if (result.exitCode != 0 ||
        !(result.stdout as String).startsWith('${asset.sha256}  ')) {
      throw const FormatException('Update package checksum mismatch');
    }
  } finally {
    client.close(force: true);
  }
}
