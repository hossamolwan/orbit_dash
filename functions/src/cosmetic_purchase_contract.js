const COSMETIC_CATALOG = Object.freeze({
  'ship.defaultSkin': { slot: 'ship', price: 0 },
  'ship.emerald': { slot: 'ship', price: 40 },
  'ship.nebula': { slot: 'ship', price: 100 },
  'ship.solar': { slot: 'ship', price: 250 },
  'ship.supernova': { slot: 'ship', price: 500 },
  'ship.obsidian': { slot: 'ship', price: 650 },
  'ship.prism': { slot: 'ship', price: 800 },
  'ship.inferno': { slot: 'ship', price: 950 },
  'ship.frostbite': { slot: 'ship', price: 1100 },
  'ship.phantom': { slot: 'ship', price: 1250 },

  'orbit.defaultOrbit': { slot: 'orbit', price: 0 },
  'orbit.aurora': { slot: 'orbit', price: 60 },
  'orbit.solar': { slot: 'orbit', price: 200 },
  'orbit.eclipse': { slot: 'orbit', price: 500 },
  'orbit.plasma': { slot: 'orbit', price: 600 },
  'orbit.ion': { slot: 'orbit', price: 750 },
  'orbit.pulsar': { slot: 'orbit', price: 900 },
  'orbit.void': { slot: 'orbit', price: 300 },
  'orbit.prism': { slot: 'orbit', price: 1200 },
  'orbit.radiant': { slot: 'orbit', price: 400 },

  'core.defaultCore': { slot: 'core', price: 0 },
  'core.crimson': { slot: 'core', price: 75 },
  'core.glacier': { slot: 'core', price: 300 },
  'core.toxic': { slot: 'core', price: 450 },
  'core.void': { slot: 'core', price: 600 },
  'core.magma': { slot: 'core', price: 750 },
  'core.ocean': { slot: 'core', price: 900 },
  'core.rose': { slot: 'core', price: 1050 },
  'core.stellar': { slot: 'core', price: 1200 },
  'core.quantum': { slot: 'core', price: 1400 },

  'trail.classic': { slot: 'trail', price: 0 },
  'trail.aurora': { slot: 'trail', price: 100 },
  'trail.solar': { slot: 'trail', price: 350 },
  'trail.frost': { slot: 'trail', price: 450 },
  'trail.phantom': { slot: 'trail', price: 550 },
  'trail.electric': { slot: 'trail', price: 700 },
  'trail.ember': { slot: 'trail', price: 850 },
  'trail.stardust': { slot: 'trail', price: 1000 },
  'trail.toxic': { slot: 'trail', price: 1150 },
  'trail.spectrum': { slot: 'trail', price: 1350 },
});

function parseCosmeticPurchaseRequest(data) {
  if (data === null || typeof data !== 'object' || Array.isArray(data)) return null;
  const { itemId } = data;
  if (typeof itemId !== 'string' || !Object.hasOwn(COSMETIC_CATALOG, itemId)) return null;
  return { itemId };
}

function calculateCosmeticPurchase({ itemId, earnedBalance, paidBalance, ownedItemIds }) {
  const item = COSMETIC_CATALOG[itemId];
  if (!item || item.price <= 0) return { status: 'invalid_item' };
  if (!Number.isSafeInteger(earnedBalance) || earnedBalance < 0 ||
      !Number.isSafeInteger(paidBalance) || paidBalance < 0 ||
      !Array.isArray(ownedItemIds) ||
      ownedItemIds.length > Object.keys(COSMETIC_CATALOG).length ||
      ownedItemIds.some((id) => typeof id !== 'string' ||
        !Object.hasOwn(COSMETIC_CATALOG, id)) ||
      new Set(ownedItemIds).size !== ownedItemIds.length) {
    return { status: 'invalid_wallet' };
  }
  if (ownedItemIds.includes(itemId)) return { status: 'already_owned' };
  const earnedSpent = Math.min(earnedBalance, item.price);
  const paidSpent = item.price - earnedSpent;
  if (paidBalance < paidSpent) return { status: 'insufficient_funds' };
  return {
    status: 'purchased',
    earnedBalance: earnedBalance - earnedSpent,
    paidBalance: paidBalance - paidSpent,
    earnedSpent,
    paidSpent,
    ownedItemIds: [...ownedItemIds, itemId],
  };
}

module.exports = { COSMETIC_CATALOG, calculateCosmeticPurchase, parseCosmeticPurchaseRequest };
