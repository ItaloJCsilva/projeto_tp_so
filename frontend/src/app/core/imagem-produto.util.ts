const PASTA_IMAGENS_LOCAIS = '/produtos';
const IMAGEM_PADRAO = '/sem-imagem.svg';
const TOTAL_IMAGENS_LOCAIS = 30;

const HOSPEDAGENS_DE_PLACEHOLDER = [
  /(^|\/\/)(www\.)?placehold\.co\//i,
  /(^|\/\/)(www\.)?placehold\.it\//i,
  /(^|\/\/)(www\.)?via\.placeholder\.com\//i,
  /(^|\/\/)(www\.)?dummyimage\.com\//i
];

function ehPlaceholderExterno(url: string): boolean {
  return HOSPEDAGENS_DE_PLACEHOLDER.some((padrao) => padrao.test(url));
}

/**
 * Resolve a imagem exibida para um produto.
 *
 * As imagens oficiais do catálogo ficam em `public/produtos/produto-{id}.svg`,
 * então a loja continua funcionando sem depender de serviços externos.
 * URLs cadastradas pelo admin continuam tendo prioridade.
 */
export function resolverImagemProduto(
  produtoId: number | null | undefined,
  imagemUrl: string | null | undefined
): string {
  const url = imagemUrl?.trim();

  if (url && !ehPlaceholderExterno(url)) {
    return url;
  }

  const idValido =
    typeof produtoId === 'number' &&
    Number.isInteger(produtoId) &&
    produtoId >= 1 &&
    produtoId <= TOTAL_IMAGENS_LOCAIS;

  return idValido ? `${PASTA_IMAGENS_LOCAIS}/produto-${produtoId}.svg` : IMAGEM_PADRAO;
}

export const imagemPadrao = IMAGEM_PADRAO;
