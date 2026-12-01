part of '../main.dart';

class GemShopDialog extends StatefulWidget {
  const GemShopDialog({
    super.key,
    required this.balance,
    this.service = const UnavailableGemPurchaseService(),
  });

  final int balance;
  final GemPurchaseService service;

  @override
  State<GemShopDialog> createState() => _GemShopDialogState();
}

class _GemShopDialogState extends State<GemShopDialog> {
  StreamSubscription<GemPurchaseResult>? _purchaseUpdates;
  String? _selectedId;
  bool _pending = false;
  bool _catalogLoading = false;
  late int _balance;
  String? _message;

  @override
  void initState() {
    super.initState();
    _balance = widget.balance;
    _purchaseUpdates = widget.service.updates.listen(_showPurchaseUpdate);
    if (widget.service.isAvailable) {
      _catalogLoading = true;
      unawaited(_loadProducts());
    }
  }

  Future<void> _loadProducts() async {
    await widget.service.loadProducts();
    if (mounted) setState(() => _catalogLoading = false);
  }

  void _showPurchaseUpdate(GemPurchaseResult result) {
    if (!mounted) return;
    setState(() {
      if (result.balance != null) _balance = result.balance!;
      _message = _purchaseMessage(result.status);
      if (result.status != GemPurchaseStatus.initiated &&
          result.status != GemPurchaseStatus.verifying) {
        _pending = false;
      }
    });
  }

  String? _purchaseMessage(GemPurchaseStatus status) => switch (status) {
    GemPurchaseStatus.unavailable =>
      widget.service.isAvailable
          ? 'Purchases are unavailable right now. Your Gem balance has not changed.'
          : 'Purchases are coming soon. Your Gem balance has not changed.',
    GemPurchaseStatus.initiated => 'Opening Google Play checkout…',
    GemPurchaseStatus.verifying => 'Verifying your purchase securely…',
    GemPurchaseStatus.pending => 'Your purchase is pending. Gems will be added after Google Play confirms it.',
    GemPurchaseStatus.successful =>
      'Purchase successful. Your Gem balance has been updated.',
    GemPurchaseStatus.canceled =>
      'Purchase canceled. Your balance has not changed.',
    GemPurchaseStatus.failed =>
      'Purchase could not be completed. Please try again later.',
    GemPurchaseStatus.verificationFailed => 'We could not verify this purchase yet. No gems were added. Tap BUY to retry verification.',
  };

  @override
  void dispose() {
    unawaited(_purchaseUpdates?.cancel());
    super.dispose();
  }

  Future<void> _purchase(GemPackage package) async {
    if (_pending) return;
    setState(() {
      _pending = true;
      _message = null;
    });
    try {
      final result = await widget.service.purchase(package);
      if (!mounted) return;
      setState(() {
        if (result.balance != null) _balance = result.balance!;
        _message = _purchaseMessage(result.status);
        _pending =
            result.status == GemPurchaseStatus.initiated ||
            result.status == GemPurchaseStatus.verifying;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _message = _purchaseMessage(GemPurchaseStatus.failed);
          _pending = false;
        });
      }
    } finally {
      if (mounted && _pending) setState(() => _pending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: const Color(0xff10182a),
    insetPadding: const EdgeInsets.all(18),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 470, maxHeight: 680),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.diamond_rounded,
              color: Color(0xffffd66e),
              size: 34,
            ),
            const SizedBox(height: 6),
            const Text(
              'GEM SHOP',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              'YOUR BALANCE  $_balance G',
              key: const ValueKey('gem-shop-balance'),
              style: const TextStyle(
                color: Color(0xffffd66e),
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 14),
            for (final package in [
              ...gemPackages,
            ]..sort((a, b) => a.displayOrder.compareTo(b.displayOrder)))
              _packageTile(package),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  _message!,
                  key: const ValueKey('gem-purchase-message'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xff65eaff),
                    fontSize: 12,
                  ),
                ),
              ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: _pending ? null : () => Navigator.of(context).pop(),
              child: const Text('CLOSE'),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _packageTile(GemPackage package) {
    final selected = package.id == _selectedId;
    return InkWell(
      key: ValueKey('gem-package-${package.id}'),
      onTap: _pending
          ? null
          : () => setState(() {
              _selectedId = package.id;
              _message = null;
            }),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? const Color(0x3328c9e8) : const Color(0xff1b263c),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: package.featured
                ? const Color(0xffffd66e)
                : selected
                ? const Color(0xff65eaff)
                : const Color(0xff34435e),
          ),
        ),
        child: Row(
          children: [
            const Icon(Icons.diamond_rounded, color: Color(0xffffd66e)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${package.totalGems} GEMS',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                  if (package.bonusGems > 0)
                    Text(
                      '${package.gems} + ${package.bonusGems} BONUS',
                      style: const TextStyle(
                        color: Color(0xff65eaff),
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  if (package.featured)
                    const Text(
                      'BEST VALUE',
                      style: TextStyle(
                        color: Color(0xffffd66e),
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1,
                      ),
                    ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  widget.service.storePrice(package.id) ??
                      package.displayPrice ??
                      '—',
                  style: const TextStyle(
                    color: Color(0xffaebbd2),
                    fontSize: 10,
                  ),
                ),
                const SizedBox(height: 4),
                FilledButton(
                  onPressed: _pending || _catalogLoading
                      ? null
                      : () => _purchase(package),
                  child: _pending
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          widget.service.productAvailable(package.id)
                              ? 'BUY'
                              : 'NOT AVAILABLE',
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
