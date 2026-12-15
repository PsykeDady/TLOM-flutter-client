#!/usr/bin/env bash
# Registers (or updates) the `tlom-flutter` OIDC client in an EXISTING Keycloak realm.
#
# New realms get the client from TLOM-server/src/main/resources/tlom-realm.json at import time; a realm that
# was imported before the Flutter client existed keeps its data (import never overrides), so it needs this once.
#
#   tool/register_keycloak_client.sh [--keycloak URL] [--realm NAME] [--admin USER] [--realm-file FILE]
#
# The admin password is read from KEYCLOAK_ADMIN_PASSWORD or prompted. Requires curl and python3.
set -euo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
KEYCLOAK=${KEYCLOAK_URL:-http://127.0.0.1:8180}
REALM=tlom
ADMIN=${KEYCLOAK_ADMIN:-admin}
REALM_FILE=$HERE/../../TLOM-server/src/main/resources/tlom-realm.json
CLIENT_ID=tlom-flutter

while [ $# -gt 0 ]; do
	case $1 in
		--keycloak)
			KEYCLOAK=${2%/}
			shift 2
			;;
		--realm)
			REALM=$2
			shift 2
			;;
		--admin)
			ADMIN=$2
			shift 2
			;;
		--realm-file)
			REALM_FILE=$2
			shift 2
			;;
		-h | --help)
			sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
			exit 0
			;;
		*)
			echo "unknown option: $1" >&2
			exit 2
			;;
	esac
done

[ -f "$REALM_FILE" ] || {
	echo "realm file not found: $REALM_FILE" >&2
	exit 1
}
if [ -z "${KEYCLOAK_ADMIN_PASSWORD:-}" ]; then
	read -r -s -p "Keycloak admin password for '$ADMIN': " KEYCLOAK_ADMIN_PASSWORD
	echo
fi

client=$(python3 - "$REALM_FILE" "$CLIENT_ID" <<'PY'
import json, sys
realm = json.load(open(sys.argv[1], encoding="utf-8"))
matches = [client for client in realm.get("clients", []) if client.get("clientId") == sys.argv[2]]
if not matches:
    sys.exit(f"client {sys.argv[2]} is not defined in {sys.argv[1]}")
print(json.dumps(matches[0]))
PY
)

token=$(curl -fsS "$KEYCLOAK/realms/master/protocol/openid-connect/token" \
	--data-urlencode grant_type=password --data-urlencode client_id=admin-cli \
	--data-urlencode "username=$ADMIN" --data-urlencode "password=$KEYCLOAK_ADMIN_PASSWORD" \
	| python3 -c '
import json
import sys
print(json.load(sys.stdin)["access_token"])
') \
	|| {
		echo "admin login failed on $KEYCLOAK" >&2
		exit 1
	}

api=$KEYCLOAK/admin/realms/$REALM/clients
existing=$(curl -fsS -H "Authorization: Bearer $token" "$api?clientId=$CLIENT_ID" \
	| python3 -c '
import json
import sys
found = json.load(sys.stdin)
print(found[0]["id"] if found else "")
')

if [ -n "$existing" ]; then
	curl -fsS -X PUT -H "Authorization: Bearer $token" -H 'Content-Type: application/json' --data "$client" "$api/$existing"
	echo "updated client $CLIENT_ID in realm $REALM"
else
	curl -fsS -X POST -H "Authorization: Bearer $token" -H 'Content-Type: application/json' --data "$client" "$api"
	echo "created client $CLIENT_ID in realm $REALM"
fi
