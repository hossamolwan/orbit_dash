import 'package:flutter/foundation.dart';

/// Stable store products, including display-only approved price metadata.
@immutable
class GemPackage {
  const GemPackage({
    required this.id,
    required this.gems,
    this.bonusGems = 0,
    required this.displayOrder,
    this.displayPrice,
    this.featured = false,
  });

  final String id;
  final int gems;
  final int bonusGems;
  final int displayOrder;
  final String? displayPrice;
  final bool featured;
  int get totalGems => gems + bonusGems;
}

const gemPackages = <GemPackage>[
  GemPackage(
    id: 'gems.small',
    gems: 500,
    displayOrder: 0,
    displayPrice: r'$0.99',
  ),
  GemPackage(
    id: 'gems.medium',
    gems: 1200,
    bonusGems: 100,
    displayOrder: 1,
    displayPrice: r'$2.99',
  ),
  GemPackage(
    id: 'gems.large',
    gems: 2500,
    bonusGems: 350,
    displayOrder: 2,
    featured: true,
    displayPrice: r'$4.99',
  ),
  GemPackage(
    id: 'gems.mega',
    gems: 6000,
    bonusGems: 1200,
    displayOrder: 3,
    displayPrice: r'$9.99',
  ),
];

enum GemPurchaseStatus {
  unavailable,
  initiated,
  pending,
  verifying,
  successful,
  canceled,
  failed,
  verificationFailed,
}

class GemPurchaseResult {
  const GemPurchaseResult(this.status, {this.balance});
  final GemPurchaseStatus status;
  final int? balance;
}

/// Payment provider boundary. Only a server-verified transaction can mutate
/// the local wallet.
abstract interface class GemPurchaseService {
  Future<GemPurchaseResult> purchase(GemPackage package);
  Stream<GemPurchaseResult> get updates;
  bool get isAvailable;
  bool productAvailable(String productId);
  String? storePrice(String productId);
  Future<void> loadProducts();
  Future<void> dispose();
}

/// Safe fallback used for local-only sessions and unsupported platforms.
class UnavailableGemPurchaseService implements GemPurchaseService {
  const UnavailableGemPurchaseService();

  @override
  Future<GemPurchaseResult> purchase(GemPackage package) async =>
      const GemPurchaseResult(GemPurchaseStatus.unavailable);

  @override
  Stream<GemPurchaseResult> get updates => const Stream.empty();

  @override
  bool get isAvailable => false;

  @override
  bool productAvailable(String productId) => false;

  @override
  String? storePrice(String productId) => null;

  @override
  Future<void> loadProducts() async {}

  @override
  Future<void> dispose() async {}
}
