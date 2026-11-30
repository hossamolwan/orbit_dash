# Purchase verification backend foundation

`verifyAndFulfillGemPurchase` is a Firebase Functions v2 callable used by the
Android Google Play purchase flow in Flutter. The client starts a consumable
purchase with the Firebase UID's SHA-256 digest as Play's obfuscated account
ID, listens for purchase updates and redeliveries, and sends only the product
ID and Google Play purchase token to this callable. It grants no gems from a
store success callback alone.

The callable verifies the token against Google Play and checks the product,
account binding, purchase state, and quantity. It determines the gem amount
from `src/purchase_contract.js`, records fulfillment idempotently, then
consumes the Play product. The client credits the exact server-returned
quantity to the UID-scoped local `GemWallet` only after a fulfilled response.
The wallet stores the backend's token hash as a persistent local idempotency
key; raw purchase tokens are not written to local storage or logs.

On Android debug builds App Check uses the debug provider. Register that
debug token in Firebase Console before testing the callable. Release Android
builds use Play Integrity. The callable continues to enforce both Firebase
Authentication and App Check.

## Request contract

The callable requires a Firebase Authentication session and App Check. Its
request contains only:

```json
{"productId":"gems.small","purchaseToken":"<Google Play token>"}
```

The authenticated Firebase UID is authoritative. The caller cannot submit a
UID, a success flag, or a gem quantity. Product IDs and grants are defined in
`src/purchase_contract.js`; grants include the existing package bonuses.

The future Billing client must set Play Billing's obfuscated external account
ID to the lowercase SHA-256 hex digest of the authenticated Firebase UID. The
backend requires the same value in the Google-verified purchase response. This
prevents a token from being claimed by a different signed-in account.

## Durable records

- `gemPurchaseTransactions/{sha256(purchaseToken)}` is the global token
  uniqueness record. It stores the transaction ID, token hash, Firebase UID,
  product ID, state, verified/fulfilled/consumed timestamps, granted amount,
  attempt metadata, and a safe failure code. The raw purchase token is never
  written to Firestore or logs.
- `players/{uid}/economy/gems` stores the server-owned `paidBalance` separately
  from the existing local wallet. It is not currently read by Flutter.

The Firestore transaction writes the paid balance and
`fulfilled_pending_consumption` record atomically. Repeated verified requests
for a fulfilled token return the existing transaction and do not grant again.
The function then consumes the Play product. If consumption fails or its
response is interrupted, the durable fulfilled state remains and a retry
checks Play's consumption state before finishing the transaction record.

States are `pending`, `fulfilled_pending_consumption`, `fulfilled`, and
`rejected`. Only a Google-verified `PURCHASED` state may grant. `PENDING` is
recorded without a grant; a verified cancellation is terminally rejected.
Google API/configuration failures return an error and grant nothing, leaving a
later authenticated request free to retry verification.

## Required setup before deployment

1. Set `PLAY_PACKAGE_NAME` to the final Android application ID. The repository
   currently uses `com.example.orbit_dash`, which must be confirmed before
   creating Play products.
2. Enable Cloud Functions and billing for the Firebase project.
3. Enable the Google Play Developer API, link the Play Console app to the
   Google Cloud project, and grant the Functions runtime service account the
   minimum Play Console/API access needed to verify and consume one-time
   products. The function uses Application Default Credentials; no service
   account key is included.
4. Configure Firebase App Check for Android before invoking the callable.
5. Review deployed Firestore rules. This repository has no tracked Firestore
   rules, so deployment must not proceed until clients are confirmed unable to
   write `gemPurchaseTransactions` or `players/{uid}/economy/gems`.
6. Create these one-time consumable Play products in the app whose package
   name is configured by `PLAY_PACKAGE_NAME`:

   - `gems.small` — 500 gems — $0.99 reference display price
   - `gems.medium` — 1,300 gems — $2.99 reference display price
   - `gems.large` — 2,850 gems — $4.99 reference display price
   - `gems.mega` — 7,200 gems — $9.99 reference display price

   The app reads the localized price from Google Play when the product is
   available. Reference prices remain display fallbacks; Play Console is the
   authority for regional prices. Configure each item as a consumable, publish
   it to the intended test track, and test with a licensed tester account.

The Play API method used is `purchases.productsv2.getproductpurchasev2`; the
runtime identity must be authorized for the Android Publisher API. No
credentials or access are assumed to be configured by this repository.

## Current limits

- Google Play Billing is enabled only on Android. Other platforms report that
  purchases are unavailable.
- The verified purchase is added to the existing local `GemWallet` after the
  callable returns. The backend's `paidBalance` remains a separate server
  record and is not currently fetched or merged across devices. Local wallet
  storage is user-editable and is not the authority for purchase fulfillment.
- The wallet remembers up to 10,000 verified transaction hashes. If that
  ledger is full, local credit fails closed; a server-backed balance reader is
  needed before the client can recover that case automatically.
- If the app exits after server fulfillment but before local wallet persistence,
  Google Play may already have consumed the product. The backend transaction
  remains idempotent, but no purchase-history/balance reconciliation endpoint
  currently repairs the local balance across devices or after lost redelivery.
- A failed Play consume is recoverable by retrying this callable; no scheduled
  reconciler or RTDN handler is included.
- Firestore rules are not created or replaced because the repository does not
  contain the current rules needed to preserve the existing player repository.
- No player-data restore/apply, migration, cloud sync, or general purchase
  coordinator is included.
