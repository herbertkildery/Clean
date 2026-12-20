# Contribuindo

## Desenvolvimento

```powershell
Install-Module Pester -MinimumVersion 5.5 -Scope CurrentUser
Invoke-Pester ./tests                  # testes
.\Clean.ps1 -Mode Deep -DryRun         # teste de fumaça (PowerShell como administrador)
```

### Criando um módulo

Registre-o em `Clean.ps1` com `Register-CleanModule` (nome, título, risco, modo mínimo, `-Run` e, opcionalmente, `-Test` para indicar "não aplicável"). Regras:

- Respeitar `$script:Cfg.DryRun` em toda ação que altera o sistema.
- Remover somente caminhos conhecidos; nunca seguir links simbólicos.
- Módulos de risco `High` existem apenas no modo `Deep`.
- Módulos do modo `Safe` são sempre `Low` e rápidos.

A suíte de testes valida essas regras.

### Codificação dos arquivos

`Clean.ps1` é UTF-8 com BOM (necessário ao Windows PowerShell 5.1). `get.ps1` deve conter apenas ASCII, pois é executado via `irm | iex`. O `.editorconfig` e o `.gitattributes` já definem isso.

## Publicando uma versão

1. Atualize `$script:Version` em `Clean.ps1` e o `CHANGELOG.md`.
2. Crie e envie a tag:

   ```bash
   git commit -am "release: X.Y.Z"
   git tag vX.Y.Z
   git push --follow-tags
   ```

O workflow **Release** executa lint e testes, confere se a tag corresponde a `$script:Version`, grava a tag e o SHA-256 no `get.ps1`, gera `SHA256SUMS` e o atestado de procedência, e publica `Clean.ps1`, `get.ps1` e `SHA256SUMS`.

## Link curto (GitHub Pages)

A cada release, o workflow publica o `get.ps1` carimbado em `https://<usuario>.github.io/Clean`. Configuração única:

1. **Settings → Pages → Source: GitHub Actions**.
2. **Settings → Environments → github-pages → Deployment branches and tags**: adicione a regra de tag `v*`
   (por padrão o ambiente só aceita deploy a partir de branches, e a release é disparada por tag).

Validação após o primeiro deploy: `(irm https://<usuario>.github.io/Clean).GetType().Name` deve retornar `String`.

Alternativa com domínio próprio: o Worker em [`infra/cloudflare-worker`](infra/cloudflare-worker) serve o mesmo conteúdo em um domínio personalizado.
