from __future__ import annotations

import sqlalchemy as sa
from fastapi import HTTPException, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import TokenClaims, UserRole
from app.core.logging import security_event
from app.db.models.agency import Agency
from app.db.models.report import Report


async def resolve_staff_agency(db: AsyncSession, staff: TokenClaims) -> Agency | None:
    """Resolve the `Agency` row for an `AGENCY_STAFF` user if `agency_code` is set."""
    if (
        staff.role != UserRole.AGENCY_STAFF
        or not staff.agency_code
        or getattr(db, "is_stub", False)
    ):
        return None
    code = staff.agency_code.strip()
    if not code:
        return None
    return await db.scalar(sa.select(Agency).where(Agency.code == code))


def effective_staff_province(
    staff: TokenClaims,
    requested_province: str | None = None,
    *,
    path: str | None = None,
) -> str | None:
    """Return the effective province filter for the caller, rejecting cross-province access."""
    if staff.role == UserRole.MINISTRY_ADMIN:
        return requested_province
    if staff.role == UserRole.AGENCY_STAFF and staff.province_code:
        if requested_province and requested_province != staff.province_code:
            security_event(
                "authority_scope_denied",
                path=path or "",
                user_id=staff.sub,
                reason="province_mismatch",
                requested_province=requested_province,
                assigned_province=staff.province_code,
            )
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Staff account is restricted to its assigned province.",
            )
        return staff.province_code
    return requested_province


def agency_scope_clause(
    staff: TokenClaims,
    *,
    staff_agency: Agency | None = None,
) -> sa.ColumnElement[bool] | None:
    """Build a SQLAlchemy predicate restricting queries to an `AGENCY_STAFF` user's agency."""
    if staff.role != UserRole.AGENCY_STAFF or not staff.agency_code:
        return None
    code = staff.agency_code.strip()
    if not code:
        return None

    predicates: list[sa.ColumnElement[bool]] = [
        Report.english_agency.ilike(f"%({code})%"),
        Report.khmer_agency.ilike(f"%({code})%"),
    ]
    if staff_agency is not None:
        predicates.extend(
            [
                Report.agency_id == staff_agency.id,
                Report.english_agency == staff_agency.english_name,
                Report.khmer_agency == staff_agency.khmer_name,
            ]
        )
    else:
        predicates.append(Report.english_agency.ilike(f"%{code}%"))
    return sa.or_(*predicates)


def report_matches_agency_scope(
    report: Report,
    staff: TokenClaims,
    *,
    staff_agency: Agency | None = None,
) -> bool:
    """Return True if `staff` is permitted to act on `report`'s routed agency."""
    if staff.role != UserRole.AGENCY_STAFF or not staff.agency_code:
        return True
    code = staff.agency_code.strip()
    if not code:
        return True

    code_lower = code.lower()
    eng_lower = (report.english_agency or "").lower()
    kh_lower = (report.khmer_agency or "").lower()
    if staff_agency is not None:
        return (
            report.agency_id == staff_agency.id
            or report.english_agency == staff_agency.english_name
            or report.khmer_agency == staff_agency.khmer_name
            or f"({code_lower})" in eng_lower
            or f"({code_lower})" in kh_lower
        )
    return (
        f"({code_lower})" in eng_lower or code_lower in eng_lower or f"({code_lower})" in kh_lower
    )


def assert_staff_report_scope(
    staff: TokenClaims,
    report: Report,
    *,
    staff_agency: Agency | None = None,
    path: str | None = None,
) -> None:
    """Enforce province and agency boundaries on single-report authority mutations."""
    if staff.role == UserRole.MINISTRY_ADMIN:
        return
    if staff.province_code and report.province_code != staff.province_code:
        security_event(
            "authority_scope_denied",
            path=path or "",
            user_id=staff.sub,
            reason="province_mismatch",
            report_id=report.id,
            report_province=report.province_code,
            assigned_province=staff.province_code,
        )
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Report is outside your assigned province scope.",
        )
    if not report_matches_agency_scope(report, staff, staff_agency=staff_agency):
        security_event(
            "authority_scope_denied",
            path=path or "",
            user_id=staff.sub,
            reason="agency_mismatch",
            report_id=report.id,
            assigned_agency=staff.agency_code,
        )
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Report is outside your assigned agency scope.",
        )
