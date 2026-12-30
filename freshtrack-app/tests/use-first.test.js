'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { buildUseFirstQueue, isIssueEligible } = require('../use-first');

const today = '2026-04-10';
function batch(overrides = {}) {
  return {
    id: 'batch-1',
    item_name: 'Rice',
    unit: 'kg',
    quantity: 2,
    received_date: '2026-04-01',
    expiry_date: '2026-04-12',
    archived: false,
    ...overrides,
  };
}

test('use-first contains only positive, received, unexpired stock through the inclusive alert boundary', () => {
  const queue = buildUseFirstQueue([
    batch({ id: 'today', expiry_date: today, quantity: 1 }),
    batch({ id: 'near', expiry_date: '2026-04-12', quantity: 2 }),
    batch({ id: 'boundary', expiry_date: '2026-04-17', quantity: 3 }),
    batch({ id: 'past', expiry_date: '2026-04-09', quantity: 4 }),
    batch({ id: 'outside', expiry_date: '2026-04-18', quantity: 5 }),
    batch({ id: 'future-receipt', received_date: '2026-04-11', expiry_date: '2026-04-12', quantity: 6 }),
    batch({ id: 'empty', expiry_date: '2026-04-12', quantity: 0 }),
    batch({ id: 'archived', expiry_date: '2026-04-12', quantity: 7, archived: true }),
    batch({ id: 'quarantined', expiry_date: '2026-04-12', quantity: 8, safety_status: 'quarantined' }),
    batch({ id: 'recalled', expiry_date: '2026-04-12', quantity: 9, safety_status: 'recalled' }),
  ], today, 7);

  assert.deepEqual(queue, [{
    itemName: 'Rice', unit: 'kg', quantityInWindow: 6,
    nextExpiryDate: today, batchCount: 3,
  }]);
});

test('use-first keeps exact item and unit keys separate and orders by next expiry deterministically', () => {
  const queue = buildUseFirstQueue([
    batch({ id: 'later', item_name: 'Beans', unit: 'kg', expiry_date: '2026-04-13' }),
    batch({ id: 'rice-grams', item_name: 'Rice', unit: 'g', expiry_date: '2026-04-11' }),
    batch({ id: 'rice-lower', item_name: 'rice', unit: 'kg', expiry_date: '2026-04-11' }),
    batch({ id: 'rice-kg', item_name: 'Rice', unit: 'kg', expiry_date: '2026-04-11' }),
  ], today, 7);
  assert.deepEqual(queue.map(({ itemName, unit }) => `${itemName}/${unit}`), [
    'Rice/g', 'Rice/kg', 'rice/kg', 'Beans/kg',
  ]);
});

test('issue eligibility rejects malformed dates and non-active safety statuses', () => {
  assert.equal(isIssueEligible(batch({ expiry_date: '2026-02-30' }), today), false);
  assert.equal(isIssueEligible(batch({ received_date: '2026-04-11' }), today), false);
  assert.equal(isIssueEligible(batch({ safety_status: 'quarantined' }), today), false);
  assert.equal(isIssueEligible(batch({ safety_status: '' }), today), false);
  assert.equal(isIssueEligible(batch({ quarantined: true }), today), false);
  assert.equal(isIssueEligible(batch(), today), true);
  assert.throws(() => buildUseFirstQueue([], 'not-a-date', 7), /valid YYYY-MM-DD/);
  assert.deepEqual(buildUseFirstQueue([batch({ expiry_date: '2026-04-18' })], today, 0), []);
});
