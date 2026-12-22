import { Component, inject, signal } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { MAT_DIALOG_DATA, MatDialogModule, MatDialogRef } from '@angular/material/dialog';
import { MatButtonModule } from '@angular/material/button';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatInputModule } from '@angular/material/input';
import { MatSelectModule } from '@angular/material/select';
import { MatSnackBar } from '@angular/material/snack-bar';

import { mensagemErro } from '../../core/error.util';
import { Categoria } from '../../models/categoria.model';
import { Produto, ProdutoRequest } from '../../models/produto.model';
import { ProdutoService } from '../../services/produto.service';

export interface ProdutoDialogData {
  produto?: Produto;
  categorias: Categoria[];
}

@Component({
  selector: 'app-produto-dialog',
  imports: [
    ReactiveFormsModule,
    MatDialogModule,
    MatButtonModule,
    MatFormFieldModule,
    MatInputModule,
    MatSelectModule
  ],
  templateUrl: './produto-dialog.component.html',
  styleUrl: './produto-dialog.component.scss'
})
export class ProdutoDialogComponent {
  private readonly produtoService = inject(ProdutoService);
  private readonly fb = inject(FormBuilder);
  private readonly snackBar = inject(MatSnackBar);
  private readonly dialogRef = inject(MatDialogRef<ProdutoDialogComponent>);

  readonly data = inject<ProdutoDialogData>(MAT_DIALOG_DATA);
  readonly salvando = signal(false);
  readonly editando = !!this.data.produto;

  readonly form = this.fb.group({
    nome: [
      this.data.produto?.nome ?? '',
      [Validators.required, Validators.maxLength(150)]
    ],
    descricao: [this.data.produto?.descricao ?? '', [Validators.maxLength(2000)]],
    marca: [this.data.produto?.marca ?? '', [Validators.maxLength(100)]],
    preco: [this.data.produto?.preco ?? null, [Validators.required, Validators.min(0.01)]],
    precoPix: [
      this.data.produto?.precoPix ?? null,
      [Validators.required, Validators.min(0.01)]
    ],
    estoque: [this.data.produto?.estoque ?? 0, [Validators.required, Validators.min(0)]],
    imagemUrl: [this.data.produto?.imagemUrl ?? '', [Validators.maxLength(500)]],
    categoriaId: [this.data.produto?.categoriaId ?? null, [Validators.required]]
  });

  salvar(): void {
    if (this.form.invalid) {
      this.form.markAllAsTouched();
      return;
    }

    const valores = this.form.getRawValue();
    const request: ProdutoRequest = {
      nome: (valores.nome ?? '').trim(),
      descricao: valores.descricao?.trim() || null,
      marca: valores.marca?.trim() || null,
      preco: Number(valores.preco),
      precoPix: Number(valores.precoPix),
      estoque: Number(valores.estoque),
      imagemUrl: valores.imagemUrl?.trim() || null,
      categoriaId: Number(valores.categoriaId)
    };

    this.salvando.set(true);

    const requisicao = this.data.produto
      ? this.produtoService.atualizar(this.data.produto.id, request)
      : this.produtoService.criar(request);

    requisicao.subscribe({
      next: () => {
        this.salvando.set(false);
        this.dialogRef.close(true);
      },
      error: (erro) => {
        this.salvando.set(false);
        this.snackBar.open(mensagemErro(erro), 'Fechar', { duration: 6000 });
      }
    });
  }
}
