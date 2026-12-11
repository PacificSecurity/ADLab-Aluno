# Como subir o laboratório

Este guia mostra como criar, usar e remover o laboratório na **sua assinatura
Azure**. Antes de começar, confira ferramentas, cotas e permissões em
[AZURE_SETUP.md](AZURE_SETUP.md).

O lab cria duas VMs Windows Server 2022 na mesma rede: `DC01` (AD e servidor de arquivos,
sem IP público) e `WS01` (ponto inicial, com IP público e a conta local
`WS01\aluno`). O acesso RDP ao `WS01` só é liberado para os IPv4 públicos que
você adicionar. Não há Bastion nem portal web. Os objetos, nomes e senhas do
cenário são derivados de uma seed aleatória criada no `init`; cada lab é um
cenário novo e isolado.

## Começo rápido

1. Instale as ferramentas e prepare a assinatura e as permissões conforme
   [AZURE_SETUP.md](AZURE_SETUP.md).
2. Autentique o Azure CLI e selecione a assinatura:
   ```bash
   az login
   az account set --subscription "ID-DA-SUA-ASSINATURA"
   ```
3. Execute `./lab.sh init`. Edite **somente** `private/config.env` para escolher
   `REGION`, `DC_SIZE`, `MEMBER_SIZE` e o disco.
4. Execute `./lab.sh config` para conferir o destino e `./lab.sh create` para
   criar e configurar o lab. Pode demorar bastante. Ao final, confirme o IP
   externo detectado para liberar o RDP.
5. Use `./lab.sh info` para ver IP, usuário e senha local. Conecte por RDP usando
   `WS01\aluno`.
6. Durante uma pausa, execute `./lab.sh stop`. Ao terminar a atividade, execute
   `./lab.sh destroy` para remover os recursos. Confirme depois no portal Azure.

## Pré-requisitos (resumo)

Detalhes e comandos em [AZURE_SETUP.md](AZURE_SETUP.md):

- **Ferramentas:** Azure CLI, Terraform 1.5+, PowerShell 7 (`pwsh`), Python 3.10+,
  `zip`, `curl` e `iconv`, em um terminal Bash (macOS ou Linux).
- **Assinatura Azure** com cota para duas VMs (quatro vCPUs na família escolhida).
- **Permissão:** Contributor no resource group exclusivo do lab (estado do
  Terraform é local; não precisa de Owner nem de Storage de tfstate).
- Provedores `Microsoft.Compute`, `Microsoft.Network`, `Microsoft.Storage` e
  `Microsoft.Resources` registrados na assinatura.

## Operação e acesso

`./lab.sh create` faz o plano Terraform, cria os recursos e provisiona as duas VMs
via Azure Run Command. Se a criação falhar, **não apague `private/`**: corrija a
causa e rode `./lab.sh create` de novo para retomar; se as VMs já existirem e só o
provisionamento falhou, use `./lab.sh configure`. `./lab.sh validate` verifica o
estado técnico do cenário.

O RDP ao `WS01` é liberado só para os IPv4 que você autorizar (TCP/3389). No fim do
`create`, o script pode mostrar o IPv4 detectado em `https://ifconfig.me/ip`;
confirme apenas se for o endereço pelo qual o seu RDP vai sair (VPN pode alterá-lo).
Para liberar outro, use `./lab.sh access add SEU_IP`. Seu IP pode mudar ao trocar
de rede ou VPN. Adicione o novo e remova o antigo. O script recusa faixas,
endereços privados e `0.0.0.0/0`. O `DC01` não recebe IP público.

```bash
./lab.sh access add            # detecta e libera seu IP atual
./lab.sh access list
./lab.sh info
./lab.sh stop
./lab.sh start
./lab.sh validate
./lab.sh destroy
```

## Comandos

| Comando | Efeito |
| --- | --- |
| `./lab.sh init` | Gera configuração, seed e segredos locais, uma vez. |
| `./lab.sh config` | Mostra assinatura, região, VMs, disco e rede configurados. |
| `./lab.sh create` | Cria duas VMs, rede, IP e Storage temporário; configura o AD e valida o cenário. Pode demorar bastante. |
| `./lab.sh validate` | Verifica o AD, os caminhos do cenário, os compartilhamentos e o WS01. As VMs precisam estar ligadas. |
| `./lab.sh stop` | Desaloca as duas VMs. |
| `./lab.sh start` | Liga DC01, espera o AD ficar saudável e depois liga WS01. |
| `./lab.sh reset` | Destrói e recria o laboratório, perdendo o progresso. Mantém a seed. Aplica mudanças de região ou tamanho feitas em `private/config.env`. |
| `./lab.sh destroy` | Destrói os recursos do laboratório após confirmação. |
| `./lab.sh info` | Mostra IP público e credencial inicial. Não compartilhe a saída. |
| `./lab.sh access add` | Consulta `ifconfig.me` por HTTPS, mostra seu IPv4 público e pede confirmação antes de liberar `/32` para RDP. |
| `./lab.sh access add 203.0.113.10` | Libera outro IPv4 público específico. Use o IP real; o exemplo é apenas ilustrativo. |
| `./lab.sh access remove 203.0.113.10` | Remove um IPv4 da regra. Ao remover o último, a regra é apagada. |
| `./lab.sh access list` | Lista os IPv4 autorizados. |

## Custo e arquivos privados

Azure cobra pelas VMs ligadas e também pode cobrar discos, armazenamento e IP público
enquanto o lab estiver parado. `stop` desaloca as VMs; `destroy` remove os
recursos gerenciados pelo Terraform. O resource group vazio e os arquivos locais
privados permanecem para sua conferência. **Consulte a calculadora da Azure para
sua região e tamanhos antes de criar**, e faça um ciclo completo de `create` e
`destroy` em uma assinatura de teste. Confira depois os recursos e a cobrança.

`private/` contém a seed, as senhas, o perfil do WS01 e o **estado local do
Terraform com credenciais administrativas das VMs**. Guarde um backup protegido
se precisar retomar o lab. **Nunca publique ou envie esse diretório.** O
`.gitignore` o ignora, mas não protege cópias feitas manualmente.

## O que você precisa providenciar

O lab **não** inclui ferramentas ofensivas nem wordlist, e as VMs não recebem
`rockyou`, ferramentas de análise ou gabarito. Para resolver o exercício, você traz:

- Suas ferramentas de enumeração e ataque de AD (coleta de ACLs/sessões, extração
  de credenciais, roasting, DCSync etc.).
- Uma wordlist para a quebra offline dos hashes (por exemplo, `rockyou`).

A lista de ferramentas usada na solução de referência está no
[WRITEUP.md](WRITEUP.md).

## Montagem local (opcional)

O fluxo automatizado é para Azure. Os scripts em `scripts/` são PowerShell e podem
servir de base para VMs locais, mas a montagem local exige criar manualmente rede,
imagens, ingressar o WS01 no domínio e adaptar a entrega de scripts; veja
[LOCAL.md](LOCAL.md). Não execute `terraform apply` fora do `lab.sh`, pois a regra
de acesso RDP é gerenciada separadamente por `access.py`.
