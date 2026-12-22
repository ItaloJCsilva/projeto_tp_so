package com.eshop.demo.dto;

import com.eshop.demo.entity.StatusPedido;

import java.math.BigDecimal;
import java.time.LocalDateTime;
import java.util.List;

public record PedidoResponse(
        Long id,
        LocalDateTime data,
        BigDecimal total,
        StatusPedido status,
        List<ItemPedidoResponse> itens
) {
}
