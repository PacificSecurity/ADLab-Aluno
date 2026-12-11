param(
  [Parameter(Mandatory)][string]$Seed,
  [Parameter(Mandatory)][string]$OutputPath
)
$ErrorActionPreference = 'Stop'
Import-Module "$PSScriptRoot\..\scripts\lib\common.psm1" -Force
Import-Module "$PSScriptRoot\..\scripts\lib\scenario.psm1" -Force
$model = Get-ScenarioModel -Seed $Seed

$names = @($model.UsuariosFile.Real + $model.UsuariosFile.Fake) |
  Sort-Object { [System.BitConverter]::ToUInt32((Get-SeedBytes -Seed $Seed -Label "usuarios::$_"), 0) }
$profile = [ordered]@{
  localAccount = $model.LocalAccount
  usuariosFile = @($names)
  service = @{ sam = $model.Users['U_SERVICO'].Sam; password = $model.Users['U_SERVICO'].Password }
}
$profile | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $OutputPath -Encoding UTF8
Write-Output 'Perfil mínimo do membro preparado com senhas do pool verificado.'
