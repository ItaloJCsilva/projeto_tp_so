import { CurrencyPipe } from '@angular/common';
import { Component, inject, signal } from '@angular/core';
import { RouterLink } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatDialog } from '@angular/material/dialog';
import { MatIconModule } from '@angular/material/icon';
import { MatPaginatorModule, PageEvent } from '@angular/material/paginator';
import { MatProgressSpinnerModule } from '@angular/material/progress-spinner';
import { MatSnackBar } from '@angular/material/snack-bar';
import { MatTableModule } from '@angular/material/table';

import { mensagemErro } from '../../core/error.util';
import { Categoria } from '../../models/categoria.model';
import { Produto } from '../../models/produto.model';
import { CategoriaService } from '../../services/categoria.service';
import { ProdutoService } from '../../services/produto.service';
import { TesteService } from '../../services/teste.service';
import { ConfirmDialogComponent, ConfirmDialogData } from './confirm-dialog.component';
import { ProdutoDialogComponent, ProdutoDialogData } from './produto-dialog.component';

interface ResultadoTeste {
  sucesso: number;
  falhas: number;
}

@Component({
  selector: 'app-admin',
  imports: [
    RouterLink,
    CurrencyPipe,
    MatButtonModule,
    MatCardModule,
    MatIconModule,
    MatPaginatorModule,
    MatProgressSpinnerModule,
    MatTableModule
  ],
  templateUrl: './admin.component.html',
  styleUrl: './admin.component.scss'
})
export class AdminComponent {
  private readonly produtoService = inject(ProdutoService);
  private readonly categoriaService = inject(CategoriaService);
  private readonly testeService = inject(TesteService);
  private readonly dialog = inject(MatDialog);
  private readonly snackBar = inject(MatSnackBar);

  readonly produtos = signal<Produto[]>([]);
  readonly categorias = signal<Categoria[]>([]);
  readonly total = signal(0);
  readonly pageIndex = signal(0);
  readonly carregando = signal(false);

  readonly testando = signal(false);
  readonly resultadoTeste = signal<ResultadoTeste | null>(null);

  readonly colunas = ['id', 'nome', 'categoria', 'preco', 'estoque', 'acoes'];
  readonly pageSize = 10;

  constructor() {
    this.carregarCategorias();
    this.carregarProdutos();
  }

  paginar(event: PageEvent): void {
    this.pageIndex.set(event.pageIndex);
    this.carregarProdutos();
  }

  abrirNovoProduto(): void {
    this.abrirFormulario();
  }

  editar(produto: Produto): void {
    this.abrirFormulario(produto);
  }

  excluir(produto: Produto): void {
    const data: ConfirmDialogData = {
      titulo: 'Excluir produto',
      mensagem: `Deseja excluir "${produto.nome}"?`,
      confirmar: 'Excluir'
    };

    this.dialog
      .open(ConfirmDialogComponent, { data, width: '420px', maxWidth: '95vw' })
      .afterClosed()
      .subscribe((confirmado: boolean | undefined) => {
        if (!confirmado) {
          return;
        }

        this.produtoService.excluir(produto.id).subscribe({
          next: () => {
            this.snackBar.open('Produto excluído com sucesso.', 'Fechar', { duration: 4000 });
            this.carregarProdutos();
          },
          error: (erro) => {
            this.snackBar.open(mensagemErro(erro), 'Fechar', { duration: 6000 });
          }
        });
      });
  }

  async dispararTesteCarga(): Promise<void> {
    if (this.testando()) {
      return;
    }

    this.testando.set(true);
    this.resultadoTeste.set(null);

    try {
      const resultados = await Promise.all(
        Array.from({ length: 50 }, () =>
          firstValueFrom(this.testeService.executarCpu())
            .then(() => true)
            .catch(() => false)
        )
      );

      const sucesso = resultados.filter((ok) => ok).length;
      this.resultadoTeste.set({ sucesso, falhas: 50 - sucesso });
    } finally {
      this.testando.set(false);
    }
  }

  private abrirFormulario(produto?: Produto): void {
    const data: ProdutoDialogData = {
      produto,
      categorias: this.categorias()
    };

    this.dialog
      .open(ProdutoDialogComponent, { data, width: '640px', maxWidth: '95vw' })
      .afterClosed()
      .subscribe((salvou: boolean | undefined) => {
        if (salvou) {
          this.snackBar.open('Produto salvo com sucesso.', 'Fechar', { duration: 4000 });
          this.carregarProdutos();
        }
      });
  }

  private carregarCategorias(): void {
    this.categoriaService.listar().subscribe({
      next: (categorias) => this.categorias.set(categorias),
      error: (erro) => {
        this.snackBar.open(mensagemErro(erro), 'Fechar', { duration: 6000 });
      }
    });
  }

  private carregarProdutos(): void {
    this.carregando.set(true);

    this.produtoService
      .listar({ page: this.pageIndex(), size: this.pageSize })
      .subscribe({
        next: (pagina) => {
          this.produtos.set(pagina.content);
          this.total.set(pagina.totalElements);
          this.carregando.set(false);

          if (pagina.content.length === 0 && this.pageIndex() > 0) {
            this.pageIndex.set(this.pageIndex() - 1);
            this.carregarProdutos();
          }
        },
        error: (erro) => {
          this.carregando.set(false);
          this.snackBar.open(mensagemErro(erro), 'Fechar', { duration: 6000 });
        }
      });
  }
}
