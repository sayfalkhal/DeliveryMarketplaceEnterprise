enum BranchItemCurrency { USD, LBP }

class BranchItemPrice {
  const BranchItemPrice({
    required this.currency,
    required this.originalMinor,
    required this.discountedMinor,
  });

  final BranchItemCurrency currency;
  final int originalMinor;
  final int? discountedMinor;
}

class BranchItemRecord {
  const BranchItemRecord({
    required this.branchId,
    required this.productId,
    required this.isAvailable,
    required this.substituteProductId,
    required this.prices,
  });

  final int branchId;
  final int productId;
  final bool isAvailable;
  final int? substituteProductId;
  final List<BranchItemPrice> prices;
}

class BranchItemPriceHistoryRecord {
  const BranchItemPriceHistoryRecord({
    required this.historyId,
    required this.branchId,
    required this.productId,
    required this.currency,
    required this.oldOriginalMinor,
    required this.oldDiscountedMinor,
    required this.newOriginalMinor,
    required this.newDiscountedMinor,
    required this.changedAt,
    this.changedByAccountId,
    this.changeReference,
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
