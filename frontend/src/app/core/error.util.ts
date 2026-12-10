import { HttpErrorResponse } from '@angular/common/http';

/**
 * Extrai a mensagem amigável devolvida pela API ({ "erro": "..." }).
 */
export function mensagemErro(erro: unknown): string {
  if (erro instanceof HttpErrorResponse) {
    if (erro.status === 0) {
      return 'Não foi possível conectar ao servidor. Tente novamente.';
    }

    const corpo = erro.error;

    if (typeof corpo === 'string' && corpo.trim()) {
      return corpo;
    }

    if (corpo && typeof corpo === 'object') {
      const resposta = corpo as { erro?: unknown; message?: unknown };

      if (typeof resposta.erro === 'string' && resposta.erro.trim()) {
        return resposta.erro;
      }

      if (typeof resposta.message === 'string' && resposta.message.trim()) {
        return resposta.message;
      }
    }

    return `Erro inesperado (HTTP ${erro.status}).`;
  }

  return 'Erro inesperado. Tente novamente.';
}
