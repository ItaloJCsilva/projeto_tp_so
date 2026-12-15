import { CurrencyPipe } from '@angular/common';
import { Component, computed, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatProgressSpinnerModule } from '@angular/material/progress-spinner';
import { MatSelectModule } from '@angular/material/select';
import { MatSnackBar } from '@angular/material/snack-bar';

import { mensagemErro } from '../../core/error.util';
import { imagemPadrao as IMAGEM_PADRAO, resolverImagemProduto } from '../../core/imagem-produto.util';
import { Produto } from '../../models/produto.model';
import { CarrinhoService } from '../../services/carrinho.service';
import { ProdutoService } from '../../services/produto.service';

@Component({
  selector: 'app-produto-detalhe',
  imports: [
    RouterLink,
    CurrencyPipe,
    MatButtonModule,
    MatCardModule,
    MatFormFieldModule,
    MatIconModule,
    MatProgressSpinnerModule,
    MatSelectModule
  ],
  templateUrl: './produto-detalhe.component.html',
  styleUrl: './produto-detalhe.component.scss'
})
export class ProdutoDetalheComponent {
  private readonly produtoService = inject(ProdutoService);
  private readonly carrinhoService = inject(CarrinhoService);
  private readonly route = inject(ActivatedRoute);
  private readonly snackBar = inject(MatSnackBar);

  readonly produto = signal<Produto | null>(null);
  readonly carregando = signal(true);
  readonly quantidade = signal(1);
  readonly imagemPadrao = IMAGEM_PADRAO;

  readonly quantidades = computed(() =>
    Array.from({ length: this.produto()?.estoque ?? 0 }, (_, indice) => indice + 1)
  );

  constructor() {
    this.route.paramMap.pipe(takeUntilDestroyed()).subscribe((params) => {
      const id = Number(params.get('id'));

      if (!Number.isInteger(id) || id <= 0) {
        this.carregando.set(false);
        this.produto.set(null);
        return;
      }

      this.carregar(id);
    });
  }

  adicionar(produto: Produto): void {
    if (produto.estoque <= 0) {
      return;
    }

    this.carrinhoService.adicionar(produto, this.quantidade());
    this.snackBar.open(`${produto.nome} adicionado ao carrinho.`, 'Fechar', {
      duration: 3000
    });
  }

  precoPix(produto: Produto): number {
    return produto.precoPix ?? produto.preco;
  }

  imagem(produto: Produto): string {
    return resolverImagemProduto(produto.id, produto.imagemUrl);
  }

  usarImagemPadrao(event: Event): void {
    const imagem = event.target as HTMLImageElement;

    if (!imagem.src.endsWith(this.imagemPadrao)) {
      imagem.src = this.imagemPadrao;
    }
  }

  private carregar(id: number): void {
    this.carregando.set(true);

    this.produtoService.buscarPorId(id).subscribe({
      next: (produto) => {
        this.produto.set(produto);
        this.quantidade.set(1);
        this.carregando.set(false);
      },
      error: (erro) => {
        this.produto.set(null);
        this.carregando.set(false);
        this.snackBar.open(mensagemErro(erro), 'Fechar', { duration: 5000 });
      }
    });
  }
}
