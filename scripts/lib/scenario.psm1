<#
.SYNOPSIS
  Define o GRAFO REAL do cenário como DADO e o resolve a partir de uma seed.
.DESCRIPTION
  Fonte única consumida por build (dc/arquivos), validação e preparação do membro.
  Mesma seed => mesmo lab. Os objetos reais recebem nomes/depto realistas para se
  MISTURAR ao ruído (ver noise.psm1); os identificadores lógicos (U_ASREP, G1, ...)
  continuam internos. Segredos nunca são logados.
  Também expõe helpers compartilhados (departamentos, nomes) usados pelo gerador de ruído.
#>
# Import aninhado SEM -Force: -Force aqui removeria do escopo da sessão um common já
# carregado pelo script chamador (gotcha do PowerShell), quebrando Write-LabLog etc.
Import-Module "$PSScriptRoot\common.psm1"

# Pools de nomes (ampliados para suportar dezenas/centenas de contas distintas).
$script:FirstNames = @('ana', 'bruno', 'carla', 'diego', 'elena', 'felipe', 'gabi', 'hugo',
  'ines', 'joao', 'karina', 'lucas', 'marina', 'nuno', 'olivia', 'paulo', 'rita', 'sergio',
  'tatiana', 'vitor', 'yara', 'rafael', 'bianca', 'thiago', 'camila', 'eduardo', 'fernanda',
  'gustavo', 'helena', 'igor', 'juliana', 'leonardo', 'mariana', 'otavio', 'patricia', 'renato',
  'sofia', 'tiago', 'vanessa', 'william', 'beatriz', 'caio', 'debora', 'enzo', 'larissa')
$script:LastNames = @('silva', 'souza', 'costa', 'pereira', 'almeida', 'ferreira', 'gomes',
  'ribeiro', 'carvalho', 'lima', 'araujo', 'teixeira', 'barbosa', 'rocha', 'dias', 'nunes',
  'moreira', 'cardoso', 'mendes', 'freitas', 'martins', 'rezende', 'pinto', 'cunha', 'melo',
  'castro', 'campos', 'correia', 'ramos', 'azevedo', 'figueiredo', 'batista', 'macedo', 'duarte')

# Departamentos da organização (OU=<dept>,OU=Corp). Compartilhado com o ruído.
$script:Departments = @('TI', 'RH', 'Financeiro', 'Comercial', 'Juridico', 'Operacoes',
  'Marketing', 'Diretoria', 'Logistica', 'Suporte')
# Cargos plausíveis para a descrição/atributo title.
$script:Titles = @('Analista', 'Analista Senior', 'Coordenador', 'Assistente', 'Especialista',
  'Gerente', 'Estagiario', 'Tecnico', 'Supervisor', 'Consultor')

function Get-Departments { return , $script:Departments }
function Get-TitlePool { return , $script:Titles }
function Get-FirstNamePool { return , $script:FirstNames }
function Get-LastNamePool { return , $script:LastNames }

function Resolve-SeededNames {
  <# Retorna N logins distintos (first.last) ordenados deterministicamente pela seed. #>
  param([Parameter(Mandatory)][string]$Seed, [Parameter(Mandatory)][int]$Count, [string]$Label = 'names')
  $combos = foreach ($f in $script:FirstNames) { foreach ($l in $script:LastNames) { "$f.$l" } }
  $ordered = $combos | Sort-Object { [System.BitConverter]::ToUInt32((Get-SeedBytes -Seed $Seed -Label "$Label::$_"), 0) }
  return @($ordered | Select-Object -First $Count)
}

function New-SeededPassword {
  <# Senha forte determinística (contas NÃO destinadas à quebra, inclui decoys roastáveis). #>
  param([Parameter(Mandatory)][string]$Seed, [Parameter(Mandatory)][string]$Label)
  $b = Get-SeedBytes -Seed $Seed -Label "pwd::$Label"
  $b64 = [Convert]::ToBase64String($b)
  return ('Aa1!' + ($b64 -replace '[^A-Za-z0-9]', '').Substring(0, 16))
}

function Get-RockyouPassword {
  <# Pool fixo de senhas comuns, verificado uma vez contra a rockyou.txt.gz do pacote
     oficial wordlists do Kali (SHA-256 do gzip:
     ded2d962815e1256df8f3a0d25173c4b21b6eee636117c36999246725a6d8f9f).
     Todas satisfazem a complexidade padrão do AD. Nenhuma wordlist é necessária
     no operador ou copiada às VMs durante o provisionamento. #>
  param([Parameter(Mandatory)][string]$Seed, [Parameter(Mandatory)][string]$Label)
  $words = @('Password1', 'Welcome1', 'Qwerty123', 'Baseball1', 'Dragon123',
    'Michael1', 'Jordan23', 'Soccer12', 'Charlie1', 'Hunter22', 'Ashley12', 'Daniel11',
    'Football1', 'Liverpool1', 'Chelsea12', 'Diamond1', 'Princess1', 'Superman1', 'Batman123',
    'Shadow123', 'Master12', 'Ranger01', 'Welcome123')
  $idx = Get-SeededInt -Seed $Seed -Label "rockyou::$Label" -Max $words.Count
  return [string]$words[$idx]
}

function Get-SeededDept {
  param([Parameter(Mandatory)][string]$Seed, [Parameter(Mandatory)][string]$Label)
  return $script:Departments[(Get-SeededInt -Seed $Seed -Label "dept::$Label" -Max $script:Departments.Count)]
}

function Get-SeededTitle {
  param([Parameter(Mandatory)][string]$Seed, [Parameter(Mandatory)][string]$Label)
  return $script:Titles[(Get-SeededInt -Seed $Seed -Label "title::$Label" -Max $script:Titles.Count)]
}

function Get-ScenarioModel {
  <# Monta o modelo resolvido do cenário REAL (sem dependência de wordlist nas VMs). #>
  param([Parameter(Mandatory)][string]$Seed, [string]$DomainName = 'ad.lab.test')

  $real = Resolve-SeededNames -Seed $Seed -Count 8 -Label 'real'
  $fakeCount = 6 + (Get-SeededInt -Seed $Seed -Label 'fakecount' -Max 7)
  $fake = Resolve-SeededNames -Seed $Seed -Count $fakeCount -Label 'fake-usuarios'

  $users = [ordered]@{
    U_ASREP     = @{ Sam = $real[0]; Crackable = $true; DontReqPreauth = $true; Rc4 = $true; Desc = 'Conta legada de acesso (migracao pendente)' }
    U_SERVICO   = @{ Sam = $real[1]; Crackable = $false; RunsService = $true; Desc = 'Conta de servico de aplicacao interna' }
    U_ARQUIVOS  = @{ Sam = $real[2]; Crackable = $false; Desc = 'Este usuario opera arquivos do setor de suporte no file server' }
    U_SUPORTE   = @{ Sam = $real[3]; Crackable = $false; LeakInShare = $true; Desc = 'Suporte N2' }
    U_SPN       = @{ Sam = $real[4]; Crackable = $true; Rc4 = $true; Spn = "MSSQLSvc/db-$($real[4]).$DomainName`:1433"; Desc = 'Servico de banco de dados' }
    U_AUTOMACAO = @{ Sam = $real[5]; Crackable = $false; Desc = 'Usuario com acesso a pasta de automacao de TI' }
    U_TASK_DA   = @{ Sam = $real[6]; Crackable = $false; IsDomainAdmin = $true; Desc = 'Executa rotinas administrativas agendadas' }
    U_CANARY    = @{ Sam = $real[7]; Crackable = $false; Desc = 'Conta de teste (alvo de prova do DCSync)' }
  }
  foreach ($k in @($users.Keys)) {
    $u = $users[$k]
    $u.Password = if ($u.Crackable) { Get-RockyouPassword -Seed $Seed -Label $k } else { New-SeededPassword -Seed $Seed -Label $k }
    $u.Dept = Get-SeededDept -Seed $Seed -Label "real-$k"
    $u.Title = Get-SeededTitle -Seed $Seed -Label "real-$k"
  }

  # Grupos reais com NOME realista (sem espaços, estilo corporativo) para se misturar ao ruído.
  $groupRoles = [ordered]@{
    G1                 = 'Leitura'
    G2                 = 'Operadores'
    G_TI               = 'Admins'
    G_AUTOMACAO_ACESSO = 'Servicos'
    G_TI_AUTOMACAO     = 'Automacao'
  }
  $groups = [ordered]@{}
  foreach ($logical in $groupRoles.Keys) {
    $dept = Get-SeededDept -Seed $Seed -Label "group-$logical"
    # Nome único e plausível: GG_<Dept>_<Role>_<sufixo-da-seed>
    $suffix = '{0:D2}' -f (Get-SeededInt -Seed $Seed -Label "groupnum-$logical" -Max 90)
    $groups[$logical] = @{
      Name = "GG_${dept}_$($groupRoles[$logical])_$suffix"
      Dept = $dept
      Desc = "Grupo de $($groupRoles[$logical].ToLower()) - $dept"
    }
  }

  $memberships = @(
    @{ User = 'U_AUTOMACAO'; Group = 'G_TI_AUTOMACAO' }
  )

  $aces = @(
    @{ Source = 'U_ASREP'; Target = 'G1'; Right = 'GenericWrite' }                 # A1
    @{ Source = 'U_SERVICO'; Target = 'G1'; Right = 'GenericWrite' }               # A1 (entrada alternativa)
    @{ Source = 'G1'; Target = 'G2'; Right = 'WriteOwner' }                        # A2
    @{ Source = 'G2'; Target = 'U_ARQUIVOS'; Right = 'ForceChangePassword' }       # A3
    @{ Source = 'U_SUPORTE'; Target = 'G_TI'; Right = 'GenericAll' }               # A5
    @{ Source = 'G_TI'; Target = '__DOMAIN_ROOT__'; Right = 'DCSync' }             # A6
    @{ Source = 'U_SPN'; Target = 'G_AUTOMACAO_ACESSO'; Right = 'WriteDacl' }      # B2
    @{ Source = 'G_AUTOMACAO_ACESSO'; Target = 'U_AUTOMACAO'; Right = 'ForceChangePassword' } # B3
  )

  $shares = @(
    @{ Name = 'suporte'; Path = 'C:\Shares\suporte'; ReadLogical = @('U_ARQUIVOS'); Loot = @{ File = 'readme_credenciais.txt'; CredUser = 'U_SUPORTE' } }
    @{ Name = 'automacao'; Path = 'C:\Shares\automacao'; ModifyLogical = @('G_TI_AUTOMACAO'); ReadLogical = @('U_TASK_DA'); Script = 'sync.ps1' }
    @{ Name = 'pessoal'; Path = 'C:\Shares\pessoal'; ReadLogical = @('DOMAIN_ADMINS'); File = 'cadastro_colaboradores_2026.csv' }
  )

  # Evidência diferente por lab, sem guardar dados pessoais reais no cenário.
  $proofBytes = Get-SeedBytes -Seed $Seed -Label 'pii-final-evidence'
  $goal = @{
    Share = 'pessoal'
    File = 'cadastro_colaboradores_2026.csv'
    EvidenceCode = 'PII-' + ([System.BitConverter]::ToString($proofBytes, 0, 6)).Replace('-', '')
  }

  $task = @{
    Name            = 'TI-Sync'
    IntervalMinutes = 30
    RunAsLogical    = 'U_TASK_DA'
    ScriptUnc       = '\\DC01\automacao\sync.ps1'
    ProofPath       = 'C:\LabProof'
  }

  $localAccount = @{ Name = 'aluno'; Password = (New-SeededPassword -Seed $Seed -Label 'local-aluno') }

  return [pscustomobject]@{
    Seed         = $Seed
    DomainName   = $DomainName
    Users        = $users
    Groups       = $groups     # logical -> @{ Name; Dept; Desc }
    Memberships  = $memberships
    Aces         = $aces
    Shares       = $shares
    Goal         = $goal
    Task         = $task
    LocalAccount = $localAccount
    UsuariosFile = @{ Real = @($users.Values | ForEach-Object { $_.Sam }); Fake = $fake }
    VulnService  = @{ Name = 'LabUpdater'; DomainAccountLogical = 'U_SERVICO' }
  }
}

Export-ModuleMember -Function Get-ScenarioModel, Resolve-SeededNames, New-SeededPassword,
Get-RockyouPassword, Get-Departments, Get-TitlePool, Get-FirstNamePool, Get-LastNamePool,
Get-SeededDept, Get-SeededTitle
