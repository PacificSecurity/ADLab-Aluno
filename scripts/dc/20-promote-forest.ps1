<#
.SYNOPSIS  Promove o DC criando a floresta/domínio (reinicia ao final).
.NOTES     Papel: dc | Fase: promote | Reboot: SIM. A senha DSRM vem do operador
           (parâmetro seguro), nunca fixada/logada. Idempotente: pula se já for DC.
#>
param(
  [Parameter(Mandatory)][string]$DomainName,
  [Parameter(Mandatory)][securestring]$SafeModePassword
)
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
$phase = 'dc-promote'
$ErrorActionPreference = 'Stop'

# Já é DC? (DomainRole 4=BDC, 5=PDC) -> nada a fazer.
$role = (Get-CimInstance Win32_ComputerSystem).DomainRole
if ($role -ge 4) { Write-LabLog -Phase $phase 'Host já é controlador de domínio; nada a fazer.'; Set-PhaseComplete $phase; return }

Write-LabLog -Phase $phase "Promovendo para floresta/domínio $DomainName (reboot esperado)."
Import-Module ADDSDeployment
Install-ADDSForest `
  -DomainName $DomainName `
  -SafeModeAdministratorPassword $SafeModePassword `
  -InstallDns `
  -DomainMode 'WinThreshold' `
  -ForestMode 'WinThreshold' `
  -NoRebootOnCompletion:$false `
  -Force
# O comando reinicia. A saúde (LDAP/Kerberos/DNS) é confirmada pós-reboot pelo
# orquestrador, que então marca a fase como concluída.
