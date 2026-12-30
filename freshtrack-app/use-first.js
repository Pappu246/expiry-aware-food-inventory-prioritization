'use strict';

(function attachUseFirst(root, factory) {
  const api = factory();
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  if (root) root.FreshTrackUseFirst = api;
})(typeof window !== 'undefined' ? window : globalThis, function createUseFirst() {
  const DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/;

  function validDate(value) {
    if (typeof value !== 'string' || !DATE_PATTERN.test(value)) return false;
    const date = new Date(`${value}T00:00:00.000Z`);
    return !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === value;
  }

  function addDays(dateText, days) {
    const date = new Date(`${dateText}T00:00:00.000Z`);
    date.setUTCDate(date.getUTCDate() + days);
    return date.toISOString().slice(0, 10);
  }

  function roundQuantity(value) {
    return Math.round((value + Number.EPSILON) * 1000) / 1000;
  }

  function compareText(a, b) { return a < b ? -1 : a > b ? 1 : 0; }

  function isIssueEligible(batch, today) {
    if (!batch || typeof batch !== 'object' || Array.isArray(batch)) return false;
    const quantity = Number(batch.quantity);
    return batch.archived !== true &&
      batch.quarantined !== true && batch.recalled !== true &&
      (!Object.hasOwn(batch, 'safety_status') || batch.safety_status === 'active') &&
      Number.isFinite(quantity) && quantity > 0 &&
      validDate(batch.received_date) && batch.received_date <= today &&
      validDate(batch.expiry_date) && batch.expiry_date >= today;
  }

  function buildUseFirstQueue(batches, today, alertDays = 7) {
    if (!validDate(today)) throw new Error('Queue date must be a valid YYYY-MM-DD date.');
    const days = Number.isInteger(Number(alertDays)) && Number(alertDays) >= 1 && Number(alertDays) <= 90
      ? Number(alertDays)
      : 7;
    const lastAlertDate = addDays(today, days);
    const groups = new Map();

    for (const batch of batches) {
      if (!isIssueEligible(batch, today) || batch.expiry_date > lastAlertDate) continue;
      const itemName = String(batch.item_name ?? '').trim();
      const unit = String(batch.unit ?? '').trim();
      if (!itemName || !unit) continue;
      // Exact string/unit keys intentionally avoid implicit unit conversion or case folding.
      const key = JSON.stringify([itemName, unit]);
      if (!groups.has(key)) {
        groups.set(key, {
          itemName,
          unit,
          quantityInWindow: 0,
          nextExpiryDate: batch.expiry_date,
          batchCount: 0,
        });
      }
      const row = groups.get(key);
      row.quantityInWindow = roundQuantity(row.quantityInWindow + Number(batch.quantity));
      if (batch.expiry_date < row.nextExpiryDate) row.nextExpiryDate = batch.expiry_date;
      row.batchCount += 1;
    }

    return [...groups.values()].sort((a, b) =>
      compareText(a.nextExpiryDate, b.nextExpiryDate) ||
      compareText(a.itemName, b.itemName) ||
      compareText(a.unit, b.unit)
    );
  }

  return { buildUseFirstQueue, isIssueEligible, validDate };
});
