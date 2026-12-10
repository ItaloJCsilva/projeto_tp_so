import { HttpClient } from '@angular/common/http';
import { Injectable, inject, signal } from '@angular/core';
import { Observable, tap } from 'rxjs';

import { environment } from '../../environments/environment';
import {
  AuthResponse,
  LoginRequest,
  RegistroRequest,
  UsuarioLogado,
  UsuarioResponse
} from '../models/auth.model';

const STORAGE_KEY = 'techhard.usuario';

@Injectable({ providedIn: 'root' })
export class AuthService {
  private readonly http = inject(HttpClient);
  private readonly apiUrl = `${environment.apiUrl}/auth`;

  private readonly _currentUser = signal<UsuarioLogado | null>(this.restaurarSessao());

  /** Usuário logado (ou null). Signal usado pela toolbar e pelos guards. */
  readonly currentUser = this._currentUser.asReadonly();

  /** true quando existe usuário e o token ainda não expirou. */
  isLoggedIn(): boolean {
    const usuario = this._currentUser();
    return !!usuario && new Date(usuario.expiraEm).getTime() > Date.now();
  }

  isAdmin(): boolean {
    return this.isLoggedIn() && this._currentUser()?.papel === 'ADMIN';
  }

  get token(): string | null {
    return this.isLoggedIn() ? (this._currentUser()?.token ?? null) : null;
  }

  login(credenciais: LoginRequest): Observable<AuthResponse> {
    return this.http.post<AuthResponse>(`${this.apiUrl}/login`, credenciais).pipe(
      tap((resposta) => this.persistir(this.paraUsuarioLogado(resposta)))
    );
  }

  register(dados: RegistroRequest): Observable<UsuarioResponse> {
    return this.http.post<UsuarioResponse>(`${this.apiUrl}/register`, dados);
  }

  me(): Observable<UsuarioResponse> {
    return this.http.get<UsuarioResponse>(`${this.apiUrl}/me`).pipe(
      tap((usuario) => {
        const atual = this._currentUser();
        if (!atual) {
          return;
        }

        this.persistir({
          ...atual,
          nome: usuario.nome,
          email: usuario.email,
          papel: usuario.papel
        });
      })
    );
  }

  logout(): void {
    localStorage.removeItem(STORAGE_KEY);
    this._currentUser.set(null);
  }

  private paraUsuarioLogado(resposta: AuthResponse): UsuarioLogado {
    return {
      token: resposta.token,
      nome: resposta.nome,
      email: resposta.email,
      papel: resposta.papel,
      expiraEm: resposta.expiraEm
    };
  }

  private persistir(usuario: UsuarioLogado): void {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(usuario));
    this._currentUser.set(usuario);
  }

  private restaurarSessao(): UsuarioLogado | null {
    try {
      const bruto = localStorage.getItem(STORAGE_KEY);

      if (!bruto) {
        return null;
      }

      const usuario = JSON.parse(bruto) as UsuarioLogado;
      const expirado = !usuario.expiraEm || new Date(usuario.expiraEm).getTime() <= Date.now();

      if (!usuario.token || expirado) {
        localStorage.removeItem(STORAGE_KEY);
        return null;
      }

      return usuario;
    } catch {
      localStorage.removeItem(STORAGE_KEY);
      return null;
    }
  }
}
