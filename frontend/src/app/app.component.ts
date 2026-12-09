import { Component, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { FormControl, ReactiveFormsModule } from '@angular/forms';
import { ActivatedRoute, Router, RouterLink, RouterOutlet } from '@angular/router';
import { MatBadgeModule } from '@angular/material/badge';
import { MatButtonModule } from '@angular/material/button';
import { MatDividerModule } from '@angular/material/divider';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { MatMenuModule } from '@angular/material/menu';
import { MatSnackBar } from '@angular/material/snack-bar';
import { MatToolbarModule } from '@angular/material/toolbar';

import { Categoria } from './models/categoria.model';
import { AuthService } from './services/auth.service';
import { CarrinhoService } from './services/carrinho.service';
import { CategoriaService } from './services/categoria.service';

@Component({
  selector: 'app-root',
  imports: [
    RouterOutlet,
    RouterLink,
    ReactiveFormsModule,
    MatToolbarModule,
    MatButtonModule,
    MatIconModule,
    MatBadgeModule,
    MatMenuModule,
    MatDividerModule,
    MatFormFieldModule,
    MatInputModule
  ],
  templateUrl: './app.component.html',
  styleUrl: './app.component.scss'
})
export class AppComponent {
  private readonly categoriaService = inject(CategoriaService);
  private readonly route = inject(ActivatedRoute);
  private readonly router = inject(Router);
  private readonly snackBar = inject(MatSnackBar);

  readonly auth = inject(AuthService);
  readonly carrinho = inject(CarrinhoService);

  readonly buscaControl = new FormControl('', { nonNullable: true });
  readonly categorias = signal<Categoria[]>([]);
  readonly categoriaSelecionada = signal<string | null>(null);

  constructor() {
    this.carregarCategorias();

    this.route.queryParamMap.pipe(takeUntilDestroyed()).subscribe((params) => {
      this.categoriaSelecionada.set(params.get('categoria'));
      this.buscaControl.setValue(params.get('busca') ?? '', { emitEvent: false });
    });
  }

  buscar(): void {
    const busca = this.buscaControl.value.trim();

    void this.router.navigate(['/'], {
      queryParams: busca ? { busca } : {}
    });
  }

  sair(): void {
    this.auth.logout();
    this.snackBar.open('Você saiu da sua conta.', 'Fechar', { duration: 3000 });
    void this.router.navigate(['/']);
  }

  private carregarCategorias(): void {
    this.categoriaService.listar().subscribe({
      next: (categorias) => this.categorias.set(categorias),
      error: () => this.categorias.set([])
    });
  }
}
