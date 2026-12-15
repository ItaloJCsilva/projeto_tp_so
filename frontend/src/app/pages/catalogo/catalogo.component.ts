import { CurrencyPipe } from '@angular/common';
import { Component, computed, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { ActivatedRoute, Router, RouterLink } from '@angular/router';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatIconModule } from '@angular/material/icon';
import { MatPaginatorModule, PageEvent } from '@angular/material/paginator';
import { MatProgressSpinnerModule } from '@angular/material/progress-spinner';
import { MatSnackBar } from '@angular/material/snack-bar';

import { mensagemErro } from '../../core/error.util';
import { imagemPadrao as IMAGEM_PADRAO, resolverImagemProduto } from '../../core/imagem-produto.util';
import { Produto } from '../../models/produto.model';
import { CarrinhoService } from '../../services/carrinho.service';
import { ProdutoService } from '../../services/produto.service';

@Component({
  selector: 'app-catalogo',
  imports: [
    RouterLink,
    CurrencyPipe,
    MatCardModule,
    MatIconModule,
    MatButtonModule,
    MatPaginatorModule,
    MatProgressSpinnerModule
  ],
  templateUrl: './catalogo.component.html',
  styleUrl: './catalogo.component.scss'
})
export class CatalogoComponent {
  private readonly produtoService = inject(ProdutoService);
  private readonly carrinhoService = inject(CarrinhoService);
  private readonly route = inject(ActivatedRoute);
  private readonly router = inject(Router);
  private readonly snackBar = inject(MatSnackBar);

  readonly produtos = signal<Produto[]>([]);
  readonly total = signal(0);
  readonly pageIndex = signal(0);
  readonly carregando = signal(false);

  readonly categoriaId = signal<number | null>(null);
  readonly busca = signal('');

  readonly pageSize = 12;
  readonly imagemPadrao = IMAGEM_PADRAO;

  readonly titulo = computed(() => {
    const busca = this.busca();
    return busca ? `Resultados para "${busca}"` : 'Catálogo';
  });

  constructor() {
    this.route.queryParamMap.pipe(takeUntilDestroyed()).subscribe((params) => {
      const categoria = Number(params.get('categoria'));
      const pagina = Number(params.get('page') ?? '0');

      this.categoriaId.set(Number.isInteger(categoria) && categoria > 0 ? categoria : null);
      this.busca.set(params.get('busca')?.trim() ?? '');
      this.pageIndex.set(Number.isInteger(pagina) && pagina > 0 ? pagina : 0);

      this.carregar();
    });
  }

  adicionar(produto: Produto): void {
    if (produto.estoque <= 0) {
      return;
    }

    this.carrinhoService.adicionar(produto);
    this.snackBar.open(`${produto.nome} adicionado ao carrinho.`, 'Fechar', {
      duration: 3000
    });
  }

  paginar(event: PageEvent): void {
    void this.router.navigate([], {
      relativeTo: this.route,
      queryParams: { page: event.pageIndex > 0 ? event.pageIndex : null },
      queryParamsHandling: 'merge'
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

  private carregar(): void {
    this.carregando.set(true);

    this.produtoService
      .listar({
        categoria: this.categoriaId(),
        busca: this.busca(),
        page: this.pageIndex(),
        size: this.pageSize
      })
      .subscribe({
        next: (pagina) => {
          this.produtos.set(pagina.content);
          this.total.set(pagina.totalElements);
          this.carregando.set(false);
        },
        error: (erro) => {
          this.produtos.set([]);
          this.total.set(0);
          this.carregando.set(false);
          this.snackBar.open(mensagemErro(erro), 'Fechar', { duration: 5000 });
        }
      });
  }
}
