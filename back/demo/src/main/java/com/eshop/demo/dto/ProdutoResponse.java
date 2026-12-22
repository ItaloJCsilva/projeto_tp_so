package com.eshop.demo.dto;

import java.math.BigDecimal;

public record ProdutoResponse(
        Long id,
        String nome,
        String descricao,
        String marca,
        BigDecimal preco,
        BigDecimal precoPix,
        Integer estoque,
        String imagemUrl,
        Long categoriaId,
        String categoriaNome
) {
}
