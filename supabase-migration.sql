-- ============================================================
-- FuelMatch — Supabase Migration
-- Executar no SQL Editor do Supabase (projeto fuelmatch)
-- ============================================================

-- Habilitar extensões necessárias
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- ── ENUMS ────────────────────────────────────────────────────

CREATE TYPE "Role" AS ENUM ('NUTRITIONIST', 'ATHLETE', 'ADMIN');
CREATE TYPE "Gender" AS ENUM ('MALE', 'FEMALE', 'OTHER');
CREATE TYPE "Goal" AS ENUM ('HYPERTROPHY', 'CUTTING', 'BODY_RECOMPOSITION', 'MAINTENANCE');
CREATE TYPE "TrainingExperience" AS ENUM ('BEGINNER', 'INTERMEDIATE', 'ADVANCED');
CREATE TYPE "MealType" AS ENUM ('PRE_WORKOUT', 'INTRA_WORKOUT', 'POST_WORKOUT', 'REGULAR');
CREATE TYPE "FoodSource" AS ENUM ('TACO', 'CUSTOM', 'BARCODE');
CREATE TYPE "TrainingIntensity" AS ENUM ('HEAVY', 'MODERATE', 'LIGHT', 'REST');
CREATE TYPE "AlertType" AS ENUM ('WEIGHT_STAGNATION', 'LOW_ADHERENCE', 'LOW_ENERGY', 'MISSED_CHECKIN', 'GOAL_ACHIEVED', 'PLATEAU_RISK');
CREATE TYPE "AlertSeverity" AS ENUM ('CRITICAL', 'WARNING', 'INFO');
CREATE TYPE "SubscriptionPlan" AS ENUM ('ATHLETE_FREE', 'ATHLETE_PRO', 'NUTRITIONIST_PRO');
CREATE TYPE "SubscriptionStatus" AS ENUM ('ACTIVE', 'INACTIVE', 'PAST_DUE', 'CANCELED');

-- ── TABELAS ──────────────────────────────────────────────────

CREATE TABLE users (
  id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  email       TEXT UNIQUE NOT NULL,
  password    TEXT NOT NULL,
  role        "Role" NOT NULL DEFAULT 'ATHLETE',
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE refresh_tokens (
  id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  token       TEXT UNIQUE NOT NULL,
  user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  expires_at  TIMESTAMPTZ NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE nutritionists (
  id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id       UUID UNIQUE NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  full_name     TEXT NOT NULL,
  crn_number    TEXT UNIQUE NOT NULL,
  specialties   TEXT[] NOT NULL DEFAULT '{}',
  bio           TEXT,
  photo_url     TEXT,
  instagram_url TEXT,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE athletes (
  id                    UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id               UUID UNIQUE NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  nutritionist_id       UUID REFERENCES nutritionists(id),
  full_name             TEXT NOT NULL,
  birth_date            TIMESTAMPTZ NOT NULL,
  gender                "Gender" NOT NULL,
  height_cm             FLOAT NOT NULL,
  weight_kg             FLOAT NOT NULL,
  body_fat_percent      FLOAT,
  lean_mass_kg          FLOAT,
  goal                  "Goal" NOT NULL,
  training_experience   "TrainingExperience" NOT NULL DEFAULT 'BEGINNER',
  training_days_per_week INT NOT NULL DEFAULT 4,
  anamnesis             JSONB,
  created_at            TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at            TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE meal_plans (
  id                  UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  athlete_id          UUID NOT NULL REFERENCES athletes(id) ON DELETE CASCADE,
  nutritionist_id     UUID NOT NULL REFERENCES nutritionists(id),
  name                TEXT NOT NULL,
  is_active           BOOLEAN NOT NULL DEFAULT FALSE,
  base_calories       FLOAT NOT NULL,
  base_protein_g      FLOAT NOT NULL,
  base_carbs_g        FLOAT NOT NULL,
  base_fat_g          FLOAT NOT NULL,
  periodization_rules JSONB,
  notes               TEXT,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE meals (
  id           UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  meal_plan_id UUID NOT NULL REFERENCES meal_plans(id) ON DELETE CASCADE,
  name         TEXT NOT NULL,
  time_of_day  TEXT NOT NULL,
  meal_type    "MealType" NOT NULL DEFAULT 'REGULAR',
  "order"      INT NOT NULL DEFAULT 0,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE foods (
  id         UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  name       TEXT NOT NULL,
  brand      TEXT,
  per_100g   BOOLEAN NOT NULL DEFAULT TRUE,
  calories   FLOAT NOT NULL,
  protein_g  FLOAT NOT NULL,
  carbs_g    FLOAT NOT NULL,
  fat_g      FLOAT NOT NULL,
  fiber_g    FLOAT,
  sodium_mg  FLOAT,
  source     "FoodSource" NOT NULL DEFAULT 'TACO',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_foods_name ON foods USING gin(to_tsvector('portuguese', name));
CREATE INDEX idx_foods_name_simple ON foods(name);

CREATE TABLE meal_foods (
  id         UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  meal_id    UUID NOT NULL REFERENCES meals(id) ON DELETE CASCADE,
  food_id    UUID NOT NULL REFERENCES foods(id),
  quantity_g FLOAT NOT NULL
);

CREATE TABLE check_ins (
  id                 UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  athlete_id         UUID NOT NULL REFERENCES athletes(id) ON DELETE CASCADE,
  week_number        INT NOT NULL,
  year               INT NOT NULL,
  weight_kg          FLOAT,
  energy_level       INT NOT NULL CHECK (energy_level BETWEEN 1 AND 5),
  sleep_quality      INT NOT NULL CHECK (sleep_quality BETWEEN 1 AND 5),
  adherence_percent  INT NOT NULL CHECK (adherence_percent BETWEEN 0 AND 100),
  performance_level  INT NOT NULL CHECK (performance_level BETWEEN 1 AND 5),
  notes              TEXT,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (athlete_id, week_number, year)
);

CREATE TABLE training_logs (
  id         UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  athlete_id UUID NOT NULL REFERENCES athletes(id) ON DELETE CASCADE,
  date       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  intensity  "TrainingIntensity" NOT NULL,
  notes      TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE alerts (
  id               UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  nutritionist_id  UUID NOT NULL REFERENCES nutritionists(id) ON DELETE CASCADE,
  athlete_id       UUID NOT NULL,
  type             "AlertType" NOT NULL,
  severity         "AlertSeverity" NOT NULL,
  message          TEXT NOT NULL,
  is_dismissed     BOOLEAN NOT NULL DEFAULT FALSE,
  dismissed_at     TIMESTAMPTZ,
  dismiss_note     TEXT,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE subscriptions (
  id                UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  nutritionist_id   UUID UNIQUE REFERENCES nutritionists(id),
  athlete_id        UUID UNIQUE REFERENCES athletes(id),
  plan              "SubscriptionPlan" NOT NULL,
  status            "SubscriptionStatus" NOT NULL DEFAULT 'INACTIVE',
  pagarme_id        TEXT UNIQUE,
  current_period_end TIMESTAMPTZ,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ── UPDATED_AT automático ─────────────────────────────────────

CREATE OR REPLACE FUNCTION update_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER users_updated_at        BEFORE UPDATE ON users        FOR EACH ROW EXECUTE FUNCTION update_updated_at();
CREATE TRIGGER nutritionists_updated_at BEFORE UPDATE ON nutritionists FOR EACH ROW EXECUTE FUNCTION update_updated_at();
CREATE TRIGGER athletes_updated_at     BEFORE UPDATE ON athletes     FOR EACH ROW EXECUTE FUNCTION update_updated_at();
CREATE TRIGGER meal_plans_updated_at   BEFORE UPDATE ON meal_plans   FOR EACH ROW EXECUTE FUNCTION update_updated_at();
CREATE TRIGGER subscriptions_updated_at BEFORE UPDATE ON subscriptions FOR EACH ROW EXECUTE FUNCTION update_updated_at();

-- ── RLS (Row Level Security) — desabilitar para uso via API ──
-- A API usa service role key, não RLS.
ALTER TABLE users           DISABLE ROW LEVEL SECURITY;
ALTER TABLE nutritionists   DISABLE ROW LEVEL SECURITY;
ALTER TABLE athletes        DISABLE ROW LEVEL SECURITY;
ALTER TABLE meal_plans      DISABLE ROW LEVEL SECURITY;
ALTER TABLE meals           DISABLE ROW LEVEL SECURITY;
ALTER TABLE foods           DISABLE ROW LEVEL SECURITY;
ALTER TABLE meal_foods      DISABLE ROW LEVEL SECURITY;
ALTER TABLE check_ins       DISABLE ROW LEVEL SECURITY;
ALTER TABLE training_logs   DISABLE ROW LEVEL SECURITY;
ALTER TABLE alerts          DISABLE ROW LEVEL SECURITY;
ALTER TABLE subscriptions   DISABLE ROW LEVEL SECURITY;
ALTER TABLE refresh_tokens  DISABLE ROW LEVEL SECURITY;
