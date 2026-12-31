ALTER TABLE profiles
  ADD COLUMN IF NOT EXISTS taste_revision BIGINT NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS learning_started_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS exploration_mix TEXT NOT NULL DEFAULT 'starting',
  ADD COLUMN IF NOT EXISTS exploration_review_marker INT NOT NULL DEFAULT 0;

UPDATE profiles
SET learning_started_at = now()
WHERE learning_started_at IS NULL;

ALTER TABLE daily_crates
  ADD COLUMN IF NOT EXISTS ranking_version TEXT,
  ADD COLUMN IF NOT EXISTS taste_revision BIGINT,
  ADD COLUMN IF NOT EXISTS draw_seed TEXT;

ALTER TABLE crate_events
  ADD COLUMN IF NOT EXISTS extra_batch_id UUID,
  ADD COLUMN IF NOT EXISTS request_id TEXT,
  ADD COLUMN IF NOT EXISTS pick_context_id UUID,
  ADD COLUMN IF NOT EXISTS created_save BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS playable_seconds DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS ignored_for_learning BOOLEAN NOT NULL DEFAULT false;

CREATE TABLE IF NOT EXISTS extra_batches (
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  day DATE NOT NULL,
  timezone TEXT NOT NULL DEFAULT 'UTC',
  request_id TEXT NOT NULL,
  track_ids TEXT[] NOT NULL,
  current_index INT NOT NULL DEFAULT 0,
  ranking_version TEXT,
  taste_revision BIGINT,
  draw_seed TEXT,
  exhausted BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (user_id, request_id)
);

CREATE INDEX IF NOT EXISTS extra_batches_user_day ON extra_batches (user_id, day, created_at);

CREATE TABLE IF NOT EXISTS pick_context (
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  crate_id UUID REFERENCES daily_crates(id) ON DELETE CASCADE,
  extra_batch_id UUID REFERENCES extra_batches(id) ON DELETE CASCADE,
  position INT NOT NULL,
  track_id TEXT NOT NULL,
  artist_id TEXT NOT NULL,
  genre_ids TEXT[] NOT NULL DEFAULT '{}',
  tag_ids TEXT[] NOT NULL DEFAULT '{}',
  playable_seconds DOUBLE PRECISION,
  category TEXT,
  exposure BOOLEAN NOT NULL DEFAULT false,
  reconstructed BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (
    (crate_id IS NOT NULL AND extra_batch_id IS NULL)
    OR (crate_id IS NULL AND extra_batch_id IS NOT NULL)
  )
);

CREATE UNIQUE INDEX IF NOT EXISTS pick_context_crate_position
  ON pick_context (crate_id, position) WHERE crate_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS pick_context_crate_track
  ON pick_context (crate_id, track_id) WHERE crate_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS pick_context_extra_position
  ON pick_context (extra_batch_id, position) WHERE extra_batch_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS pick_context_extra_track
  ON pick_context (extra_batch_id, track_id) WHERE extra_batch_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS crate_events_active_extra_decision
  ON crate_events (extra_batch_id, track_id)
  WHERE undone = false AND extra_batch_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS crate_events_user_created
  ON crate_events (user_id, created_at);

CREATE TABLE IF NOT EXISTS revisit_events (
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  playback_id TEXT NOT NULL,
  track_id TEXT NOT NULL,
  day DATE NOT NULL,
  occurred_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  genre_ids TEXT[] NOT NULL DEFAULT '{}',
  tag_ids TEXT[] NOT NULL DEFAULT '{}',
  artist_id TEXT,
  UNIQUE (user_id, playback_id)
);

CREATE INDEX IF NOT EXISTS revisit_events_user_track_day
  ON revisit_events (user_id, track_id, day, occurred_at);

CREATE TABLE IF NOT EXISTS request_receipts (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  request_id TEXT NOT NULL,
  operation TEXT NOT NULL,
  target TEXT,
  payload_fingerprint TEXT NOT NULL,
  result_ref TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, request_id)
);
