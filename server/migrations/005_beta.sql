ALTER TABLE users ADD COLUMN verified_at timestamptz, ADD COLUMN session_version integer NOT NULL DEFAULT 0;
CREATE TABLE email_codes (
 email text NOT NULL, purpose text NOT NULL, digest text NOT NULL, source text NOT NULL,
 sent_at timestamptz NOT NULL DEFAULT now(), attempts integer NOT NULL DEFAULT 0,
 PRIMARY KEY(email,purpose)
);
CREATE INDEX email_codes_source ON email_codes(source,sent_at);
ALTER TABLE extra_batches ADD COLUMN pilot_grant boolean NOT NULL DEFAULT false;
CREATE UNIQUE INDEX one_daily_bonus ON extra_batches(user_id,day) WHERE pilot_grant;
