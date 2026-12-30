ALTER TABLE profiles
  ADD COLUMN IF NOT EXISTS display_name TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS bio TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS photo_key TEXT,
  ADD COLUMN IF NOT EXISTS timezone TEXT NOT NULL DEFAULT 'UTC',
  ADD COLUMN IF NOT EXISTS artist_view BOOLEAN NOT NULL DEFAULT false;

ALTER TABLE daily_crates
  ADD COLUMN IF NOT EXISTS id UUID,
  ADD COLUMN IF NOT EXISTS timezone TEXT NOT NULL DEFAULT 'UTC';

UPDATE daily_crates SET id = gen_random_uuid() WHERE id IS NULL;

ALTER TABLE daily_crates
  ALTER COLUMN id SET DEFAULT gen_random_uuid(),
  ALTER COLUMN id SET NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS daily_crates_id ON daily_crates (id);

ALTER TABLE crate_events
  ADD COLUMN IF NOT EXISTS crate_id UUID;

UPDATE crate_events e
SET crate_id = c.id
FROM daily_crates c
WHERE e.crate_id IS NULL AND e.user_id = c.user_id AND e.day = c.day;

CREATE UNIQUE INDEX IF NOT EXISTS crate_events_active_decision
  ON crate_events (crate_id, track_id)
  WHERE undone = false AND crate_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS crate_events_crate ON crate_events (crate_id, created_at);

ALTER TABLE artists
  ADD COLUMN IF NOT EXISTS links TEXT NOT NULL DEFAULT '';
