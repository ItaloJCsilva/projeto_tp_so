import { Injectable, computed, signal } from '@angular/core';

import { ItemCarrinho } from '../models/carrinho.model';
import { Produto } from '../models/produto.model';

const STORAGE_KEY = 'techhard.carrinho';

@Injectable({ providedIn: 'root' })
export class CarrinhoService {
  private readonly _itens = signal<ItemCarrinho[]>(this.restaurar());

  readonly itens = this._itens.asReadonly();

  readonly quantidadeTotal = computed(() =>
    this._itens().reduce((total, item) => total + item.quantidade, 0)
  );

  readonly total = computed(() =>
    this._itens().reduce(
      (total, item) => total + this.precoUnitario(item) * item.quantidade,
      0
    )
  );

  adicionar(produto: Produto, quantidade = 1): void {
    if (produto.estoque <= 0) {
      return;
    }

    const quantidadeDesejada = Math.max(1, Math.min(quantidade, produto.estoque));
    const itens = this._itens();
    const existente = itens.find((item) => item.produtoId === produto.id);

    const atualizados = existente
      ? itens.map((item) =>
          item.produtoId === produto.id
            ? {
                ...item,
                nome: produto.nome,
                imagemUrl: produto.imagemUrl,
                preco: produto.preco,
                precoPix: produto.precoPix,
                estoque: produto.estoque,
                quantidade: Math.min(
                  item.quantidade + quantidadeDesejada,
                  produto.estoque
                )
              }
            : item
        )
      : [
          ...itens,
          {
            produtoId: produto.id,
            nome: produto.nome,
            imagemUrl: produto.imagemUrl,
            preco: produto.preco,
            precoPix: produto.precoPix,
            estoque: produto.estoque,
            quantidade: quantidadeDesejada
          }
        ];

    this.atualizar(atualizados);
  }

  alterarQuantidade(produtoId: number, quantidade: number): void {
    const itens = this._itens().map((item) => {
      if (item.produtoId !== produtoId) {
        return item;
      }

      const limite = Math.max(item.estoque, 1);
      const novaQuantidade = Number.isFinite(quantidade)
        ? Math.min(Math.max(Math.trunc(quantidade), 1), limite)
        : 1;

      return { ...item, quantidade: novaQuantidade };
    });

    this.atualizar(itens);
  }

  remover(produtoId: number): void {
    this.atualizar(this._itens().filter((item) => item.produtoId !== produtoId));
  }

  limpar(): void {
    this.atualizar([]);
  }

  precoUnitario(item: ItemCarrinho): number {
    return item.precoPix ?? item.preco;
  }

  private atualizar(itens: ItemCarrinho[]): void {
    this._itens.set(itens);
    localStorage.setItem(STORAGE_KEY, JSON.stringify(itens));
  }

  private restaurar(): ItemCarrinho[] {
    try {
      const bruto = localStorage.getItem(STORAGE_KEY);

      if (!bruto) {
        return [];
      }

      const itens = JSON.parse(bruto) as ItemCarrinho[];
      return Array.isArray(itens) ? itens : [];
    } catch {
      localStorage.removeItem(STORAGE_KEY);
      return [];
    }
  }
}
