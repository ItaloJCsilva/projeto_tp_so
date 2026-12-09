import { HttpClient, HttpParams } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { Observable } from 'rxjs';

import { environment } from '../../environments/environment';
import { Page } from '../models/page.model';
import { Produto, ProdutoRequest } from '../models/produto.model';

export interface FiltrosProduto {
  categoria?: number | null;
  busca?: string | null;
  page?: number;
  size?: number;
}

@Injectable({ providedIn: 'root' })
export class ProdutoService {
  private readonly http = inject(HttpClient);
  private readonly apiUrl = `${environment.apiUrl}/produtos`;

  listar(filtros: FiltrosProduto = {}): Observable<Page<Produto>> {
    let params = new HttpParams()
      .set('page', String(filtros.page ?? 0))
      .set('size', String(filtros.size ?? 12));

    if (filtros.categoria != null) {
      params = params.set('categoria', String(filtros.categoria));
    }

    const busca = filtros.busca?.trim();
    if (busca) {
      params = params.set('busca', busca);
    }

    return this.http.get<Page<Produto>>(this.apiUrl, { params });
  }

  buscarPorId(id: number): Observable<Produto> {
    return this.http.get<Produto>(`${this.apiUrl}/${id}`);
  }

  criar(produto: ProdutoRequest): Observable<Produto> {
    return this.http.post<Produto>(this.apiUrl, produto);
  }

  atualizar(id: number, produto: ProdutoRequest): Observable<Produto> {
    return this.http.put<Produto>(`${this.apiUrl}/${id}`, produto);
  }

  excluir(id: number): Observable<void> {
    return this.http.delete<void>(`${this.apiUrl}/${id}`);
  }
}
