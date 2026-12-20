-- ClinicFlow migration 0003: authentication, sessions, MFA, modules.
--
-- user_sessions, auth_tokens and user_mfa are GLOBAL auth tables (no
-- RLS), like users/permissions from Phase 2: authentication happens
-- before a tenant context exists, and every lookup is by a hashed
-- single-use/rotating token or by the authenticated user id. They
-- still carry organization_id where relevant so revocation is scoped
-- and auditable, and application code checks it on every use.
-- organization_modules is a normal tenant table with RLS.

CREATE TABLE user_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES users (id),
  organization_id uuid NOT NULL REFERENCES organizations (id),
  membership_id uuid NOT NULL,
  family_id uuid NOT NULL,
  refresh_token_hash text NOT NULL UNIQUE,
  status text NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'rotated', 'revoked', 'expired')),
  expires_at timestamptz NOT NULL,
  revoked_at timestamptz,
  replaced_by_id uuid REFERENCES user_sessions (id),
  ip_address text,
  user_agent text,
  last_used_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT user_sessions_membership_fk
    FOREIGN KEY (organization_id, membership_id)
    REFERENCES organization_memberships (organization_id, id)
);
CREATE INDEX user_sessions_user_idx ON user_sessions (user_id, status);
CREATE INDEX user_sessions_family_idx ON user_sessions (family_id);
CREATE INDEX user_sessions_org_user_idx
  ON user_sessions (organization_id, user_id, status);

CREATE TABLE auth_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  purpose text NOT NULL
    CHECK (purpose IN ('password_reset', 'invitation', 'mfa_challenge')),
  user_id uuid REFERENCES users (id),
  organization_id uuid REFERENCES organizations (id),
  membership_id uuid,
  token_hash text NOT NULL UNIQUE,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX auth_tokens_user_purpose_idx
  ON auth_tokens (user_id, purpose, consumed_at);

CREATE TABLE user_mfa (
  user_id uuid PRIMARY KEY REFERENCES users (id),
  secret_encrypted text NOT NULL,
  enabled boolean NOT NULL DEFAULT false,
  recovery_code_hashes jsonb NOT NULL DEFAULT '[]'::jsonb,
  confirmed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE organization_modules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES organizations (id),
  module_code text NOT NULL,
  enabled boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT organization_modules_org_id_unique UNIQUE (organization_id, id),
  CONSTRAINT organization_modules_org_module_unique
    UNIQUE (organization_id, module_code)
);

ALTER TABLE organization_modules ENABLE ROW LEVEL SECURITY;
ALTER TABLE organization_modules FORCE ROW LEVEL SECURITY;
CREATE POLICY organization_modules_tenant_isolation ON organization_modules
  USING (organization_id = app_current_organization_id())
  WITH CHECK (organization_id = app_current_organization_id());

-- Login/register need to resolve an organization by slug before any
-- tenant context exists. This narrow SECURITY DEFINER function is
-- the only pre-tenant read of organizations; it returns identity
-- fields only, never tenant data. Owned by the migrator role.
CREATE OR REPLACE FUNCTION cf_auth_organization_by_slug(p_slug text)
RETURNS TABLE (
  id uuid,
  name text,
  slug text,
  timezone text,
  default_currency char(3),
  default_locale text,
  status text
)
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT id, name, slug, timezone, default_currency, default_locale, status
  FROM organizations
  WHERE slug = lower(p_slug) AND deleted_at IS NULL;
$$;
REVOKE ALL ON FUNCTION cf_auth_organization_by_slug(text) FROM PUBLIC;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'clinicflow_app') THEN
    EXECUTE 'GRANT SELECT, INSERT, UPDATE, DELETE ON user_sessions, auth_tokens, user_mfa, organization_modules TO clinicflow_app';
    EXECUTE 'GRANT EXECUTE ON FUNCTION cf_auth_organization_by_slug(text) TO clinicflow_app';
  END IF;
END;
$$;
