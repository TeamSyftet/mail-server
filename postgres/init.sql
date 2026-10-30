-- Create databases
CREATE DATABASE roundcube;

-- Create extensions
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- Create tables for postfix
CREATE TABLE domain (
    domain character varying(255) NOT NULL,
    description character varying(255),
    aliases integer DEFAULT 0,
    mailboxes integer DEFAULT 0,
    active boolean DEFAULT true,
    created timestamp without time zone DEFAULT now(),
    modified timestamp without time zone DEFAULT now(),
    CONSTRAINT domain_key PRIMARY KEY (domain)
);

CREATE TABLE mailbox (
    username character varying(255) NOT NULL,
    password character varying(255) NOT NULL,
    name character varying(255),
    maildir character varying(255) NOT NULL,
    quota bigint DEFAULT 0,
    domain character varying(255) NOT NULL,
    created timestamp without time zone DEFAULT now(),
    modified timestamp without time zone DEFAULT now(),
    active boolean DEFAULT true,
    CONSTRAINT mailbox_key PRIMARY KEY (username),
    FOREIGN KEY (domain) REFERENCES domain(domain) ON DELETE CASCADE
);

CREATE TABLE alias (
    address character varying(255) NOT NULL,
    goto text NOT NULL,
    domain character varying(255) NOT NULL,
    created timestamp without time zone DEFAULT now(),
    modified timestamp without time zone DEFAULT now(),
    active boolean DEFAULT true,
    CONSTRAINT alias_key PRIMARY KEY (address),
    FOREIGN KEY (domain) REFERENCES domain(domain) ON DELETE CASCADE
);

-- Create admin user
CREATE TABLE admin (
    username character varying(255) NOT NULL,
    password character varying(255) NOT NULL,
    created timestamp without time zone DEFAULT now(),
    modified timestamp without time zone DEFAULT now(),
    active boolean DEFAULT true,
    superadmin boolean DEFAULT false,
    CONSTRAINT admin_key PRIMARY KEY (username)
);

-- Create domain admins table
CREATE TABLE domain_admins (
    username character varying(255) NOT NULL,
    domain character varying(255) NOT NULL,
    created timestamp without time zone DEFAULT now(),
    active boolean DEFAULT true,
    FOREIGN KEY (username) REFERENCES admin(username) ON DELETE CASCADE,
    FOREIGN KEY (domain) REFERENCES domain(domain) ON DELETE CASCADE
);