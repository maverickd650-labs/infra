#!/usr/bin/env bash
#MISE description="Bootstrap Doco-CD on nereus (pass -- --check for a dry run)"
#MISE dir="{{config_root}}/ansible/nereus"
set -euo pipefail

# Ansible reads Infisical Cloud as you, so no machine identity is stored.
# `infisical login` opens the browser when there's no valid session.
if ! infisical user get token --plain >/dev/null 2>&1; then
    mise run log info "Logging in to Infisical Cloud" domain "$INFISICAL_DOMAIN"
    infisical login --domain "$INFISICAL_DOMAIN"
fi

INFISICAL_USER_TOKEN="$(infisical user get token --plain)"
export INFISICAL_USER_TOKEN
exec ansible-playbook -i inventory.yaml playbook.yaml "$@"
