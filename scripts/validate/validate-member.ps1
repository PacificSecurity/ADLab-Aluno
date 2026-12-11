<# Verifica as duas entradas e a ausência de gabarito no membro. #>
$ErrorActionPreference = 'Stop'
$results = [System.Collections.Generic.List[object]]::new()
function Add-Check([string]$Name, [bool]$Pass) {
  $results.Add([pscustomobject]@{ Name = $Name; Pass = $Pass })
}
$student = Get-LocalUser -Name 'aluno' -ErrorAction SilentlyContinue
Add-Check 'aluno-local-habilitado' ([bool]($student -and $student.Enabled))
$rdpGroup = Get-LocalGroupMember -Group 'Remote Desktop Users' -ErrorAction SilentlyContinue
Add-Check 'aluno-pode-rdp' ([bool]($student -and ($rdpGroup | Where-Object { $_.SID.Value -eq $student.SID.Value })))
Add-Check 'rdp-habilitado' ([bool]((Get-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections).fDenyTSConnections -eq 0 -and (Get-Service TermService).Status -eq 'Running'))
$svc = Get-CimInstance Win32_Service -Filter "Name='LabAgent'"
Add-Check 'servico-dominio-rodando' ([bool]($svc -and $svc.State -eq 'Running' -and $svc.StartName -match '\\'))
$updater = Get-Service -Name LabUpdater -ErrorAction SilentlyContinue
Add-Check 'servico-vulneravel-presente' ([bool]$updater)
if ($updater) {
  $sddl = (sc.exe sdshow LabUpdater) -join ''
  $sid = (New-Object System.Security.Principal.NTAccount($env:COMPUTERNAME, 'aluno')).Translate([System.Security.Principal.SecurityIdentifier]).Value
  Add-Check 'servico-vulneravel-change-config' ($sddl -match [regex]::Escape("CCDCLCSWRPWPDTLOCRRC;;;$sid"))
}
Add-Check 'arquivo-usuarios' (Test-Path -LiteralPath 'C:\Users\Public\Desktop\usuarios.txt')
Add-Check 'perfil-provisionamento-removido' (-not (Test-Path -LiteralPath 'C:\LabProvision\member-profile.json'))
Add-Check 'scripts-implantacao-removidos' (-not (Test-Path -LiteralPath 'C:\LabProvision\scripts'))
Add-Check 'logs-implantacao-removidos' (-not (Test-Path -LiteralPath 'C:\LabProvision\logs'))
Add-Check 'modelo-ad-ausente' (-not (Test-Path -LiteralPath 'C:\LabProvision\scripts\lib\scenario.psm1'))
Add-Check 'gabarito-ausente' (-not (Test-Path -LiteralPath 'C:\LabProvision\scripts\validate\e2e-walk.ps1'))
Add-Check 'rockyou-ausente' (-not [bool](Get-ChildItem -Path 'C:\Tools' -Recurse -File -Filter '*rockyou*' -ErrorAction SilentlyContinue))
$results | ConvertTo-Json -Depth 4
if (@($results | Where-Object { -not $_.Pass }).Count -eq 0) { Write-Output 'LAB_VALIDATION_OK:member' }
