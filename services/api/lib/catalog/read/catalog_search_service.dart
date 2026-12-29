import 'catalog_read_repository.dart';
import 'catalog_search.dart';

class CatalogSearchService {
  CatalogSearchService(this._repository);

  final CatalogReadRepository _repository;

  Future<List<PublicProductSearchResult>> search({
    required String query,
    int limit = 20,
  }) {
    final normalized = query.trim();
    if (normalized.isEmpty || normalized.runes.length > 120) {
      throw const FormatException('Invalid search query.');
    }
    if (limit < 1 || limit > 50) {
      throw const FormatException('Invalid search limit.');
    }
    return _repository.searchVisibleProducts(query: normalized, limit: limit);
  }

  Future<List<PublicProductSearchResult>> compare(List<int> productIds) {
    if (productIds.length < 2 ||
        productIds.length > 10 ||
        productIds.any((id) => id <= 0) ||
        productIds.toSet().length != productIds.length) {
      throw const FormatException('Invalid comparison products.');
    }
    return _repository.compareVisibleProducts(productIds);
  }
}
