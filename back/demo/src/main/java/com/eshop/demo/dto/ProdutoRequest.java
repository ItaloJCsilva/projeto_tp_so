package com.eshop.demo.dto;

import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

import java.math.BigDecimal;

public record ProdutoRequest(
        @NotBlank(message = "O nome é obrigatório")
        @Size(max = 150, message = "O nome deve ter no máximo 150 caracteres")
        String nome,

        @Size(max = 2000, message = "A descrição deve ter no máximo 2000 caracteres")
        String descricao,

        @Size(max = 100, message = "A marca deve ter no máximo 100 caracteres")
        String marca,

        @NotNull(message = "O preço é obrigatório")
        @Positive(message = "O preço deve ser maior que zero")
        @Digits(integer = 10, fraction = 2, message = "O preço deve ter no máximo 2 casas decimais")
        BigDecimal preco,

        @Positive(message = "O preço PIX deve ser maior que zero")
        @Digits(integer = 10, fraction = 2, message = "O preço PIX deve ter no máximo 2 casas decimais")
        BigDecimal precoPix,

        @NotNull(message = "O estoque é obrigatório")
        @PositiveOrZero(message = "O estoque não pode ser negativo")
        Integer estoque,

        @Size(max = 500, message = "A URL da imagem deve ter no máximo 500 caracteres")
        String imagemUrl,

        @NotNull(message = "A categoria é obrigatória")
        Long categoriaId
) {
}
