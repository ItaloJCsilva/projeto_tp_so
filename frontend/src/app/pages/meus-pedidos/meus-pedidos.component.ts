import { CurrencyPipe, DatePipe } from '@angular/common';
import { Component, inject, signal } from '@angular/core';
import { RouterLink } from '@angular/router';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatIconModule } from '@angular/material/icon';
import { MatProgressSpinnerModule } from '@angular/material/progress-spinner';
import { MatSnackBar } from '@angular/material/snack-bar';

import { mensagemErro } from '../../core/error.util';
import { Pedido, StatusPedido } from '../../models/pedido.model';
import { PedidoService } from '../../services/pedido.service';

@Component({
  selector: 'app-meus-pedidos',
  imports: [
    RouterLink,
    CurrencyPipe,
    DatePipe,
    MatButtonModule,
    MatCardModule,
    MatIconModule,
    MatProgressSpinnerModule
  ],
  templateUrl: './meus-pedidos.component.html',
  styleUrl: './meus-pedidos.component.scss'
})
export class MeusPedidosComponent {
  private readonly pedidoService = inject(PedidoService);
  private readonly snackBar = inject(MatSnackBar);

  readonly pedidos = signal<Pedido[]>([]);
  readonly carregando = signal(true);

  constructor() {
    this.carregar();
  }

  rotuloStatus(status: StatusPedido): string {
    const rotulos: Record<StatusPedido, string> = {
      CRIADO: 'Criado',
      CONFIRMADO: 'Confirmado',
      CANCELADO: 'Cancelado',
      CONCLUIDO: 'Concluído'
    };

    return rotulos[status] ?? status;
  }

  private carregar(): void {
    this.pedidoService.meus().subscribe({
      next: (pedidos) => {
        this.pedidos.set(pedidos);
        this.carregando.set(false);
      },
      error: (erro) => {
        this.carregando.set(false);
        this.snackBar.open(mensagemErro(erro), 'Fechar', { duration: 6000 });
      }
    });
  }
}
