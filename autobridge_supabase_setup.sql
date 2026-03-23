-- ═══════════════════════════════════════════════════════════════
--  AUTOBRIDGE LLC — SUPABASE DATABASE SETUP
--  Run this entire file in: Supabase → SQL Editor → New Query
--  Takes about 10 seconds. Run it only once.
-- ═══════════════════════════════════════════════════════════════


-- ─── 1. PROFILES TABLE ───────────────────────────────────────────
-- Stores extra info about each user (linked to Supabase Auth)
CREATE TABLE IF NOT EXISTS profiles (
  id          UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  first_name  TEXT NOT NULL DEFAULT '',
  last_name   TEXT NOT NULL DEFAULT '',
  phone       TEXT,
  city        TEXT,
  role        TEXT NOT NULL DEFAULT 'client',  -- 'client' or 'admin'
  created_at  TIMESTAMPTZ DEFAULT NOW()
);

-- Auto-create a profile row whenever someone signs up
CREATE OR REPLACE FUNCTION create_profile_for_new_user()
RETURNS TRIGGER AS $$
BEGIN
  INSERT INTO public.profiles (id, first_name, last_name, role)
  VALUES (NEW.id, '', '', 'client')
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION create_profile_for_new_user();


-- ─── 2. ORDERS TABLE ─────────────────────────────────────────────
-- Every import order submitted through the portal
CREATE TABLE IF NOT EXISTS orders (
  id                TEXT PRIMARY KEY,          -- e.g. AB-2025-001
  client_id         UUID REFERENCES profiles(id) ON DELETE SET NULL,
  client_name       TEXT,
  vehicle           TEXT NOT NULL,
  auction_site      TEXT,                       -- 'Copart' or 'IAAI'
  auction_link      TEXT,
  auction_location  TEXT,
  state             TEXT,                       -- US state abbreviation
  lot_id            TEXT,
  assigned_port     TEXT NOT NULL,              -- Auto-assigned by portal
  towing_usd        NUMERIC(10,2) DEFAULT 0,
  shipping_method   TEXT,                       -- 'RoRo', 'Container LCL', 'Container FCL'
  vehicle_type      TEXT,                       -- 'sedan', 'suv', etc.
  bid_price_usd     NUMERIC(10,2) DEFAULT 0,    -- Actual winning bid (updated by admin)
  max_bid_usd       NUMERIC(10,2) DEFAULT 0,    -- Client's max bid limit
  total_usd         NUMERIC(10,2) DEFAULT 0,    -- Total import cost USD
  total_ngn         NUMERIC(14,2) DEFAULT 0,    -- Total import cost Naira
  status            TEXT DEFAULT 'Bid Won',     -- Current shipment status
  latest_note       TEXT,                       -- Last admin note to client
  date              DATE,
  created_at        TIMESTAMPTZ DEFAULT NOW(),
  updated_at        TIMESTAMPTZ DEFAULT NOW()
);

-- Auto-update the updated_at timestamp
CREATE OR REPLACE FUNCTION update_updated_at()
RETURNS TRIGGER AS $$
BEGIN NEW.updated_at = NOW(); RETURN NEW; END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS orders_updated_at ON orders;
CREATE TRIGGER orders_updated_at
  BEFORE UPDATE ON orders
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();


-- ─── 3. TRANSACTIONS TABLE ───────────────────────────────────────
-- Line-by-line breakdown of every payment per order
CREATE TABLE IF NOT EXISTS transactions (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id     TEXT REFERENCES orders(id) ON DELETE CASCADE,
  date         DATE DEFAULT CURRENT_DATE,
  description  TEXT NOT NULL,
  usd          NUMERIC(10,2) DEFAULT 0,
  ngn          NUMERIC(14,2) GENERATED ALWAYS AS (usd * 1620) STORED,
  type         TEXT,       -- 'bid','fee','towing','port','freight','docs'
  is_paid      BOOLEAN DEFAULT FALSE,
  paid_at      TIMESTAMPTZ,
  created_at   TIMESTAMPTZ DEFAULT NOW()
);

-- Auto-set paid_at when is_paid flips to true
CREATE OR REPLACE FUNCTION set_paid_at()
RETURNS TRIGGER AS $$
BEGIN
  IF NEW.is_paid = TRUE AND OLD.is_paid = FALSE THEN
    NEW.paid_at = NOW();
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS transactions_paid_at ON transactions;
CREATE TRIGGER transactions_paid_at
  BEFORE UPDATE ON transactions
  FOR EACH ROW EXECUTE FUNCTION set_paid_at();


-- ─── 4. NOTIFICATIONS TABLE ──────────────────────────────────────
-- In-portal notifications sent to clients (and admin)
CREATE TABLE IF NOT EXISTS notifications (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     UUID REFERENCES profiles(id) ON DELETE CASCADE,
  icon        TEXT DEFAULT '📋',
  body        TEXT NOT NULL,
  is_read     BOOLEAN DEFAULT FALSE,
  created_at  TIMESTAMPTZ DEFAULT NOW()
);


-- ─── 5. ROW LEVEL SECURITY (RLS) ─────────────────────────────────
-- This ensures clients can ONLY see their own data
-- Admins can see everything

ALTER TABLE profiles      ENABLE ROW LEVEL SECURITY;
ALTER TABLE orders        ENABLE ROW LEVEL SECURITY;
ALTER TABLE transactions  ENABLE ROW LEVEL SECURITY;
ALTER TABLE notifications ENABLE ROW LEVEL SECURITY;

-- PROFILES: users can read/update their own profile only
DROP POLICY IF EXISTS "Users view own profile" ON profiles;
CREATE POLICY "Users view own profile"
  ON profiles FOR SELECT
  USING (auth.uid() = id);

DROP POLICY IF EXISTS "Users update own profile" ON profiles;
CREATE POLICY "Users update own profile"
  ON profiles FOR UPDATE
  USING (auth.uid() = id);

DROP POLICY IF EXISTS "Users insert own profile" ON profiles;
CREATE POLICY "Users insert own profile"
  ON profiles FOR INSERT
  WITH CHECK (auth.uid() = id);

-- Admins can read all profiles
DROP POLICY IF EXISTS "Admins view all profiles" ON profiles;
CREATE POLICY "Admins view all profiles"
  ON profiles FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM profiles
      WHERE id = auth.uid() AND role = 'admin'
    )
  );

-- ORDERS: clients see only their orders; admins see all
DROP POLICY IF EXISTS "Clients view own orders" ON orders;
CREATE POLICY "Clients view own orders"
  ON orders FOR SELECT
  USING (
    client_id = auth.uid()
    OR EXISTS (SELECT 1 FROM profiles WHERE id = auth.uid() AND role = 'admin')
  );

DROP POLICY IF EXISTS "Clients insert orders" ON orders;
CREATE POLICY "Clients insert orders"
  ON orders FOR INSERT
  WITH CHECK (client_id = auth.uid());

DROP POLICY IF EXISTS "Admins update orders" ON orders;
CREATE POLICY "Admins update orders"
  ON orders FOR UPDATE
  USING (
    EXISTS (SELECT 1 FROM profiles WHERE id = auth.uid() AND role = 'admin')
  );

-- TRANSACTIONS: clients see their order transactions; admins see all
DROP POLICY IF EXISTS "Clients view own transactions" ON transactions;
CREATE POLICY "Clients view own transactions"
  ON transactions FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM orders
      WHERE orders.id = transactions.order_id
        AND (orders.client_id = auth.uid()
             OR EXISTS (SELECT 1 FROM profiles WHERE id = auth.uid() AND role = 'admin'))
    )
  );

DROP POLICY IF EXISTS "Clients insert transactions" ON transactions;
CREATE POLICY "Clients insert transactions"
  ON transactions FOR INSERT
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM orders
      WHERE orders.id = transactions.order_id AND orders.client_id = auth.uid()
    )
  );

DROP POLICY IF EXISTS "Admins update transactions" ON transactions;
CREATE POLICY "Admins update transactions"
  ON transactions FOR UPDATE
  USING (
    EXISTS (SELECT 1 FROM profiles WHERE id = auth.uid() AND role = 'admin')
  );

-- NOTIFICATIONS: users see only their own
DROP POLICY IF EXISTS "Users view own notifications" ON notifications;
CREATE POLICY "Users view own notifications"
  ON notifications FOR SELECT
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS "Users update own notifications" ON notifications;
CREATE POLICY "Users update own notifications"
  ON notifications FOR UPDATE
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS "System insert notifications" ON notifications;
CREATE POLICY "System insert notifications"
  ON notifications FOR INSERT
  WITH CHECK (
    user_id = auth.uid()
    OR EXISTS (SELECT 1 FROM profiles WHERE id = auth.uid() AND role = 'admin')
  );


-- ─── 6. INDEXES (for fast queries) ───────────────────────────────
CREATE INDEX IF NOT EXISTS idx_orders_client_id    ON orders(client_id);
CREATE INDEX IF NOT EXISTS idx_orders_status       ON orders(status);
CREATE INDEX IF NOT EXISTS idx_orders_created_at   ON orders(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_txns_order_id       ON transactions(order_id);
CREATE INDEX IF NOT EXISTS idx_notifs_user_id      ON notifications(user_id);
CREATE INDEX IF NOT EXISTS idx_notifs_created_at   ON notifications(created_at DESC);


-- ─── 7. MAKE YOURSELF AN ADMIN ───────────────────────────────────
-- After you sign up through the portal, run this line to give yourself admin access.
-- Replace the email with YOUR email address:

-- UPDATE profiles
-- SET role = 'admin'
-- WHERE id = (SELECT id FROM auth.users WHERE email = 'autobridge5558@gmail.com');

-- ─── DONE ────────────────────────────────────────────────────────
-- All 4 tables created with security rules.
-- Your portal is ready to connect.
