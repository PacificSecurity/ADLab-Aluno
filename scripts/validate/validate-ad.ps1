<#
.SYNOPSIS  Validação de saúde do AD (não-mutante). Roda no DC. Emite JSON.
.NOTES     Usado pelo `lab.sh validate`. NÃO altera o cenário.
#>
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
Import-Module ActiveDirectory -ErrorAction SilentlyContinue
$results = New-Object System.Collections.Generic.List[object]
function Add-Check { param($Name, [bool]$Pass, $Detail = '') $results.Add([pscustomobject]@{ Name = $Name; Pass = $Pass; Detail = "$Detail" }) }

try { $d = Get-ADDomain; Add-Check 'dc-responde' $true $d.DNSRoot }
catch { Add-Check 'dc-responde' $false $_.Exception.Message }

try { $null = Resolve-DnsName -Name (Get-ADDomain).DNSRoot -ErrorAction Stop; Add-Check 'dns-resolve-dominio' $true }
catch { Add-Check 'dns-resolve-dominio' $false $_.Exception.Message }

try {
  $w = (w32tm /query /status) 2>&1 | Out-String
  Add-Check 'tempo-sincronizado' ($w -match 'Source' -and $w -notmatch 'not synchronized') $w.Trim().Split("`n")[0]
}
catch { Add-Check 'tempo-sincronizado' $false $_.Exception.Message }

foreach ($cn in @('WS01')) {
  try { $c = Get-ADComputer -Identity $cn -ErrorAction Stop; Add-Check "membro-$cn-ingressado" $true $c.DistinguishedName }
  catch { Add-Check "membro-$cn-ingressado" $false 'não encontrado no domínio' }
}

try {
  $kt = (klist 2>&1 | Out-String)
  Add-Check 'kerberos-tgt' ($kt -match 'krbtgt') 'cache de tickets'
}
catch { Add-Check 'kerberos-tgt' $false $_.Exception.Message }

$results | ConvertTo-Json -Depth 4
if (@($results | Where-Object { -not $_.Pass }).Count -eq 0) { Write-Output 'LAB_VALIDATION_OK:ad' }
