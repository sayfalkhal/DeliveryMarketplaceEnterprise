import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:delivery_marketplace_api/storage/object_storage.dart';
import 'package:test/test.dart';

const _testBucket = 'delivery-t017-test';

void main() {
  test('S3-compatible storage uploads and downloads synthetic bytes', () async {
    final environment = Platform.environment;
    final endpoint = _endpoint(environment);
    final accessKeyId = _requiredSetting(environment, 'S3_ACCESS_KEY_ID');
    final secretAccessKey = _requiredSetting(
      environment,
      'S3_SECRET_ACCESS_KEY',
      trim: false,
    );
    final bucket = _requiredSetting(environment, 'S3_BUCKET');
    if (bucket != _testBucket) {
      throw const FormatException(
        'S3_BUCKET must name the dedicated T017 test bucket.',
      );
    }

    final region = _region(environment);
    final usePathStyle = _usePathStyle(environment);
    final client = _createClient(
      endpoint: endpoint,
      accessKeyId: accessKeyId,
      secretAccessKey: secretAccessKey,
      region: region,
      usePathStyle: usePathStyle,
    );

    final randomPart = Random.secure().nextInt(1 << 32).toRadixString(16);
    final key =
        't017/smoke/${pid}_${DateTime.now().microsecondsSinceEpoch}_$randomPart.bin';
    final payload = Uint8List.fromList([0, 17, 83, 51, 255, 4, 0, 190]);
    String? failure;

    try {
      await client.uploadBytes(
        bucket: bucket,
        key: key,
        bytes: payload,
        contentType: 'application/octet-stream',
      );
      final downloaded = await client.getObjectBytes(bucket: bucket, key: key);
      expect(downloaded, orderedEquals(payload));
    } catch (_) {
      failure = 'S3 smoke test failed; check S3_* configuration and service readiness.';
    } finally {
      try {
        await client.deleteObject(bucket: bucket, key: key);
      } catch (_) {
        failure ??= 'S3 object cleanup failed.';
      }
      try {
        await client.close();
      } catch (_) {
        failure ??= 'S3 client cleanup failed.';
      }
    }

    if (failure != null) throw StateError(failure);
  });
}

ObjectStorageClient _createClient({
  required Uri endpoint,
  required String accessKeyId,
  required String secretAccessKey,
  required String region,
  required bool usePathStyle,
}) {
  try {
    return ObjectStorageClient(
      endpoint: endpoint,
      accessKeyId: accessKeyId,
      secretAccessKey: secretAccessKey,
      region: region,
      usePathStyle: usePathStyle,
    );
  } catch (_) {
    throw const FormatException(
      'S3 client configuration is invalid; check S3_* settings.',
    );
  }
}

Uri _endpoint(Map<String, String> environment) {
  final rawEndpoint = _requiredSetting(environment, 'S3_ENDPOINT');
  final endpoint = Uri.tryParse(rawEndpoint);
  if (endpoint == null ||
      !{'http', 'https'}.contains(endpoint.scheme) ||
      endpoint.host.isEmpty) {
    throw const FormatException('S3_ENDPOINT must be a valid HTTP(S) URL.');
  }
  return endpoint;
}

String _requiredSetting(
  Map<String, String> environment,
  String name, {
  bool trim = true,
}) {
  final rawValue = environment[name];
  final value = trim ? rawValue?.trim() : rawValue;
  if (value == null || value.isEmpty) {
    throw FormatException('Required environment variable $name is missing.');
  }
  return value;
}

String _region(Map<String, String> environment) {
  final rawRegion = environment['S3_REGION'];
  if (rawRegion == null) return 'us-east-1';
  final region = rawRegion.trim();
  if (region.isEmpty) {
    throw const FormatException('S3_REGION must not be empty.');
  }
  return region;
}

bool _usePathStyle(Map<String, String> environment) {
  final rawValue = environment['S3_USE_PATH_STYLE'];
  if (rawValue == null) return true;

  switch (rawValue.toLowerCase()) {
    case 'true':
      return true;
    case 'false':
      return false;
    default:
      throw const FormatException('S3_USE_PATH_STYLE must be true or false.');
  }
}
