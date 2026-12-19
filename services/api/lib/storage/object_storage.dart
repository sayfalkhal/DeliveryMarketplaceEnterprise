import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:s3_client/s3_client.dart';

final class ObjectStorageClient {
  ObjectStorageClient._({
    required S3Client client,
    required http.Client httpClient,
  }) : _client = client,
       _httpClient = httpClient;

  factory ObjectStorageClient({
    required Uri endpoint,
    required String accessKeyId,
    required String secretAccessKey,
    String region = 'us-east-1',
    bool usePathStyle = true,
  }) {
    if (!{'http', 'https'}.contains(endpoint.scheme) ||
        endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty) {
      throw ArgumentError(
        'The S3 endpoint must be an absolute HTTP(S) URL without credentials.',
      );
    }
    if (accessKeyId.isEmpty || secretAccessKey.isEmpty) {
      throw ArgumentError('S3 access key credentials are required.');
    }

    final httpClient = http.Client();
    final client = S3Client(
      baseEndpoint: endpoint,
      credentials: S3CredentialsProvider.static(
        accessKeyId: accessKeyId,
        secretAccessKey: secretAccessKey,
      ),
      region: region,
      usePathStyle: usePathStyle,
      httpClient: httpClient,
    );
    return ObjectStorageClient._(client: client, httpClient: httpClient);
  }

  final S3Client _client;
  final http.Client _httpClient;

  Future<void> uploadBytes({
    required String bucket,
    required String key,
    required Uint8List bytes,
    String? contentType,
  }) async {
    await _client.putObject(
      bucket: bucket,
      key: key,
      body: Stream<Uint8List>.value(bytes),
      contentLength: bytes.length,
      contentType: contentType,
    );
  }

  Future<Uint8List> getObjectBytes({
    required String bucket,
    required String key,
  }) async {
    final object = await _client.getObject(bucket: bucket, key: key);
    return object.toBytes();
  }

  Future<void> deleteObject({required String bucket, required String key}) {
    return _client.deleteObject(bucket: bucket, key: key);
  }

  Future<void> close() async {
    _httpClient.close();
  }
}
