ALTER TABLE crate_events
  ADD COLUMN IF NOT EXISTS ignored_for_learning BOOLEAN NOT NULL DEFAULT false;
