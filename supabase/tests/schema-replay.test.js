'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const { PGlite } = require('@electric-sql/pglite');

const root = path.resolve(__dirname, '..');
const baselinePath = path.join(root, 'baselines', '20261218_freshtrack_public_schema.sql');
const migrationDir = path.join(root, 'migrations');
const migrationFiles = fs.readdirSync(migrationDir).filter((name) => name.endsWith('.sql')).sort();
const baselineSql = fs.readFileSync(baselinePath, 'utf8');

async function newDisposableDatabase({ applyBaseline = true, applyMigrations = true } = {}) {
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
  if (applyBaseline) await db.exec(baselineSql);
  if (applyMigrations) {
    for (const file of migrationFiles) {
      await db.exec(fs.readFileSync(path.join(migrationDir, file), 'utf8'));
    }
  }
  return db;
}

async function setActor(db, userId) {
  await db.query("SELECT set_config('request.jwt.claim.sub', $1, false)", [userId]);
}

function addDays(isoDate, days) {
  const date = new Date(`${isoDate}T00:00:00.000Z`);
  date.setUTCDate(date.getUTCDate() + days);
  return date.toISOString().slice(0, 10);
}

async function databaseToday(db) {
  const result = await db.query("SELECT (timezone('Asia/Kolkata', now()))::date::text AS today");
  return result.rows[0].today;
}

async function receive(db, batchCode, expiryDate, quantity, userId) {
  await setActor(db, userId);
  const batch = {
    batchCode,
    itemName: 'Rice',
    category: 'Grains',
    quantity,
    unit: 'kg',
    receivedDate: await databaseToday(db),
    expiryDate,
    supplier: 'TEST FIXTURE',
    costPerUnit: 10,
    notes: 'Synthetic PGlite contract fixture',
  };
  const result = await db.query('SELECT public.freshtrack_receive_batch($1::jsonb) AS value', [JSON.stringify(batch)]);
  return result.rows[0].value;
}

async function count(db, sql, args = []) {
  const result = await db.query(sql, args);
  return Number(result.rows[0].count);
}

test('current schema snapshot plus all tracked migrations replays on a clean disposable Postgres', async (t) => {
  const db = await newDisposableDatabase();
  t.after(() => db.close());

  const version = await db.query('SELECT version() AS version');
  const tables = await count(db, "SELECT count(*) AS count FROM pg_tables WHERE schemaname='public' AND tablename LIKE 'freshtrack_%'");
  const columns = await count(db, "SELECT count(*) AS count FROM information_schema.columns WHERE table_schema='public' AND table_name LIKE 'freshtrack_%'");
  // PostgreSQL's pg_constraint includes one synthetic `n` entry per NOT NULL
  // column; compare the 27 declared CHECK / FK / PK constraints from the live
  // metadata rather than counting those implementation details.
  const constraints = await count(db, "SELECT count(*) AS count FROM pg_constraint c JOIN pg_class t ON t.oid=c.conrelid JOIN pg_namespace n ON n.oid=t.relnamespace WHERE n.nspname='public' AND t.relname LIKE 'freshtrack_%' AND c.contype IN ('c','f','p','u')");
  const indexes = await count(db, "SELECT count(*) AS count FROM pg_indexes WHERE schemaname='public' AND tablename LIKE 'freshtrack_%'");
  const policies = await count(db, "SELECT count(*) AS count FROM pg_policies WHERE schemaname='public' AND tablename LIKE 'freshtrack_%'");
  const triggers = await count(db, "SELECT count(*) AS count FROM information_schema.triggers WHERE trigger_schema='public' AND event_object_table LIKE 'freshtrack_%'");
  const functions = await count(db, "SELECT count(*) AS count FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname LIKE 'freshtrack_%'");
  const migrationsApplied = await db.query('SELECT $1::int AS count', [migrationFiles.length]);

  assert.match(version.rows[0].version, /PostgreSQL/);
  assert.equal(tables, 4);
  assert.equal(columns, 34);
  assert.equal(constraints, 27);
  assert.equal(indexes, 10);
  assert.equal(policies, 4);
  assert.equal(triggers, 2);
  assert.equal(functions, 10);
  assert.equal(migrationsApplied.rows[0].count, 5);

  for (const table of ['freshtrack_batches', 'freshtrack_movements', 'freshtrack_settings', 'freshtrack_backup_snapshots']) {
    const rls = await db.query(
      'SELECT c.relrowsecurity AS enabled, c.relforcerowsecurity AS forced FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname=$1 AND c.relname=$2',
      ['public', table],
    );
    assert.deepEqual(rls.rows[0], { enabled: true, forced: false });
    const grants = await db.query(
      'SELECT has_table_privilege($1,$2,$3) AS allowed',
      ['authenticated', `public.${table}`, 'SELECT'],
    );
    assert.equal(grants.rows[0].allowed, true);
    for (const role of ['anon', 'authenticated']) {
      const denied = await db.query(
        'SELECT has_table_privilege($1,$2,$3) AS allowed',
        [role, `public.${table}`, 'INSERT'],
      );
      assert.equal(denied.rows[0].allowed, false);
    }
    const anonymousRead = await db.query(
      'SELECT has_table_privilege($1,$2,$3) AS allowed',
      ['anon', `public.${table}`, 'SELECT'],
    );
    assert.equal(anonymousRead.rows[0].allowed, false);
  }
});

test('SECURITY DEFINER RPCs pin search_path and internal trigger/snapshot helpers stay non-callable to clients', async (t) => {
  const db = await newDisposableDatabase();
  t.after(() => db.close());

  const functions = await db.query(`
    SELECT p.proname AS name, p.prosecdef AS security_definer, p.proconfig AS config,
      has_function_privilege('anon', p.oid, 'EXECUTE') AS anon_execute,
      has_function_privilege('authenticated', p.oid, 'EXECUTE') AS authenticated_execute
    FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname LIKE 'freshtrack_%'
    ORDER BY p.proname
  `);
  assert.equal(functions.rows.length, 10);
  for (const fn of functions.rows) {
    assert.ok(fn.config?.includes('search_path=""'), `${fn.name} must pin an empty search_path`);
    assert.equal(fn.anon_execute, false, `${fn.name} must not be executable by anon`);
    const internal = ['freshtrack_preserve_snapshot', 'freshtrack_set_updated_at'].includes(fn.name);
    assert.equal(fn.authenticated_execute, !internal, `${fn.name} has an unexpected authenticated EXECUTE grant`);
    assert.equal(fn.security_definer, fn.name !== 'freshtrack_set_updated_at');
  }
});

test('a clean replay without the captured schema baseline fails closed at the missing trigger helper', async (t) => {
  const db = await newDisposableDatabase({ applyBaseline: false, applyMigrations: false });
  t.after(() => db.close());

  await db.exec(fs.readFileSync(path.join(migrationDir, migrationFiles[0]), 'utf8'));
  await assert.rejects(
    db.exec(fs.readFileSync(path.join(migrationDir, migrationFiles[1]), 'utf8')),
    /freshtrack_set_updated_at\(\).*does not exist/i,
    'The second tracked migration currently assumes the absent historical schema baseline.',
  );
});

test('database FEFO RPC allocates by expiry, returns shortfall, and never consumes expired or another user stock', async (t) => {
  const db = await newDisposableDatabase();
  t.after(() => db.close());

  const userA = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  const userB = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
  await db.query('INSERT INTO auth.users(id) VALUES ($1), ($2)', [userA, userB]);
  const today = await databaseToday(db);

  const first = await receive(db, 'FEFO-EARLY', addDays(today, 2), 2, userA);
  const second = await receive(db, 'FEFO-LATE', addDays(today, 10), 10, userA);
  await receive(db, 'OTHER-USER', addDays(today, 1), 7, userB);

  // Only the disposable test fixture uses direct owner SQL to model old stock;
  // no production rows are touched.
  await db.query(
    `INSERT INTO public.freshtrack_batches
      (user_id,batch_code,item_name,category,quantity,unit,received_date,expiry_date)
     VALUES ($1,'TEST-EXPIRED','Rice','Grains',5,'kg',$2::date - 7,$2::date - 1)`,
    [userA, today],
  );

  await setActor(db, userA);
  const issued = await db.query(
    `SELECT public.freshtrack_issue_stock('Rice','kg',3,'FEFO',$1::date,'TEST-ISSUE','synthetic') AS value`,
    [today],
  );
  const allocation = issued.rows[0].value;
  assert.equal(Number(allocation.fulfilled), 3);
  assert.equal(Number(allocation.shortfall), 0);
  assert.equal(allocation.allocations.length, 2);
  assert.equal(allocation.allocations[0].batchId, first.id);
  assert.equal(Number(allocation.allocations[0].quantity), 2);
  assert.equal(allocation.allocations[1].batchId, second.id);
  assert.equal(Number(allocation.allocations[1].quantity), 1);

  const overRequest = await db.query(
    `SELECT public.freshtrack_issue_stock('Rice','kg',20,'FEFO',$1::date,'TEST-SHORTFALL','synthetic') AS value`,
    [today],
  );
  assert.equal(Number(overRequest.rows[0].value.fulfilled), 9);
  assert.equal(Number(overRequest.rows[0].value.shortfall), 11);

  const expired = await db.query("SELECT quantity FROM public.freshtrack_batches WHERE user_id=$1 AND batch_code='TEST-EXPIRED'", [userA]);
  assert.equal(Number(expired.rows[0].quantity), 5);
  const otherTenant = await db.query("SELECT quantity FROM public.freshtrack_batches WHERE user_id=$1 AND batch_code='OTHER-USER'", [userB]);
  assert.equal(Number(otherTenant.rows[0].quantity), 7);

  await assert.rejects(
    receive(db, 'REJECT-PAST-EXPIRY', addDays(today, -1), 1, userA),
    /invalid or the batch is already expired/i,
  );
});

test('authenticated table access is owner-filtered and direct writes remain denied', async (t) => {
  const db = await newDisposableDatabase();
  t.after(() => db.close());
  const userA = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  const userB = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
  await db.query('INSERT INTO auth.users(id) VALUES ($1), ($2)', [userA, userB]);
  const today = await databaseToday(db);
  await receive(db, 'RLS-A', addDays(today, 5), 2, userA);
  await receive(db, 'RLS-B', addDays(today, 5), 3, userB);

  await setActor(db, userA);
  await db.exec('SET ROLE authenticated');
  const visible = await db.query('SELECT batch_code FROM public.freshtrack_batches ORDER BY batch_code');
  assert.deepEqual(visible.rows.map((row) => row.batch_code), ['RLS-A']);
  await assert.rejects(
    db.query("UPDATE public.freshtrack_batches SET quantity=99 WHERE batch_code='RLS-A'"),
    /permission denied/i,
  );
  await db.exec('RESET ROLE');
});

test('restore RPC accepts valid numeric quantities and rejects malformed payload before replacing stock', async (t) => {
  const db = await newDisposableDatabase();
  t.after(() => db.close());
  const user = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  await db.query('INSERT INTO auth.users(id) VALUES ($1)', [user]);
  const today = await databaseToday(db);
  await receive(db, 'PRE-RESTORE', addDays(today, 20), 4, user);
  await setActor(db, user);

  const batchId = '11111111-1111-4111-8111-111111111111';
  const movementId = '22222222-2222-4222-8222-222222222222';
  const batches = [{
    id: batchId,
    batchCode: 'RESTORED-1',
    itemName: 'Rice',
    category: 'Grains',
    quantity: 1.25,
    unit: 'kg',
    receivedDate: today,
    expiryDate: addDays(today, 30),
    supplier: '',
    costPerUnit: 0,
    notes: '',
    archived: false,
  }];
  const movements = [{
    id: movementId,
    batchId,
    date: today,
    batchCode: 'RESTORED-1',
    itemName: 'Rice',
    unit: 'kg',
    type: 'RECEIVE',
    quantity: 1.25,
    policy: '',
    reference: '',
    notes: 'Synthetic restore fixture',
  }];
  const restored = await db.query(
    'SELECT public.freshtrack_replace_inventory($1::jsonb,$2::jsonb,7) AS value',
    [JSON.stringify(batches), JSON.stringify(movements)],
  );
  assert.equal(restored.rows[0].value.restored, true);
  assert.equal(Number(restored.rows[0].value.batches), 1);
  assert.equal(Number(restored.rows[0].value.movements), 1);

  const invalid = [{ ...batches[0], quantity: -3 }];
  await assert.rejects(
    db.query('SELECT public.freshtrack_replace_inventory($1::jsonb,$2::jsonb,7)', [JSON.stringify(invalid), JSON.stringify(movements)]),
    /invalid batch record/i,
  );

  // This payload passes the function's initial batch-field checks but violates
  // the table cost constraint after the function has started replacement.
  // PostgreSQL must roll back the entire RPC, including its deletes/snapshot.
  const constraintInvalid = [{ ...batches[0], costPerUnit: -1 }];
  await assert.rejects(
    db.query('SELECT public.freshtrack_replace_inventory($1::jsonb,$2::jsonb,7)', [JSON.stringify(constraintInvalid), JSON.stringify(movements)]),
    /freshtrack_batches_cost_per_unit_check/i,
  );
  const stillPresent = await db.query('SELECT batch_code, quantity FROM public.freshtrack_batches WHERE user_id=$1', [user]);
  assert.deepEqual(stillPresent.rows, [{ batch_code: 'RESTORED-1', quantity: '1.250' }]);
});

test('stock adjustments enforce expiry, quantity and ownership gates; zero-stock batches can be archived', async (t) => {
  const db = await newDisposableDatabase();
  t.after(() => db.close());
  const owner = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  const other = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
  await db.query('INSERT INTO auth.users(id) VALUES ($1), ($2)', [owner, other]);
  const today = await databaseToday(db);
  const active = await receive(db, 'ADJUST-ACTIVE', addDays(today, 5), 5, owner);
  const otherBatch = await receive(db, 'ADJUST-OTHER', addDays(today, 5), 2, other);
  await setActor(db, owner);

  await assert.rejects(
    db.query("SELECT public.freshtrack_adjust_stock($1,'writeoff',1,'test')", [active.id]),
    /only expired stock can be written off/i,
  );
  const increased = await db.query(
    "SELECT public.freshtrack_adjust_stock($1,'receive',2,'test') AS value",
    [active.id],
  );
  assert.equal(Number(increased.rows[0].value.quantity), 7);
  await assert.rejects(
    db.query("SELECT public.freshtrack_adjust_stock($1,'remove',8,'test')", [active.id]),
    /exceeds current stock/i,
  );
  await assert.rejects(
    db.query("SELECT public.freshtrack_adjust_stock($1,'remove',1,'test')", [otherBatch.id]),
    /batch not found/i,
  );
  await assert.rejects(
    db.query('SELECT public.freshtrack_archive_batch($1)', [active.id]),
    /only when quantity is zero/i,
  );

  await db.query(
    `INSERT INTO public.freshtrack_batches
      (user_id,batch_code,item_name,category,quantity,unit,received_date,expiry_date)
     VALUES ($1,'ADJUST-EXPIRED','Rice','Grains',3,'kg',$2::date - 7,$2::date - 1)`,
    [owner, today],
  );
  const expired = await db.query("SELECT id FROM public.freshtrack_batches WHERE user_id=$1 AND batch_code='ADJUST-EXPIRED'", [owner]);
  await assert.rejects(
    db.query("SELECT public.freshtrack_adjust_stock($1,'receive',1,'test')", [expired.rows[0].id]),
    /cannot receive more units into an expired batch/i,
  );
  const writtenOff = await db.query(
    "SELECT public.freshtrack_adjust_stock($1,'writeoff',2,'expired stock test') AS value",
    [expired.rows[0].id],
  );
  assert.equal(Number(writtenOff.rows[0].value.quantity), 1);

  const issued = await db.query(
    "SELECT public.freshtrack_issue_stock('Rice','kg',7,'FEFO',$1::date,'ARCHIVE-TEST','test') AS value",
    [today],
  );
  assert.equal(Number(issued.rows[0].value.fulfilled), 7);
  const archived = await db.query('SELECT public.freshtrack_archive_batch($1) AS value', [active.id]);
  assert.equal(archived.rows[0].value.archived, true);
});

test('alert-day settings are owner-scoped and reject values outside the database constraint', async (t) => {
  const db = await newDisposableDatabase();
  t.after(() => db.close());
  const owner = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  const other = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
  await db.query('INSERT INTO auth.users(id) VALUES ($1), ($2)', [owner, other]);
  await setActor(db, owner);

  const updated = await db.query('SELECT public.freshtrack_set_alert_days(21) AS value');
  assert.equal(Number(updated.rows[0].value.alertDays), 21);
  await assert.rejects(
    db.query('SELECT public.freshtrack_set_alert_days(0)'),
    /alert window must be from 1 to 90 days/i,
  );
  const rows = await db.query('SELECT user_id, alert_days FROM public.freshtrack_settings ORDER BY user_id');
  assert.deepEqual(rows.rows, [{ user_id: owner, alert_days: 21 }]);
});
