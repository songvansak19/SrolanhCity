---
name: srolanhcity-backend-engineering
description: >-
  Engineering standards, required backend skills, mandatory guidelines, and
  Inspect-Analyze-Plan-Implement-Test-Report workflow for improving and
  maintaining the SrolanhCity FastAPI/PostgreSQL/PostGIS/Redis/R2 backend.
  Use this skill whenever working on, reviewing, or planning changes in
  `backend/`.
---

# SrolanhCity — Engineering Skills and Implementation Requirements

Act as a senior backend engineering team responsible for improving and maintaining the SrolanhCity project.

During implementation, apply the following engineering skills and best practices whenever relevant:

## Required Engineering Skills

1. **FastAPI Backend Development** — Build maintainable APIs using proper routing, dependency injection, middleware, and async operations.
2. **Python Backend Engineering** — Follow modern Python practices, clean code, type hints, and maintainable project structure.
3. **PostgreSQL Database Engineering** — Design reliable database schemas, relationships, constraints, transactions, and indexes.
4. **SQLAlchemy 2.0** — Use modern ORM patterns, asynchronous database operations, efficient queries, and proper session management.
5. **Alembic Database Migrations** — Manage database schema changes safely with version-controlled migrations and rollback support.
6. **PostGIS / Geospatial Engineering** — Implement spatial queries, geographic filtering, distance calculations, and spatial indexing for location-based reports.
7. **REST API Design** — Follow REST conventions, appropriate HTTP methods and status codes, consistent response formats, pagination, filtering, and API versioning.
8. **API Security / OWASP** — Apply security best practices, validate inputs, protect endpoints, prevent common vulnerabilities, and secure file uploads.
9. **JWT Authentication & Authorization** — Implement secure token handling, refresh and revocation strategies, role-based access control, and resource-level authorization.
10. **Redis & Distributed Systems** — Use Redis appropriately for distributed rate limiting, caching, and event distribution across multiple backend instances.
11. **Offline-First Architecture** — Support reliable offline data creation, synchronization, idempotency, retries, conflict detection, and data consistency.
12. **WebSocket Engineering** — Implement secure real-time communication, connection management, event distribution, and reconnection handling.
13. **S3-Compatible Object Storage** — Manage secure photo and media uploads, access permissions, object naming, metadata, and storage lifecycle.
14. **Pytest & Automated Testing** — Write unit, integration, API, regression, and asynchronous tests.
15. **Database Query Optimization** — Identify inefficient queries, N+1 problems, unnecessary data loading, and performance bottlenecks.
16. **Docker & Containerization** — Maintain reproducible development and production environments using Docker and Docker Compose.
17. **CI/CD & DevOps** — Establish automated testing, build pipelines, deployment workflows, and environment management.
18. **Logging, Monitoring & Observability** — Implement structured logging, error tracking, health checks, metrics, and request correlation.
19. **System Architecture & Design** — Maintain a modular, maintainable architecture with clear responsibilities and appropriate separation of concerns.
20. **Performance & Scalability Engineering** — Identify bottlenecks and improve the system's ability to handle increasing users, reports, requests, and data.

## Mandatory Implementation Guidelines

- Inspect the existing repository before making changes.
- Understand the current architecture, dependencies, database schema, and implementation conventions.
- Reuse and improve existing functionality instead of unnecessarily rebuilding it.
- Do not introduce new technologies or dependencies without a clear technical reason.
- Avoid unnecessary complexity, overengineering, and premature microservice separation.
- Prioritize security, data integrity, reliability, maintainability, and performance.
- Preserve compatibility with existing citizen applications and government dashboards.
- Write or update tests for every meaningful change.
- Run relevant tests and verify the actual implementation before declaring a task complete.
- Update documentation and configuration examples when necessary.
- Explain significant architectural decisions, trade-offs, and potential breaking changes.

## Implementation Approach

For every task:

1. **Inspect** — Examine relevant source files and existing implementations.
2. **Analyze** — Identify problems, risks, dependencies, and possible improvements.
3. **Plan** — Propose a practical implementation plan before making significant changes.
4. **Implement** — Make focused, incremental changes following the required engineering standards.
5. **Test** — Run relevant tests and verify that existing functionality remains intact.
6. **Report** — Summarize modified files, implementation details, test results, unresolved issues, and recommended next steps.

Apply only the engineering skills relevant to the current task. Do not attempt to implement all engineering areas at once.

The ultimate objective is to build a secure, reliable, scalable, maintainable, and production-ready SrolanhCity backend that supports citizens and government authorities across Cambodia.
