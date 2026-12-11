<#
.SYNOPSIS  Prepara a VM para uso de ferramentas escolhidas pelo aluno.
.DESCRIPTION
  Desabilita a proteção em tempo real do Defender para permitir o uso de ferramentas
  de aula. Nenhum toolkit ou wordlist é copiado para a VM pelo provisionamento.
  Idempotente.
#>
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
$phase = 'member-tooling'
if (Test-PhaseComplete $phase) { Write-LabLog -Phase $phase 'Ambiente já preparado; nada a fazer.'; return }
$ErrorActionPreference = 'Stop'

Write-LabLog -Phase $phase 'Desabilitando proteção em tempo real do Defender.'
Set-MpPreference -DisableRealtimeMonitoring $true -ErrorAction SilentlyContinue

Set-PhaseComplete $phase
Write-LabLog -Phase $phase 'Ambiente preparado sem ferramentas pré-instaladas.'
