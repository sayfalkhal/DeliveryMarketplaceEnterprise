import 'package:delivery_marketplace_api/catalog/branch_items/branch_item.dart';

class BulkPriceEntry {
  const BulkPriceEntry({required this.productId, required this.prices});

  final int productId;
  final List<BranchItemPrice> prices;
}

class BulkPriceHistoryRecord {
  const BulkPriceHistoryRecord({
    required this.historyId,
    required this.branchId,
    required this.productId,
    required this.currency,
    required this.oldOriginalMinor,
    required this.oldDiscountedMinor,
    required this.newOriginalMinor,
    required this.newDiscountedMinor,
    required this.changedAt,
    required this.changedByAccountId,
    required this.changeReference,
  });

  final int historyId;
  final int branchId;
  final int productId;
  final BranchItemCurrency currency;
  final int? oldOriginalMinor;
  final int? oldDiscountedMinor;
  final int newOriginalMinor;
  final int? newDiscountedMinor;
  final DateTime changedAt;
  final int? changedByAccountId;
  final String? changeReference;
}
