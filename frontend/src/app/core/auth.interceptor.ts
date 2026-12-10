import { HttpErrorResponse, HttpInterceptorFn } from '@angular/common/http';
import { inject } from '@angular/core';
import { Router } from '@angular/router';
import { MatSnackBar } from '@angular/material/snack-bar';
import { catchError, throwError } from 'rxjs';

import { AuthService } from '../services/auth.service';

export const authInterceptor: HttpInterceptorFn = (req, next) => {
  const authService = inject(AuthService);
  const router = inject(Router);
  const snackBar = inject(MatSnackBar);

  const isApi = req.url.startsWith('/api');
  const isAuthEndpoint =
    req.url.includes('/api/auth/login') || req.url.includes('/api/auth/register');
  const token = isApi && !isAuthEndpoint ? authService.token : null;

  const requisicao = token
    ? req.clone({ setHeaders: { Authorization: `Bearer ${token}` } })
    : req;

  return next(requisicao).pipe(
    catchError((erro: HttpErrorResponse) => {
      const deveTratar401 =
        erro.status === 401 && isApi && !isAuthEndpoint && !router.url.startsWith('/login');

      if (deveTratar401) {
        const returnUrl = router.url;
        authService.logout();

        void router.navigate(['/login'], {
          queryParams: { returnUrl }
        });

        snackBar.open('Sessão expirada. Faça login novamente.', 'Fechar', {
          duration: 5000
        });
      }

      return throwError(() => erro);
    })
  );
};
