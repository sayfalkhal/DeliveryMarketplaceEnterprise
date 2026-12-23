class ProductMediaMetadata {
  const ProductMediaMetadata({
    required this.mediaId,
    required this.productId,
    required this.position,
    required this.isPrimary,
    required this.contentType,
    required this.sizeBytes,
  });

  final int mediaId;
  final int productId;
  final int position;
  final bool isPrimary;
  final String contentType;
  final int sizeBytes;
}

class ProductMediaAsset {
  const ProductMediaAsset({required this.metadata, required this.bytes});

  final ProductMediaMetadata metadata;
  final List<int> bytes;
}

class ProductMediaObjectRecord {
  const ProductMediaObjectRecord({
    required this.metadata,
    required this.objectKey,
  });

  final ProductMediaMetadata metadata;
  final String objectKey;
}
