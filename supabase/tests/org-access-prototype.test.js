'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const { PGlite } = require('@electric-sql/pglite');

const proposalPath = path.join(__dirname, '..', 'proposals', '20261218_org_location_access.sql');
const proposalSql = fs.readFileSync(proposalPath, 'utf8');
const ids = {
  owner: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  manager: 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
  staff: 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
  suspended: 'dddddddd-dddd-4ddd-8ddd-dddddddddddd',
  outsider: 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',
  noMembership: 'ffffffff-ffff-4fff-8fff-ffffffffffff',
  orgA: '11111111-1111-4111-8111-111111111111',
  orgB: '22222222-2222-4222-8222-222222222222',
  locA1: '33333333-3333-4333-8333-333333333331',
  locA2: '33333333-3333-4333-8333-333333333332',
  locB1: '44444444-4444-4444-8444-444444444441',
  memberOwner: '55555555-5555-4555-8555-555555555551',
  memberManager: '55555555-5555-4555-8555-555555555552',
  memberStaff: '55555555-5555-4555-8555-555555555553',
  memberSuspended: '55555555-5555-4555-8555-555555555554',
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
  await db.exec(proposalSql);
  await db.exec(`
    INSERT INTO auth.users(id) VALUES
      ('${ids.owner}'), ('${ids.manager}'), ('${ids.staff}'),
      ('${ids.suspended}'), ('${ids.outsider}'), ('${ids.noMembership}');
    INSERT INTO public.organizations(id, name) VALUES
      ('${ids.orgA}', 'Org A'), ('${ids.orgB}', 'Org B');
    INSERT INTO public.locations(id, organization_id, name) VALUES
      ('${ids.locA1}', '${ids.orgA}', 'A - North'),
      ('${ids.locA2}', '${ids.orgA}', 'A - South'),
      ('${ids.locB1}', '${ids.orgB}', 'B - Main');
    INSERT INTO public.organization_memberships(id, organization_id, user_id, role, status) VALUES
      ('${ids.memberOwner}', '${ids.orgA}', '${ids.owner}', 'owner', 'active'),
      ('${ids.memberManager}', '${ids.orgA}', '${ids.manager}', 'manager', 'active'),
      ('${ids.memberStaff}', '${ids.orgA}', '${ids.staff}', 'staff', 'active'),
      ('${ids.memberSuspended}', '${ids.orgA}', '${ids.suspended}', 'staff', 'suspended'),
      ('${ids.memberOther}', '${ids.orgB}', '${ids.outsider}', 'owner', 'active');
    INSERT INTO public.membership_locations(membership_id, organization_id, location_id) VALUES
      ('${ids.memberManager}', '${ids.orgA}', '${ids.locA1}'),
      ('${ids.memberStaff}', '${ids.orgA}', '${ids.locA1}'),
      ('${ids.memberSuspended}', '${ids.orgA}', '${ids.locA1}');
  `);
  return db;
}

async function runAs(db, userId, callback) {
  await db.query("SELECT set_config('request.jwt.claim.sub', $1, false)", [userId]);
  await db.exec('SET ROLE authenticated');
  try {
    return await callback();
  } finally {
    await db.exec('RESET ROLE');
  }
}

test('org owners are organization-wide; managers and staff are limited to explicitly assigned locations', async (t) => {
  const db = await newDb();
  t.after(() => db.close());

  await runAs(db, ids.owner, async () => {
    const orgs = await db.query('SELECT id FROM public.organizations ORDER BY id');
    assert.deepEqual(orgs.rows.map((row) => row.id), [ids.orgA]);
    const locations = await db.query('SELECT id FROM public.locations ORDER BY id');
    assert.deepEqual(locations.rows.map((row) => row.id), [ids.locA1, ids.locA2]);
    const members = await db.query('SELECT user_id FROM public.organization_memberships ORDER BY user_id');
    assert.equal(members.rows.length, 4);
  });

  for (const userId of [ids.manager, ids.staff]) {
    await runAs(db, userId, async () => {
      const orgs = await db.query('SELECT id FROM public.organizations ORDER BY id');
      assert.deepEqual(orgs.rows.map((row) => row.id), [ids.orgA]);
      const locations = await db.query('SELECT id FROM public.locations ORDER BY id');
      assert.deepEqual(locations.rows.map((row) => row.id), [ids.locA1]);
      const members = await db.query('SELECT user_id FROM public.organization_memberships ORDER BY user_id');
      assert.deepEqual(members.rows.map((row) => row.user_id), [userId]);
    });
  }
});

test('no membership, suspended membership and another organization cannot grant access', async (t) => {
  const db = await newDb();
  t.after(() => db.close());

  for (const userId of [ids.suspended, ids.noMembership]) {
    await runAs(db, userId, async () => {
      const orgs = await db.query('SELECT id FROM public.organizations ORDER BY id');
      const locations = await db.query('SELECT id FROM public.locations ORDER BY id');
      assert.deepEqual(orgs.rows, []);
      assert.deepEqual(locations.rows, []);
    });
  }

  await runAs(db, ids.outsider, async () => {
    const orgs = await db.query('SELECT id FROM public.organizations ORDER BY id');
    const locations = await db.query('SELECT id FROM public.locations ORDER BY id');
    assert.deepEqual(orgs.rows.map((row) => row.id), [ids.orgB]);
    assert.deepEqual(locations.rows.map((row) => row.id), [ids.locB1]);
  });

  await runAs(db, ids.manager, async () => {
    const hasOtherLocation = await db.query('SELECT public.org_has_location_access($1,$2) AS allowed', [ids.orgA, ids.locA2]);
    const hasForeignOrg = await db.query('SELECT public.org_has_location_access($1,$2) AS allowed', [ids.orgB, ids.locB1]);
    assert.equal(hasOtherLocation.rows[0].allowed, false);
    assert.equal(hasForeignOrg.rows[0].allowed, false);
  });
});

test('tenant consistency is enforced by composite foreign keys, and authenticated clients cannot write directly', async (t) => {
  const db = await newDb();
  t.after(() => db.close());

  await assert.rejects(
    db.query('INSERT INTO public.membership_locations(membership_id,organization_id,location_id) VALUES ($1,$2,$3)', [ids.memberManager, ids.orgA, ids.locB1]),
    /foreign key/i,
  );
  await assert.rejects(
    db.query('DELETE FROM public.organizations WHERE id=$1', [ids.orgA]),
    /foreign key/i,
    'Organization deletion must not cascade through its inventory authorization structure.',
  );

  await runAs(db, ids.owner, async () => {
    await assert.rejects(
      db.query("UPDATE public.organizations SET name='spoofed' WHERE id=$1", [ids.orgA]),
      /permission denied/i,
    );
    await assert.rejects(
      db.query("INSERT INTO public.locations(organization_id,name) VALUES ($1,'unauthorized')", [ids.orgA]),
      /permission denied/i,
    );
  });
});

test('prototype authorization helpers pin an empty search_path and are not executable by anon', async (t) => {
  const db = await newDb();
  t.after(() => db.close());
  const functions = await db.query(`
    SELECT p.proname AS name, p.prosecdef AS security_definer, p.proconfig AS config,
      has_function_privilege('anon', p.oid, 'EXECUTE') AS anon_execute
    FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname LIKE 'org_%'
    ORDER BY p.proname
  `);
  assert.equal(functions.rows.length, 4);
  for (const fn of functions.rows) {
    assert.equal(fn.security_definer, true);
    assert.ok(fn.config?.includes('search_path=""'));
    assert.equal(fn.anon_execute, false);
  }
});
