# ZakFit API

Vapor 4 API for ZakFit, backed by MariaDB 10.4.

## Setup

1. Copy `.env.example` to `.env` and fill in the values. `.env` is never committed.
2. Create the two databases (main and tests) in `utf8mb4_unicode_ci`, and grant the API account all privileges on both.
3. Build: `swift build`.

## Database in one command

The schema migrations are generated from the data model (`docs/conception/modele/generer.py`), the same source as `docs/conception/sql/01-schema.sql`. Reference data (CIQUAL foods, portions, allergens, Compendium activities) is loaded by the `SeedReferenceData` migration.

```bash
swift run ZakFitAPI seed-demo --revert             # remove the demo accounts and all their data
swift run ZakFitAPI migrate --revert --yes         # empty the database (reverts the last batch)
swift run ZakFitAPI migrate --yes                  # schema + reference data
swift run ZakFitAPI seed-demo                      # demo accounts (Zak LeBoss and others)
```

- `seed-demo --revert` removes every account with an `@example.com` address (a domain reserved for examples, so no real account can use it), with everything they own, in one transaction.
- Reference data refuses to be reverted while any account exists, since meals and workouts point to it. Nothing is deleted in that case, and the error says which command to run first.
- `migrate --revert` reverts the last batch only: after `migrate` was run several times, repeat it until nothing is left.
- Every table is created in `utf8mb4_unicode_ci`, whatever the database default is. Constraint and index names are the ones of `01-schema.sql` (a test checks it).

The demo password is the `DEMO_PASSWORD` used when `docs/conception/donnees/outils/generer_demo.py` generated the data; only bcrypt hashes are stored.

## Encryption at rest

The brief asks for sensitive data to be encrypted (page 25: passwords, dietary preferences, etc.). ZakFit answers with three layers:

- **Passwords** are hashed with bcrypt before they are stored, and never returned by the API.
- **All stored data is encrypted at rest** by MariaDB: every InnoDB table (account, health profile, weigh-ins, allergens, diets, meals, workouts, consents), the redo log and temporary files.
- **Data minimisation:** the back-office shows no individual health data, and global statistics hide any group of fewer than 5 people.

### What encryption at rest protects against

MariaDB stores tables as files on disk (`user.ibd`, `weigh_in.ibd`…). Without encryption, anyone who gets those files can read them with no password. With encryption, the files are unreadable without the key. This covers:

- a stolen or lost server, laptop or disk;
- a copied disk image, backup of the data folder, or a disk that is thrown away or resold;
- another user of the machine, or a hosting provider, reading the files directly instead of going through MariaDB.

It does **not** protect against:

- someone who connects to MariaDB with a valid account: MariaDB decrypts for them (that is the job of authentication, roles and per-user data checks in the API);
- a flaw in the API, such as SQL injection, since the API reads decrypted data;
- data on the network (HTTPS does that) or a plain-text export made with `mysqldump`.

### Setup used here, and what production would change

`scripts/enable-mariadb-encryption.sh` sets it up on a local XAMPP install (macOS):

1. It creates an AES-256 key outside the repository, readable only by the MariaDB system account. An existing key is never replaced, because replacing it would make the data unreadable.
2. It backs up `my.cnf`, then enables the `file_key_management` plugin, with `innodb_encrypt_tables`, `innodb_encrypt_log` and `encrypt_tmp_files`.

```bash
sudo bash scripts/enable-mariadb-encryption.sh   # then restart MariaDB
```

It is a server setting: the API code does not change, and the project still runs on a MariaDB without encryption. It applies to every database on the server, not only ZakFit.

Restart MariaDB with `xampp stopmysql`, then `xampp startmysql`. If `stopmysql` answers "not running" while MariaDB is running (its `.pid` file is missing), stop it with `mysqladmin -u root shutdown` first. Check that it really restarted: `SHOW GLOBAL STATUS LIKE 'Uptime'` must be a few seconds.

### Proof that it works

Checked on 1 December 2026, after the restart:

1. **The settings are on** (any account can read them):

   ```sql
   SHOW VARIABLES WHERE Variable_name IN
     ('innodb_encrypt_tables', 'innodb_encrypt_log', 'encrypt_tmp_files');
   -- innodb_encrypt_tables ON, innodb_encrypt_log ON, encrypt_tmp_files ON
   ```

2. **Every table is encrypted** (needs the PROCESS privilege, so root):

   ```sql
   SELECT COUNT(*) AS tablespaces, SUM(ENCRYPTION_SCHEME = 1) AS encrypted
   FROM information_schema.INNODB_TABLESPACES_ENCRYPTION
   WHERE NAME LIKE 'zakfit/%';
   -- 27 tablespaces (26 tables + Fluent's migration table), 27 encrypted
   ```

   Across the whole server, 130 tablespaces out of 130 are encrypted, and none is still being encrypted (`ROTATING_OR_FLUSHING = 0`).

3. **The file on disk is unreadable without the key.** The `user` table holds 20 demo e-mail addresses ending in `@example.com`. None of them appears in the table's file:

   ```bash
   sudo grep -a -o "example.com" /Applications/XAMPP/xamppfiles/var/mysql/zakfit/user.ibd | wc -l
   # 0
   ```

   Through MariaDB, `SELECT email FROM user` still returns them in clear: MariaDB decrypts for accounts it lets in.

**Limit of this setup:** the key sits on the same disk as the data. Against the theft of the whole machine, the real protection here is full-disk encryption (FileVault). **In production, the key would live elsewhere, in a key vault separate from the database server** (for example a managed KMS, or MariaDB's HashiCorp Vault plugin). Here, the goal is to put in place the mechanism the brief asks for, and to prove it works. Keep a copy of the key somewhere safe: without it, the encrypted data is lost.

## Run

```bash
swift run ZakFitAPI serve --hostname 0.0.0.0 --port 8080
```

- `GET /health`: service and database status (the database version is not exposed).
- `GET /docs/`: Swagger UI for `docs/conception/api/openapi.yaml`.

## Tests

```bash
swift test
```

Tests read `backend/.env` and run against `TEST_DATABASE_NAME`, which is migrated and reverted for every test. The app refuses to start in testing mode if `TEST_DATABASE_NAME` is the same as `DATABASE_NAME`, so the tests can never empty the main database.
