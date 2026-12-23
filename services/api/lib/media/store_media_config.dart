final class StoreMediaConfig {
  StoreMediaConfig({
    required this.maxBytes,
    required Set<String> allowedMimeTypes,
  }) : allowedMimeTypes = Set.unmodifiable(allowedMimeTypes) {
    if (maxBytes <= 0) throw ArgumentError.value(maxBytes, 'maxBytes');
    if (this.allowedMimeTypes.isEmpty ||
        !safeMimeTypes.containsAll(this.allowedMimeTypes)) {
      throw ArgumentError(
        'Allowed media MIME types must be a non-empty safe image subset.',
      );
    }
  }

  factory StoreMediaConfig.fromEnvironment(Map<String, String> environment) {
    final rawMaxBytes = environment['STORE_MEDIA_MAX_BYTES']?.trim();
    final maxBytes = rawMaxBytes == null ? null : int.tryParse(rawMaxBytes);
    if (maxBytes == null || maxBytes <= 0) {
      throw const FormatException(
        'STORE_MEDIA_MAX_BYTES must be a positive integer.',
      );
    }
    final rawTypes = environment['STORE_MEDIA_ALLOWED_MIME_TYPES']?.trim();
    if (rawTypes == null || rawTypes.isEmpty) {
      throw const FormatException(
        'STORE_MEDIA_ALLOWED_MIME_TYPES must explicitly list allowed image types.',
      );
    }
    final types = rawTypes.split(',').map((value) => value.trim()).toSet();
    if (types.any((value) => value.isEmpty) ||
        !safeMimeTypes.containsAll(types)) {
      throw const FormatException(
        'STORE_MEDIA_ALLOWED_MIME_TYPES may contain only image/jpeg, image/png, and image/webp.',
      );
    }
    return StoreMediaConfig(maxBytes: maxBytes, allowedMimeTypes: types);
  }

  static const safeMimeTypes = {'image/jpeg', 'image/png', 'image/webp'};

  final int maxBytes;
  final Set<String> allowedMimeTypes;
}
