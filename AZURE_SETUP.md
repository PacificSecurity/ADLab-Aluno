# Preparação da Azure

## 1. Ferramentas e assinatura

Instale Azure CLI, Terraform 1.5 ou superior, PowerShell 7 (`pwsh`), Python 3.10 ou superior, `zip`, `curl` e `iconv`. Use um terminal Bash em macOS ou Linux. Os comandos de instalação variam por sistema; use as páginas oficiais do [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli), [Terraform](https://developer.hashicorp.com/terraform/install) e [PowerShell](https://learn.microsoft.com/powershell/scripting/install/installing-powershell).

```bash
az login
az account list -o table
az account set --subscription "ID-DA-SUA-ASSINATURA"
az account show --query '{id:id,name:name,tenantId:tenantId}' -o json
./lab.sh init
./lab.sh config
```

O `init` cria `private/config.env` e `private/secrets.env`. Edite **somente** `private/config.env` para região e tamanhos. O script usa a assinatura gravada nesse arquivo e recusa executar se a assinatura ativa do `az` for diferente.

## 2. Escolha região e tamanho

Os padrões são `centralus`, `Standard_B2s_v2` para DC01 e `Standard_B2ls_v2` para WS01. É possível trocar para tamanhos equivalentes, inclusive da série D, editando `DC_SIZE` e `MEMBER_SIZE`. Não use menos memória para o DC sem testar o AD. Confirme a disponibilidade da SKU e as **duas cotas**, família de VM e total regional:

```bash
REGION=centralus
az vm list-skus --location "$REGION" --resource-type virtualMachines --size Standard_B2s_v2 --all -o table
az vm list-skus --location "$REGION" --resource-type virtualMachines --size Standard_B2ls_v2 --all -o table
az vm list-usage --location "$REGION" -o table
```

Na saída de `list-skus`, confira a linha **exata** da SKU escolhida e a coluna `Restrictions`. `None` indica que aquela consulta não mostrou restrições de SKU; a cota e a capacidade ainda podem impedir a criação. Se faltar cota, peça aumento no portal Azure em **Quotas > Compute** ou escolha outra região/tamanho. Cada VM padrão usa dois vCPUs, então o conjunto precisa de quatro vCPUs regionais e da família correspondente. Veja [cotas de VMs](https://learn.microsoft.com/azure/virtual-machines/quotas) e [pedidos por família](https://learn.microsoft.com/azure/quotas/per-vm-quota-requests).

`OS_DISK_SKU` aceita `StandardSSD_LRS` (padrão) ou `Standard_LRS` (HDD, geralmente menor preço e menor desempenho). O IP público do WS01 é Standard/static e é mantido enquanto o lab existir. A região e o tamanho só mudam em um lab já criado após `./lab.sh reset`, que apaga o progresso.

## 3. Permissões mínimas

Para o pacote como está, a identidade usada pelo Azure CLI e Terraform precisa de **Contributor no resource group exclusivo do lab**. Esse papel cobre VMs, rede, IP público, Storage, comandos nas VMs e obtenção da chave da conta de staging. Não precisa de Owner, User Access Administrator nem de Storage Blob Data Contributor para executar o lab. O Terraform usa estado **local**, portanto não há Storage de tfstate nem Bastion para preparar.

Se você tiver Contributor na assinatura, `./lab.sh create` pode criar o resource group automaticamente. Para limitar a identidade ao resource group, um administrador da assinatura precisa criá-lo e atribuir Contributor **antes** do `create`. Depois do `init`, leia `RESOURCE_GROUP` em `private/config.env` e execute, com a conta que administra a assinatura:

```bash
source private/config.env
az group create --name "$RESOURCE_GROUP" --location "$REGION"
```

Os provedores `Microsoft.Compute`, `Microsoft.Network`, `Microsoft.Storage` e `Microsoft.Resources` devem estar registrados na assinatura. Registrar provedores é uma ação no escopo da assinatura; faça isso com uma identidade que tenha essa permissão, **não** com o SP limitado ao resource group:

```bash
for provider in Microsoft.Compute Microsoft.Network Microsoft.Storage Microsoft.Resources; do
  az provider register --namespace "$provider" --wait
  az provider show --namespace "$provider" --query '{name:namespace,state:registrationState}' -o table
done
```

O provider Terraform foi configurado para não tentar registrar provedores automaticamente, permitindo usar Contributor apenas no resource group. Veja [registro de provedores](https://learn.microsoft.com/azure/azure-resource-manager/troubleshooting/error-register-resource-provider) e a [configuração do AzureRM](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs).

### Opção A: usar sua própria conta

Depois de receber Contributor no resource group, `az login`, selecione a assinatura e rode `./lab.sh create`. A conta não precisa ser administradora da assinatura se o resource group e os provedores já estiverem prontos.

### Opção B: usar um service principal

Execute esta parte com uma conta autorizada a criar aplicativos e atribuir papéis no resource group. O comando devolve **client secret value**; guarde-o em local privado, não em Git. O administrador pode usar:

```bash
source private/config.env
SCOPE="/subscriptions/$SUBSCRIPTION_ID/resourceGroups/$RESOURCE_GROUP"
umask 077
az ad sp create-for-rbac --name "sp-$RESOURCE_GROUP" --role Contributor --scopes "$SCOPE" > private/sp.json
python3 - <<'PY'
import json
d=json.load(open('private/sp.json'))
print('Client ID:', d['appId'])
print('Tenant ID:', d['tenant'])
print('O segredo foi salvo apenas em private/sp.json')
PY
```

Em seguida, entre com o SP. Substitua os três valores pelo `appId`, `tenant` e **`password`** de `private/sp.json`; use o valor do segredo, não o ID do segredo:

```bash
az login --service-principal --username "CLIENT_ID" --password "CLIENT_SECRET_VALUE" --tenant "TENANT_ID"
az account set --subscription "ID-DA-SUA-ASSINATURA"
az account show --query '{id:id,user:user.name}' -o json
./lab.sh create
```

Se o Terraform não conseguir autenticar usando a sessão do Azure CLI no seu ambiente, exporte `ARM_TENANT_ID`, `ARM_CLIENT_ID` e `ARM_CLIENT_SECRET` no seu terminal, com os mesmos valores do SP. Não os escreva em `config.env` ou no repositório. O script exporta `ARM_SUBSCRIPTION_ID` a partir da configuração. Consulte [criação de SP e RBAC](https://learn.microsoft.com/cli/azure/ad/sp).

## 4. Acesso, operação e remoção

`./lab.sh create` faz o plano Terraform, cria os recursos e provisiona as duas VMs. A configuração de AD usa Azure Run Command e scripts temporários em um Storage privado. Se a criação falhar, **não apague `private/`**: corrija a causa e rode `./lab.sh create` para retomar; se as VMs já existirem e só o provisionamento falhou, use `./lab.sh configure`. `./lab.sh validate` verifica o estado técnico do cenário.

No fim do `create`, o script pode mostrar o IPv4 público detectado em `https://ifconfig.me/ip`. Confirme apenas se for o endereço pelo qual o seu RDP sairá (VPN pode alterá-lo). Para liberar outro IPv4, use `./lab.sh access add SEU_IP`. A regra é limitada a TCP/3389 e ao IP privado do WS01. O acesso direto por RDP expõe um serviço na Internet para os IPs autorizados; mantenha o sistema e suas credenciais protegidos. Veja [conexão RDP](https://learn.microsoft.com/azure/virtual-machines/windows/connect-rdp) e [NSG por IP de origem](https://learn.microsoft.com/troubleshoot/azure/virtual-machines/troubleshoot-rdp-nsg-problem).

```bash
./lab.sh access list
./lab.sh info
./lab.sh stop
./lab.sh start
./lab.sh validate
./lab.sh destroy
```

`destroy` remove apenas recursos registrados no estado Terraform; não apaga um resource group que já existia nem apaga `private/`. Para confirmar que o grupo ficou vazio: `az resource list -g "$(source private/config.env; printf %s "$RESOURCE_GROUP")" -o table`. Se quiser remover o grupo, faça isso separadamente depois de conferir que não há outros recursos nele.
