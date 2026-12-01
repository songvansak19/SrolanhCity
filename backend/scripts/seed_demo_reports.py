from __future__ import annotations

import asyncio

from app.config import get_settings
from app.db.seeds import seed_reference_data
from app.db.seeds.demo_reports import seed_demo_reports
from app.db.session import get_session_factory
from app.services.storage import get_storage_for_settings


async def _main() -> None:
    settings = get_settings()
    factory = get_session_factory()
    storage = get_storage_for_settings(settings)
    async with factory() as session:
        ref = await seed_reference_data(session)
        demo = await seed_demo_reports(session, storage=storage)
    print(f"seed_reference_data={ref} seed_demo_reports={demo}")


if __name__ == "__main__":
    asyncio.run(_main())
