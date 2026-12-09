import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { Observable } from 'rxjs';

import { environment } from '../../environments/environment';

@Injectable({ providedIn: 'root' })
export class TesteService {
  private readonly http = inject(HttpClient);

  executarCpu(): Observable<string> {
    return this.http.get(`${environment.apiUrl}/teste/cpu`, { responseType: 'text' });
  }
}
