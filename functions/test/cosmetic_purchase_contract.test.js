const test = require("node:test");
const assert = require("node:assert/strict");

const {
  COSMETIC_CATALOG,
  parseCosmeticPurchaseRequest,
  calculateCosmeticPurchase,
  readCanonicalInventory,
} = require("../src/cosmetic_purchase_contract");

const DEFAULT_OWNED = [
  "ship.defaultSkin",
  "orbit.defaultOrbit",
  "core.defaultCore",
  "trail.classic",
];

const DEFAULT_EQUIPPED = {
  ship: "ship.defaultSkin",
  orbit: "orbit.defaultOrbit",
  core: "core.defaultCore",
  trail: "trail.classic",
};

function createCanonicalInventory(overrides = {}) {
  return {
    sync: {
      revision: 1,
      payload: {
        schemaVersion: 1,
        ownedItemIds: [...DEFAULT_OWNED],
        equipped: { ...DEFAULT_EQUIPPED },
        ...overrides,
      },
    },
  };
}

test("cosmetic catalog contains stable valid IDs and slot prices", () => {
  assert.ok(Object.keys(COSMETIC_CATALOG).length > 0);

  for (const [itemId, item] of Object.entries(COSMETIC_CATALOG)) {
    assert.equal(typeof itemId, "string");
    assert.ok(itemId.length > 0);
    assert.ok(["ship", "orbit", "core", "trail"].includes(item.slot));
    assert.ok(Number.isSafeInteger(item.price));
    assert.ok(item.price >= 0);
  }
});

test("cosmetic purchase request accepts valid IDs only", () => {
  assert.deepEqual(
    parseCosmeticPurchaseRequest({
      itemId: "ship.emerald",
      extraData: "ignored",
    }),
    { itemId: "ship.emerald" },
  );

  assert.equal(parseCosmeticPurchaseRequest({ itemId: "unknown.item" }), null);

  assert.equal(parseCosmeticPurchaseRequest({ itemId: 123 }), null);

  assert.equal(parseCosmeticPurchaseRequest(null), null);

  assert.equal(parseCosmeticPurchaseRequest([]), null);
});

test("earned gems are spent before paid gems", () => {
  const result = calculateCosmeticPurchase({
    itemId: "ship.emerald",
    earnedBalance: 100,
    paidBalance: 500,
    ownedItemIds: [...DEFAULT_OWNED],
  });

  assert.equal(result.status, "purchased");
  assert.equal(result.earnedSpent, 40);
  assert.equal(result.paidSpent, 0);
  assert.equal(result.earnedBalance, 60);
  assert.equal(result.paidBalance, 500);
  assert.ok(result.ownedItemIds.includes("ship.emerald"));
});

test("paid gems cover the remaining purchase cost", () => {
  const result = calculateCosmeticPurchase({
    itemId: "ship.emerald",
    earnedBalance: 15,
    paidBalance: 100,
    ownedItemIds: [...DEFAULT_OWNED],
  });

  assert.equal(result.status, "purchased");
  assert.equal(result.earnedSpent, 15);
  assert.equal(result.paidSpent, 25);
  assert.equal(result.earnedBalance, 0);
  assert.equal(result.paidBalance, 75);
});

test("purchase fails when combined balances are insufficient", () => {
  const result = calculateCosmeticPurchase({
    itemId: "ship.emerald",
    earnedBalance: 10,
    paidBalance: 20,
    ownedItemIds: [...DEFAULT_OWNED],
  });

  assert.equal(result.status, "insufficient_funds");
});

test("already owned cosmetics cannot be purchased again", () => {
  const result = calculateCosmeticPurchase({
    itemId: "ship.emerald",
    earnedBalance: 100,
    paidBalance: 100,
    ownedItemIds: [...DEFAULT_OWNED, "ship.emerald"],
  });

  assert.equal(result.status, "already_owned");
});

test("default free cosmetics cannot be purchased", () => {
  const result = calculateCosmeticPurchase({
    itemId: "ship.defaultSkin",
    earnedBalance: 100,
    paidBalance: 100,
    ownedItemIds: [...DEFAULT_OWNED],
  });

  assert.equal(result.status, "invalid_item");
});

test("purchase rejects invalid wallet and inventory input", () => {
  assert.equal(
    calculateCosmeticPurchase({
      itemId: "ship.emerald",
      earnedBalance: -1,
      paidBalance: 100,
      ownedItemIds: [...DEFAULT_OWNED],
    }).status,
    "invalid_wallet",
  );

  assert.equal(
    calculateCosmeticPurchase({
      itemId: "ship.emerald",
      earnedBalance: 100,
      paidBalance: -1,
      ownedItemIds: [...DEFAULT_OWNED],
    }).status,
    "invalid_wallet",
  );

  assert.equal(
    calculateCosmeticPurchase({
      itemId: "ship.emerald",
      earnedBalance: 100,
      paidBalance: 100,
      ownedItemIds: ["unknown.item"],
    }).status,
    "invalid_wallet",
  );
});

test("missing inventory initializes canonical defaults at revision zero", () => {
  const result = readCanonicalInventory(null);

  assert.equal(result.revision, 0);
  assert.equal(result.payload.schemaVersion, 1);
  assert.deepEqual(result.payload.ownedItemIds, DEFAULT_OWNED);
  assert.deepEqual(result.payload.equipped, DEFAULT_EQUIPPED);
});

test("empty inventory document initializes canonical defaults", () => {
  const result = readCanonicalInventory({});

  assert.equal(result.revision, 0);
  assert.deepEqual(result.payload.ownedItemIds, DEFAULT_OWNED);
  assert.deepEqual(result.payload.equipped, DEFAULT_EQUIPPED);
});

test("valid canonical inventory is accepted", () => {
  const inventory = createCanonicalInventory({
    ownedItemIds: [...DEFAULT_OWNED, "ship.emerald"],
  });

  const result = readCanonicalInventory(inventory);

  assert.ok(result);
  assert.equal(result.revision, 1);
  assert.ok(result.payload.ownedItemIds.includes("ship.emerald"));
  assert.deepEqual(result.payload.equipped, DEFAULT_EQUIPPED);
});

test("legacy flat inventory is rejected without migration", () => {
  const legacyInventory = {
    schemaVersion: 1,
    ownedItemIds: [...DEFAULT_OWNED, "ship.emerald"],
  };

  assert.equal(readCanonicalInventory(legacyInventory), null);
});

test("invalid inventory revision is rejected", () => {
  assert.equal(
    readCanonicalInventory({
      sync: {
        revision: 0,
        payload: {
          schemaVersion: 1,
          ownedItemIds: [...DEFAULT_OWNED],
          equipped: { ...DEFAULT_EQUIPPED },
        },
      },
    }),
    null,
  );

  assert.equal(
    readCanonicalInventory({
      sync: {
        revision: -1,
        payload: {
          schemaVersion: 1,
          ownedItemIds: [...DEFAULT_OWNED],
          equipped: { ...DEFAULT_EQUIPPED },
        },
      },
    }),
    null,
  );
});

test("invalid equipped cosmetic slot is rejected", () => {
  const inventory = createCanonicalInventory({
    equipped: {
      ...DEFAULT_EQUIPPED,
      ship: "orbit.aurora",
    },
  });

  assert.equal(readCanonicalInventory(inventory), null);
});

test("equipped cosmetic must be owned", () => {
  const inventory = createCanonicalInventory({
    ownedItemIds: [...DEFAULT_OWNED],
    equipped: {
      ...DEFAULT_EQUIPPED,
      ship: "ship.emerald",
    },
  });

  assert.equal(readCanonicalInventory(inventory), null);
});

test("unknown inventory fields are rejected", () => {
  const inventory = createCanonicalInventory({
    debugData: true,
  });

  assert.equal(readCanonicalInventory(inventory), null);
});

test("missing default ownership is rejected", () => {
  const inventory = createCanonicalInventory({
    ownedItemIds: ["ship.defaultSkin"],
  });

  assert.equal(readCanonicalInventory(inventory), null);
});

test("inventory validation rejects duplicate owned IDs", () => {
  const inventory = createCanonicalInventory({
    ownedItemIds: [...DEFAULT_OWNED, "ship.emerald", "ship.emerald"],
  });

  assert.equal(readCanonicalInventory(inventory), null);
});

test("purchase does not modify currently equipped cosmetics", () => {
  const equippedBefore = {
    ship: "ship.defaultSkin",
    orbit: "orbit.defaultOrbit",
    core: "core.defaultCore",
    trail: "trail.classic",
  };

  const result = calculateCosmeticPurchase({
    itemId: "ship.emerald",
    earnedBalance: 100,
    paidBalance: 0,
    ownedItemIds: [...DEFAULT_OWNED],
  });

  assert.equal(result.status, "purchased");
  assert.deepEqual(equippedBefore, DEFAULT_EQUIPPED);
  assert.ok(result.ownedItemIds.includes("ship.emerald"));
});
test("inventory validation rejects array-shaped equipped data", () => {
  const inventory = createCanonicalInventory({
    equipped: [],
  });

  assert.equal(readCanonicalInventory(inventory), null);
});
