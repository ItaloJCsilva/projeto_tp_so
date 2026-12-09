export interface ItemCarrinho {
  produtoId: number;
  nome: string;
  imagemUrl: string | null;
  preco: number;
  precoPix: number | null;
  estoque: number;
  quantidade: number;
}
