<#
.SYNOPSIS  Conta local comum do aluno + arquivo `usuarios` (reais + fictícios).
.DESCRIPTION
  Ponto de partida: conta LOCAL (não de domínio), em Remote Desktop Users, sem admin e
  sem credencial de domínio. O arquivo `usuarios` mistura nomes reais e falsos (ordem/
  proporção da seed) e não marca a conta AS-REP. Senha da conta local -> manifesto.
  Idempotente.
#>
param([string]$ProfilePath = 'C:\LabProvision\member-profile.json')
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
$phase = 'member-local'
if (Test-PhaseComplete $phase) { Write-LabLog -Phase $phase 'Conta local já criada; nada a fazer.'; return }
$ErrorActionPreference = 'Stop'

$profile = Get-Content -LiteralPath $ProfilePath -Raw | ConvertFrom-Json
$acct = $profile.localAccount

if (-not (Get-LocalUser -Name $acct.Name -ErrorAction SilentlyContinue)) {
  New-LocalUser -Name $acct.Name -Password (ConvertTo-SecureString $acct.Password -AsPlainText -Force) `
    -FullName 'Aluno' -Description 'Acesso de laboratorio' -PasswordNeverExpires
}
$studentSid = (Get-LocalUser -Name $acct.Name -ErrorAction Stop).SID.Value
$rdpMembers = Get-LocalGroupMember -Group 'Remote Desktop Users' -ErrorAction Stop
if (-not ($rdpMembers | Where-Object { $_.SID.Value -eq $studentSid })) {
  Add-LocalGroupMember -Group 'Remote Desktop Users' -Member $acct.Name -ErrorAction Stop
}
# NÃO adicionar a Administrators nem conceder credencial de domínio.

# Arquivo `usuarios` no Desktop público (visível ao aluno após RDP).
$names = @($profile.usuariosFile)
$dest = 'C:\Users\Public\Desktop\usuarios.txt'
Set-Content -Path $dest -Value $names -Encoding UTF8
Write-LabLog -Phase $phase "Arquivo usuarios criado ($($names.Count) nomes; conta vulnerável não marcada)."

Set-PhaseComplete $phase
Write-LabLog -Phase $phase 'Conta local e arquivo usuarios criados.'
