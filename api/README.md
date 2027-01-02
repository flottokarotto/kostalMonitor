# KostalMonitor API Contract (OpenAPI 3.1)

[openapi.yaml](openapi.yaml) is the **single source of truth** for the REST API and WebSocket (`/ws`) payload schemas.

This layout serves as a blueprint for **independent backend and frontend repositories**: neither side needs the other's source code to build, type-check, or verify contract compatibility.

## How It Works

```text
                api/openapi.yaml (OpenAPI 3.1, versioned contract)
                    /                                       \
   Backend (Ada, zero Node deps)                Frontend (TypeScript, zero Ada deps)
   -----------------------------                ------------------------------------
   1. `test_kostal_monitor --dump-contract`     1. `npm run gen:api` (openapi-typescript)
      emits real JSON payloads from                 generates `src/api.generated.ts`
      Monitor.JSON & Monitor.Database           2. `src/api.ts` re-exports all API types
   2. `api/validate_contract.py` checks            directly from `api.generated.ts`
      every payload against `openapi.yaml`      3. `npm run check:api` fails CI if
      (strict `additionalProperties: false`)        generated types drift from the spec
```

## Local Commands

```bash
# Regenerate TypeScript types after editing api/openapi.yaml
make gen-api

# Run both backend (Ada -> OpenAPI) and frontend (OpenAPI -> TS) contract checks
make check-contract
```

## Splitting Into Separate Repositories

1. Move `api/openapi.yaml` (and optionally `api/validate_contract.py`) into the backend repo release artifacts **or** into a dedicated contract repository tagged with SemVer (e.g. `v1.2.0`).
2. In the **backend CI**, fetch or pin the contract spec and validate emitted JSON samples:
   ```bash
   ./tests/bin/test_kostal_monitor --dump-contract /tmp/samples.json
   python3 api/validate_contract.py path/to/openapi.yaml /tmp/samples.json
   ```
3. In the **frontend repo**, point `OPENAPI_SPEC` at the pinned URL, package path, or git submodule:
   ```bash
   OPENAPI_SPEC=https://raw.githubusercontent.com/<org>/<contract-repo>/v1.2.0/openapi.yaml npm run gen:api
   OPENAPI_SPEC=https://raw.githubusercontent.com/<org>/<contract-repo>/v1.2.0/openapi.yaml npm run check:api
   ```
4. Optionally run `oasdiff` in contract PRs to catch breaking schema changes automatically.
