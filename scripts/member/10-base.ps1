<#
.SYNOPSIS  Membro (W) fase base: relógio, Windows Update off, RDP habilitado.
.NOTES     Papel: member | Fase: base | Reboot: não embutido. Idempotente.
           RDP exposto no IP público do WS01, liberado no NSG só para os IPs do aluno.
#>
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
$phase = 'member-base'
if (Test-PhaseComplete $phase) { Write-LabLog -Phase $phase 'Já concluída; nada a fazer.'; return }
$ErrorActionPreference = 'Stop'

Set-TimeZone -Id 'UTC'
Set-Service -Name wuauserv -StartupType Disabled
Stop-Service -Name wuauserv -Force -ErrorAction SilentlyContinue

Set-ItemProperty -Path 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name 'fDenyTSConnections' -Value 0
Enable-NetFirewallRule -DisplayGroup 'Remote Desktop' -ErrorAction SilentlyContinue

Set-PhaseComplete $phase
Write-LabLog -Phase $phase 'Fase base do membro concluída.'
