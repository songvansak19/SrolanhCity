from __future__ import annotations

from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, Request, status

from app.config import get_settings
from app.core.auth import TokenClaims, get_current_user_optional
from app.schemas.ai import (
    ClassifyIssueRequest,
    ClassifyIssueResponse,
    HelpChatRequest,
    HelpChatResponse,
    TranscribeVoiceRequest,
    TranscribeVoiceResponse,
    TranslateRequest,
    TranslateResponse,
)
from app.services.ai_proxy import (
    AiInvalidInputError,
    AiPayloadTooLargeError,
    AiProxyService,
    AiRateLimitError,
    AiUnconfiguredError,
    AiUpstreamResponseError,
)
from app.services.rate_limit import (
    RateLimiterUnavailableError,
    ai_limit_for_role,
    enforce_rate_limit,
    get_rate_limiter_for_settings,
)

router = APIRouter(prefix="/ai", tags=["AI Proxy"])

_default_ai_proxy = AiProxyService()


def get_ai_proxy_service() -> AiProxyService:
    """Dependency returning the server-side Gemini proxy service."""
    return _default_ai_proxy


def get_ai_rate_limiter(request: Request) -> object:
    """Dependency returning the role-aware AI rate limiter."""
    settings = getattr(request.app.state, "settings", None) or get_settings()
    return get_rate_limiter_for_settings(settings)


AiServiceDep = Annotated[AiProxyService, Depends(get_ai_proxy_service)]
AiLimiterDep = Annotated[object, Depends(get_ai_rate_limiter)]
OptionalUser = Annotated[TokenClaims | None, Depends(get_current_user_optional)]


def _client_key(request: Request) -> str:
    return request.client.host if request.client else "anonymous"


async def _enforce_ai_quota(
    request: Request,
    limiter: object,
    current_user: TokenClaims | None,
) -> None:
    settings = getattr(request.app.state, "settings", None) or get_settings()
    key = current_user.sub if current_user else _client_key(request)
    role = current_user.role if current_user else None
    try:
        await enforce_rate_limit(
            limiter,
            f"ai:{key}",
            max_requests=ai_limit_for_role(settings, role),
            window_seconds=60,
        )
    except AiRateLimitError as exc:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail=str(exc),
        ) from exc
    except RateLimiterUnavailableError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc


@router.post("/classify-issue", response_model=ClassifyIssueResponse)
async def classify_issue(
    payload: ClassifyIssueRequest,
    request: Request,
    service: AiServiceDep,
    ai_limiter: AiLimiterDep,
    current_user: OptionalUser = None,
) -> ClassifyIssueResponse:
    """Classify a civic issue photo via the server-side Gemini AI proxy."""
    await _enforce_ai_quota(request, ai_limiter, current_user)
    try:
        return await service.classify_issue(payload, client_key=_client_key(request))
    except AiInvalidInputError as exc:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=str(exc)) from exc
    except AiPayloadTooLargeError as exc:
        raise HTTPException(status_code=status.HTTP_413_CONTENT_TOO_LARGE, detail=str(exc)) from exc
    except AiRateLimitError as exc:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail=str(exc),
        ) from exc
    except AiUnconfiguredError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except AiUpstreamResponseError as exc:
        raise HTTPException(status_code=status.HTTP_502_BAD_GATEWAY, detail=str(exc)) from exc


@router.post("/transcribe-voice", response_model=TranscribeVoiceResponse)
async def transcribe_voice(
    payload: TranscribeVoiceRequest,
    request: Request,
    service: AiServiceDep,
    ai_limiter: AiLimiterDep,
    current_user: OptionalUser = None,
) -> TranscribeVoiceResponse:
    """Transcribe a Khmer/English citizen voice memo ephemerally via Gemini AI."""
    await _enforce_ai_quota(request, ai_limiter, current_user)
    try:
        return await service.transcribe_voice(payload, client_key=_client_key(request))
    except AiInvalidInputError as exc:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=str(exc)) from exc
    except AiPayloadTooLargeError as exc:
        raise HTTPException(status_code=status.HTTP_413_CONTENT_TOO_LARGE, detail=str(exc)) from exc
    except AiRateLimitError as exc:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail=str(exc),
        ) from exc
    except AiUnconfiguredError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except AiUpstreamResponseError as exc:
        raise HTTPException(status_code=status.HTTP_502_BAD_GATEWAY, detail=str(exc)) from exc


@router.post("/help-chat", response_model=HelpChatResponse)
async def help_chat(
    payload: HelpChatRequest,
    request: Request,
    service: AiServiceDep,
    ai_limiter: AiLimiterDep,
    current_user: OptionalUser = None,
) -> HelpChatResponse:
    """Answer citizen questions with Cambodia hotline & ticket-aware context."""
    await _enforce_ai_quota(request, ai_limiter, current_user)
    try:
        return await service.help_chat(payload, client_key=_client_key(request))
    except AiRateLimitError as exc:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail=str(exc),
        ) from exc
    except AiUnconfiguredError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except AiUpstreamResponseError as exc:
        raise HTTPException(status_code=status.HTTP_502_BAD_GATEWAY, detail=str(exc)) from exc


@router.post("/translate", response_model=TranslateResponse)
async def translate_comment(
    payload: TranslateRequest,
    request: Request,
    service: AiServiceDep,
    ai_limiter: AiLimiterDep,
    current_user: OptionalUser = None,
) -> TranslateResponse:
    """Translate citizen comments between Khmer (`km`) and English (`en`)."""
    await _enforce_ai_quota(request, ai_limiter, current_user)
    try:
        return await service.translate_text(payload, client_key=_client_key(request))
    except AiRateLimitError as exc:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail=str(exc),
        ) from exc
    except AiUnconfiguredError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except AiUpstreamResponseError as exc:
        raise HTTPException(status_code=status.HTTP_502_BAD_GATEWAY, detail=str(exc)) from exc
