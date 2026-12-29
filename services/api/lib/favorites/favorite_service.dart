import 'package:postgres/postgres.dart';

import 'favorite_models.dart';
import 'favorite_repository.dart';

class FavoriteService {
  FavoriteService(this._repository);

  final FavoriteRepository _repository;

  Future<List<CustomerFavorite>> list(int customerAccountId) {
    _validateAccount(customerAccountId);
    return _repository.listForCustomer(customerAccountId);
  }

  Future<CustomerFavorite> addStore({
    required int customerAccountId,
    required int storeId,
  }) async {
    _validateAccount(customerAccountId);
    _validateId(storeId);
    try {
      final favorite = await _repository.addStore(
        customerAccountId: customerAccountId,
        storeId: storeId,
      );
      if (favorite == null) throw const FavoriteNotFoundException();
      return favorite;
    } on ServerException catch (error) {
      if (error.code == '23505') throw const FavoriteConflictException();
      rethrow;
    }
  }

  Future<CustomerFavorite> addProduct({
    required int customerAccountId,
    required int productId,
  }) async {
    _validateAccount(customerAccountId);
    _validateId(productId);
    try {
      final favorite = await _repository.addProduct(
        customerAccountId: customerAccountId,
        productId: productId,
      );
      if (favorite == null) throw const FavoriteNotFoundException();
      return favorite;
    } on ServerException catch (error) {
      if (error.code == '23505') throw const FavoriteConflictException();
      rethrow;
    }
  }

  Future<void> delete({
    required int customerAccountId,
    required int favoriteId,
  }) async {
    _validateAccount(customerAccountId);
    _validateId(favoriteId);
    if (!await _repository.deleteForCustomer(
      customerAccountId: customerAccountId,
      favoriteId: favoriteId,
    )) {
      throw const FavoriteNotFoundException();
    }
  }

  void _validateAccount(int accountId) {
    if (accountId <= 0) throw const FavoriteValidationException();
  }

  void _validateId(int id) {
    if (id <= 0) throw const FavoriteValidationException();
  }
}
