enum StoreMediaKind { logo, cover }

class StoreMediaMetadata {
  const StoreMediaMetadata({
    required this.storeId,
    required this.kind,
    required this.objectKey,
    required this.contentType,
    required this.byteSize,
  });

  final int storeId;
  final StoreMediaKind kind;
  final String objectKey;
  final String contentType;
  final int byteSize;
}

class StoreMediaAsset {
  const StoreMediaAsset({required this.contentType, required this.bytes});

  final String contentType;
  final List<int> bytes;
}
