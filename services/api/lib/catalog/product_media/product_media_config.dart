final class ProductMediaConfig {
  ProductMediaConfig({
    required this.maxInputBytes,
    required Set<String> allowedMimeTypes,
    required this.maxDimension,
    required this.jpegQuality,
    required this.webpQuality,
    required this.pngCompressionLevel,
  }) : allowedMimeTypes = Set.unmodifiable(allowedMimeTypes) {
    if (maxInputBytes <= 0 || maxDimension <= 0) {
      throw ArgumentError('Media byte and dimension limits must be positive.');
    }
    if (!const {
          'image/jpeg',
          'image/png',
          'image/webp',
        }.containsAll(this.allowedMimeTypes) ||
        this.allowedMimeTypes.isEmpty) {
      throw ArgumentError('Allowed product image MIME types are invalid.');
    }
    if (jpegQuality < 1 ||
        jpegQuality > 100 ||
        webpQuality < 1 ||
        webpQuality > 100 ||
        pngCompressionLevel < 0 ||
        pngCompressionLevel > 9) {
      throw ArgumentError(
        'Image encoder settings are outside supported ranges.',
      );
    }
  }

  factory ProductMediaConfig.fromEnvironment(Map<String, String> environment) {
    int requiredInt(String key, {int? minimum, int? maximum}) {
      final parsed = int.tryParse(environment[key]?.trim() ?? '');
      if (parsed == null ||
          (minimum != null && parsed < minimum) ||
          (maximum != null && parsed > maximum)) {
        throw FormatException(
          '$key is missing or outside its supported range.',
        );
      }
      return parsed;
    }

    final rawTypes = environment['PRODUCT_MEDIA_ALLOWED_MIME_TYPES']?.trim();
    if (rawTypes == null || rawTypes.isEmpty) {
      throw const FormatException(
        'PRODUCT_MEDIA_ALLOWED_MIME_TYPES must be configured.',
      );
    }
    final types = rawTypes.split(',').map((value) => value.trim()).toSet();
    if (types.any((value) => value.isEmpty)) {
      throw const FormatException('Product media MIME types are invalid.');
    }
    return ProductMediaConfig(
      maxInputBytes: requiredInt('PRODUCT_MEDIA_MAX_INPUT_BYTES', minimum: 1),
      allowedMimeTypes: types,
      maxDimension: requiredInt('PRODUCT_MEDIA_MAX_DIMENSION', minimum: 1),
      jpegQuality: requiredInt(
        'PRODUCT_MEDIA_JPEG_QUALITY',
        minimum: 1,
        maximum: 100,
      ),
      webpQuality: requiredInt(
        'PRODUCT_MEDIA_WEBP_QUALITY',
        minimum: 1,
        maximum: 100,
      ),
      pngCompressionLevel: requiredInt(
        'PRODUCT_MEDIA_PNG_COMPRESSION_LEVEL',
        minimum: 0,
        maximum: 9,
      ),
    );
  }

  final int maxInputBytes;
  final Set<String> allowedMimeTypes;
  final int maxDimension;
  final int jpegQuality;
  final int webpQuality;
  final int pngCompressionLevel;
}
