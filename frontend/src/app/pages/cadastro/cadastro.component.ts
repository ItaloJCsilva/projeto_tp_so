import { Component, inject, signal } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { ActivatedRoute, Router, RouterLink } from '@angular/router';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatInputModule } from '@angular/material/input';
import { MatSnackBar } from '@angular/material/snack-bar';

import { mensagemErro } from '../../core/error.util';
import { AuthService } from '../../services/auth.service';

@Component({
  selector: 'app-cadastro',
  imports: [
    RouterLink,
    ReactiveFormsModule,
    MatButtonModule,
    MatCardModule,
    MatFormFieldModule,
    MatInputModule
  ],
  templateUrl: './cadastro.component.html',
  styleUrl: '../auth.scss'
})
export class CadastroComponent {
  private readonly authService = inject(AuthService);
  private readonly fb = inject(FormBuilder);
  private readonly route = inject(ActivatedRoute);
  private readonly router = inject(Router);
  private readonly snackBar = inject(MatSnackBar);

  readonly enviando = signal(false);
  readonly returnUrl = this.route.snapshot.queryParamMap.get('returnUrl') ?? '/';

  readonly form = this.fb.nonNullable.group({
    nome: ['', [Validators.required, Validators.maxLength(120)]],
    email: ['', [Validators.required, Validators.email, Validators.maxLength(150)]],
    senha: ['', [Validators.required, Validators.minLength(8), Validators.maxLength(72)]]
  });

  get returnUrlQuery(): { returnUrl?: string } {
    return this.returnUrl !== '/' ? { returnUrl: this.returnUrl } : {};
  }

  cadastrar(): void {
    if (this.form.invalid) {
      this.form.markAllAsTouched();
      return;
    }

    const dados = this.form.getRawValue();
    this.enviando.set(true);

    this.authService.register(dados).subscribe({
      next: () => {
        // Cadastro concluído: faz login automaticamente com as mesmas credenciais.
        this.authService.login({ email: dados.email, senha: dados.senha }).subscribe({
          next: () => {
            this.enviando.set(false);
            this.snackBar.open('Cadastro realizado com sucesso!', 'Fechar', { duration: 4000 });
            void this.router.navigateByUrl(this.destinoSeguro());
          },
          error: () => {
            this.enviando.set(false);
            this.snackBar.open('Cadastro realizado. Faça login para continuar.', 'Fechar', {
              duration: 5000
            });
            void this.router.navigate(['/login'], { queryParams: this.returnUrlQuery });
          }
        });
      },
      error: (erro) => {
        this.enviando.set(false);
        this.snackBar.open(mensagemErro(erro), 'Fechar', { duration: 5000 });
      }
    });
  }

  private destinoSeguro(): string {
    return this.returnUrl.startsWith('/') && !this.returnUrl.startsWith('//')
      ? this.returnUrl
      : '/';
  }
}
