#!/usr/bin/env python3
"""Validate real JSON payloads emitted by the Ada backend against OpenAPI 3.1 schemas.

Usage:
    python3 api/validate_contract.py api/openapi.yaml /tmp/kostal_contract_samples.json
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import yaml
from jsonschema import Draft202012Validator


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(f"Usage: {argv[0]} <openapi.yaml> <samples.json>", file=sys.stderr)
        return 2

    spec_path = Path(argv[1])
    samples_path = Path(argv[2])

    spec = yaml.safe_load(spec_path.read_text(encoding="utf-8"))
    components = spec.get("components")
    if not isinstance(components, dict) or not isinstance(components.get("schemas"), dict):
        print(f"ERROR: {spec_path} is missing components.schemas", file=sys.stderr)
        return 2

    data = json.loads(samples_path.read_text(encoding="utf-8"))
    samples = data.get("samples", [])
    if not samples:
        print(f"ERROR: No contract samples found in {samples_path}", file=sys.stderr)
        return 1

    schemas = components["schemas"]
    failures = 0

    for entry in samples:
        schema_name = entry["schema"]
        label = entry.get("label", schema_name)
        payload = entry["payload"]

        if schema_name not in schemas:
            print(f"[FAIL] {label}: unknown schema '{schema_name}'", file=sys.stderr)
            failures += 1
            continue

        root_schema = {
            "$schema": "https://json-schema.org/draft/2020-12/schema",
            "components": components,
            "$ref": f"#/components/schemas/{schema_name}",
        }
        validator = Draft202012Validator(root_schema)
        errors = sorted(validator.iter_errors(payload), key=lambda e: list(e.path))
        if errors:
            failures += 1
            print(f"[FAIL] {label} ({schema_name}):", file=sys.stderr)
            for err in errors[:10]:
                path = ".".join(str(p) for p in err.path) or "<root>"
                print(f"       - {path}: {err.message}", file=sys.stderr)
        else:
            print(f"[OK] {label} ({schema_name})")

    if failures:
        print(f"\nContract validation FAILED ({failures}/{len(samples)} samples).", file=sys.stderr)
        return 1

    print(f"\nAll {len(samples)} contract samples match {spec_path}.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
