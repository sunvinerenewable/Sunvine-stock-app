-- Migration: 001_initial_schema.sql
-- Sunvine Renewable Energy Scanner Bridge
-- PostgreSQL Logical Schema per Master Plan Section 6

CREATE TABLE IF NOT EXISTS organizations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name VARCHAR(255) NOT NULL,
    code VARCHAR(64) NOT NULL UNIQUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS users (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES organizations(id) ON DELETE RESTRICT,
    username VARCHAR(128) NOT NULL,
    email VARCHAR(255) NOT NULL,
    password_hash VARCHAR(255) NOT NULL,
    role VARCHAR(32) NOT NULL CHECK (role IN ('ADMIN', 'OPERATOR', 'VIEWER', 'INSPECTOR')),
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_users_org_email UNIQUE (organization_id, email),
    CONSTRAINT uq_users_org_username UNIQUE (organization_id, username)
);

CREATE TABLE IF NOT EXISTS devices (
    id VARCHAR(128) PRIMARY KEY,
    organization_id UUID NOT NULL REFERENCES organizations(id) ON DELETE RESTRICT,
    user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    label VARCHAR(255) NOT NULL,
    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS warehouses (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES organizations(id) ON DELETE RESTRICT,
    code VARCHAR(64) NOT NULL,
    name VARCHAR(255) NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_warehouses_org_code UNIQUE (organization_id, code)
);

CREATE TABLE IF NOT EXISTS brands (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES organizations(id) ON DELETE RESTRICT,
    name VARCHAR(255) NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_brands_org_name UNIQUE (organization_id, name)
);

CREATE TABLE IF NOT EXISTS panel_models (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES organizations(id) ON DELETE RESTRICT,
    brand_id UUID NOT NULL REFERENCES brands(id) ON DELETE RESTRICT,
    model_code VARCHAR(128) NOT NULL,
    wattage_wp INTEGER NOT NULL CHECK (wattage_wp > 0),
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_models_org_brand_code UNIQUE (organization_id, brand_id, model_code)
);

CREATE TABLE IF NOT EXISTS parties (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES organizations(id) ON DELETE RESTRICT,
    name VARCHAR(255) NOT NULL,
    party_type VARCHAR(32) NOT NULL CHECK (party_type IN ('SUPPLIER', 'DEALER', 'CUSTOMER')),
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_parties_org_name_type UNIQUE (organization_id, name, party_type)
);

CREATE TABLE IF NOT EXISTS inventory_serials (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES organizations(id) ON DELETE RESTRICT,
    brand_id UUID NOT NULL REFERENCES brands(id) ON DELETE RESTRICT,
    panel_model_id UUID NOT NULL REFERENCES panel_models(id) ON DELETE RESTRICT,
    serial_raw VARCHAR(255) NOT NULL,
    serial_normalized VARCHAR(255) NOT NULL,
    status VARCHAR(32) NOT NULL CHECK (status IN ('AVAILABLE', 'DISPATCHED', 'QUARANTINED', 'DAMAGED')),
    current_warehouse_id UUID NOT NULL REFERENCES warehouses(id) ON DELETE RESTRICT,
    initial_inward_date DATE,
    initial_inward_ref VARCHAR(255),
    last_outward_date DATE,
    last_outward_ref VARCHAR(255),
    last_outward_party_id UUID REFERENCES parties(id) ON DELETE SET NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_serials_org_brand_normalized UNIQUE (organization_id, brand_id, serial_normalized)
);

CREATE TABLE IF NOT EXISTS stock_transactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES organizations(id) ON DELETE RESTRICT,
    type VARCHAR(32) NOT NULL CHECK (type IN ('INWARD', 'OUTWARD', 'RETURN', 'TRANSFER', 'ADJUSTMENT')),
    status VARCHAR(32) NOT NULL CHECK (status IN ('DRAFT', 'PENDING_SYNC', 'POSTED', 'REJECTED', 'CANCELLED')),
    transaction_no VARCHAR(128) NOT NULL,
    reference_no VARCHAR(255),
    party_id UUID REFERENCES parties(id) ON DELETE RESTRICT,
    source_warehouse_id UUID REFERENCES warehouses(id) ON DELETE RESTRICT,
    destination_warehouse_id UUID REFERENCES warehouses(id) ON DELETE RESTRICT,
    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by UUID REFERENCES users(id) ON DELETE SET NULL,
    source_channel VARCHAR(32) NOT NULL CHECK (source_channel IN ('SCANNER', 'EXCEL_ACTION', 'MANUAL')),
    idempotency_key VARCHAR(255),
    notes TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_transactions_org_txno UNIQUE (organization_id, transaction_no),
    CONSTRAINT uq_transactions_org_idempotency UNIQUE (organization_id, idempotency_key)
);

CREATE TABLE IF NOT EXISTS stock_transaction_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES organizations(id) ON DELETE RESTRICT,
    transaction_id UUID NOT NULL REFERENCES stock_transactions(id) ON DELETE CASCADE,
    serial_id UUID REFERENCES inventory_serials(id) ON DELETE RESTRICT,
    brand_id UUID NOT NULL REFERENCES brands(id) ON DELETE RESTRICT,
    serial_raw VARCHAR(255) NOT NULL,
    serial_normalized VARCHAR(255) NOT NULL,
    from_state VARCHAR(32) CHECK (from_state IS NULL OR from_state IN ('AVAILABLE', 'DISPATCHED', 'QUARANTINED', 'DAMAGED')),
    to_state VARCHAR(32) NOT NULL CHECK (to_state IN ('AVAILABLE', 'DISPATCHED', 'QUARANTINED', 'DAMAGED')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS scan_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES organizations(id) ON DELETE RESTRICT,
    device_id VARCHAR(128) NOT NULL,
    operator_id UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    client_event_id UUID NOT NULL,
    raw_serial VARCHAR(255) NOT NULL,
    normalized_serial VARCHAR(255) NOT NULL,
    brand_id UUID NOT NULL REFERENCES brands(id) ON DELETE RESTRICT,
    panel_model_id UUID NOT NULL REFERENCES panel_models(id) ON DELETE RESTRICT,
    warehouse_id UUID NOT NULL REFERENCES warehouses(id) ON DELETE RESTRICT,
    transaction_type VARCHAR(32) NOT NULL CHECK (transaction_type IN ('INWARD', 'OUTWARD', 'RETURN')),
    local_timestamp TIMESTAMPTZ NOT NULL,
    received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    sync_status VARCHAR(32) NOT NULL CHECK (sync_status IN ('ACCEPTED', 'PROVISIONAL', 'DUPLICATE', 'CONFLICT', 'REJECTED')),
    error_code VARCHAR(64),
    error_message TEXT,
    applied_transaction_id UUID REFERENCES stock_transactions(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_scan_events_org_client_event UNIQUE (organization_id, client_event_id)
);

CREATE TABLE IF NOT EXISTS excel_actions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES organizations(id) ON DELETE RESTRICT,
    action_id VARCHAR(128) NOT NULL,
    workbook_file_id VARCHAR(255),
    action_type VARCHAR(32) NOT NULL CHECK (action_type IN ('INWARD', 'OUTWARD', 'RETURN')),
    brand_name VARCHAR(255) NOT NULL,
    serial VARCHAR(255) NOT NULL,
    model_wattage VARCHAR(255),
    warehouse_name VARCHAR(255),
    party_name VARCHAR(255),
    reference VARCHAR(255),
    action_date DATE,
    notes TEXT,
    requested_by VARCHAR(255),
    status VARCHAR(32) NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'PROCESSED', 'REJECTED')),
    error_details TEXT,
    applied_transaction_id UUID REFERENCES stock_transactions(id) ON DELETE SET NULL,
    processed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_excel_actions_org_action_id UNIQUE (organization_id, action_id)
);

CREATE TABLE IF NOT EXISTS excel_sync_jobs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES organizations(id) ON DELETE RESTRICT,
    status VARCHAR(32) NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'PROCESSING', 'COMPLETED', 'FAILED')),
    attempts INTEGER NOT NULL DEFAULT 0,
    max_attempts INTEGER NOT NULL DEFAULT 5,
    next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    target_db_revision VARCHAR(64),
    error TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS workbook_connections (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES organizations(id) ON DELETE RESTRICT,
    provider VARCHAR(64) NOT NULL DEFAULT 'GOOGLE_DRIVE',
    file_id VARCHAR(255) NOT NULL,
    revision_or_etag VARCHAR(255),
    last_successful_sync_at TIMESTAMPTZ,
    sync_status VARCHAR(32) NOT NULL DEFAULT 'IDLE' CHECK (sync_status IN ('IDLE', 'SYNCING', 'ERROR')),
    error_message TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_workbook_connections_org UNIQUE (organization_id, provider)
);

CREATE TABLE IF NOT EXISTS audit_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES organizations(id) ON DELETE RESTRICT,
    actor_id UUID REFERENCES users(id) ON DELETE SET NULL,
    action VARCHAR(128) NOT NULL,
    target_type VARCHAR(128) NOT NULL,
    target_id VARCHAR(255) NOT NULL,
    before_json JSONB,
    after_json JSONB,
    timestamp TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    ip_address VARCHAR(64),
    user_agent TEXT
);

-- Performance Indexes
CREATE INDEX IF NOT EXISTS idx_serials_lookup ON inventory_serials(organization_id, brand_id, serial_normalized);
CREATE INDEX IF NOT EXISTS idx_serials_status ON inventory_serials(organization_id, current_warehouse_id, status);
CREATE INDEX IF NOT EXISTS idx_transactions_org_occurred ON stock_transactions(organization_id, occurred_at DESC);
CREATE INDEX IF NOT EXISTS idx_transactions_party ON stock_transactions(organization_id, party_id);
CREATE INDEX IF NOT EXISTS idx_scan_events_device ON scan_events(organization_id, device_id, received_at DESC);
CREATE INDEX IF NOT EXISTS idx_excel_sync_pending ON excel_sync_jobs(organization_id, status, next_attempt_at);
CREATE INDEX IF NOT EXISTS idx_audit_logs_target ON audit_logs(organization_id, target_type, target_id);
