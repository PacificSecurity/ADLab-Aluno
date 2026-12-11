<#
.SYNOPSIS  Popula o AD com o grafo do cenário e grava o manifesto do cenário (privado).
.DESCRIPTION
  Consome Get-ScenarioModel (fonte única). Cria OU, grupos, usuários (senhas/descrições
  da seed), ajusta AS-REP/SPN/RC4, aplica TODAS as arestas (A1..A6, B2..B3) e concede a
  replicação (DCSync) a G_TI na raiz. Grava o manifesto com os segredos, que nunca são
  logados. Idempotente: reexecutar não duplica objetos nem troca a seed.
.PARAMETER Seed          Semente do lab.
.PARAMETER ManifestPath  Destino do manifesto (restrito a SYSTEM/Administrators).
#>
param(
  [Parameter(Mandatory)][string]$Seed,
  [string]$ManifestPath = 'C:\LabProvision\manifest\scenario.json'
)
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
Import-Module "$PSScriptRoot\..\lib\scenario.psm1" -Force
Import-Module "$PSScriptRoot\..\lib\ad-helpers.psm1" -Force
Import-Module ActiveDirectory
$phase = 'dc-scenario'
if (Test-PhaseComplete $phase) { Write-LabLog -Phase $phase 'Cenário já aplicado; nada a fazer.'; return }
$ErrorActionPreference = 'Stop'

$domain = Get-ADDomain
$domainDN = $domain.DistinguishedName
$model = Get-ScenarioModel -Seed $Seed -DomainName $domain.DNSRoot
Write-LabLog -Phase $phase "Aplicando cenário no domínio $($domain.DNSRoot)."

# --- Estrutura de OUs: OU=Corp + OUs por departamento (os reais se MISTURAM ao ruído) ---
function Ensure-OU([string]$name, [string]$parentDN) {
  $dn = "OU=$name,$parentDN"
  if (-not (Get-ADOrganizationalUnit -Filter "distinguishedName -eq '$dn'" -ErrorAction SilentlyContinue)) {
    New-ADOrganizationalUnit -Name $name -Path $parentDN -ProtectedFromAccidentalDeletion $false
  }
  return $dn
}
$corpDN = Ensure-OU 'Corp' $domainDN

# --- Grupos (nome realista, no OU do departamento) ---
foreach ($logical in $model.Groups.Keys) {
  $g = $model.Groups[$logical]
  $gou = Ensure-OU $g.Dept $corpDN
  if (-not (Get-ADGroup -Filter "Name -eq '$($g.Name)'" -ErrorAction SilentlyContinue)) {
    New-ADGroup -Name $g.Name -SamAccountName $g.Name -GroupScope Global -GroupCategory Security -Path $gou -Description $g.Desc
    Write-LabLog -Phase $phase "Grupo criado: $logical ($($g.Name))"
  }
}

# --- Usuários (no OU do departamento, com title/department/descrição) ---
foreach ($key in $model.Users.Keys) {
  $u = $model.Users[$key]
  $uou = Ensure-OU $u.Dept $corpDN
  if (-not (Get-ADUser -Filter "SamAccountName -eq '$($u.Sam)'" -ErrorAction SilentlyContinue)) {
    New-ADUser -Name $u.Sam -SamAccountName $u.Sam -Path $uou -Enabled $true `
      -AccountPassword (ConvertTo-SecureString $u.Password -AsPlainText -Force) `
      -Description $u.Desc -Department $u.Dept -Title $u.Title -PasswordNeverExpires $true
    Write-LabLog -Phase $phase "Usuário criado: $key"
  }
  if ($u.DontReqPreauth) { Set-DisabledPreauth -SamAccountName $u.Sam -Enabled $true }
  if ($u.Rc4) { Set-Rc4Only -SamAccountName $u.Sam }
  if ($u.Spn) { Set-ADUser -Identity $u.Sam -ServicePrincipalNames @{ Replace = $u.Spn } }
  if ($u.IsDomainAdmin) { Add-ADGroupMember -Identity 'Domain Admins' -Members $u.Sam -ErrorAction SilentlyContinue }
}

# --- Pertencimentos iniciais (resolve o nome realista do grupo) ---
foreach ($m in $model.Memberships) {
  Add-ADGroupMember -Identity $model.Groups[$m.Group].Name -Members $model.Users[$m.User].Sam -ErrorAction SilentlyContinue
}

# --- Resolver DN/SID por identificador lógico ---
function Resolve-DN([string]$logical) {
  if ($logical -eq '__DOMAIN_ROOT__') { return $domainDN }
  if ($model.Users.Contains($logical)) { return (Get-ADUser -Identity $model.Users[$logical].Sam).DistinguishedName }
  return (Get-ADGroup -Identity $model.Groups[$logical].Name).DistinguishedName
}
function Resolve-SID([string]$logical) {
  if ($model.Users.Contains($logical)) { return (Get-PrincipalSid -SamAccountName $model.Users[$logical].Sam) }
  return (Get-PrincipalSid -SamAccountName $model.Groups[$logical].Name)   # grupo (nome realista)
}

# --- Arestas do grafo ---
foreach ($e in $model.Aces) {
  $sid = Resolve-SID $e.Source
  $tdn = Resolve-DN $e.Target
  $changed = Grant-GraphEdge -Sid $sid -TargetDN $tdn -Right $e.Right
  Write-LabLog -Phase $phase ("Aresta {0} --{1}--> {2} [{3}]" -f $e.Source, $e.Right, $e.Target, ($(if ($changed) { 'aplicada' } else { 'já existia' })))
}

# --- Manifesto do cenário: contém segredos; não registrar o conteúdo em logs ---
$manifest = [ordered]@{
  seed           = $Seed
  domain         = $domain.DNSRoot
  generatedAtUtc = (Get-Date -Format o)
  localAccount   = $model.LocalAccount
  users          = @{}
  groups         = $model.Groups
  edges          = $model.Aces
  canary         = @{ logical = 'U_CANARY'; sam = $model.Users['U_CANARY'].Sam }
  task           = $model.Task
}
foreach ($key in $model.Users.Keys) {
  $u = $model.Users[$key]
  $manifest.users[$key] = @{ sam = $u.Sam; password = $u.Password; crackable = [bool]$u.Crackable; spn = $u.Spn; dontReqPreauth = [bool]$u.DontReqPreauth }
}
$dir = Split-Path $ManifestPath -Parent
if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
$manifest | ConvertTo-Json -Depth 6 | Set-Content -Path $ManifestPath -Encoding UTF8
# Restringe o manifesto a SYSTEM/Administrators (fora do alcance do aluno).
icacls $ManifestPath /inheritance:r /grant:r 'SYSTEM:F' 'Administrators:F' | Out-Null
Write-LabLog -Phase $phase "Manifesto gravado em $ManifestPath (acesso restrito; conteúdo não logado)."

Set-PhaseComplete $phase
Write-LabLog -Phase $phase 'Grafo do cenário aplicado.'
