<#
.SYNOPSIS  Ingressa o membro no domínio (após DC saudável). Reinicia. Idempotente.
#>
param(
  [Parameter(Mandatory)][string]$DomainName,
  [Parameter(Mandatory)][pscredential]$JoinCredential
)
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
$phase = 'member-join'
$ErrorActionPreference = 'Stop'

if ((Get-CimInstance Win32_ComputerSystem).PartOfDomain) {
  Write-LabLog -Phase $phase 'Já ingressado; nada a fazer.'; Set-PhaseComplete $phase; return
}
Write-LabLog -Phase $phase "Ingressando membro em $DomainName (reboot esperado)."
Add-Computer -DomainName $DomainName -Credential $JoinCredential -Restart -Force
