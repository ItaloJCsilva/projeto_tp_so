package com.eshop.demo.dto;

import com.eshop.demo.entity.Papel;

import java.time.Instant;

public record LoginResponse(
        String token,
        String tipo,
        String nome,
        String email,
        Papel papel,
        Instant expiraEm
) {
}
