export type StatusPedido = 'CRIADO' | 'CONFIRMADO' | 'CANCELADO' | 'CONCLUIDO';

export interface ItemPedidoResponse {
  produtoId: number;
  nomeProduto: string;
  quantidade: number;
  precoUnitario: number;
  subtotal: number;
}

export interface Pedido {
  id: number;
  data: string;
  total: number;
  status: StatusPedido;
  itens: ItemPedidoResponse[];
}

export interface PedidoRequest {
  itens: Array<{
    produtoId: number;
    quantidade: number;
  }>;
}
