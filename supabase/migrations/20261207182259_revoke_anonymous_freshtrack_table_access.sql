-- FreshTrack cloud UI validates a user session before reading inventory.
-- Anonymous API clients need no access to private inventory tables.
REVOKE ALL PRIVILEGES ON TABLE
  public.freshtrack_batches,
  public.freshtrack_movements,
  public.freshtrack_settings,
  public.freshtrack_backup_snapshots
FROM anon;
