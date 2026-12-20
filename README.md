<div align="center">

# 🧹 Clean

**Limpeza profunda e segura de disco para Windows 10/11 — em uma linha, sem baixar nada.**

[![CI](https://github.com/herbertkildery/Clean/actions/workflows/ci.yml/badge.svg)](https://github.com/herbertkildery/Clean/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/herbertkildery/Clean)](https://github.com/herbertkildery/Clean/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

</div>

```powershell
irm https://get.clean.win | iex
```

> Sem telemetria · sem dependências · código aberto · hash SHA-256 verificado a cada execução

## Início rápido

Abra o **PowerShell** (não precisa ser como administrador: o Clean pede elevação sozinho) e execute:

```powershell
irm https://get.clean.win | iex
```

Quer ver o que seria removido **sem apagar nada**? Passe parâmetros assim:

```powershell
& ([scriptblock]::Create((irm https://get.clean.win))) -DryRun
```

Mais exemplos:

```powershell
# Automático e sem risco (bom para tarefa agendada)
& ([scriptblock]::Create((irm https://get.clean.win))) -Mode Safe -Yes

# Manutenção completa, simulando primeiro
& ([scriptblock]::Create((irm https://get.clean.win))) -Mode Deep -DryRun

# Somente Docker e WSL
& ([scriptblock]::Create((irm https://get.clean.win))) -Only Docker,Wsl

# Tudo, exceto a varredura do Defender
& ([scriptblock]::Create((irm https://get.clean.win))) -Mode Deep -Skip Defender

# Versão fixa (recomendado em ambientes corporativos)
irm https://get.clean.win/v/4.0.1 | iex
```

<details>
<summary>Prefere baixar e ler antes de executar?</summary>

```powershell
irm https://github.com/herbertkildery/Clean/releases/latest/download/Clean.ps1 -OutFile Clean.ps1
Get-Content .\Clean.ps1 | more            # leia
.\Clean.ps1 -DryRun                        # simule
.\Clean.ps1                                # execute
```
</details>

## Modos

| Modo | O que faz | Perguntas |
|---|---|---|
| **Safe** | Apenas temporários (com +2 dias), caches, miniaturas, dumps e DNS. | Nenhuma |
| **Standard** *(padrão)* | Safe + Lixeira, histórico dos navegadores, Docker, WSL, Windows.old, pontos de restauração antigos. | Uma por item |
| **Deep** | Standard + DISM, SFC, WinSxS, Defender, logs de eventos, Prefetch, hibernação, Copilot, rede, Windows Update, senhas salvas. | Uma por item; ações irreversíveis exigem digitar `SIM` |

Veja todos os módulos com `-List`. Cada módulo tem um **risco**:

- **Low** – recriado automaticamente pelo Windows/apps; roda sem perguntar.
- **Medium** – pede confirmação `S/N` (aceita automaticamente com `-Yes`).
- **High** – irreversível; exige digitar `SIM`. **Nunca** é aceito por `-Yes`, a menos que você cite o módulo em `-Only`.

## Parâmetros

| Parâmetro | Descrição |
|---|---|
| `-Mode Safe\|Standard\|Deep` | Conjunto de módulos (padrão: `Standard`). |
| `-DryRun` | Simula tudo e mostra quanto espaço seria liberado. Nada é alterado. |
| `-Only A,B` / `-Skip A,B` | Executa só estes módulos / pula estes módulos. |
| `-Yes` | Responde "sim" às confirmações de risco Medium. Não reinicia o PC. |
| `-CloseApps` | Fecha navegadores abertos antes de limpar (sem isso, arquivos em uso são ignorados). |
| `-NoRestorePoint` | Não cria ponto de restauração. |
| `-Reboot` | Reinicia ao final sem perguntar. |
| `-List` | Lista os módulos e sai. |
| `-LogDir <pasta>` | Pasta dos logs (padrão: `%ProgramData%\Clean\logs`). |

## Segurança

- **Proteção de dados:** o Clean **não** apaga favoritos, cookies, senhas nem autopreenchimento por padrão.
  Remover senhas é um módulo à parte (`BrowserPasswords`), exige `SIM` e cria backup com acesso restrito.
- **Ponto de restauração** criado automaticamente antes de qualquer ação de risco Medium/High (o Windows limita a 1 a cada 24 h).
- **Sem seguir links/junctions**, sem tocar em pastas fora da lista, sem apagar a pasta raiz dos caches.
- **Verificação de integridade:** o `get.ps1` de cada release embute o SHA-256 do `Clean.ps1` e aborta se não conferir.
- **Procedência:** artefatos com atestado do GitHub Actions: `gh attestation verify Clean.ps1 --repo herbertkildery/Clean`.
- **Sem rede** além do download inicial. Detalhes em [SECURITY.md](SECURITY.md).

## Requisitos

Windows 10 ou 11 · PowerShell 5.1+ (já incluso no Windows) · conta com direitos de administrador.

## Solução de problemas

| Sintoma | Causa / solução |
|---|---|
| `a execução de scripts foi desabilitada` | Política de grupo (`MachinePolicy`) bloqueando scripts. O Clean já usa `-ExecutionPolicy Bypass` no processo, mas GPO tem precedência: fale com o administrador de TI. |
| `FALHA DE INTEGRIDADE` | O arquivo baixado não é o publicado na release (rede corporativa com proxy que altera conteúdo?). **Não execute.** Baixe de outra rede e confira o `SHA256SUMS` da release. |
| Poucos MB liberados | Navegadores abertos mantêm arquivos em uso. Use `-CloseApps`. |
| `Outra instância do Clean já está em execução` | Há outro Clean aberto (ou travado). Encerre-o no Gerenciador de Tarefas. |
| Reverter algo | Use o ponto de restauração criado no início, ou o backup em `%ProgramData%\Clean\Backups`. |

O log completo de cada execução fica em `%ProgramData%\Clean\logs`.

## Publicando o seu link (para quem mantém o projeto)

O comando funciona assim que existir uma release. Há três formas de ter a URL, da mais simples à mais "bonita":

1. **Direto do GitHub (grátis, imediato).**
   `irm https://github.com/herbertkildery/Clean/releases/latest/download/get.ps1 | iex`
2. **Domínio curto com Cloudflare Worker (recomendado).** Compre/aponte um domínio (ex.: `clean.win`) para o
   Cloudflare, publique [`infra/cloudflare-worker`](infra/cloudflare-worker) com `npx wrangler deploy` e descomente a rota em
   `wrangler.toml`. O Worker serve o `get.ps1` da última release em `/` e versões fixas em `/v/<versão>`.
3. **Qualquer redirecionador 302.** `irm` segue redirecionamentos; basta apontar `get.seudominio` para o link da opção 1.

> ⚠️ `clean.win` é só o exemplo do README: o domínio precisa ser **seu**. Confirme a disponibilidade no registrador
> e atualize as URLs deste README e o `REPO` em `infra/cloudflare-worker/worker.js`.

### Lançando uma versão

```bash
# 1. Atualize $script:Version em Clean.ps1 e o CHANGELOG.md
git commit -am "release: 4.0.1" && git tag v4.0.1 && git push --follow-tags
```

O workflow `Release` roda lint + testes, confere que a tag bate com `$script:Version`, carimba tag e SHA-256 no
`get.ps1`, gera `SHA256SUMS`, o atestado de procedência e publica `Clean.ps1`, `get.ps1` e `SHA256SUMS`.

## Desenvolvimento

```powershell
Install-Module Pester -MinimumVersion 5.5 -Scope CurrentUser
Invoke-Pester ./tests                      # testes
.\Clean.ps1 -Mode Deep -DryRun             # teste de fumaça (como administrador)
```

Para criar um módulo, use `Register-CleanModule` em `Clean.ps1` (nome, título, risco, modo mínimo, `-Run`, opcional `-Test`
para "não aplicável"). Regras: respeitar `$script:Cfg.DryRun`, nunca apagar fora de caminhos conhecidos, e que
risco `High` só exista no modo `Deep`. A suíte de testes valida essas invariantes.

## Licença

[MIT](LICENSE) © Kildery
