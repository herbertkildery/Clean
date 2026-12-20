// Proxy de https://get.clean.win -> get.ps1 da última release no GitHub.
//   /              -> releases/latest/download/get.ps1
//   /v/4.0.0       -> releases/download/v4.0.0/get.ps1   (versão fixa)
// O script em si carrega o hash SHA-256 do Clean.ps1; este Worker não precisa ser "confiável"
// além de servir o get.ps1 correto.
const REPO = 'herbertkildery/Clean';

export default {
  async fetch(request) {
    const { pathname } = new URL(request.url);
    let upstream = `https://github.com/${REPO}/releases/latest/download/get.ps1`;

    const pinned = pathname.match(/^\/v\/(\d+\.\d+\.\d+)$/);
    if (pinned) upstream = `https://github.com/${REPO}/releases/download/v${pinned[1]}/get.ps1`;
    else if (pathname !== '/') return new Response('Not found', { status: 404 });

    const res = await fetch(upstream, { redirect: 'follow', cf: { cacheTtl: 300, cacheEverything: true } });
    if (!res.ok) return new Response('Release não encontrada', { status: 502 });

    return new Response(res.body, {
      status: 200,
      headers: {
        'content-type': 'text/plain; charset=utf-8',
        'cache-control': 'public, max-age=300',
        'x-content-type-options': 'nosniff',
      },
    });
  },
};
