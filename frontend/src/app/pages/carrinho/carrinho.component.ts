import { CurrencyPipe } from '@angular/common';
import { HttpErrorResponse } from '@angular/common/http';
import { Component, inject, signal } from '@angular/core';
import { Router, RouterLink } from '@angular/router';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatIconModule } from '@angular/material/icon';
import { MatSnackBar } from '@angular/material/snack-bar';
import { MatTableModule } from '@angular/material/table';

import { mensagemErro } from '../../core/error.util';
import { imagemPadrao, resolverImagemProduto } from '../../core/imagem-produto.util';
import { ItemCarrinho } from '../../models/carrinho.model';
import { PedidoRequest } from '../../models/pedido.model';
import { AuthService } from '../../services/auth.service';
import { CarrinhoService } from '../../services/carrinho.service';
import { PedidoService } from '../../services/pedido.service';

@Component({
  selector: 'app-carrinho',
  imports: [
    RouterLink,
    CurrencyPipe,
    MatButtonModule,
    MatCardModule,
    MatIconModule,
    MatTableModule
  ],
  templateUrl: './carrinho.component.html',
  styleUrl: './carrinho.component.scss'
})
export class CarrinhoComponent {
  private readonly pedidoService = inject(PedidoService);
  private readonly router = inject(Router);
  private readonly snackBar = inject(MatSnackBar);

  readonly auth = inject(AuthService);
  readonly carrinho = inject(CarrinhoService);
  readonly enviando = signal(false);

  readonly colunas = ['produto', 'preco', 'quantidade', 'subtotal', 'acoes'];

  alterarQuantidade(item: ItemCarrinho, event: Event): void {
    const valor = Number((event.target as HTMLInputElement).value);
    this.carrinho.alterarQuantidade(item.produtoId, valor);
  }

  remover(item: ItemCarrinho): void {
    this.carrinho.remover(item.produtoId);
    this.snackBar.open(`${item.nome} removido do carrinho.`, 'Fechar', { duration: 3000 });
  }

  subtotal(item: ItemCarrinho): number {
    return this.carrinho.precoUnitario(item) * item.quantidade;
  }

  imagem(item: ItemCarrinho): string {
    return resolverImagemProduto(item.produtoId, item.imagemUrl);
  }

  usarImagemPadrao(event: Event): void {
    const imagem = event.target as HTMLImageElement;

    if (!imagem.src.endsWith(imagemPadrao)) {
      imagem.src = imagemPadrao;
    }
  }

  finalizar(): void {
    if (this.carrinho.itens().length === 0 || this.enviando()) {
      return;
    }

    if (!this.auth.isLoggedIn()) {
      void this.router.navigate(['/login'], {
        queryParams: { returnUrl: '/carrinho' }
      });
      return;
    }

    const pedido: PedidoRequest = {
      itens: this.carrinho.itens().map((item) => ({
        produtoId: item.produtoId,
        quantidade: item.quantidade
      }))
    };

    this.enviando.set(true);

    this.pedidoService.criar(pedido).subscribe({
      next: (pedidoCriado) => {
        this.enviando.set(false);
        this.carrinho.limpar();
        this.snackBar.open(`Pedido #${pedidoCriado.id} criado com sucesso!`, 'Fechar', {
          duration: 5000
        });
        void this.router.navigate(['/']);
      },
      error: (erro: unknown) => {
        this.enviando.set(false);

        if (erro instanceof HttpErrorResponse && erro.status === 401) {
          return;
        }

        this.snackBar.open(mensagemErro(erro), 'Fechar', { duration: 6000 });
      }
    });
  }
}
