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
  selector: 'app-login',
  imports: [
    RouterLink,
    ReactiveFormsModule,
    MatButtonModule,
    MatCardModule,
    MatFormFieldModule,
    MatInputModule
  ],
  templateUrl: './login.component.html',
  styleUrl: '../auth.scss'
})
export class LoginComponent {
  private readonly authService = inject(AuthService);
  private readonly fb = inject(FormBuilder);
  private readonly route = inject(ActivatedRoute);
  private readonly router = inject(Router);
  private readonly snackBar = inject(MatSnackBar);

  readonly enviando = signal(false);
  readonly returnUrl = this.route.snapshot.queryParamMap.get('returnUrl') ?? '/';

  readonly form = this.fb.nonNullable.group({
    email: ['', [Validators.required, Validators.email]],
    senha: ['', [Validators.required, Validators.minLength(8)]]
  });

  get returnUrlQuery(): { returnUrl?: string } {
    return this.returnUrl !== '/' ? { returnUrl: this.returnUrl } : {};
  }

  entrar(): void {
    if (this.form.invalid) {
      this.form.markAllAsTouched();
      return;
    }

    this.enviando.set(true);

    this.authService.login(this.form.getRawValue()).subscribe({
      next: () => {
        this.enviando.set(false);
        void this.router.navigateByUrl(this.destinoSeguro());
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
