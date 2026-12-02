# SrolanhCity Backend — Production Operations Runbook

## 1. Architecture & Hosted Services
- **API:** Render Web Service (`srolanhcity-api`, Docker build from `backend/Dockerfile`, port `10000`).
- **Database:** Supabase PostgreSQL 16 + PostGIS 3.4 (Session Pooler on port `5432`, `postgresql+asyncpg://...`).
- **Object Storage:** Private S3-compatible bucket `srolanhcity-media` on Supabase Storage (`S3_*` env vars, path-style addressing).
- **Cache, Rate Limiting & WebSocket Pub/Sub:** Redis (`REDIS_URL`, e.g., Upstash `rediss://...`).
- **Frontend Clients:** GitHub Pages PWA (`https://songvansak19.github.io/SrolanhCity/`) and Android release APK (`API_BASE_URL=https://srolanhcity-api.onrender.com`).

---

## 2. Health, Readiness & Observability
- **Liveness:** `GET /api/v1/health` — checks `database`, `redis`, `storage`, and `ai_proxy`.
- **Readiness:** `GET /api/v1/ready` — returns `200` only when Postgres is reachable **and** Alembic schema revision matches `head`.
- **Logs & Correlation:** `LOG_JSON=true` emits structured JSON logs with `X-Request-ID` on every response and security audit events (`authority_scope_denied`, `rejected_upload`, `refresh_token_reuse_detected`, `ws_auth_rejected`).

---

## 3. Database Migrations & Backups
### Routine Migrations
`backend/docker-entrypoint.sh` runs `python -m app.db.migrations` before starting Uvicorn when `RUN_MIGRATIONS_ON_START=true`.
- It automatically stamps `0001_baseline` if a pre-Alembic database already has `provinces` without `alembic_version`, then runs `alembic upgrade head`.

### Manual Migration / Rollback
```bash
cd backend
DATABASE_URL="postgresql+asyncpg://..." alembic current
DATABASE_URL="postgresql+asyncpg://..." alembic upgrade head
# Roll back one revision if needed:
DATABASE_URL="postgresql+asyncpg://..." alembic downgrade -1
```

### Backups & Restore
- Rely on Supabase automated daily backups / Point-in-Time Recovery (PITR) for production.
- Manual logical backup before risky schema changes:
  ```bash
  pg_dump "$DIRECT_POSTGRES_URL" --format=custom --no-owner -f srolanhcity_backup.dump
  ```
- Restore into a clean database:
  ```bash
  pg_restore --no-owner --dbname="$DIRECT_POSTGRES_URL" srolanhcity_backup.dump
  ```

---

## 4. Redis (Upstash) Activation
1. Provision a free Upstash Redis database in the nearest region (e.g. Singapore).
2. Set `REDIS_URL=rediss://default:<password>@<host>:<port>` in Render Environment Variables.
3. Verify `GET /api/v1/health` reports `"redis": {"status": "ok"}`.
4. **Behavior on outage:** Auth/OTP/AI/report-create rate limiters fail closed (`503`) in `production`/`staging`; analytics cache fails open to direct SQL queries.

---

## 5. Private Media Storage Lifecycle
### Migrate Legacy Inline Base64 Photos to S3
```bash
cd backend
python -m scripts.migrate_photos_to_storage
```

### Sweep Orphaned S3 Objects
Run dry-run first, then `--delete` to remove objects not referenced by `report_photos` or `reports.resolved_after_object_key`:
```bash
python -m scripts.sweep_orphan_objects
python -m scripts.sweep_orphan_objects --delete
```

### Purge Legacy Inline Base64 Columns (Post-APK Rollout)
Once older citizen APKs (`1.0.0+2` and earlier) are no longer active:
1. Set `PHOTO_LEGACY_INLINE=false` on Render.
2. Run dry-run, then apply:
   ```bash
   python -m scripts.purge_legacy_inline_photos
   python -m scripts.purge_legacy_inline_photos --apply
   ```

---

## 6. Authority Accounts & WebSocket Auth
### Bootstrap First Ministry Admin
```bash
cd backend
ADMIN_PASSWORD="<strong-password-min-10-chars>" \
  python -m scripts.create_admin_user \
  --email admin@srolanhcity.gov.kh \
  --role ministry_admin
```

### Provision / Disable Staff
- Use `GET/POST/PATCH /api/v1/authority/users` with a `ministry_admin` Bearer token.
- Setting `"is_active": false` immediately revokes all active refresh tokens for that account.
- Staff can enroll 2FA via `POST /api/v1/auth/authority/totp/setup` + `/confirm`.

### Enforce WebSocket Auth
Once all deployed mobile/web clients pass `?token=<jwt>` (included in `1.0.0+3`+), set `WS_REQUIRE_AUTH=true` in Render to reject unauthenticated `/api/v1/ws/reports` connections with `4401`.

---

## 7. Render Rollback Procedure
1. In the Render Dashboard → **Events**, select the last healthy deploy and click **Rollback to this deploy**.
2. If the rolled-back code predates a schema migration, run `alembic downgrade <prev_rev>` against Supabase before rolling back the container.
3. Verify `GET /api/v1/ready` and `GET /api/v1/reports/markers?zoom=15` return `200`.
