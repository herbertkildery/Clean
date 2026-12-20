# Clean

Ferramenta de limpeza de disco e manutenção para Windows 10 e 11. Executa direto do PowerShell, sem instalação, com simulação prévia e confirmação antes de qualquer ação de risco.

[![CI](https://github.com/herbertkildery/Clean/actions/workflows/ci.yml/badge.svg)](https://github.com/herbertkildery/Clean/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/herbertkildery/Clean)](https://github.com/herbertkildery/Clean/releases/latest)
[![Licença: MIT](https://img.shields.io/badge/licen%C3%A7a-MIT-blue.svg)](LICENSE)

## Uso

Abra o PowerShell e execute:

```powershell
irm https://github.com/herbertkildery/Clean/releases/latest/download/get.ps1 | iex
```

O Clean solicita privilégios de administrador automaticamente. Antes de executar, o script baixado é verificado por SHA-256.

Para passar parâmetros, use o formato abaixo:

```powershell
& ([scriptblock]::Create((irm https://github.com/herbertkildery/Clean/releases/latest/download/get.ps1))) -Mode Safe -DryRun
```

> Recomendação: execute a primeira vez com `-DryRun`. Ele simula toda a limpeza e informa quanto espaço seria liberado, sem alterar nada.

## Modos

| Modo | Conteúdo | Confirmações |
|---|---|---|
| `Safe` | Arquivos temporários, caches e dumps de erro. Remove apenas temporários com mais de 2 dias. | Nenhuma |
| `Standard` (padrão) | `Safe` + Lixeira, histórico de navegação, Docker, WSL, Windows.old e pontos de restauração antigos. | Uma por item |
| `Deep` | `Standard` + manutenção do sistema (DISM, SFC, WinSxS, Defender, logs, rede e outros). | Uma por item; ações irreversíveis exigem digitar `SIM` |

## O que é limpo

| Módulo | Descrição | Modo |
|---|---|---|
| `UserTemp` | Temporários e cache de internet de todos os usuários | Safe |
| `SystemTemp` | `Windows\Temp` | Safe |
| `BrowserCache` | Cache de Chrome, Edge, Brave, Vivaldi, Opera, Opera GX e Firefox (todos os perfis) | Safe |
| `CrashDumps` | Dumps de memória e relatórios de erro (WER) | Safe |
| `Thumbnails` | Cache de miniaturas e ícones | Safe |
| `WindowsUpdateCache` | Downloads do Windows Update já baixados | Safe |
| `DeliveryOptimization` | Cache de Otimização de Entrega | Safe |
| `DevCaches` | Caches de npm, pip e NuGet | Safe |
| `DnsCache` | Cache DNS | Safe |
| `RecycleBin` | Esvazia a Lixeira | Standard |
| `BrowserHistory` | Histórico de navegação (favoritos, senhas e cookies são preservados) | Standard |
| `Docker` | Imagens, containers parados e cache de build sem uso (volumes são preservados) | Standard |
| `Wsl` | Compacta os discos virtuais `.vhdx` do WSL e do Docker Desktop | Standard |
| `WindowsOld` | Remove `Windows.old` | Standard |
| `RestorePoints` | Pontos de restauração com mais de 30 dias | Standard |
| `Spooler` | Fila de impressão | Deep |
| `Hibernation` | Desativa a hibernação e remove `hiberfil.sys` | Deep |
| `Copilot` | Remove e desativa o Microsoft Copilot | Deep |
| `EventLogs` | Limpa os logs de eventos do Windows | Deep |
| `Prefetch` | Limpa o Prefetch | Deep |
| `Dism` | `DISM /RestoreHealth` | Deep |
| `Sfc` | `sfc /scannow` | Deep |
| `ComponentCleanup` | Limpeza do Component Store (WinSxS) | Deep |
| `WindowsUpdate` | Busca e instala atualizações | Deep |
| `Defender` | Atualiza definições e executa varredura completa | Deep |
| `NetworkReset` | Reseta Winsock e TCP/IP (exige reinicialização) | Deep |
| `BrowserPasswords` | Remove senhas salvas dos navegadores, com backup protegido. **Risco alto** | Deep |
| `ResetBase` | `WinSxS /ResetBase`, irreversível. **Risco alto** | Deep |

Execute `-List` para ver a lista completa na sua versão.

## Parâmetros

| Parâmetro | Descrição |
|---|---|
| `-Mode Safe\|Standard\|Deep` | Define o conjunto de módulos. Padrão: `Standard`. |
| `-DryRun` | Simula a execução. Nada é alterado. |
| `-Only <módulos>` | Executa somente os módulos informados, separados por vírgula. |
| `-Skip <módulos>` | Ignora os módulos informados. |
| `-Yes` | Aceita automaticamente as confirmações de risco médio. Não reinicia o computador. |
| `-CloseApps` | Fecha os navegadores abertos antes da limpeza. Sem isso, arquivos em uso são ignorados. |
| `-NoRestorePoint` | Não cria ponto de restauração. |
| `-Reboot` | Reinicia o computador ao final, sem perguntar. |
| `-List` | Lista os módulos disponíveis e sai. |
| `-LogDir <pasta>` | Pasta dos logs. Padrão: `%ProgramData%\Clean\logs`. |

## Exemplos

Os exemplos usam `$u` como atalho para o endereço do script:

```powershell
$u = 'https://github.com/herbertkildery/Clean/releases/latest/download/get.ps1'
```

```powershell
# Simular a limpeza padrão
& ([scriptblock]::Create((irm $u))) -DryRun

# Limpeza segura e automática (adequada para tarefa agendada)
& ([scriptblock]::Create((irm $u))) -Mode Safe -Yes

# Manutenção completa, sem a varredura do Defender
& ([scriptblock]::Create((irm $u))) -Mode Deep -Skip Defender

# Apenas Docker e WSL
& ([scriptblock]::Create((irm $u))) -Only Docker,Wsl

# Fechar os navegadores e limpar cache e histórico
& ([scriptblock]::Create((irm $u))) -Only BrowserCache,BrowserHistory -CloseApps
```

Para fixar uma versão específica, use o link da release correspondente:
`https://github.com/herbertkildery/Clean/releases/download/v4.0.2/get.ps1`

Para ler o código antes de executar:

```powershell
irm https://github.com/herbertkildery/Clean/releases/latest/download/Clean.ps1 -OutFile Clean.ps1
.\Clean.ps1 -DryRun
```

## Segurança

- **Dados do usuário:** favoritos, cookies, senhas e autopreenchimento não são removidos por padrão. A remoção de senhas é um módulo separado, exige digitar `SIM` e gera backup com acesso restrito.
- **Reversão:** um ponto de restauração é criado antes de ações de risco médio ou alto (o Windows permite um a cada 24 horas).
- **Escopo:** apenas caminhos conhecidos são tocados; links simbólicos e junctions não são seguidos.
- **Integridade:** o `get.ps1` de cada release contém o SHA-256 do `Clean.ps1` e interrompe a execução se não conferir.
- **Privacidade:** nenhuma telemetria. A única requisição de rede é o download inicial.

Mais detalhes em [SECURITY.md](SECURITY.md).

## Requisitos

- Windows 10 ou 11
- PowerShell 5.1 ou superior (incluso no Windows)
- Conta com permissões de administrador

## Perguntas frequentes

**Como desfazer uma limpeza?** Use o ponto de restauração criado no início da execução. Caches e temporários são recriados pelo Windows e pelos aplicativos.

**Onde ficam os logs?** Em `%ProgramData%\Clean\logs` (os 20 mais recentes são mantidos).

**Por que liberou pouco espaço?** Navegadores abertos mantêm arquivos em uso. Feche-os ou use `-CloseApps`.

**Aparece "FALHA DE INTEGRIDADE".** O arquivo baixado não corresponde ao publicado. Não execute; tente novamente em outra rede e compare com o `SHA256SUMS` da release.

**A execução de scripts está bloqueada.** Uma política de grupo (`MachinePolicy`) tem precedência sobre o `-ExecutionPolicy Bypass` usado pelo Clean. Procure o administrador de TI.

## Contribuição e licença

Veja [CONTRIBUTING.md](CONTRIBUTING.md) para desenvolvimento e publicação de versões. Distribuído sob a licença [MIT](LICENSE).
