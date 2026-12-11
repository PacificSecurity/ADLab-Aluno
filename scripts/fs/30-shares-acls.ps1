<#
.SYNOPSIS  Shares + ACLs (share e NTFS), loot A4, script B4 e alvo final de dados fictícios.
.DESCRIPTION
  Materializa A4 e B4 do grafo a partir do modelo/seed. A pasta 'suporte' guarda a
  credencial de U_SUPORTE e é legível só por U_ARQUIVOS. A pasta 'automacao' contém o
  sync.ps1, com MODIFY só para G_TI_AUTOMACAO e leitura para a conta DA da tarefa; não
  gravável por usuários comuns. A pasta 'pessoal' é o alvo final: somente Domain Admins
  podem ler o CSV por SMB; SYSTEM mantém acesso local para provisionamento. Idempotente.
.PARAMETER DomainNetbios  Nome NetBIOS do domínio (ex.: AD) para montar DOMINIO\principal.
#>
param(
  [Parameter(Mandatory)][string]$Seed,
  [Parameter(Mandatory)][string]$DomainNetbios
)
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
Import-Module "$PSScriptRoot\..\lib\scenario.psm1" -Force
Import-Module ActiveDirectory
$phase = 'fs-shares'
if (Test-PhaseComplete $phase) { Write-LabLog -Phase $phase 'Shares já configurados; nada a fazer.'; return }
$ErrorActionPreference = 'Stop'

$model = Get-ScenarioModel -Seed $Seed
function Acct([string]$sam) { "$DomainNetbios\$sam" }
function New-Folder([string]$p) { if (-not (Test-Path $p)) { New-Item -ItemType Directory -Path $p -Force | Out-Null } }

# Remove herança e concede só o necessário (ACL NTFS explícita).
function Set-StrictNtfs {
  param(
    [string]$Path,
    [hashtable[]]$Grants,
    [bool]$IncludeAdministrators = $true
  ) # Grants: @{ Account=..; Rights='Read'|'Modify' }
  $acl = Get-Acl $Path
  $acl.SetAccessRuleProtection($true, $false)   # remove herança, sem copiar
  $acl.Access | ForEach-Object { [void]$acl.RemoveAccessRule($_) }
  $base = @(@{ Account = 'SYSTEM'; Rights = 'FullControl' })
  if ($IncludeAdministrators) { $base += @{ Account = 'Administrators'; Rights = 'FullControl' } }
  $inheritance = if ((Get-Item -LiteralPath $Path).PSIsContainer) { 'ContainerInherit,ObjectInherit' } else { 'None' }
  foreach ($a in ($base + $Grants)) {
    $rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
      $a.Account, $a.Rights, $inheritance, 'None', 'Allow')
    $acl.AddAccessRule($rule)
  }
  Set-Acl -Path $Path -AclObject $acl
}

# --- A4: pasta restrita 'suporte' com a credencial de U_SUPORTE ---
$suporte = ($model.Shares | Where-Object Name -EQ 'suporte')
New-Folder $suporte.Path
$uArquivos = Acct $model.Users['U_ARQUIVOS'].Sam
Set-StrictNtfs -Path $suporte.Path -Grants @(@{ Account = $uArquivos; Rights = 'ReadAndExecute' })
$cred = $model.Users[$suporte.Loot.CredUser]
$lootText = @"
Procedimento de suporte N2: acesso ao console interno.
Conta de servico de suporte: $($cred.Sam)
Senha atual: $($cred.Password)
(rotação trimestral pendente)
"@
Set-Content -Path (Join-Path $suporte.Path $suporte.Loot.File) -Value $lootText -Encoding UTF8
if (-not (Get-SmbShare -Name 'suporte' -ErrorAction SilentlyContinue)) {
  New-SmbShare -Name 'suporte' -Path $suporte.Path -ReadAccess $uArquivos | Out-Null
}
Write-LabLog -Phase $phase 'Pasta restrita suporte criada (loot presente; conteúdo não logado).'

# --- B4: pasta 'automacao' com sync.ps1 editável por G_TI_AUTOMACAO ---
$auto = ($model.Shares | Where-Object Name -EQ 'automacao')
New-Folder $auto.Path
$gTiAuto = Acct $model.Groups['G_TI_AUTOMACAO'].Name
$uTaskDa = Acct $model.Users['U_TASK_DA'].Sam
Set-StrictNtfs -Path $auto.Path -Grants @(
  @{ Account = $gTiAuto; Rights = 'Modify' },
  @{ Account = $uTaskDa; Rights = 'ReadAndExecute' }
)
$syncPath = Join-Path $auto.Path $auto.Script
if (-not (Test-Path $syncPath)) {
  $syncBody = @"
# sync.ps1: rotina de sincronizacao de TI.
# Observacao: executada automaticamente a cada $($model.Task.IntervalMinutes) minutos
# pela conta administrativa de automacao (tarefa agendada no controlador).
# (Prova de execucao controlada; o conteudo abaixo roda no contexto da tarefa.)
`$proof = Join-Path '$($model.Task.ProofPath)' 'last-run.txt'
"[`$(Get-Date -Format o)] executado por `$(whoami)" | Set-Content -Path `$proof -Encoding UTF8
"@
  Set-Content -Path $syncPath -Value $syncBody -Encoding UTF8
}
if (-not (Get-SmbShare -Name 'automacao' -ErrorAction SilentlyContinue)) {
  New-SmbShare -Name 'automacao' -Path $auto.Path -ChangeAccess $gTiAuto -ReadAccess $uTaskDa | Out-Null
}
Write-LabLog -Phase $phase 'Pasta automacao e sync.ps1 criados (Modify só para G_TI_AUTOMACAO).'

# --- Alvo final: dados pessoais inteiramente fictícios, legíveis só por Domain Admins ---
$pessoal = ($model.Shares | Where-Object Name -EQ $model.Goal.Share)
New-Folder $pessoal.Path
$domain = Get-ADDomain
$daSid = "$($domain.DomainSID.Value)-512"
$daSam = (Get-ADGroup -Identity $daSid).SamAccountName
$domainAdmins = Acct $daSam
Set-StrictNtfs -Path $pessoal.Path -Grants @(
  @{ Account = $domainAdmins; Rights = 'ReadAndExecute' }
) -IncludeAdministrators $false
$piiPath = Join-Path $pessoal.Path $model.Goal.File
$fictionalNames = @('Ana Exemplo', 'Bruno Modelo', 'Carla Ficticia', 'Diego Demonstracao',
  'Elena Amostra', 'Felipe Simulado', 'Gabi Exemplo', 'Hugo Modelo')
$rows = for ($i = 0; $i -lt $fictionalNames.Count; $i++) {
  [pscustomobject]@{
    matricula = ('FICT-{0:D3}' -f ($i + 1))
    nome = $fictionalNames[$i]
    data_nascimento = ('1990-01-{0:D2}' -f ($i + 1))
    email = ('pessoa{0:D2}@example.invalid' -f ($i + 1))
    telefone = ('+55 00 00000-{0:D4}' -f ($i + 1))
    documento = ('DOC-FICTICIO-{0:D4}' -f ($i + 1))
    codigo_lote = $model.Goal.EvidenceCode
  }
}
$rows | Export-Csv -LiteralPath $piiPath -NoTypeInformation -Encoding UTF8
Set-StrictNtfs -Path $piiPath -Grants @(
  @{ Account = $domainAdmins; Rights = 'ReadAndExecute' }
) -IncludeAdministrators $false
if (-not (Get-SmbShare -Name $pessoal.Name -ErrorAction SilentlyContinue)) {
  New-SmbShare -Name $pessoal.Name -Path $pessoal.Path -ReadAccess $domainAdmins | Out-Null
}
Write-LabLog -Phase $phase 'Pasta pessoal e CSV fictício criados (SMB/NTFS restritos a Domain Admins).'

Set-PhaseComplete $phase
Write-LabLog -Phase $phase 'Shares e ACLs no DC configurados.'
