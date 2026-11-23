import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

class ApkMasterExport {
  static const _configuredUrl = String.fromEnvironment('APK_EXPORT_URL');
  static const _installation = MethodChannel('sunvine/installation-key');
  static bool get configured => Platform.isAndroid && _configuredUrl.isNotEmpty;

  String? _session;

  Future<Map<String, dynamic>> snapshot(
    bool preview,
    Map<String, String> filters,
  ) async {
    var session = _session ??= await _enroll();
    final request = {'preview': preview, 'filters': filters};
    final Map<String, dynamic> result;
    try {
      result =
          await _post('snapshot-challenge', {...request, 'session': session});
    } on _ExpiredInstallation {
      session = _session = await _enroll();
      return _signedSnapshot(
          session,
          await _post('snapshot-challenge', {
            ...request,
            'session': session,
          }));
    }
    return _signedSnapshot(session, result);
  }

  Future<String> _enroll() async {
    final response = await _post('enrollment-challenge', {});
    final challenge = response['challenge'] as String;
    final chain = await _installation.invokeListMethod<Uint8List>(
      'enroll',
      _challengeBytes(challenge),
    );
    if (chain == null || chain.isEmpty) {
      throw StateError('Could not verify this Android installation.');
    }
    final result = await _post('enroll', {
      'challenge': challenge,
      'chain': chain.map(base64Encode).toList(),
    });
    return result['session'] as String;
  }

  Future<Map<String, dynamic>> _signedSnapshot(
    String session,
    Map<String, dynamic> response,
  ) async {
    final challenge = response['challenge'] as String;
    final proof = await _installation.invokeMethod<Uint8List>(
      'sign',
      _challengeBytes(challenge),
    );
    if (proof == null) throw StateError('Could not verify this installation.');
    return _post('snapshot', {
      'session': session,
      'challenge': challenge,
      'proof': base64Encode(proof),
    });
  }

  Uint8List _challengeBytes(String value) {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(value)) {
      throw const FormatException('Invalid export challenge.');
    }
    return Uint8List.fromList(List.generate(
      32,
      (index) =>
          int.parse(value.substring(index * 2, index * 2 + 2), radix: 16),
    ));
  }

  Future<Map<String, dynamic>> _post(
    String action,
    Map<String, Object> data,
  ) async {
    final url = Uri.parse(
        _configuredUrl.endsWith('/') ? _configuredUrl : '$_configuredUrl/');
    if (url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment) {
      throw StateError('APK export requires a valid HTTPS server URL.');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.postUrl(url.resolve(action));
      request.followRedirects = false;
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(data));
      final response =
          await request.close().timeout(const Duration(seconds: 35));
      if (response.statusCode == 401) throw const _ExpiredInstallation();
      if (response.statusCode != 200) {
        throw StateError(response.statusCode == 403
            ? 'This Sunvine installation could not be verified.'
            : 'The export server is unavailable.');
      }
      final body = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 30));
      return Map<String, dynamic>.from(jsonDecode(body) as Map);
    } finally {
      client.close(force: true);
    }
  }
}

class _ExpiredInstallation implements Exception {
  const _ExpiredInstallation();
}
