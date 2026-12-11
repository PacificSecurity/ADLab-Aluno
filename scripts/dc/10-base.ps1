<#
.SYNOPSIS  DC fase base: relógio, Windows Update off, feature AD DS, pré-checagens.
.NOTES     Papel: dc | Fase: base | Reboot: não embutido. Idempotente.
#>
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
$phase = 'dc-base'
if (Test-PhaseComplete $phase) { Write-LabLog -Phase $phase 'Já concluída; nada a fazer.'; return }
$ErrorActionPreference = 'Stop'

Write-LabLog -Phase $phase 'Relógio em UTC (Kerberos depende de sincronismo).'
Set-TimeZone -Id 'UTC'

Write-LabLog -Phase $phase 'Desabilitando Windows Update (lab isolado; evitar drift).'
Set-Service -Name wuauserv -StartupType Disabled
Stop-Service -Name wuauserv -Force -ErrorAction SilentlyContinue

$free = [math]::Round((Get-PSDrive C).Free / 1GB, 1)
Write-LabLog -Phase $phase "Espaço livre em C: ${free} GiB (registrar para decisão de smalldisk)."

Write-LabLog -Phase $phase 'Instalando feature AD-Domain-Services + ferramentas.'
Install-WindowsFeature -Name AD-Domain-Services -IncludeManagementTools | Out-Null

Set-PhaseComplete $phase
Write-LabLog -Phase $phase 'Fase base do DC concluída (promoção vai na fase 20).'
