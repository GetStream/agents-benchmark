#!/usr/bin/env bash
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
cd "$here"

REPORT_DATE="${REPORT_DATE:-$(date -u +%Y-%m-%d)}"
REGION="${TURBOPUFFER_REGION:-gcp-us-east4}"
MODEL="${KNOWLEDGE_LLM:-gpt-6-luna}"
CONCURRENCY="${CONCURRENCY:-6}"

if [ -z "${TURBOPUFFER_API_KEY:-}" ]; then
  echo "TURBOPUFFER_API_KEY is required" >&2
  exit 1
fi
if [ -z "${OPENAI_API_KEY:-}" ]; then
  echo "OPENAI_API_KEY is required" >&2
  exit 1
fi

go run ./cmd/knowledgebench run \
  -region "$REGION" \
  -model "$MODEL" \
  -concurrency "$CONCURRENCY" \
  -out "reports/$REPORT_DATE" \
  "$@"
