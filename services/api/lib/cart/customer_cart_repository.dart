import 'package:postgres/postgres.dart';

import 'customer_cart.dart';

class CustomerCartRepository {
  CustomerCartRepository(this._connection);

  final Connection _connection;

  Future<CustomerCart> read(int customerAccountId) async {
    final cart = await _ensureCart(_connection, customerAccountId);
    return _readWith(_connection, cart.$1, cart.$2);
  }

  Future<CustomerCart> readForUpdate(
    Session transaction,
    int customerAccountId,
  ) async {
    final (cartId, version) = await _lockCart(transaction, customerAccountId);
    return _readWith(transaction, cartId, version);
  }

  Future<CustomerCart> add({
    required int customerAccountId,
    required int expectedVersion,
    required CustomerCartLineInput input,
  }) => _connection.runTx(
    (tx) => addInTransaction(
      tx,
      customerAccountId: customerAccountId,
      expectedVersion: expectedVersion,
      input: input,
    ),
  );

  Future<CustomerCart> addInTransaction(
    Session transaction, {
    required int customerAccountId,
    required int expectedVersion,
    required CustomerCartLineInput input,
  }) async {
    final tx = transaction;
    final (cartId, version) = await _lockCart(tx, customerAccountId);
    if (version != expectedVersion) throw const CustomerCartConflictException();
    final valid = await tx.execute(
      Sql.named('''
        SELECT 1
        FROM stores s
        JOIN store_branches b ON b.store_id=s.store_id
        JOIN branch_items i ON i.branch_id=b.branch_id
        JOIN catalog_products p ON p.product_id=i.product_id
        JOIN branch_item_prices price ON price.branch_id=i.branch_id
          AND price.product_id=i.product_id
        WHERE s.store_id=@storeId AND b.branch_id=@branchId
          AND i.product_id=@productId AND s.status='open'
          AND s.is_visible AND b.is_visible AND i.is_available AND p.is_visible
        LIMIT 1
      '''),
      parameters: {
        'storeId': input.storeId,
        'branchId': input.branchId,
        'productId': input.productId,
      },
    );
    if (valid.isEmpty) throw const CustomerCartLineNotFoundException();
    final existing = await tx.execute(
      Sql.named('''
        SELECT quantity FROM customer_cart_lines
        WHERE cart_id=@cartId AND store_id=@storeId AND branch_id=@branchId
          AND product_id=@productId
      '''),
      parameters: {
        'cartId': cartId,
        'storeId': input.storeId,
        'branchId': input.branchId,
        'productId': input.productId,
      },
    );
    if (existing.isNotEmpty &&
        (existing.single[0] as int) + input.quantity > 99) {
      throw const CustomerCartValidationException();
    }
    await tx.execute(
      Sql.named('''
        INSERT INTO customer_cart_lines (
          cart_id, store_id, branch_id, product_id, quantity, customer_note
        ) VALUES (@cartId, @storeId, @branchId, @productId, @quantity, @note)
        ON CONFLICT (cart_id, store_id, branch_id, product_id) DO UPDATE SET
          quantity = customer_cart_lines.quantity + EXCLUDED.quantity,
          customer_note = CASE WHEN EXCLUDED.customer_note = ''
            THEN customer_cart_lines.customer_note ELSE EXCLUDED.customer_note END,
          updated_at = now()
      '''),
      parameters: {
        'cartId': cartId,
        'storeId': input.storeId,
        'branchId': input.branchId,
        'productId': input.productId,
        'quantity': input.quantity,
        'note': input.customerNote,
      },
    );
    final nextVersion = await _incrementVersion(tx, cartId);
    return _readWith(tx, cartId, nextVersion);
  }

  Future<CustomerCart> update({
    required int customerAccountId,
    required int expectedVersion,
    required int cartLineId,
    required int quantity,
    required String customerNote,
  }) => _connection.runTx((tx) async {
    final (cartId, version) = await _lockCart(tx, customerAccountId);
    if (version != expectedVersion) throw const CustomerCartConflictException();
    final ownedLine = await tx.execute(
      Sql.named('''SELECT cart_line_id FROM customer_cart_lines
        WHERE cart_id=@cartId AND cart_line_id=@lineId FOR UPDATE'''),
      parameters: {'cartId': cartId, 'lineId': cartLineId},
    );
    if (ownedLine.isEmpty) throw const CustomerCartLineNotFoundException();
    final availableRows = await tx.execute(
      Sql.named('''
        SELECT 1
        FROM customer_cart_lines l
        JOIN stores s ON s.store_id=l.store_id
        JOIN store_branches b ON b.branch_id=l.branch_id AND b.store_id=l.store_id
        JOIN branch_items i ON i.branch_id=l.branch_id AND i.product_id=l.product_id
        JOIN catalog_products p ON p.product_id=l.product_id
        WHERE l.cart_id=@cartId AND l.cart_line_id=@lineId
          AND s.status='open' AND s.is_visible AND b.is_visible
          AND i.is_available AND p.is_visible
          AND EXISTS (SELECT 1 FROM branch_item_prices price
            WHERE price.branch_id=l.branch_id AND price.product_id=l.product_id)
        FOR UPDATE OF l
      '''),
      parameters: {'cartId': cartId, 'lineId': cartLineId},
    );
    if (availableRows.isEmpty)
      throw const CustomerCartItemUnavailableException();
    final rows = await tx.execute(
      Sql.named('''
        UPDATE customer_cart_lines
        SET quantity=@quantity, customer_note=@note, updated_at=now()
        WHERE cart_id=@cartId AND cart_line_id=@lineId
        RETURNING cart_line_id
      '''),
      parameters: {
        'cartId': cartId,
        'lineId': cartLineId,
        'quantity': quantity,
        'note': customerNote,
      },
    );
    if (rows.isEmpty) throw const CustomerCartLineNotFoundException();
    final nextVersion = await _incrementVersion(tx, cartId);
    return _readWith(tx, cartId, nextVersion);
  });

  Future<CustomerCart> remove({
    required int customerAccountId,
    required int expectedVersion,
    required int cartLineId,
  }) => _connection.runTx((tx) async {
    final (cartId, version) = await _lockCart(tx, customerAccountId);
    if (version != expectedVersion) throw const CustomerCartConflictException();
    final rows = await tx.execute(
      Sql.named(
        '''DELETE FROM customer_cart_lines
        WHERE cart_id=@cartId AND cart_line_id=@lineId RETURNING cart_line_id''',
      ),
      parameters: {'cartId': cartId, 'lineId': cartLineId},
    );
    if (rows.isEmpty) throw const CustomerCartLineNotFoundException();
    final nextVersion = await _incrementVersion(tx, cartId);
    return _readWith(tx, cartId, nextVersion);
  });

  Future<CustomerCart> addCustomLine({
    required int customerAccountId,
    required int expectedVersion,
    required CustomerCustomCartLineInput input,
  }) => _connection.runTx(
    (tx) => addCustomLineInTransaction(
      tx,
      customerAccountId: customerAccountId,
      expectedVersion: expectedVersion,
      input: input,
    ),
  );

  Future<CustomerCart> addCustomLineInTransaction(
    Session transaction, {
    required int customerAccountId,
    required int expectedVersion,
    required CustomerCustomCartLineInput input,
  }) async {
    final tx = transaction;
    final (cartId, version) = await _lockCart(tx, customerAccountId);
    if (version != expectedVersion) throw const CustomerCartConflictException();
    await _requireOwnedCustomImage(
      tx,
      customerAccountId: customerAccountId,
      imageId: input.imageId,
    );
    await tx.execute(
      Sql.named('''
        INSERT INTO customer_cart_custom_lines
          (cart_id, customer_account_id, source_store_name, item_description,
           image_id, quantity, customer_note)
        VALUES (@cartId, @customerAccountId, @sourceStoreName, @description,
                @imageId, @quantity, @customerNote)
      '''),
      parameters: {
        'cartId': cartId,
        'customerAccountId': customerAccountId,
        'sourceStoreName': input.sourceStoreName,
        'description': input.description,
        'imageId': input.imageId,
        'quantity': input.quantity,
        'customerNote': input.customerNote,
      },
    );
    final nextVersion = await _incrementVersion(tx, cartId);
    return _readWith(tx, cartId, nextVersion);
  }

  Future<CustomerCart> updateCustomLine({
    required int customerAccountId,
    required int expectedVersion,
    required int customLineId,
    required CustomerCustomCartLineInput input,
  }) => _connection.runTx((tx) async {
    final (cartId, version) = await _lockCart(tx, customerAccountId);
    if (version != expectedVersion) throw const CustomerCartConflictException();
    await _requireOwnedCustomImage(
      tx,
      customerAccountId: customerAccountId,
      imageId: input.imageId,
    );
    final rows = await tx.execute(
      Sql.named('''
        UPDATE customer_cart_custom_lines
        SET source_store_name=@sourceStoreName,
            item_description=@description,
            image_id=@imageId,
            quantity=@quantity,
            customer_note=@customerNote,
            updated_at=now()
        WHERE cart_id=@cartId AND custom_line_id=@customLineId
        RETURNING custom_line_id
      '''),
      parameters: {
        'cartId': cartId,
        'customLineId': customLineId,
        'sourceStoreName': input.sourceStoreName,
        'description': input.description,
        'imageId': input.imageId,
        'quantity': input.quantity,
        'customerNote': input.customerNote,
      },
    );
    if (rows.isEmpty) throw const CustomerCustomCartLineNotFoundException();
    final nextVersion = await _incrementVersion(tx, cartId);
    return _readWith(tx, cartId, nextVersion);
  });

  Future<CustomerCart> removeCustomLine({
    required int customerAccountId,
    required int expectedVersion,
    required int customLineId,
  }) => _connection.runTx((tx) async {
    final (cartId, version) = await _lockCart(tx, customerAccountId);
    if (version != expectedVersion) throw const CustomerCartConflictException();
    final rows = await tx.execute(
      Sql.named('''
        DELETE FROM customer_cart_custom_lines
        WHERE cart_id=@cartId AND custom_line_id=@customLineId
        RETURNING custom_line_id
      '''),
      parameters: {'cartId': cartId, 'customLineId': customLineId},
    );
    if (rows.isEmpty) throw const CustomerCustomCartLineNotFoundException();
    final nextVersion = await _incrementVersion(tx, cartId);
    return _readWith(tx, cartId, nextVersion);
  });

  Future<void> _requireOwnedCustomImage(
    Session tx, {
    required int customerAccountId,
    required String? imageId,
  }) async {
    if (imageId == null) return;
    final rows = await tx.execute(
      Sql.named('''
        SELECT image_id FROM customer_cart_custom_item_images
        WHERE image_id=@imageId AND customer_account_id=@customerAccountId
        FOR KEY SHARE
      '''),
      parameters: {'imageId': imageId, 'customerAccountId': customerAccountId},
    );
    if (rows.isEmpty) throw const CustomerCustomCartImageNotFoundException();
  }

  Future<(int, int)> _ensureCart(Session executor, int accountId) async {
    await executor.execute(
      Sql.named('''INSERT INTO customer_carts(customer_account_id)
        VALUES (@accountId) ON CONFLICT (customer_account_id) DO NOTHING'''),
      parameters: {'accountId': accountId},
    );
    final rows = await executor.execute(
      Sql.named('''SELECT cart_id, version FROM customer_carts
        WHERE customer_account_id=@accountId'''),
      parameters: {'accountId': accountId},
    );
    return (rows.single[0] as int, rows.single[1] as int);
  }

  Future<(int, int)> _lockCart(Session tx, int accountId) async {
    await _ensureCart(tx, accountId);
    final rows = await tx.execute(
      Sql.named('''SELECT cart_id, version FROM customer_carts
        WHERE customer_account_id=@accountId FOR UPDATE'''),
      parameters: {'accountId': accountId},
    );
    return (rows.single[0] as int, rows.single[1] as int);
  }

  Future<int> _incrementVersion(Session tx, int cartId) async {
    final rows = await tx.execute(
      Sql.named('''UPDATE customer_carts SET version=version+1, updated_at=now()
        WHERE cart_id=@cartId RETURNING version'''),
      parameters: {'cartId': cartId},
    );
    return rows.single[0] as int;
  }

  Future<CustomerCart> _readWith(
    Session executor,
    int cartId,
    int version,
  ) async {
    final rows = await executor.execute(
      Sql.named('''
        SELECT l.cart_line_id, l.store_id, s.name_ar, s.name_en, l.branch_id,
               b.address, l.product_id, p.name_ar, p.name_en, l.quantity,
               l.customer_note,
               COALESCE((s.status='open' AND s.is_visible AND b.is_visible AND
                i.is_available AND p.is_visible AND price.currency IS NOT NULL), FALSE),
               price.currency, price.original_minor::TEXT,
               COALESCE(price.discounted_minor, price.original_minor)::TEXT,
               price.updated_at
        FROM customer_cart_lines l
        JOIN stores s ON s.store_id=l.store_id
        JOIN store_branches b ON b.branch_id=l.branch_id AND b.store_id=l.store_id
        JOIN catalog_products p ON p.product_id=l.product_id
        LEFT JOIN branch_items i ON i.branch_id=l.branch_id AND i.product_id=l.product_id
        LEFT JOIN branch_item_prices price
          ON price.branch_id=l.branch_id AND price.product_id=l.product_id
        WHERE l.cart_id=@cartId
        ORDER BY l.store_id, l.branch_id, l.cart_line_id, price.currency
      '''),
      parameters: {'cartId': cartId},
    );
    final lines = <int, CustomerCartLine>{};
    final prices = <int, List<CustomerCartPrice>>{};
    for (final row in rows) {
      final lineId = row[0] as int;
      lines.putIfAbsent(
        lineId,
        () => CustomerCartLine(
          cartLineId: lineId,
          storeId: row[1] as int,
          storeNameAr: row[2] as String,
          storeNameEn: row[3] as String,
          branchId: row[4] as int,
          branchAddress: row[5] as String,
          productId: row[6] as int,
          productNameAr: row[7] as String,
          productNameEn: row[8] as String,
          quantity: row[9] as int,
          customerNote: row[10] as String,
          available: row[11] as bool,
          prices: const [],
        ),
      );
      if (row[12] != null) {
        prices
            .putIfAbsent(lineId, () => [])
            .add(
              CustomerCartPrice(
                currency: row[12] as String,
                originalUnitPriceMinor: row[13] as String,
                effectiveUnitPriceMinor: row[14] as String,
                updatedAtUtc: (row[15] as DateTime).toUtc(),
              ),
            );
      }
    }
    final customRows = await executor.execute(
      Sql.named('''
        SELECT custom_line_id, source_store_name, item_description,
               image_id, quantity, customer_note
        FROM customer_cart_custom_lines
        WHERE cart_id=@cartId
        ORDER BY custom_line_id
      '''),
      parameters: {'cartId': cartId},
    );
    return CustomerCart(
      version: version,
      lines: [
        for (final line in lines.values)
          CustomerCartLine(
            cartLineId: line.cartLineId,
            storeId: line.storeId,
            storeNameAr: line.storeNameAr,
            storeNameEn: line.storeNameEn,
            branchId: line.branchId,
            branchAddress: line.branchAddress,
            productId: line.productId,
            productNameAr: line.productNameAr,
            productNameEn: line.productNameEn,
            quantity: line.quantity,
            customerNote: line.customerNote,
            available: line.available,
            prices: List.unmodifiable(prices[line.cartLineId] ?? const []),
          ),
      ],
      customLines: [
        for (final row in customRows)
          CustomerCustomCartLine(
            customLineId: row[0] as int,
            sourceStoreName: row[1] as String,
            description: row[2] as String?,
            imageId: row[3] as String?,
            quantity: row[4] as int,
            customerNote: row[5] as String,
          ),
      ],
    );
  }
}
