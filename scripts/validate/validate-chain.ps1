<#
.SYNOPSIS  Validação NÃO-MUTANTE das arestas do grafo vs. modelo/manifesto. Roda no DC.
.DESCRIPTION
  Para cada aresta do cenário (mesmo Get-ScenarioModel/seed), confere por LEITURA de DACL
  que o direito existe; verifica flags (AS-REP, SPN, RC4), a conta canário e a tarefa.
  Checagens de ACL de SHARE/NTFS ficam na validação de arquivos executada no DC.
  NÃO abusa de nada. Emite JSON por verificação.
#>
param([Parameter(Mandatory)][string]$Seed, [string]$ManifestPath = 'C:\LabProvision\manifest\scenario.json')
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
Import-Module "$PSScriptRoot\..\lib\scenario.psm1" -Force
Import-Module "$PSScriptRoot\..\lib\ad-helpers.psm1" -Force
Import-Module ActiveDirectory
$ErrorActionPreference = 'Stop'

$results = New-Object System.Collections.Generic.List[object]
function Add-Check { param($Name, [bool]$Pass, $Detail = '') $results.Add([pscustomobject]@{ Name = $Name; Pass = $Pass; Detail = "$Detail" }) }

$domain = Get-ADDomain
$domainDN = $domain.DistinguishedName
$model = Get-ScenarioModel -Seed $Seed -DomainName $domain.DNSRoot

function Resolve-DN([string]$logical) {
  if ($logical -eq '__DOMAIN_ROOT__') { return $domainDN }
  if ($model.Users.Contains($logical)) { return (Get-ADUser -Identity $model.Users[$logical].Sam).DistinguishedName }
  return (Get-ADGroup -Identity $model.Groups[$logical].Name).DistinguishedName
}
function Resolve-SID([string]$logical) {
  if ($model.Users.Contains($logical)) { return (Get-PrincipalSid -SamAccountName $model.Users[$logical].Sam) }
  return (Get-PrincipalSid -SamAccountName $model.Groups[$logical].Name)
}

# --- Arestas ---
foreach ($e in $model.Aces) {
  try {
    $ok = Test-GraphEdge -Sid (Resolve-SID $e.Source) -TargetDN (Resolve-DN $e.Target) -Right $e.Right
    Add-Check ("aresta:{0}-{1}->{2}" -f $e.Source, $e.Right, $e.Target) $ok
  }
  catch { Add-Check ("aresta:{0}-{1}->{2}" -f $e.Source, $e.Right, $e.Target) $false $_.Exception.Message }
}

# --- Flags das entradas ---
$asrep = Get-ADUser -Identity $model.Users['U_ASREP'].Sam -Properties userAccountControl, 'msDS-SupportedEncryptionTypes'
Add-Check 'asrep:dont-req-preauth' ([bool]($asrep.userAccountControl -band 0x400000))
Add-Check 'asrep:rc4' ([bool](($asrep.'msDS-SupportedEncryptionTypes') -band 4))

$spn = Get-ADUser -Identity $model.Users['U_SPN'].Sam -Properties servicePrincipalName, 'msDS-SupportedEncryptionTypes'
Add-Check 'spn:presente' ([bool]$spn.servicePrincipalName)
Add-Check 'spn:rc4' ([bool](($spn.'msDS-SupportedEncryptionTypes') -band 4))
foreach ($logical in @('U_ARQUIVOS', 'U_AUTOMACAO')) {
  $actual = (Get-ADUser -Identity $model.Users[$logical].Sam -Properties Description).Description
  Add-Check "descricao:$logical" ($actual -eq $model.Users[$logical].Desc)
}

# --- Anti-atalho: U_ASREP NÃO deve ter GenericWrite em G2 (só em G1) ---
try {
  $leak = Test-GraphEdge -Sid (Resolve-SID 'U_ASREP') -TargetDN (Resolve-DN 'G2') -Right 'GenericWrite'
  Add-Check 'anti-atalho:asrep-sem-direito-em-G2' (-not $leak)
}
catch { Add-Check 'anti-atalho:asrep-sem-direito-em-G2' $false $_.Exception.Message }

# --- Conta canário e tarefa ---
Add-Check 'canary:existe' ([bool](Get-ADUser -Filter "SamAccountName -eq '$($model.Users['U_CANARY'].Sam)'"))
Add-Check 'tarefa:registrada' ([bool](Get-ScheduledTask -TaskName $model.Task.Name -ErrorAction SilentlyContinue))

# --- Manifesto presente (segredos fora do repo) ---
Add-Check 'manifesto:presente' (Test-Path $ManifestPath)

$results | ConvertTo-Json -Depth 4
if (@($results | Where-Object { -not $_.Pass }).Count -eq 0) { Write-Output 'LAB_VALIDATION_OK:chain' }
