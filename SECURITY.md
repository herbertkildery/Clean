# Política de segurança

## Reportando uma vulnerabilidade

Abra um [Security Advisory privado](../../security/advisories/new) no GitHub. Não abra issue pública.
Respondemos em até 7 dias.

## Modelo de confiança do `irm | iex`

Executar um script remoto exige confiança. O Clean reduz esse risco assim:

1. **Hash pinado.** O `get.ps1` de cada release contém o SHA-256 exato do `Clean.ps1` daquela versão e
   aborta (código 4) se o arquivo baixado for diferente.
2. **Releases versionadas com atestado de procedência.** Os artefatos têm atestado de *build provenance*
   do GitHub Actions (`gh attestation verify Clean.ps1 --repo herbertkildery/Clean`).
3. **Zero telemetria.** O Clean não faz nenhuma requisição de rede além do download inicial.
4. **Auditável.** Rode primeiro com `-DryRun`, ou baixe e leia o script antes de executar.
5. **Versão fixa.** Use `https://get.clean.win/v/4.0.2` (ou o link de release da tag) em vez de `latest`.

## O que o Clean grava no disco

- `%ProgramData%\Clean\logs\` — logs das execuções (últimos 20).
- `%ProgramData%\Clean\Backups\` — somente se você aprovar a remoção de senhas; pasta com ACL restrita
  a SYSTEM e Administradores. Apague quando não precisar mais.
