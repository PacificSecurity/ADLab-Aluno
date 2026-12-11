<#
.SYNOPSIS  DNS pós-promoção: zona reversa do spoke e validação de resolução.
.NOTES     Papel: dc | Fase: dns | Reboot: não. Idempotente.
#>
param([string]$ReverseZoneNetworkId = '10.80.1.0/27')
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
$phase = 'dc-dns'
if (Test-PhaseComplete $phase) { Write-LabLog -Phase $phase 'Já concluída; nada a fazer.'; return }
$ErrorActionPreference = 'Stop'

Write-LabLog -Phase $phase 'Validando AD DS e DNS.'
Get-ADDomain | Out-Null  # falha aqui = DC ainda não saudável

$octets = ($ReverseZoneNetworkId -split '/')[0] -split '\.'
$reverseZone = '{0}.{1}.{2}.in-addr.arpa' -f $octets[2], $octets[1], $octets[0]
if (-not (Get-DnsServerZone -Name $reverseZone -ErrorAction SilentlyContinue)) {
  Write-LabLog -Phase $phase "Criando zona reversa para $ReverseZoneNetworkId."
  Add-DnsServerPrimaryZone -NetworkId $ReverseZoneNetworkId -ReplicationScope 'Domain'
}

# O Blob de staging de scripts precisa de resolução pública, mesmo com service
# endpoint e sem NAT. Encaminhar DNS para o resolver interno da Azure.
$forwarders = @((Get-DnsServerForwarder).IPAddress.IPAddressToString)
if ('168.63.129.16' -notin $forwarders) {
  Add-DnsServerForwarder -IPAddress '168.63.129.16'
}
Resolve-DnsName -Name (Get-ADDomain).DNSRoot -ErrorAction Stop | Out-Null

Set-PhaseComplete $phase
Write-LabLog -Phase $phase 'DNS do DC concluído.'
