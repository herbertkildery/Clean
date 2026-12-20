# Changelog

Formato baseado em [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/) e [SemVer](https://semver.org/lang/pt-BR/).

## [4.0.3] - 2026-12-20

### Adicionado
- Link curto via GitHub Pages: `irm https://herbertkildery.github.io/Clean | iex` (publicado a cada release).

## [4.0.2] - 2026-12-20

### Corrigido
- Sem `-Only`/`-Skip`, nenhum módulo era selecionado ("Módulo desconhecido: ''"): uma lista vazia virava `@('')`.

## [4.0.1] - 2026-12-20

### Corrigido
- `get.ps1` apontava para o repositório errado (404 ao baixar o `Clean.ps1`); agora usa `herbertkildery/Clean`.

## [4.0.0] - 2026-12-20

Reescrita para produção. Parte do comportamento padrão mudou para ser **seguro por padrão**.

### Adicionado
- Instalação por link: `irm <url> | iex`, via `get.ps1` com verificação SHA-256 e releases no GitHub.
- Modos `Safe`, `Standard` e `Deep`; módulos classificados por risco (Low / Medium / High).
- `-DryRun` (simulação completa), `-Only`, `-Skip`, `-List`, `-Yes`, `-CloseApps`, `-NoRestorePoint`, `-Reboot`.
- Resumo final por módulo (status, espaço, tempo) e variação real de espaço livre no disco.
- Logs em `%ProgramData%\Clean\logs` (rotação: últimos 20) e trava contra execuções simultâneas.
- Suporte a todos os perfis dos navegadores (`Profile 1`, `Profile 2`...), Opera GX e todos os usuários da máquina.
- Suporte a discos do WSL registrados em qualquer pasta e ao Docker Desktop.
- Testes (Pester), análise estática (PSScriptAnalyzer) e CI/CD no GitHub Actions.

### Corrigido
- **Perda de dados:** o script apagava `places.sqlite` do Firefox (contém os **favoritos**) e o `Web Data`
  do Chromium (autopreenchimento e cartões salvos). Não são mais tocados.
- Auto-elevação quebrava fora de arquivo local (`$PSCommandPath` vazio sob `irm | iex`).
- `Remove-ComputerRestorePoint` e `Clear-DeliveryOptimizationCache` não existem: os erros eram silenciados e
  a limpeza nunca acontecia. Agora usa `Win32_ShadowCopy` e `Delete-DeliveryOptimizationCache`.
- `icacls ... Administrators:F` falhava em Windows em português (o grupo é "Administradores"); agora usa o SID.
- `takeown /d Y` falhava em Windows localizado; agora tenta as letras de confirmação dos idiomas comuns.
- Cache do Firefox estava no caminho errado (Roaming em vez de Local).
- `wuauserv` ficava parado ao final; serviços agora voltam ao estado original (mesmo com Ctrl+C).
- Cache do WSL/Docker: o Docker agora roda **antes** de compactar o `.vhdx`, para que o espaço seja de fato recuperado.
- Backup de senhas ficava em `C:\` sem proteção; agora fica em pasta com ACL restrita.
- Tamanho liberado era calculado com duas varreduras por pasta; agora é somado durante a remoção.

### Alterado
- Fechar apps não é mais automático: Steam e Teams deixaram de ser encerrados; navegadores só com `-CloseApps` ou confirmação.
- Windows Update, limpeza de logs de eventos, Prefetch, reset de rede, DISM, SFC, Defender, Copilot e
  hibernação agora só rodam no modo `Deep` e com confirmação.
- Reset de rede não faz mais `ipconfig /release` + `/renew` (derrubava a conexão sem necessidade).
- Remoção de senhas exige digitar `SIM` e nunca é aceita por `-Yes` (somente com `-Only BrowserPasswords`).
- Modo `Safe` só remove temporários com mais de 2 dias.

### Removido
- Reinício do Explorer (reiniciá-lo a partir de um processo elevado faz o shell rodar como administrador).
- Limpeza do cache do WhatsApp Desktop (podia deslogar a sessão) e da pasta `ProgramData\Temp`/`ccmcache`.
- Limpeza de cookies, de "Recentes" e de histórico do Firefox (veja "Corrigido").
- Remoção da chave `WindowsAI` no Copilot (apagava uma política em vez de definir uma).
