export interface Produto {
  id: number;
  nome: string;
  descricao: string | null;
  marca: string | null;
  preco: number;
  precoPix: number | null;
  estoque: number;
  imagemUrl: string | null;
  categoriaId: number;
  categoriaNome: string;
}

export interface ProdutoRequest {
  nome: string;
  descricao: string | null;
  marca: string | null;
  preco: number;
  precoPix: number | null;
  estoque: number;
  imagemUrl: string | null;
  categoriaId: number;
}
