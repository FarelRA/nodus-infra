#!/usr/bin/env bash
# Setup-openclaw.sh generates the OpenClaw gateway password, model provider key
# placeholder and rendered openclaw.json under the podman data tree.
#
# Usage:
#   bash deploy/setup-openclaw.sh
#   CPA_API_KEY=... TELEGRAM_BOT_TOKEN=... bash deploy/setup-openclaw.sh
#
# Existing files are kept; remove one to regenerate it. Model and Telegram
# secrets are never committed: provide them via env on first run (stored 600
# under the podman user) or edit the generated .env afterwards.
set -euo pipefail

source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

CONFIG_DIR="$DATA_DIR/openclaw/config"
WORKSPACE_DIR="$DATA_DIR/openclaw/workspace"
SECRETS_DIR="$DATA_DIR/openclaw/secrets"
ENV_FILE="$CONFIG_DIR/.env"
CONFIG_FILE="$CONFIG_DIR/openclaw.json"
TEMPLATE="$REPO_DIR/services/openclaw/openclaw.json.example"

[ -f "$TEMPLATE" ] || die "missing template: $TEMPLATE"
need_cmd openssl

for dir in "$CONFIG_DIR" "$WORKSPACE_DIR" "$SECRETS_DIR"; do
	[ -d "$dir" ] || install_file /dev/null "$dir/.keep" 644
	rm -f "$dir/.keep"
done

CPA_BASE_URL="${CPA_BASE_URL:-https://cpa.farel.at.eu.org/v1}"
TRUSTED_PROXY_CIDRS="${TRUSTED_PROXY_CIDRS:-10.89.0.0/24}"

if [ -e "$ENV_FILE" ]; then
	keep_existing "$ENV_FILE"
else
	GATEWAY_PASSWORD="${OPENCLAW_GATEWAY_PASSWORD:-$(new_hex 32)}"
	tmp="$(mktemp)"; trap "rm -f $tmp" EXIT
	{
		printf 'OPENCLAW_GATEWAY_PASSWORD=%s\n' "$GATEWAY_PASSWORD"
		printf 'CPA_API_KEY=%s\n' "${CPA_API_KEY:-}"
		printf 'TELEGRAM_BOT_TOKEN=%s\n' "${TELEGRAM_BOT_TOKEN:-}"
		printf 'GEMINI_API_KEY=%s\n' "${GEMINI_API_KEY:-}"
	} >"$tmp"
	install_file "$tmp" "$ENV_FILE" 600
	rm -f "$tmp"; trap - EXIT
	echo "wrote $ENV_FILE (600, contains credentials; never commit)"
	echo "  Gateway password : $GATEWAY_PASSWORD"
	if [ -z "${CPA_API_KEY:-}" ]; then
		echo "  CPA_API_KEY    : EMPTY - set it in $ENV_FILE before starting"
	fi
	if [ -z "${TELEGRAM_BOT_TOKEN:-}" ]; then
		echo "  TELEGRAM_BOT_TOKEN: EMPTY - set it in $ENV_FILE, then restart (channel stays disabled until set)"
	fi
fi

if [ -e "$CONFIG_FILE" ]; then
	keep_existing "$CONFIG_FILE"
	exit 0
fi

tmp="$(mktemp)"; trap "rm -f $tmp" EXIT
sed -e "s|{{CPA_BASE_URL}}|$CPA_BASE_URL|g" \
	-e "s|{{TRUSTED_PROXY_CIDRS}}|$TRUSTED_PROXY_CIDRS|g" "$TEMPLATE" >"$tmp"
if grep -q '{{' "$tmp"; then
	die "unrendered placeholder in $TEMPLATE"
fi
install_file "$tmp" "$CONFIG_FILE" 600
rm -f "$tmp"; trap - EXIT

chmod 700 "$CONFIG_DIR" "$WORKSPACE_DIR" "$SECRETS_DIR" 2>/dev/null || sudo -n chmod 700 "$CONFIG_DIR" "$WORKSPACE_DIR" "$SECRETS_DIR" || true

echo "wrote $CONFIG_FILE (600, SecretRefs only; never commit secrets)"
echo "next: sudo -iu podman deploy openclaw"
