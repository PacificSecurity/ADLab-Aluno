<#
.SYNOPSIS  Habilita o serviço de arquivos no DC.
.NOTES     Papel: dc (arquivos) | Fase: base | Reboot: não embutido. Idempotente.
#>
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
$phase = 'fs-base'
if (Test-PhaseComplete $phase) { Write-LabLog -Phase $phase 'Já concluída; nada a fazer.'; return }
$ErrorActionPreference = 'Stop'

Set-TimeZone -Id 'UTC'
Set-Service -Name wuauserv -StartupType Disabled
Stop-Service -Name wuauserv -Force -ErrorAction SilentlyContinue
Install-WindowsFeature -Name FS-FileServer | Out-Null

Set-PhaseComplete $phase
Write-LabLog -Phase $phase 'Serviço de arquivos no DC configurado.'
