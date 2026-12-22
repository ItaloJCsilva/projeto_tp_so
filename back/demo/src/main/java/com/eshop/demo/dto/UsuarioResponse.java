package com.eshop.demo.dto;

import com.eshop.demo.entity.Papel;

public record UsuarioResponse(
        Long id,
        String nome,
        String email,
        Papel papel
) {
}
