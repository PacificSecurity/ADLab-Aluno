<# Remove o perfil de provisionamento do membro antes de entregar a VM. #>
$ErrorActionPreference = 'Stop'
$path = 'C:\LabProvision\member-profile.json'
if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
if (Test-Path -LiteralPath $path) { throw 'Perfil do membro ainda presente' }
Write-Output 'Perfil de provisionamento removido.'
