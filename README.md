<div align="center">

# 🧹 Clean

**Limpeza de disco e manutenção para Windows 10 e 11 — direto do PowerShell, sem instalar nada.**

[![CI](https://github.com/herbertkildery/Clean/actions/workflows/ci.yml/badge.svg)](https://github.com/herbertkildery/Clean/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/herbertkildery/Clean?color=2ea44f)](https://github.com/herbertkildery/Clean/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/herbertkildery/Clean/total?color=blue)](https://github.com/herbertkildery/Clean/releases)
[![Windows 10/11](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D6?logo=windows&logoColor=white)](#requisitos)
[![PowerShell 5.1+](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?logo=powershell&logoColor=white)](#requisitos)
[![Licença: MIT](https://img.shields.io/badge/licen%C3%A7a-MIT-blue.svg)](LICENSE)

</div>

> [!TIP]
> **Primeira vez?** Execute com `-DryRun`: o Clean simula toda a limpeza e informa quanto espaço seria liberado, sem alterar nada.

## ⚡ Uso rápido

Abra o PowerShell e execute:

```powershell
irm https://github.com/herbertkildery/Clean/releases/latest/download/get.ps1 | iex
```

O Clean solicita privilégios de administrador automaticamente. Antes de executar, o script baixado é verificado por **SHA-256** — se não conferir com o publicado, nada roda.

Para passar parâmetros:

```powershell
& ([scriptblock]::Create((irm https://github.com/herbertkildery/Clean/releases/latest/download/get.ps1))) -Mode Safe -DryRun
```

## 🎚️ Modos

| Modo | Conteúdo | Confirmações |
|:---|:---|:---|
| 🟢 **`Safe`** | Arquivos temporários, caches e dumps de erro. Remove apenas temporários com mais de 2 dias. | Nenhuma |
| 🟡 **`Standard`** *(padrão)* | `Safe` + Lixeira, histórico de navegação, Docker, WSL, Windows.old e pontos de restauração antigos. | Uma por item |
| 🔴 **`Deep`** | `Standard` + manutenção do sistema (DISM, SFC, WinSxS, Defender, logs, rede e outros). | Uma por item; ações irreversíveis exigem digitar `SIM` |

## 🗂️ O que é limpo

<details>
<summary><b>🟢 Safe — 9 módulos</b></summary>

| Módulo | Descrição |
|:---|:---|
| `UserTemp` | Temporários e cache de internet de todos os usuários |
| `SystemTemp` | `Windows\Temp` |
| `BrowserCache` | Cache de Chrome, Edge, Brave, Vivaldi, Opera, Opera GX e Firefox (todos os perfis) |
| `CrashDumps` | Dumps de memória e relatórios de erro (WER) |
| `Thumbnails` | Cache de miniaturas e ícones |
| `WindowsUpdateCache` | Downloads do Windows Update já baixados |
| `DeliveryOptimization` | Cache de Otimização de Entrega |
| `DevCaches` | Caches de npm, pip e NuGet |
| `DnsCache` | Cache DNS |

</details>

<details>
<summary><b>🟡 Standard — 6 módulos</b></summary>

| Módulo | Descrição |
|:---|:---|
| `RecycleBin` | Esvazia a Lixeira |
| `BrowserHistory` | Histórico de navegação (favoritos, senhas e cookies são preservados) |
| `Docker` | Imagens, containers parados e cache de build sem uso (volumes são preservados) |
| `Wsl` | Compacta os discos virtuais `.vhdx` do WSL e do Docker Desktop |
| `WindowsOld` | Remove `Windows.old` |
| `RestorePoints` | Pontos de restauração com mais de 30 dias |

</details>

<details>
<summary><b>🔴 Deep — 13 módulos</b></summary>

| Módulo | Descrição |
|:---|:---|
| `Spooler` | Fila de impressão |
| `Hibernation` | Desativa a hibernação e remove `hiberfil.sys` |
| `Copilot` | Remove e desativa o Microsoft Copilot |
| `EventLogs` | Limpa os logs de eventos do Windows |
| `Prefetch` | Limpa o Prefetch |
| `Dism` | `DISM /RestoreHealth` |
| `Sfc` | `sfc /scannow` |
| `ComponentCleanup` | Limpeza do Component Store (WinSxS) |
| `WindowsUpdate` | Busca e instala atualizações |
| `Defender` | Atualiza definições e executa varredura completa |
| `NetworkReset` | Reseta Winsock e TCP/IP (exige reinicialização) |
| `BrowserPasswords` | Remove senhas salvas dos navegadores, com backup protegido. **Risco alto** |
| `ResetBase` | `WinSxS /ResetBase`, irreversível. **Risco alto** |

</details>

Execute `-List` para ver a lista completa na sua versão.

## 🎛️ Parâmetros

| Parâmetro | Descrição |
|:---|:---|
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

## 💡 Exemplos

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

## 🔒 Segurança

| | |
|:---|:---|
| 👤 **Dados do usuário** | Favoritos, cookies, senhas e autopreenchimento não são removidos por padrão. A remoção de senhas é um módulo separado, exige digitar `SIM` e gera backup com acesso restrito. |
| ↩️ **Reversão** | Um ponto de restauração é criado antes de ações de risco médio ou alto (o Windows permite um a cada 24 horas). |
| 🎯 **Escopo** | Apenas caminhos conhecidos são tocados; links simbólicos e junctions não são seguidos. |
| ✅ **Integridade** | O `get.ps1` de cada release contém o SHA-256 do `Clean.ps1` e interrompe a execução se não conferir. |
| 🕵️ **Privacidade** | Nenhuma telemetria. A única requisição de rede é o download inicial. |

Mais detalhes em [SECURITY.md](SECURITY.md).

## 📋 Requisitos

- Windows 10 ou 11
- PowerShell 5.1 ou superior (incluso no Windows)
- Conta com permissões de administrador

## ❓ Perguntas frequentes

<details>
<summary><b>Como desfazer uma limpeza?</b></summary>

Use o ponto de restauração criado no início da execução. Caches e temporários são recriados pelo Windows e pelos aplicativos.

</details>

<details>
<summary><b>Onde ficam os logs?</b></summary>

Em `%ProgramData%\Clean\logs` (os 20 mais recentes são mantidos).

</details>

<details>
<summary><b>Por que liberou pouco espaço?</b></summary>

Navegadores abertos mantêm arquivos em uso. Feche-os ou use `-CloseApps`.

</details>

<details>
<summary><b>Aparece "FALHA DE INTEGRIDADE".</b></summary>

O arquivo baixado não corresponde ao publicado. Não execute; tente novamente em outra rede e compare com o `SHA256SUMS` da release.

</details>

<details>
<summary><b>A execução de scripts está bloqueada.</b></summary>

Uma política de grupo (`MachinePolicy`) tem precedência sobre o `-ExecutionPolicy Bypass` usado pelo Clean. Procure o administrador de TI.

</details>

## 🤝 Contribuição e licença

Veja [CONTRIBUTING.md](CONTRIBUTING.md) para desenvolvimento e publicação de versões. Distribuído sob a licença [MIT](LICENSE).

<div align="center">

<sub>Feito com PowerShell · Sem instalação · Sem telemetria</sub>

</div>
