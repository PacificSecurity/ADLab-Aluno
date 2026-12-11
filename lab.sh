#!/usr/bin/env bash
# Laboratório pessoal de AD: Azure, duas VMs, RDP do WS01 somente por IP autorizado.
set -euo pipefail
umask 077

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PRIVATE="$ROOT/private"
CONFIG="$PRIVATE/config.env"
DEPLOYED="$PRIVATE/deployed.env"
SECRETS="$PRIVATE/secrets.env"
WORK="$PRIVATE/terraform"
TEMP=""
LOCKED=0
cleanup() {
  [ -z "$TEMP" ] || rm -rf "$TEMP"
  [ "$LOCKED" -eq 0 ] || rmdir "$PRIVATE/.operation.lock" 2>/dev/null || true
}
trap cleanup EXIT
log() { printf '[adlab] %s\n' "$*"; }
die() { printf '[adlab] ERRO: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "instale $1 antes de continuar"; }

lock() {
  mkdir -p "$PRIVATE"
  if ! mkdir "$PRIVATE/.operation.lock" 2>/dev/null; then
    die "outra operação está em andamento. Se ela terminou abruptamente, remova $PRIVATE/.operation.lock"
  fi
  LOCKED=1
}

load_config() { # desired | deployed
  local file="$CONFIG"
  if [ "$1" = deployed ] && [ -f "$DEPLOYED" ]; then file="$DEPLOYED"; fi
  [ -f "$file" ] && [ -f "$SECRETS" ] || die "execute ./lab.sh init primeiro"
  # Arquivos privados criados pelo init e editáveis somente pelo dono.
  source "$file"
  source "$SECRETS"
  : "${SUBSCRIPTION_ID:?}" "${RESOURCE_GROUP:?}" "${REGION:?}" "${DC_SIZE:?}" "${MEMBER_SIZE:?}" "${SEED:?}"
  [[ "$SUBSCRIPTION_ID" =~ ^[0-9a-fA-F-]{36}$ ]] || die "SUBSCRIPTION_ID inválido"
  [[ "$RESOURCE_GROUP" =~ ^[A-Za-z0-9._-]{1,90}$ ]] || die "RESOURCE_GROUP inválido"
  [[ "$REGION" =~ ^[a-z0-9]+$ ]] || die "REGION inválida"
  [[ "$DC_SIZE" =~ ^Standard_[A-Za-z0-9_]+$ && "$MEMBER_SIZE" =~ ^Standard_[A-Za-z0-9_]+$ ]] || die "tamanho de VM inválido"
  [[ "$SEED" =~ ^[0-9a-fA-F]{64}$ ]] || die "SEED deve ter 64 caracteres hexadecimais"
  : "${VNET_CIDR:=10.80.1.0/24}" "${OS_DISK_SIZE_GB:=64}" "${OS_DISK_SKU:=StandardSSD_LRS}"
  : "${NOISE_USERS:=60}" "${NOISE_GROUPS:=10}" "${NOISE_WORKSTATIONS:=40}" "${NOISE_SERVERS:=30}" "${NOISE_FOLDERS:=18}"
  RG="$RESOURCE_GROUP"
  VM_DC="vm-adlab-pratica-dc"
  VM_MEMBER="vm-adlab-pratica-member"
  export ARM_SUBSCRIPTION_ID="$SUBSCRIPTION_ID"
  export TF_VAR_subscription_id="$SUBSCRIPTION_ID" TF_VAR_resource_group_name="$RG"
  export TF_VAR_location="$REGION" TF_VAR_dc_size="$DC_SIZE" TF_VAR_member_size="$MEMBER_SIZE"
  export TF_VAR_vnet_cidr="$VNET_CIDR" TF_VAR_os_disk_size_gb="$OS_DISK_SIZE_GB" TF_VAR_os_disk_sku="$OS_DISK_SKU"
}

confirm_subscription() {
  need az
  local active
  active="$(az account show --query id -o tsv 2>/dev/null)" || die "faça az login (usuário ou service principal)"
  [ "$active" = "$SUBSCRIPTION_ID" ] || die "assinatura ativa $active é diferente da configurada $SUBSCRIPTION_ID"
  log "Assinatura confirmada: $active"
}

sync_terraform() {
  need terraform
  mkdir -p "$WORK"
  cp "$ROOT"/terraform/*.tf "$WORK/"
  terraform -chdir="$WORK" init -input=false >/dev/null
}

tf_output() { terraform -chdir="$WORK" output -raw "$1"; }
ps_b64() { printf '%s' "$1" | iconv -f UTF-8 -t UTF-16LE | base64 | tr -d '\r\n'; }
new_temp() {
  [ -z "$TEMP" ] || rm -rf "$TEMP"
  TEMP="$(mktemp -d "$PRIVATE/temp.XXXXXX")"
}

cmd_init() {
  need az; need python3; need pwsh; need terraform; need zip; need iconv; need curl
  if [ -f "$CONFIG" ] || [ -f "$SECRETS" ]; then die "configuração já existe em $PRIVATE"; fi
  local subscription suffix
  subscription="$(az account show --query id -o tsv 2>/dev/null)" || die "faça az login primeiro"
  suffix="$(python3 -c 'import secrets; print(secrets.token_hex(3))')"
  mkdir -p "$PRIVATE"; chmod 700 "$PRIVATE"
  cat > "$CONFIG" <<EOF
SUBSCRIPTION_ID='$subscription'
RESOURCE_GROUP='rg-adlab-pratica-$suffix'
REGION='centralus'
DC_SIZE='Standard_B2s_v2'
MEMBER_SIZE='Standard_B2ls_v2'
VNET_CIDR='10.80.1.0/24'
OS_DISK_SIZE_GB='64'
OS_DISK_SKU='StandardSSD_LRS'
NOISE_USERS='60'
NOISE_GROUPS='10'
NOISE_WORKSTATIONS='40'
NOISE_SERVERS='30'
NOISE_FOLDERS='18'
EOF
  python3 - "$SECRETS" <<'PY'
import os, secrets, sys
with os.fdopen(os.open(sys.argv[1], os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), 'w') as f:
    f.write("SEED='" + secrets.token_hex(32) + "'\n")
    f.write("DSRM_PASSWORD='Aa1!" + secrets.token_urlsafe(28) + "'\n")
    f.write("JOIN_USER='labjoin'\n")
    f.write("JOIN_PASSWORD='Aa1!" + secrets.token_urlsafe(28) + "'\n")
PY
  chmod 600 "$CONFIG" "$SECRETS"
  log "Configuração criada: $CONFIG"
  log "Edite REGION, DC_SIZE e MEMBER_SIZE antes de criar. Mantenha private/ fora do Git."
  log "Grupo sugerido: rg-adlab-pratica-$suffix"
}

cmd_config() {
  load_config desired
  printf 'Assinatura: %s\nResource group: %s\nRegião: %s\nDC: %s\nWS01: %s\nDisco: %s / %s GB\nRede: %s\n' \
    "$SUBSCRIPTION_ID" "$RESOURCE_GROUP" "$REGION" "$DC_SIZE" "$MEMBER_SIZE" "$OS_DISK_SKU" "$OS_DISK_SIZE_GB" "$VNET_CIDR"
  if [ -f "$DEPLOYED" ] && ! cmp -s "$CONFIG" "$DEPLOYED"; then
    log "Configuração mudou desde o último deploy; execute reset para aplicar a nova região/tamanho."
  fi
}

preflight() {
  need pwsh; need zip; need iconv; need python3
  pwsh -NoProfile -NonInteractive \
    -File "$ROOT/orchestrator/prepare-member-profile.ps1" -Seed "$SEED" \
    -OutputPath "$PRIVATE/member-profile.json" >/dev/null
  log "Seed e perfil de aluno preparados."
}

ensure_resource_group() {
  if ! az group show -n "$RG" -o none 2>/dev/null; then
    log "Criando resource group $RG em $REGION"
    az group create -n "$RG" -l "$REGION" -o none || die "não foi possível criar $RG; peça ao administrador para criá-lo e conceder Contributor nele"
  fi
}

require_running() {
  local power
  power="$(az vm get-instance-view -g "$RG" -n "$1" --query "instanceView.statuses[?code=='PowerState/running'] | [0].code" -o tsv 2>/dev/null)" || die "VM $1 não encontrada"
  [ "$power" = "PowerState/running" ] || die "VM $1 não está ligada"
}
wait_running() {
  log "Aguardando $1 ligar..."
  az vm wait -g "$RG" -n "$1" --custom "instanceView.statuses[?code=='PowerState/running']" --timeout 600
}

STAGING_URL_DC=""; STAGING_URL_MEMBER=""; STORAGE_KEY=""; STORAGE_ACCOUNT=""; STORAGE_CONTAINER=""
stage_scripts() {
  STORAGE_ACCOUNT="$(tf_output storage_account_name)"
  STORAGE_CONTAINER="$(tf_output storage_container_name)"
  STORAGE_KEY="$(az storage account keys list -g "$RG" -n "$STORAGE_ACCOUNT" --query '[0].value' -o tsv)"
  [ -n "$STORAGE_KEY" ] || die "sem chave da conta de staging"
  new_temp
  (cd "$ROOT" && zip -qr "$TEMP/scripts-dc.zip" scripts/lib scripts/dc scripts/fs \
    scripts/validate/validate-ad.ps1 scripts/validate/validate-chain.ps1 \
    scripts/validate/validate-noise.ps1 scripts/validate/validate-fs.ps1)
  (cd "$ROOT" && zip -qr "$TEMP/scripts-member.zip" scripts/lib/common.psm1 scripts/member)
  (cd "$PRIVATE" && zip -q "$TEMP/scripts-member.zip" member-profile.json)
  local expiry role sas blob
  expiry="$(python3 - <<'PY'
from datetime import datetime, timedelta, timezone
print((datetime.now(timezone.utc) + timedelta(hours=2)).strftime('%Y-%m-%dT%H:%MZ'))
PY
)"
  for role in dc member; do
    blob="staging/scripts-$role.zip"
    az storage blob upload --account-name "$STORAGE_ACCOUNT" --container-name "$STORAGE_CONTAINER" \
      --name "$blob" --file "$TEMP/scripts-$role.zip" --account-key "$STORAGE_KEY" --overwrite -o none
    sas="$(az storage blob generate-sas --account-name "$STORAGE_ACCOUNT" --container-name "$STORAGE_CONTAINER" \
      --name "$blob" --permissions r --expiry "$expiry" --account-key "$STORAGE_KEY" -o tsv)"
    if [ "$role" = dc ]; then STAGING_URL_DC="https://$STORAGE_ACCOUNT.blob.core.windows.net/$STORAGE_CONTAINER/$blob?$sas"
    else STAGING_URL_MEMBER="https://$STORAGE_ACCOUNT.blob.core.windows.net/$STORAGE_CONTAINER/$blob?$sas"; fi
  done
}

expand_scripts() { # VM, URL SAS
  local output
  output="$(az vm run-command invoke -g "$RG" -n "$1" --command-id RunPowerShellScript --scripts \
    "\$ErrorActionPreference='Stop'; New-Item -ItemType Directory -Force 'C:\\LabProvision' | Out-Null; icacls 'C:\\LabProvision' /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null; if (\$LASTEXITCODE -ne 0) { throw 'ACL staging' }; \$z='C:\\LabProvision\\scripts.zip'; Invoke-WebRequest -UseBasicParsing -Uri '$2' -OutFile \$z; Expand-Archive -Path \$z -DestinationPath 'C:\\LabProvision' -Force; Remove-Item \$z -Force; 'LAB_STAGING_OK'" \
    --query 'value[0].message' -o tsv)" || die "staging falhou em $1"
  [[ "$output" == *LAB_STAGING_OK* ]] || die "staging não confirmou sucesso em $1"
}

delete_stage_blobs() {
  local role
  for role in dc member; do
    az storage blob delete --account-name "$STORAGE_ACCOUNT" --container-name "$STORAGE_CONTAINER" \
      --name "staging/scripts-$role.zip" --account-key "$STORAGE_KEY" -o none 2>/dev/null || true
  done
  STORAGE_KEY=""; STAGING_URL_DC=""; STAGING_URL_MEMBER=""
}

run_ps() { # VM, script, arguments
  local output
  output="$(az vm run-command invoke -g "$RG" -n "$1" --command-id RunPowerShellScript \
    --scripts "\$ErrorActionPreference='Stop'; & '$2' ${3:-}; 'LAB_PHASE_OK'" \
    --query 'value[0].message' -o tsv)" || die "Run Command falhou: $1 $2"
  [[ "$output" == *LAB_PHASE_OK* ]] || { printf '%s\n' "$output" >&2; die "fase não confirmou sucesso: $1 $2"; }
}
run_ps_reboot() {
  az vm run-command invoke -g "$RG" -n "$1" --command-id RunPowerShellScript \
    --scripts "& '$2' ${3:-}" >/dev/null 2>&1 || true
}
run_validation() {
  local output
  output="$(az vm run-command invoke -g "$RG" -n "$1" --command-id RunPowerShellScript \
    --scripts "& '$2' ${4:-}" --query 'value[0].message' -o tsv)" || die "validação $3 falhou"
  [[ "$output" == *"LAB_VALIDATION_OK:$3"* ]] || { printf '%s\n' "$output" >&2; die "validação $3 não passou"; }
  log "Validação $3: OK"
}
run_member_validation() {
  local output
  output="$(az vm run-command invoke -g "$RG" -n "$VM_MEMBER" --command-id RunPowerShellScript \
    --scripts "$(cat "$ROOT/scripts/validate/validate-member.ps1")" --query 'value[0].message' -o tsv)" || die "validação member falhou"
  [[ "$output" == *LAB_VALIDATION_OK:member* ]] || { printf '%s\n' "$output" >&2; die "validação member não passou"; }
  log "Validação member: OK"
}
cleanup_member_staging() {
  local output
  output="$(az vm run-command invoke -g "$RG" -n "$VM_MEMBER" --command-id RunPowerShellScript \
    --scripts '$ErrorActionPreference="Stop"; $root="C:\LabProvision"; if (Test-Path -LiteralPath "C:\LabProvision\member-profile.json") { throw "perfil ainda presente" }; foreach ($name in @("scripts","logs")) { $path=Join-Path $root $name; if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction Stop }; if (Test-Path -LiteralPath $path) { throw "staging presente" } }; "LAB_MEMBER_STAGING_CLEAN"' \
    --query 'value[0].message' -o tsv)" || die "limpeza do staging falhou"
  [[ "$output" == *LAB_MEMBER_STAGING_CLEAN* ]] || die "limpeza do staging não confirmou sucesso"
}

wait_ad() {
  local output attempt
  for attempt in $(seq 1 24); do
    output="$(az vm run-command invoke -g "$RG" -n "$VM_DC" --command-id RunPowerShellScript \
      --scripts "\$ErrorActionPreference='Stop'; Import-Module ActiveDirectory; \$d=Get-ADDomain; Resolve-DnsName \$d.DNSRoot -ErrorAction Stop | Out-Null; Get-Service NTDS,KDC,DNS | Where-Object Status -ne Running | ForEach-Object { throw \$_.Name }; 'LAB_AD_HEALTHY'" \
      --query 'value[0].message' -o tsv 2>/dev/null)" || true
    [[ "$output" == *LAB_AD_HEALTHY* ]] && { log "AD/DNS/Kerberos saudáveis"; return; }
    sleep 15
  done
  die "AD/DNS/Kerberos não ficaram saudáveis"
}
set_dns() {
  local output
  output="$(az vm run-command invoke -g "$RG" -n "$1" --command-id RunPowerShellScript \
    --scripts "\$ErrorActionPreference='Stop'; \$n=Get-NetIPConfiguration | Where-Object { \$_.IPv4Address -and \$_.IPv4DefaultGateway -and \$_.NetAdapter.Status -eq 'Up' } | Select-Object -First 1; if (-not \$n) { throw 'NIC sem gateway' }; Set-DnsClientServerAddress -InterfaceIndex \$n.InterfaceIndex -ServerAddresses '$2'; 'LAB_DNS_OK'" \
    --query 'value[0].message' -o tsv)" || die "falha ao configurar DNS de $1"
  [[ "$output" == *LAB_DNS_OK* ]] || die "DNS de $1 não confirmado"
}
wait_join() {
  local output attempt
  for attempt in $(seq 1 16); do
    output="$(az vm run-command invoke -g "$RG" -n "$VM_MEMBER" --command-id RunPowerShellScript \
      --scripts "\$ErrorActionPreference='Stop'; if (-not (Get-CimInstance Win32_ComputerSystem).PartOfDomain) { throw 'sem domínio' }; if (-not (Test-ComputerSecureChannel)) { throw 'canal inseguro' }; 'LAB_JOIN_OK'" \
      --query 'value[0].message' -o tsv 2>/dev/null)" || true
    [[ "$output" == *LAB_JOIN_OK* ]] && { log "WS01 ingressado no domínio"; return; }
    sleep 15
  done
  die "WS01 não ingressou no domínio"
}

cmd_validate() {
  load_config deployed; confirm_subscription; sync_terraform; require_running "$VM_DC"; require_running "$VM_MEMBER"
  local dc_pub member_pub expected_pub S='C:\LabProvision\scripts'
  dc_pub="$(az network nic show -g "$RG" -n nic-adlab-pratica-dc --query 'ipConfigurations[0].publicIPAddress.id' -o tsv)"
  [ -z "$dc_pub" ] || die "DC tem IP público inesperado"
  member_pub="$(az network nic show -g "$RG" -n nic-adlab-pratica-member --query 'ipConfigurations[0].publicIPAddress.id' -o tsv)"
  expected_pub="$(az network public-ip show -g "$RG" -n pip-adlab-pratica-member --query id -o tsv)"
  [ "$member_pub" = "$expected_pub" ] || die "IP público não associado ao WS01"
  run_validation "$VM_DC" "$S\\validate\\validate-ad.ps1" ad
  run_validation "$VM_DC" "$S\\validate\\validate-chain.ps1" chain "-Seed '$SEED'"
  run_validation "$VM_DC" "$S\\validate\\validate-noise.ps1" noise "-Seed '$SEED' -UserCount $NOISE_USERS -GroupCount $NOISE_GROUPS -WorkstationCount $NOISE_WORKSTATIONS -ServerCount $NOISE_SERVERS -FolderCount $NOISE_FOLDERS"
  run_validation "$VM_DC" "$S\\validate\\validate-fs.ps1" fs "-Seed '$SEED' -DomainNetbios 'AD'"
  run_member_validation
}

cmd_configure() {
  load_config deployed; confirm_subscription; sync_terraform; require_running "$VM_DC"; require_running "$VM_MEMBER"; preflight
  local S='C:\LabProvision\scripts' join_b64 dsrm_b64 cred dc_ip
  join_b64="$(ps_b64 "$JOIN_PASSWORD")"; dsrm_b64="$(ps_b64 "$DSRM_PASSWORD")"
  cred="(New-Object System.Management.Automation.PSCredential('AD\\$JOIN_USER',(ConvertTo-SecureString ([Text.Encoding]::Unicode.GetString([Convert]::FromBase64String('$join_b64'))) -AsPlainText -Force)))"
  log "1/5 Enviando scripts de provisionamento"
  stage_scripts; expand_scripts "$VM_DC" "$STAGING_URL_DC"; expand_scripts "$VM_MEMBER" "$STAGING_URL_MEMBER"; delete_stage_blobs
  log "2/5 Configurando DC, AD e arquivos"
  run_ps "$VM_DC" "$S\\dc\\10-base.ps1"
  run_ps "$VM_DC" "$S\\fs\\10-base.ps1"
  run_ps_reboot "$VM_DC" "$S\\dc\\20-promote-forest.ps1" "-DomainName 'ad.lab.test' -SafeModePassword (ConvertTo-SecureString ([Text.Encoding]::Unicode.GetString([Convert]::FromBase64String('$dsrm_b64'))) -AsPlainText -Force)"
  wait_running "$VM_DC"; dc_ip="$(tf_output dc_private_ip)"; set_dns "$VM_DC" "$dc_ip"; wait_ad
  local reverse_network
  reverse_network="$(tf_output hosts_subnet_cidr)"
  run_ps "$VM_DC" "$S\\dc\\30-dns.ps1" "-ReverseZoneNetworkId '$reverse_network'"
  run_ps "$VM_DC" "$S\\dc\\25-join-user.ps1" "-Sam '$JOIN_USER' -Password ([Text.Encoding]::Unicode.GetString([Convert]::FromBase64String('$join_b64')))"
  log "3/5 Ingressando WS01 no domínio"
  set_dns "$VM_MEMBER" "$dc_ip"
  run_ps "$VM_MEMBER" "$S\\member\\10-base.ps1"
  run_ps_reboot "$VM_MEMBER" "$S\\member\\20-domain-join.ps1" "-DomainName 'ad.lab.test' -JoinCredential $cred"
  wait_running "$VM_MEMBER"; set_dns "$VM_MEMBER" "$dc_ip"; wait_join
  run_ps "$VM_DC" "$S\\dc\\26-disable-join-user.ps1" "-Sam '$JOIN_USER'"
  local noise="-UserCount $NOISE_USERS -GroupCount $NOISE_GROUPS -WorkstationCount $NOISE_WORKSTATIONS -ServerCount $NOISE_SERVERS -FolderCount $NOISE_FOLDERS"
  log "4/5 Criando objetos e pastas de ruído"
  run_ps "$VM_DC" "$S\\dc\\35-noise-ad.ps1" "-Seed '$SEED' $noise"
  run_ps "$VM_DC" "$S\\fs\\25-noise-shares.ps1" "-Seed '$SEED' -DomainNetbios 'AD' $noise"
  log "5/5 Criando cenário e conta local"
  run_ps "$VM_DC" "$S\\dc\\40-scenario-ad.ps1" "-Seed '$SEED'"
  run_ps "$VM_DC" "$S\\fs\\30-shares-acls.ps1" "-Seed '$SEED' -DomainNetbios 'AD'"
  run_ps "$VM_MEMBER" "$S\\member\\30-local-account.ps1"
  run_ps "$VM_MEMBER" "$S\\member\\40-vuln-service.ps1" "-DomainNetbios 'AD'"
  run_ps "$VM_MEMBER" "$S\\member\\50-tooling.ps1"
  run_ps "$VM_MEMBER" "$S\\member\\60-cleanup.ps1"
  run_ps "$VM_DC" "$S\\dc\\41-scheduled-task.ps1" "-Seed '$SEED'"
  cleanup_member_staging
  cmd_validate
  log "Lab configurado e validado."
}

cmd_create() {
  load_config desired; confirm_subscription; preflight
  if [ -f "$DEPLOYED" ] && ! cmp -s "$CONFIG" "$DEPLOYED"; then
    die "há um lab com outra configuração. Execute destroy (ou reset) antes de trocar região/tamanho"
  fi
  ensure_resource_group; sync_terraform
  [ -f "$DEPLOYED" ] || cp "$CONFIG" "$DEPLOYED"
  new_temp
  terraform -chdir="$WORK" plan -input=false -out="$TEMP/create.tfplan"
  terraform -chdir="$WORK" apply -input=false "$TEMP/create.tfplan"
  cmd_configure
  if [ -t 0 ]; then cmd_access add; else log "RDP fechado. Execute ./lab.sh access add [IP] para liberar seu IPv4."; fi
  cmd_info
}

cmd_start() {
  load_config deployed; confirm_subscription; sync_terraform
  local dc_ip
  dc_ip="$(tf_output dc_private_ip)"
  az vm start -g "$RG" -n "$VM_DC" -o none; wait_running "$VM_DC"; set_dns "$VM_DC" "$dc_ip"; wait_ad
  az vm start -g "$RG" -n "$VM_MEMBER" -o none; wait_running "$VM_MEMBER"; set_dns "$VM_MEMBER" "$dc_ip"; wait_join
  cleanup_member_staging
  log "Lab ligado."
}
cmd_stop() {
  load_config deployed; confirm_subscription
  az vm deallocate -g "$RG" -n "$VM_MEMBER" -o none
  az vm deallocate -g "$RG" -n "$VM_DC" -o none
  log "Duas VMs desalocadas. Disco, Storage e IP público ainda podem gerar custos."
}
cmd_access() {
  load_config deployed; confirm_subscription; sync_terraform
  python3 "$ROOT/access.py" "$@" --rg "$RG" --nsg "$(tf_output nsg_name)" --member-ip "$(tf_output member_private_ip)"
}
cmd_info() {
  load_config deployed; confirm_subscription; sync_terraform; preflight
  local name password
  name="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["localAccount"]["Name"])' "$PRIVATE/member-profile.json")"
  password="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["localAccount"]["Password"])' "$PRIVATE/member-profile.json")"
  printf 'RDP: %s:3389\nUsuário: WS01\\%s\nSenha local: %s\n' "$(tf_output member_public_ip)" "$name" "$password"
  cmd_access list
}
cmd_destroy() {
  load_config deployed; confirm_subscription; sync_terraform
  new_temp
  terraform -chdir="$WORK" plan -destroy -input=false -out="$TEMP/destroy.tfplan"
  if [ "${1:-}" != --yes ]; then
    local answer
    read -r -p "Apagar o lab e todo o progresso? Digite DESTROY: " answer
    [ "$answer" = DESTROY ] || die "cancelado"
  fi
  terraform -chdir="$WORK" apply -input=false "$TEMP/destroy.tfplan"
  rm -f "$DEPLOYED"
  log "Recursos do lab destruídos. O resource group vazio e a seed local foram mantidos."
}
cmd_reset() {
  local answer
  read -r -p "Reset apaga todo o progresso e recria as VMs com a mesma seed. Digite RESET: " answer
  [ "$answer" = RESET ] || die "cancelado"
  cmd_destroy --yes
  cmd_create
}

usage() {
  cat <<'EOF'
Uso: ./lab.sh init | config | create | configure | validate | start | stop | reset | destroy [--yes] | info
     ./lab.sh access add [IPv4] | remove [IPv4] | list
Edite private/config.env para mudar região, tamanhos, disco ou CIDR; execute reset para aplicar em lab existente.
EOF
}

case "${1:-}" in
  init)       lock; cmd_init ;;
  config)     cmd_config ;;
  create)     lock; cmd_create ;;
  configure)  lock; cmd_configure ;;
  validate)   lock; cmd_validate ;;
  start)      lock; cmd_start ;;
  stop)       lock; cmd_stop ;;
  reset)      lock; cmd_reset ;;
  destroy)    lock; cmd_destroy "${2:-}" ;;
  info)       cmd_info ;;
  access)     lock; shift; cmd_access "$@" ;;
  *)          usage; exit 1 ;;
esac
