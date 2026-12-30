'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const { PGlite } = require('@electric-sql/pglite');

const proposalDir = path.join(__dirname, '..', 'proposals');
const accessSql = fs.readFileSync(path.join(proposalDir, '20261218_org_location_access.sql'), 'utf8');
const inventorySql = fs.readFileSync(path.join(proposalDir, '20261218_org_inventory_workflow.sql'), 'utf8');
const ids = {
  owner: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  manager: 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
  staff: 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
  outsider: 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',
  orgA: '11111111-1111-4111-8111-111111111111',
  orgB: '22222222-2222-4222-8222-222222222222',
  locA1: '33333333-3333-4333-8333-333333333331',
  locA2: '33333333-3333-4333-8333-333333333332',
  locB1: '44444444-4444-4444-8444-444444444441',
  memberOwner: '55555555-5555-4555-8555-555555555551',
  memberManager: '55555555-5555-4555-8555-555555555552',
  memberStaff: '55555555-5555-4555-8555-555555555553',
  memberOther: '55555555-5555-4555-8555-555555555555',
};

async function newDb() {
  const db = new PGlite();
  await db.exec(`
    CREATE ROLE anon;
    CREATE ROLE authenticated;
    CREATE ROLE service_role;
    CREATE SCHEMA auth;
    CREATE TABLE auth.users (id uuid PRIMARY KEY);
    CREATE FUNCTION auth.uid() RETURNS uuid
      LANGUAGE sql STABLE
      AS $$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
    GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
  `);
  await db.exec(accessSql);
  await db.exec(inventorySql);
  await db.exec(`
    INSERT INTO auth.users(id) VALUES
      ('${ids.owner}'), ('${ids.manager}'), ('${ids.staff}'), ('${ids.outsider}');
    INSERT INTO public.organizations(id, name) VALUES
      ('${ids.orgA}', 'Org A'), ('${ids.orgB}', 'Org B');
    INSERT INTO public.locations(id, organization_id, name) VALUES
      ('${ids.locA1}', '${ids.orgA}', 'A - North'),
      ('${ids.locA2}', '${ids.orgA}', 'A - South'),
      ('${ids.locB1}', '${ids.orgB}', 'B - Main');
    INSERT INTO public.organization_memberships(id, organization_id, user_id, role) VALUES
      ('${ids.memberOwner}', '${ids.orgA}', '${ids.owner}', 'owner'),
      ('${ids.memberManager}', '${ids.orgA}', '${ids.manager}', 'manager'),
      ('${ids.memberStaff}', '${ids.orgA}', '${ids.staff}', 'staff'),
      ('${ids.memberOther}', '${ids.orgB}', '${ids.outsider}', 'owner');
    INSERT INTO public.membership_locations(membership_id, organization_id, location_id) VALUES
      ('${ids.memberManager}', '${ids.orgA}', '${ids.locA1}'),
      ('${ids.memberStaff}', '${ids.orgA}', '${ids.locA1}');
  `);
  return db;
}

async function setActor(db, userId) {
  await db.query("SELECT set_config('request.jwt.claim.sub', $1, false)", [userId]);
}

async function today(db) {
  const result = await db.query("SELECT (timezone('Asia/Kolkata', now()))::date::text AS today");
  return result.rows[0].today;
}

function addDays(date, days) {
  const value = new Date(`${date}T00:00:00.000Z`);
  value.setUTCDate(value.getUTCDate() + days);
  return value.toISOString().slice(0, 10);
}

async function receive(db, userId, batchCode, item, quantity, expiryDate, locationId = ids.locA1, unit = 'kg') {
  await setActor(db, userId);
  const result = await db.query(
    `SELECT public.org_receive_batch($1,$2,$3,$4,$5,$6,$7::date,$8::date,$9,$10) AS value`,
    [ids.orgA, locationId, batchCode, item, unit, quantity, await today(db), expiryDate, `receive:${batchCode}`, 'synthetic test'],
  );
  return result.rows[0].value;
}

test('org-scoped FEFO issue allocates in stable expiry order and records attributable movements', async (t) => {
  const db = await newDb();
  t.after(() => db.close());
  const currentDate = await today(db);
  const early = await receive(db, ids.owner, 'LOT-EARLY', 'Rice', 2, addDays(currentDate, 2));
  const later = await receive(db, ids.owner, 'LOT-LATER', 'Rice', 5, addDays(currentDate, 10));

  await setActor(db, ids.staff);
  const result = await db.query(
    `SELECT public.org_issue_stock($1,$2,'Rice','kg',3,'FEFO',$3::date,'issue-key-1','REQ-1') AS value`,
    [ids.orgA, ids.locA1, currentDate],
  );
  const issue = result.rows[0].value;
  assert.equal(Number(issue.requested), 3);
  assert.equal(Number(issue.fulfilled), 3);
  assert.equal(Number(issue.shortfall), 0);
  assert.deepEqual(issue.allocations.map((line) => [line.batchId, Number(line.quantity)]), [[early.id, 2], [later.id, 1]]);

  const retry = await db.query(
    `SELECT public.org_issue_stock($1,$2,'Rice','kg',3,'FEFO',$3::date,'issue-key-1','REQ-1') AS value`,
    [ids.orgA, ids.locA1, currentDate],
  );
  assert.deepEqual(retry.rows[0].value, issue, 'same idempotency key and payload must replay the original result');
  await assert.rejects(
    db.query(
      `SELECT public.org_issue_stock($1,$2,'Rice','kg',4,'FEFO',$3::date,'issue-key-1','REQ-1')`,
      [ids.orgA, ids.locA1, currentDate],
    ),
    /idempotency key was already used with different request data/i,
  );

  const audit = await db.query(
    "SELECT actor_user_id, event_type, quantity, policy FROM public.org_inventory_movements WHERE reference='REQ-1' ORDER BY quantity",
  );
  assert.deepEqual(audit.rows, [
    { actor_user_id: ids.staff, event_type: 'ISSUE', quantity: '1.000', policy: 'FEFO' },
    { actor_user_id: ids.staff, event_type: 'ISSUE', quantity: '2.000', policy: 'FEFO' },
  ]);
});

test('receive retries replay one batch/movement and reject an idempotency key reused with different data', async (t) => {
  const db = await newDb();
  t.after(() => db.close());
  const currentDate = await today(db);
  await setActor(db, ids.staff);
  const args = [ids.orgA, ids.locA1, 'IDEMPOTENT-LOT', 'Rice', 'kg', 2, currentDate, addDays(currentDate, 5), 'receive-key-once', 'same request'];
  const first = await db.query(
    'SELECT public.org_receive_batch($1,$2,$3,$4,$5,$6,$7::date,$8::date,$9,$10) AS value',
    args,
  );
  const retry = await db.query(
    'SELECT public.org_receive_batch($1,$2,$3,$4,$5,$6,$7::date,$8::date,$9,$10) AS value',
    args,
  );
  assert.deepEqual(retry.rows[0].value, first.rows[0].value);
  await assert.rejects(
    db.query(
      'SELECT public.org_receive_batch($1,$2,$3,$4,$5,$6,$7::date,$8::date,$9,$10)',
      [ids.orgA, ids.locA1, 'IDEMPOTENT-LOT', 'Rice', 'kg', 3, currentDate, addDays(currentDate, 5), 'receive-key-once', 'same request'],
    ),
    /idempotency key was already used with different request data/i,
  );
  const batches = await db.query("SELECT id, quantity FROM public.org_inventory_batches WHERE batch_code='IDEMPOTENT-LOT'");
  const movements = await db.query("SELECT id FROM public.org_inventory_movements WHERE batch_id=$1", [first.rows[0].value.id]);
  assert.deepEqual(batches.rows, [{ id: first.rows[0].value.id, quantity: '2.000' }]);
  assert.equal(movements.rows.length, 1);
  const ledgerAcl = await db.query(
    "SELECT has_table_privilege('authenticated','public.org_inventory_operations','SELECT') AS can_read",
  );
  assert.equal(ledgerAcl.rows[0].can_read, false, 'clients must not inspect the private idempotency ledger');
});

test('item and unit matching is exact; no case folding or unit conversion is applied', async (t) => {
  const db = await newDb();
  t.after(() => db.close());
  const currentDate = await today(db);
  await receive(db, ids.owner, 'EXACT-RICE-KG', 'Rice', 3, addDays(currentDate, 5));
  await receive(db, ids.owner, 'LOWERCASE-RICE-KG', 'rice', 4, addDays(currentDate, 4));
  await receive(db, ids.owner, 'RICE-GRAMS', 'Rice', 20, addDays(currentDate, 3), ids.locA1, 'g');

  await setActor(db, ids.staff);
  const result = await db.query(
    `SELECT public.org_issue_stock($1,$2,'Rice','kg',5,'FEFO',$3::date,'exact-item-unit-key','exact match') AS value`,
    [ids.orgA, ids.locA1, currentDate],
  );
  assert.equal(Number(result.rows[0].value.fulfilled), 3);
  assert.equal(Number(result.rows[0].value.shortfall), 2);
  assert.equal(result.rows[0].value.allocations.length, 1);
  const remaining = await db.query(
    "SELECT item_name, unit, quantity FROM public.org_inventory_batches WHERE batch_code IN ('LOWERCASE-RICE-KG','RICE-GRAMS') ORDER BY batch_code",
  );
  assert.deepEqual(remaining.rows, [
    { item_name: 'rice', unit: 'kg', quantity: '4.000' },
    { item_name: 'Rice', unit: 'g', quantity: '20.000' },
  ]);
});

test('issue reports an honest shortfall and excludes expired, quarantined, recalled and other-location stock', async (t) => {
  const db = await newDb();
  t.after(() => db.close());
  const currentDate = await today(db);
  await receive(db, ids.owner, 'ELIGIBLE', 'Beans', 1, addDays(currentDate, 5), ids.locA1);
  await receive(db, ids.owner, 'OTHER-LOCATION', 'Beans', 8, addDays(currentDate, 5), ids.locA2);
  await db.query(
    `INSERT INTO public.org_inventory_batches
      (organization_id,location_id,batch_code,item_name,unit,quantity,received_date,expiry_date,safety_status,created_by)
     VALUES
      ($1,$2,'OLD','Beans','kg',5,$3::date - 8,$3::date - 1,'active',$4),
      ($1,$2,'QUARANTINED','Beans','kg',4,$3::date - 1,$3::date + 4,'quarantined',$4),
      ($1,$2,'RECALLED','Beans','kg',6,$3::date - 1,$3::date + 4,'recalled',$4)`,
    [ids.orgA, ids.locA1, currentDate, ids.owner],
  );

  await setActor(db, ids.staff);
  const result = await db.query(
    `SELECT public.org_issue_stock($1,$2,'Beans','kg',10,'FEFO',$3::date,'issue-key-short','REQ-SHORT') AS value`,
    [ids.orgA, ids.locA1, currentDate],
  );
  assert.equal(Number(result.rows[0].value.fulfilled), 1);
  assert.equal(Number(result.rows[0].value.shortfall), 9);
  assert.equal(result.rows[0].value.allocations.length, 1);
  const untouched = await db.query(
    "SELECT batch_code, quantity FROM public.org_inventory_batches WHERE organization_id=$1 AND location_id=$2 AND batch_code IN ('OLD','QUARANTINED','RECALLED','OTHER-LOCATION') ORDER BY batch_code",
    [ids.orgA, ids.locA1],
  );
  assert.deepEqual(untouched.rows, [
    { batch_code: 'OLD', quantity: '5.000' },
    { batch_code: 'QUARANTINED', quantity: '4.000' },
    { batch_code: 'RECALLED', quantity: '6.000' },
  ]);
});

test('staff can receive only at assigned locations; cross-location and cross-organization writes fail closed', async (t) => {
  const db = await newDb();
  t.after(() => db.close());
  const currentDate = await today(db);

  const allowed = await receive(db, ids.staff, 'STAFF-RECEIPT', 'Oil', 2, addDays(currentDate, 5), ids.locA1);
  assert.equal(allowed.created_by, ids.staff);
  await assert.rejects(
    receive(db, ids.staff, 'UNASSIGNED-LOCATION', 'Oil', 2, addDays(currentDate, 5), ids.locA2),
    /no access to this organization location/i,
  );

  await setActor(db, ids.manager);
  await assert.rejects(
    db.query(
      `SELECT public.org_receive_batch($1,$2,'FOREIGN-ORG','Oil','kg',1,$3::date,$4::date,'foreign-key','spoof')`,
      [ids.orgB, ids.locB1, currentDate, addDays(currentDate, 5)],
    ),
    /no access to this organization location/i,
  );

  await setActor(db, ids.manager);
  const managerScope = await db.query('SELECT public.org_can_manage_location($1,$2) AS assigned, public.org_can_manage_location($1,$3) AS unassigned', [ids.orgA, ids.locA1, ids.locA2]);
  assert.deepEqual(managerScope.rows[0], { assigned: true, unassigned: false });
  await setActor(db, ids.staff);
  const staffManagement = await db.query('SELECT public.org_can_manage_location($1,$2) AS allowed', [ids.orgA, ids.locA1]);
  assert.equal(staffManagement.rows[0].allowed, false);

  await setActor(db, ids.owner);
  const ownerScope = await db.query('SELECT public.org_can_manage_location($1,$2) AS allowed', [ids.orgA, ids.locA2]);
  assert.equal(ownerScope.rows[0].allowed, true);
  const ownerReceipt = await db.query(
    `SELECT public.org_receive_batch($1,$2,'OWNER-OTHER-LOCATION','Oil','kg',1,$3::date,$4::date,'owner-other-location-key','owner') AS value`,
    [ids.orgA, ids.locA2, currentDate, addDays(currentDate, 5)],
  );
  assert.equal(ownerReceipt.rows[0].value.location_id, ids.locA2);

  await setActor(db, ids.outsider);
  await db.query(
    `SELECT public.org_receive_batch($1,$2,'ORG-B-ONLY','Oil','kg',1,$3::date,$4::date,'org-b-key','tenant B')`,
    [ids.orgB, ids.locB1, currentDate, addDays(currentDate, 5)],
  );
  await db.exec('SET ROLE authenticated');
  const visible = await db.query('SELECT batch_code FROM public.org_inventory_batches ORDER BY batch_code');
  assert.deepEqual(visible.rows.map((row) => row.batch_code), ['ORG-B-ONLY']);
  await db.exec('RESET ROLE');
});

test('expiry-day stock is eligible, expired receipts are rejected, and direct inventory writes are denied', async (t) => {
  const db = await newDb();
  t.after(() => db.close());
  const currentDate = await today(db);
  const expiringToday = await receive(db, ids.staff, 'EXPIRY-TODAY', 'Yogurt', 1, currentDate);
  assert.equal(expiringToday.expiry_date, currentDate);
  await assert.rejects(
    receive(db, ids.staff, 'PAST-EXPIRY', 'Yogurt', 1, addDays(currentDate, -1)),
    /batch details.*already expired/i,
  );

  await setActor(db, ids.staff);
  await db.exec('SET ROLE authenticated');
  const visible = await db.query('SELECT id FROM public.org_inventory_batches WHERE id=$1', [expiringToday.id]);
  assert.deepEqual(visible.rows.map((row) => row.id), [expiringToday.id]);
  await assert.rejects(
    db.query('UPDATE public.org_inventory_batches SET quantity=99 WHERE id=$1', [expiringToday.id]),
    /permission denied/i,
  );
  await assert.rejects(
    db.query('DELETE FROM public.org_inventory_movements WHERE batch_id=$1', [expiringToday.id]),
    /permission denied/i,
  );
  await db.exec('RESET ROLE');

  const issue = await db.query(
    `SELECT public.org_issue_stock($1,$2,'Yogurt','kg',1,'FEFO',$3::date,'expiry-day-key','expiry-day') AS value`,
    [ids.orgA, ids.locA1, currentDate],
  );
  assert.equal(Number(issue.rows[0].value.fulfilled), 1);
  assert.equal(issue.rows[0].value.allocations[0].batchId, expiringToday.id);
});

test('only managers can adjust/write off stock, and archive is idempotent and zero-stock-only', async (t) => {
  const db = await newDb();
  t.after(() => db.close());
  const currentDate = await today(db);
  const batch = await receive(db, ids.owner, 'MANAGED-LOT', 'Rice', 2, addDays(currentDate, 4));

  await setActor(db, ids.staff);
  await assert.rejects(
    db.query("SELECT public.org_adjust_stock($1,$2,$3,'add',1,'staff-adjust','blocked')", [ids.orgA, ids.locA1, batch.id]),
    /manager access to this organization location is required/i,
  );
  await assert.rejects(
    db.query("SELECT public.org_archive_batch($1,$2,$3,'staff-archive')", [ids.orgA, ids.locA1, batch.id]),
    /manager access to this organization location is required/i,
  );

  await setActor(db, ids.manager);
  await assert.rejects(
    db.query('SELECT public.org_archive_batch($1,$2,$3,$4)', [ids.orgA, ids.locA1, batch.id, 'archive-early']),
    /only when quantity is zero/i,
  );
  const added = await db.query(
    "SELECT public.org_adjust_stock($1,$2,$3,'add',1,'manager-add','count correction') AS value",
    [ids.orgA, ids.locA1, batch.id],
  );
  assert.equal(Number(added.rows[0].value.quantity), 3);
  const addRetry = await db.query(
    "SELECT public.org_adjust_stock($1,$2,$3,'add',1,'manager-add','count correction') AS value",
    [ids.orgA, ids.locA1, batch.id],
  );
  assert.deepEqual(addRetry.rows[0].value, added.rows[0].value);
  await assert.rejects(
    db.query("SELECT public.org_adjust_stock($1,$2,$3,'add',2,'manager-add','changed')", [ids.orgA, ids.locA1, batch.id]),
    /idempotency key was already used with different request data/i,
  );
  const removed = await db.query(
    "SELECT public.org_adjust_stock($1,$2,$3,'remove',3,'manager-remove','count correction') AS value",
    [ids.orgA, ids.locA1, batch.id],
  );
  assert.equal(Number(removed.rows[0].value.quantity), 0);
  const archived = await db.query(
    'SELECT public.org_archive_batch($1,$2,$3,$4) AS value',
    [ids.orgA, ids.locA1, batch.id, 'manager-archive'],
  );
  assert.equal(archived.rows[0].value.safety_status, 'archived');
  const archiveRetry = await db.query(
    'SELECT public.org_archive_batch($1,$2,$3,$4) AS value',
    [ids.orgA, ids.locA1, batch.id, 'manager-archive'],
  );
  assert.deepEqual(archiveRetry.rows[0].value, archived.rows[0].value);

  await db.query(
    `INSERT INTO public.org_inventory_batches
      (organization_id,location_id,batch_code,item_name,unit,quantity,received_date,expiry_date,created_by)
     VALUES ($1,$2,'EXPIRED-MANAGED','Rice','kg',2,$3::date - 10,$3::date - 1,$4)`,
    [ids.orgA, ids.locA1, currentDate, ids.owner],
  );
  const expired = await db.query("SELECT id FROM public.org_inventory_batches WHERE batch_code='EXPIRED-MANAGED'");
  const notExpired = await receive(db, ids.owner, 'NOT-EXPIRED-WRITEOFF', 'Rice', 1, addDays(currentDate, 5));
  await setActor(db, ids.manager);
  await assert.rejects(
    db.query("SELECT public.org_adjust_stock($1,$2,$3,'writeoff',1,'not-expired','test')", [ids.orgA, ids.locA1, notExpired.id]),
    /only expired stock can be written off/i,
  );
  const writtenOff = await db.query(
    "SELECT public.org_adjust_stock($1,$2,$3,'writeoff',1,'expired-writeoff','expired stock') AS value",
    [ids.orgA, ids.locA1, expired.rows[0].id],
  );
  assert.equal(Number(writtenOff.rows[0].value.quantity), 1);
  const movementTypes = await db.query(
    "SELECT event_type FROM public.org_inventory_movements WHERE batch_id=$1 ORDER BY event_type",
    [expired.rows[0].id],
  );
  assert.deepEqual(movementTypes.rows, [{ event_type: 'EXPIRED_WRITE_OFF' }]);
});
