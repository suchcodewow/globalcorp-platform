#!/usr/bin/env bash
# Creates the per-project Harness Artifact Registries that the Globalcorp Build stages push to:
#
#   <project>-globalcorp          DOCKER  images (globalcorp-heritage, -finance, -insurance, -retail)
#   <project>-globalcorp-charts   HELM    charts, each packaged with the image it was built with
#
# <project> is the project identifier in lower case with "_" turned into "-", the same slug the
# pipelines and the infrastructure definition use (jauntybadger -> jauntybadger-globalcorp).
# Both registries are public: the cluster pulls images and the Deploy stage fetches charts without
# credentials. Everything in them is built from public source.
#
#   HARNESS_API_KEY=pat.xxx scripts/harness-bootstrap.sh <org> <project> [<project> ...]
#
# Safe to re-run: existing registries are left alone. Needs curl and python3.
set -euo pipefail

ACCOUNT="${HARNESS_ACCOUNT:-8mh-FIIHQUapLuB6K0Cd-w}"
API="${HARNESS_API:-https://app.harness.io}"
: "${HARNESS_API_KEY:?set HARNESS_API_KEY to a Harness PAT or service account token}"
[[ $# -ge 2 ]] || { echo "usage: $0 <org> <project> [<project> ...]" >&2; exit 2; }
ORG="$1"; shift

har() { # har <method> <path> [json body]
  curl -sS -o /tmp/har-bootstrap.$$ -w "%{http_code}" -X "$1" -H "x-api-key: $HARNESS_API_KEY" \
    -H "Content-Type: application/json" "$API/har/api/v1$2" ${3:+-d "$3"}
}

for PROJECT in "$@"; do
  slug="$(echo "$PROJECT" | tr '[:upper:]' '[:lower:]' | tr '_' '-')"
  parent="$ACCOUNT/$ORG/$PROJECT"
  for spec in "$slug-globalcorp:DOCKER:Globalcorp images" "$slug-globalcorp-charts:HELM:Globalcorp Helm charts"; do
    IFS=: read -r id type desc <<<"$spec"
    # HAR paths go unencoded; encoded ones are redirected.
    if [[ "$(har GET "/registry/$parent/$id/+")" == 200 ]]; then
      echo "registry/$id exists (unchanged)"
      continue
    fi
    body=$(python3 -c 'import json,sys; print(json.dumps({"identifier":sys.argv[1],"packageType":sys.argv[2],
      "isPublic":True,"parentRef":sys.argv[3],"description":sys.argv[4],"config":{"type":"VIRTUAL","upstreamProxies":[]}}))' \
      "$id" "$type" "$parent" "$desc (public). Created by globalcorp-platform/scripts/harness-bootstrap.sh.")
    code="$(har POST "/registry?space_ref=$parent" "$body")"
    if [[ "$code" == 2* ]]; then
      echo "registry/$id created"
    else
      echo "registry/$id: HTTP $code: $(head -c 300 /tmp/har-bootstrap.$$)" >&2
      exit 1
    fi
  done
done
rm -f /tmp/har-bootstrap.$$
