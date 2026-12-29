-- Create separate database for Roundcube webmail state
CREATE DATABASE roundcube;

-- Enable pgcrypto on the primary mailserver database
-- Note: PostfixAdmin automatically creates and migrates the domain, mailbox,
-- alias, admin, domain_admins, quota2, and config tables on startup.
CREATE EXTENSION IF NOT EXISTS pgcrypto;
