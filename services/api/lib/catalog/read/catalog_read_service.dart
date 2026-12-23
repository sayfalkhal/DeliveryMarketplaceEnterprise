import 'catalog_read.dart';
import 'catalog_read_repository.dart';

class CatalogReadService {
  CatalogReadService(this._repository);

  final CatalogReadRepository _repository;

  Future<List<PublicStore>> listVisibleStores() =>
      _repository.listVisibleStores();

  Future<PublicStore?> getVisibleStore(int storeId) {
    _validateId(storeId, 'storeId');
    return _repository.getVisibleStore(storeId);
  }

  Future<List<PublicStoreBranch>> listVisibleBranches(int storeId) {
    _validateId(storeId, 'storeId');
    return _repository.listVisibleBranches(storeId);
  }

  Future<List<PublicBranchProduct>> listAvailableProducts(int branchId) {
    _validateId(branchId, 'branchId');
    return _repository.listAvailableProducts(branchId);
  }

  void _validateId(int value, String name) {
    if (value <= 0) throw FormatException('$name must be positive.');
  }
}
