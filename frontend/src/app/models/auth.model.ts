export type Papel = 'ADMIN' | 'CLIENTE';

export interface LoginRequest {
  email: string;
  senha: string;
}

export interface RegistroRequest {
  nome: string;
  email: string;
  senha: string;
}

/**
 * Contrato de POST /api/auth/login.
 * O backend envia a expiração do token em `expiraEm` (Instant ISO-8601).
 */
export interface AuthResponse {
  token: string;
  tipo: string;
  nome: string;
  email: string;
  papel: Papel;
  expiraEm: string;
}

export interface UsuarioResponse {
  id: number;
  nome: string;
  email: string;
  papel: Papel;
}

export interface UsuarioLogado {
  token: string;
  nome: string;
  email: string;
  papel: Papel;
  expiraEm: string;
}
