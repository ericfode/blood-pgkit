CREATE SCHEMA shop;
CREATE TYPE shop.mood AS ENUM ('calm', 'it''s busy');
CREATE DOMAIN shop.price AS numeric(20, 4) CHECK (VALUE >= 0);
CREATE FUNCTION shop.refuse() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION '"#no deletes"#'; END $$;

CREATE TABLE every_kind (
  id bigint PRIMARY KEY,
  small smallint NOT NULL,
  whole integer,
  ratio double precision NOT NULL,
  exact numeric NOT NULL,
  flag boolean NOT NULL,
  body text NOT NULL,
  note varchar(200),
  token uuid NOT NULL,
  raw bytea NOT NULL,
  seen_at timestamptz NOT NULL,
  born date NOT NULL,
  doc jsonb NOT NULL,
  tags text[] NOT NULL,
  counts bigint[]
);

CREATE TABLE shop."Order" (
  "match" integer GENERATED ALWAYS AS IDENTITY,
  "Unit price" shop.price NOT NULL DEFAULT 1.5,
  mood shop.mood NOT NULL DEFAULT 'calm',
  made_at timestamptz NOT NULL DEFAULT now(),
  remark text DEFAULT 'none',
  doubled numeric GENERATED ALWAYS AS ("Unit price" * 2) STORED,
  PRIMARY KEY ("match")
);
CREATE TRIGGER keep BEFORE DELETE ON shop."Order" FOR EACH ROW EXECUTE FUNCTION shop.refuse();
CREATE INDEX order_mood ON shop."Order" (mood) WHERE remark IS NOT NULL;
CREATE VIEW shop.calm AS SELECT "match" FROM shop."Order" WHERE mood = 'calm';

CREATE TABLE tally (
  day date NOT NULL,
  name text NOT NULL,
  amount bigint NOT NULL,
  PRIMARY KEY (day, name)
) PARTITION BY RANGE (day);
CREATE TABLE tally_2026 PARTITION OF tally FOR VALUES FROM ('2026-01-01') TO ('2027-01-01');
