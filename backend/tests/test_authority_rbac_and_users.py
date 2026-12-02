from __future__ import annotations

from datetime import UTC, datetime, timedelta

import httpx
import pytest
import sqlalchemy as sa
from fastapi import FastAPI
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.auth import UserRole, create_access_token
from app.core.passwords import compute_totp, verify_password
from app.db.models.report import Report
from app.db.models.user import User
from scripts.create_admin_user import upsert_authority_user


async def _seed_scoped_reports(session_factory: async_sessionmaker[AsyncSession]) -> None:
    now = datetime.now(UTC)
    async with session_factory() as session:
        session.add_all(
            [
                Report(
                    id="#SC-RBAC-PP-POT",
                    category="pothole",
                    khmer_title="រណ្តៅភ្នំពេញ",
                    english_title="PP Pothole",
                    khmer_location="ភ្នំពេញ",
                    english_location="Phnom Penh",
                    lat=11.5564,
                    lng=104.9282,
                    province_code="phnom_penh",
                    khmer_province="រាជធានីភ្នំពេញ",
                    english_province="Phnom Penh",
                    road_class="majorArtery",
                    severity=5,
                    affected_citizens=15,
                    priority_raw=5.0,
                    priority_level=5,
                    status="submitted",
                    khmer_agency="ក្រសួងសាធារណការ និងដឹកជញ្ជូន (MPWT)",
                    english_agency="Ministry of Public Works & Transport (MPWT)",
                    created_at=now - timedelta(hours=30),
                ),
                Report(
                    id="#SC-RBAC-PP-EDC",
                    category="streetlight",
                    khmer_title="ភ្លើងផ្លូវភ្នំពេញ",
                    english_title="PP Streetlight",
                    khmer_location="ភ្នំពេញ",
                    english_location="Phnom Penh",
                    lat=11.56,
                    lng=104.92,
                    province_code="phnom_penh",
                    khmer_province="រាជធានីភ្នំពេញ",
                    english_province="Phnom Penh",
                    road_class="secondary",
                    severity=3,
                    affected_citizens=2,
                    priority_raw=2.8,
                    priority_level=3,
                    status="resolved",
                    khmer_agency="អគ្គិសនីកម្ពុជា (EDC)",
                    english_agency="Electricité du Cambodge (EDC)",
                    created_at=now - timedelta(hours=10),
                    resolved_at=now - timedelta(hours=4),
                ),
                Report(
                    id="#SC-RBAC-SR-POT",
                    category="pothole",
                    khmer_title="រណ្តៅសៀមរាប",
                    english_title="SR Pothole",
                    khmer_location="សៀមរាប",
                    english_location="Siem Reap",
                    lat=13.3671,
                    lng=103.8448,
                    province_code="siem_reap",
                    khmer_province="ខេត្តសៀមរាប",
                    english_province="Siem Reap",
                    road_class="secondary",
                    severity=4,
                    affected_citizens=5,
                    priority_raw=3.5,
                    priority_level=4,
                    status="submitted",
                    khmer_agency="មន្ទីរសាធារណការ និងដឹកជញ្ជូនខេត្ត (DPWT)",
                    english_agency="Provincial Dept. of Public Works & Transport (DPWT)",
                    created_at=now - timedelta(hours=2),
                ),
            ]
        )
        await session.commit()


@pytest.mark.asyncio
async def test_province_and_agency_scoping_on_queue_mutations_and_analytics(
    sqlite_app: FastAPI,
    sqlite_session_factory: async_sessionmaker[AsyncSession],
) -> None:
    """AGENCY_STAFF is restricted to its province/agency; MINISTRY_ADMIN is unrestricted."""
    await _seed_scoped_reports(sqlite_session_factory)

    pp_staff_token = create_access_token(
        subject="staff-pp",
        role=UserRole.AGENCY_STAFF,
        province_code="phnom_penh",
    )
    edc_staff_token = create_access_token(
        subject="staff-edc",
        role=UserRole.AGENCY_STAFF,
        agency_code="EDC",
    )
    admin_token = create_access_token(
        subject="admin-1",
        role=UserRole.MINISTRY_ADMIN,
    )

    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        pp_headers = {"Authorization": f"Bearer {pp_staff_token}"}
        edc_headers = {"Authorization": f"Bearer {edc_staff_token}"}
        admin_headers = {"Authorization": f"Bearer {admin_token}"}

        # 1. Province-scoped staff sees only Phnom Penh in queue, KPIs, heatmap
        q_pp = await client.get("/api/v1/authority/queue", headers=pp_headers)
        assert q_pp.status_code == 200
        q_pp_body = q_pp.json()
        assert [item["id"] for item in q_pp_body["items"]] == ["#SC-RBAC-PP-POT"]
        assert q_pp_body["pending_count"] == 1
        assert q_pp_body["critical_p5_count"] == 1
        assert q_pp_body["resolved_count"] == 1

        # Requesting a different province returns 403
        q_mismatch = await client.get(
            "/api/v1/authority/queue",
            params={"province_code": "siem_reap"},
            headers=pp_headers,
        )
        assert q_mismatch.status_code == 403

        kpi_pp = await client.get("/api/v1/authority/analytics/kpis", headers=pp_headers)
        assert kpi_pp.status_code == 200
        assert kpi_pp.json()["total_reports"] == 2
        assert kpi_pp.json()["resolved_count"] == 1
        assert kpi_pp.json()["avg_mttr_hours"] == 6.0
        assert kpi_pp.json()["by_province"] == {"phnom_penh": 2}

        hm_pp = await client.get("/api/v1/authority/analytics/heatmap", headers=pp_headers)
        assert hm_pp.status_code == 200
        assert len(hm_pp.json()["features"]) == 1
        assert hm_pp.json()["features"][0]["properties"]["province_code"] == "phnom_penh"

        # 2. Out-of-province dispatch/resolve rejected with 403; in-province succeeds
        sr_dispatch_denied = await client.post(
            "/api/v1/authority/reports/%23SC-RBAC-SR-POT/dispatch",
            json={"crew_code": "B-07"},
            headers=pp_headers,
        )
        assert sr_dispatch_denied.status_code == 403

        sr_resolve_denied = await client.post(
            "/api/v1/authority/reports/%23SC-RBAC-SR-POT/resolve",
            json={"fixed_duration_english": "Fixed"},
            headers=pp_headers,
        )
        assert sr_resolve_denied.status_code == 403

        pp_dispatch_ok = await client.post(
            "/api/v1/authority/reports/%23SC-RBAC-PP-POT/dispatch",
            json={"crew_code": "B-09"},
            headers=pp_headers,
        )
        assert pp_dispatch_ok.status_code == 200
        assert pp_dispatch_ok.json()["crewCode"] == "B-09"

        # 3. Agency-scoped staff (EDC) sees only EDC reports & cannot mutate MPWT reports
        q_edc = await client.get("/api/v1/authority/queue", headers=edc_headers)
        assert q_edc.status_code == 200
        assert q_edc.json()["items"] == []
        assert q_edc.json()["resolved_count"] == 1

        kpi_edc = await client.get("/api/v1/authority/analytics/kpis", headers=edc_headers)
        assert kpi_edc.status_code == 200
        assert kpi_edc.json()["total_reports"] == 1
        assert kpi_edc.json()["resolved_count"] == 1

        edc_dispatch_denied = await client.post(
            "/api/v1/authority/reports/%23SC-RBAC-PP-POT/dispatch",
            json={"crew_code": "E-01"},
            headers=edc_headers,
        )
        assert edc_dispatch_denied.status_code == 403

        # 4. MINISTRY_ADMIN sees all provinces/agencies and can dispatch Siem Reap
        kpi_admin = await client.get("/api/v1/authority/analytics/kpis", headers=admin_headers)
        assert kpi_admin.status_code == 200
        admin_kpis = kpi_admin.json()
        assert admin_kpis["total_reports"] == 3
        assert admin_kpis["open_reports"] == 2
        assert admin_kpis["critical_p5_count"] == 1
        assert admin_kpis["resolved_count"] == 1
        assert admin_kpis["sla_breach_count"] == 1
        assert admin_kpis["by_province"] == {"phnom_penh": 2, "siem_reap": 1}

        hm_admin = await client.get("/api/v1/authority/analytics/heatmap", headers=admin_headers)
        assert hm_admin.status_code == 200
        assert len(hm_admin.json()["features"]) == 2

        sr_dispatch_ok = await client.post(
            "/api/v1/authority/reports/%23SC-RBAC-SR-POT/dispatch",
            json={"crew_code": "SR-01"},
            headers=admin_headers,
        )
        assert sr_dispatch_ok.status_code == 200


@pytest.mark.asyncio
async def test_authority_user_provisioning_deactivation_and_totp_flow(
    sqlite_app: FastAPI,
) -> None:
    """Admin can provision/disable staff (revoking tokens), and staff can enable TOTP 2FA."""
    staff_token = create_access_token(subject="plain-staff", role=UserRole.AGENCY_STAFF)
    admin_token = create_access_token(subject="ministry-admin", role=UserRole.MINISTRY_ADMIN)

    transport = httpx.ASGITransport(app=sqlite_app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        staff_headers = {"Authorization": f"Bearer {staff_token}"}
        admin_headers = {"Authorization": f"Bearer {admin_token}"}

        # Non-admin blocked from /authority/users
        list_denied = await client.get("/api/v1/authority/users", headers=staff_headers)
        assert list_denied.status_code == 403
        assert (
            await client.post(
                "/api/v1/authority/users",
                json={"email": "x@gov.kh", "password": "VeryLongPassword123"},
                headers=staff_headers,
            )
        ).status_code == 403

        # Invalid province / agency returns 422
        bad_prov = await client.post(
            "/api/v1/authority/users",
            json={
                "email": "badprov@srolanhcity.gov.kh",
                "password": "StrongPassword!123",
                "province_code": "atlantis",
            },
            headers=admin_headers,
        )
        assert bad_prov.status_code == 422

        bad_agency = await client.post(
            "/api/v1/authority/users",
            json={
                "email": "badagency@srolanhcity.gov.kh",
                "password": "StrongPassword!123",
                "agency_code": "NOPE",
            },
            headers=admin_headers,
        )
        assert bad_agency.status_code == 422

        # Create scoped agency_staff user
        created = await client.post(
            "/api/v1/authority/users",
            json={
                "email": "edc.pp@srolanhcity.gov.kh",
                "password": "StrongPassword!123",
                "role": "agency_staff",
                "english_name": "EDC Phnom Penh",
                "province_code": "phnom_penh",
                "agency_code": "EDC",
            },
            headers=admin_headers,
        )
        assert created.status_code == 201
        created_user = created.json()
        assert created_user["email"] == "edc.pp@srolanhcity.gov.kh"
        assert created_user["province_code"] == "phnom_penh"
        assert created_user["agency_code"] == "EDC"
        assert created_user["is_active"] is True
        assert created_user["totp_enabled"] is False
        user_id = created_user["id"]

        # Duplicate email returns 409
        dup = await client.post(
            "/api/v1/authority/users",
            json={
                "email": "edc.pp@srolanhcity.gov.kh",
                "password": "StrongPassword!123",
            },
            headers=admin_headers,
        )
        assert dup.status_code == 409

        # List returns created user
        listed = await client.get("/api/v1/authority/users", headers=admin_headers)
        assert listed.status_code == 200
        assert any(u["id"] == user_id for u in listed.json())

        # Login succeeds without TOTP initially
        login_res = await client.post(
            "/api/v1/auth/authority/login",
            json={"email": "edc.pp@srolanhcity.gov.kh", "password": "StrongPassword!123"},
        )
        assert login_res.status_code == 200
        login_body = login_res.json()
        user_access = login_body["access_token"]
        user_refresh = login_body["refresh_token"]
        assert user_refresh

        # Setup + confirm TOTP
        user_headers = {"Authorization": f"Bearer {user_access}"}
        totp_setup = await client.post("/api/v1/auth/authority/totp/setup", headers=user_headers)
        assert totp_setup.status_code == 200
        secret = totp_setup.json()["secret"]
        assert totp_setup.json()["otpauth_uri"].startswith("otpauth://totp/SrolanhCity:")
        assert totp_setup.json()["totp_enabled"] is False

        bad_confirm = await client.post(
            "/api/v1/auth/authority/totp/confirm",
            json={"totp_code": "000000"},
            headers=user_headers,
        )
        assert bad_confirm.status_code == 400

        valid_confirm = await client.post(
            "/api/v1/auth/authority/totp/confirm",
            json={"totp_code": compute_totp(secret)},
            headers=user_headers,
        )
        assert valid_confirm.status_code == 200
        assert valid_confirm.json()["totp_enabled"] is True

        # Login now requires TOTP
        no_totp = await client.post(
            "/api/v1/auth/authority/login",
            json={"email": "edc.pp@srolanhcity.gov.kh", "password": "StrongPassword!123"},
        )
        assert no_totp.status_code == 401

        with_totp = await client.post(
            "/api/v1/auth/authority/login",
            json={
                "email": "edc.pp@srolanhcity.gov.kh",
                "password": "StrongPassword!123",
                "totp_code": compute_totp(secret),
            },
        )
        assert with_totp.status_code == 200
        active_refresh = with_totp.json()["refresh_token"]

        # Disable user -> revokes refresh tokens and blocks login
        disabled = await client.patch(
            f"/api/v1/authority/users/{user_id}",
            json={"is_active": False},
            headers=admin_headers,
        )
        assert disabled.status_code == 200
        assert disabled.json()["is_active"] is False

        refresh_after_disable = await client.post(
            "/api/v1/auth/refresh",
            json={"refresh_token": active_refresh},
        )
        assert refresh_after_disable.status_code == 401

        login_after_disable = await client.post(
            "/api/v1/auth/authority/login",
            json={
                "email": "edc.pp@srolanhcity.gov.kh",
                "password": "StrongPassword!123",
                "totp_code": compute_totp(secret),
            },
        )
        assert login_after_disable.status_code == 401


@pytest.mark.asyncio
async def test_create_admin_user_cli_helper_is_idempotent(
    sqlite_session_factory: async_sessionmaker[AsyncSession],
) -> None:
    """upsert_authority_user creates, skips duplicates cleanly, and supports updates."""
    async with sqlite_session_factory() as session:
        user, created = await upsert_authority_user(
            session,
            email="root@srolanhcity.gov.kh",
            password="InitialAdminPassword123",
        )
        assert created is True
        assert user.role == UserRole.MINISTRY_ADMIN.value

        existing, created_again = await upsert_authority_user(
            session,
            email="root@srolanhcity.gov.kh",
            password="DifferentPassword123",
            update_if_exists=False,
        )
        assert created_again is False
        assert existing.id == user.id
        assert verify_password("InitialAdminPassword123", existing.password_hash or "")

        updated, created_third = await upsert_authority_user(
            session,
            email="root@srolanhcity.gov.kh",
            password="RotatedAdminPassword123",
            province_code="phnom_penh",
            agency_code="MPWT",
            update_if_exists=True,
        )
        assert created_third is False
        assert verify_password("RotatedAdminPassword123", updated.password_hash or "")
        persisted = await session.scalar(sa.select(User).where(User.id == user.id))
        assert persisted is not None
        assert persisted.home_province_code == "phnom_penh"
